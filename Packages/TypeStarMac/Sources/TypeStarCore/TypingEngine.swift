import Foundation

// MARK: - 结果类型

/// 每次按键的反馈
public enum KeyResult: Equatable {
    case correct
    case wrong(expected: Character)   // 打错：严格模式不推进；宽松模式标红后继续
    case unitCompleted                // 打完一个词/单元
    case sessionCompleted(SessionResult)
}

/// 验证策略（借鉴 Open-Typer 的可插拔验证器思想）
public enum ValidationMode: String, Codable, Hashable, Sendable {
    /// 严格：打错不推进，等重打（儿童友好）
    case blockOnError
    /// 宽松：打错标红继续，结算时统一统计（真实打字体验，句子/导入文本适用）
    case freeTyping
}

/// 当前单元内已输入的字符及其正误（宽松模式渲染用）
public struct TypedChar: Equatable, Sendable {
    public let char: Character
    public let correct: Bool

    public init(char: Character, correct: Bool) {
        self.char = char
        self.correct = correct
    }
}

/// 一局结算
public struct SessionResult: Equatable {
    public let duration: TimeInterval
    public let keystrokes: Int
    public let correct: Int
    public let wrong: Int
    public let accuracy: Double       // 0...1
    public let cpm: Double            // 每分钟正确字符数
    public let wpm: Double            // 每分钟正确词数（5 字符 = 1 词）
    public let stars: Int
    public let consistency: Double    // 0...100 节奏稳定性（按秒 CPM 的 kogasa 变异）

    public init(duration: TimeInterval, keystrokes: Int, correct: Int, wrong: Int,
                accuracy: Double, cpm: Double, wpm: Double = 0, stars: Int,
                consistency: Double = 0) {
        self.duration = duration
        self.keystrokes = keystrokes
        self.correct = correct
        self.wrong = wrong
        self.accuracy = accuracy
        self.cpm = cpm
        self.wpm = wpm
        self.stars = stars
        self.consistency = consistency
    }
}

/// 已完成单元的节奏快照（每词速度点数据源）。
/// duration 为"词距"口径：本单元完成时刻 − 上一单元完成时刻（首单元从首键起算），
/// 含词间停顿——这是学习者感知的真实节奏，也便于暴露"哪个词卡住了"。
public struct UnitTiming: Equatable, Sendable {
    public let index: Int              // 单元下标（对应 units[index]）
    public let charCount: Int          // 单元字符数
    public let duration: TimeInterval  // 打完该单元的净用时（暂停已剔除）

    public init(index: Int, charCount: Int, duration: TimeInterval) {
        self.index = index
        self.charCount = charCount
        self.duration = duration
    }

    /// 该单元的平均键速（CPM）；duration 非正时为 0
    public var cpm: Double {
        guard duration > 0.05 else { return 0 }
        return Double(charCount) / duration * 60
    }
}

/// 实时统计快照（视图层轮询用）
public struct LiveStats {
    public let elapsed: TimeInterval
    public let overallCPM: Double
    public let rollingCPM: Double     // 最近 10 秒滑动窗口
    public let overallWPM: Double
    public let rollingWPM: Double     // 最近 10 秒滑动窗口
    public let accuracy: Double
    public let keystrokes: Int
    public let correct: Int
    public let wrong: Int
    public let mistypes: [(Character, Int)]   // 按次数降序
}

// MARK: - 双字转移计时

/// 双字聚合：键 = 文本中相邻两字符（"th" = 给定 t 打 h）。
/// 打字速度的瓶颈在手指转移，单键计时无法区分——qu 对谁都快，个人弱的是特定转移。
public struct BigramTally: Sendable {
    public var hitCount = 0        // 该转移被尝试的次数（含误击）
    public var missCount = 0       // 其中第二个字符打错的次数
    var timeSum: Double = 0        // 有效计时样本的毫秒总和
    var timeCount = 0              // 有效计时样本数

    /// 有效计时的平均毫秒（无样本为 nil）
    public var meanMs: Double? {
        timeCount > 0 ? timeSum / Double(timeCount) : nil
    }

    /// 转成可持久化的直方图条目
    public var persisted: BigramHit {
        BigramHit(hitCount: hitCount, missCount: missCount, timeToType: meanMs ?? 0)
    }
}

// MARK: - 打字引擎

/// 纯逻辑打字状态机：输入字符序列（词表/字符对/句子），逐键推进。
/// 通过注入 `clock` 实现时间可控、可单测。线程模型：仅在调用方线程使用（UI 主线程）。
public final class TypingEngine {

    private let clock: () -> Date
    private let goals: StageGoals
    /// 验证策略：宽松模式下打错也推进
    public let validationMode: ValidationMode

    public private(set) var units: [String]        // 待打单元（词或字符对）
    public private(set) var unitIndex: Int = 0
    public private(set) var charIndex: Int = 0     // 当前单元内位置

    private var startDate: Date?
    private var endDate: Date?
    /// 暂停累计时长（从 elapsed 中扣除，保证 CPM 不被离开时间稀释）
    private var totalPaused: TimeInterval = 0
    private var pausedAt: Date?
    public private(set) var isPaused = false
    public private(set) var keystrokes = 0
    public private(set) var correctCount = 0
    public private(set) var wrongCount = 0
    /// 误击统计：键 = 期望字符（“哪个键没打对”比“打成了什么”对教学更有用）
    public private(set) var mistypes: [Character: Int] = [:]
    /// 混淆键对统计（“期望→实际”，如 "s→d"）：相邻键混淆分析的数据基础
    public private(set) var mistypedPairs: [String: Int] = [:]
    /// 每个字符的正确击键计数（指法画像数据源：char → finger 聚合）
    public private(set) var correctByChar: [Character: Int] = [:]
    /// 双字转移计时（诊断/掌握度数据源；只在同一单元内的相邻字符间统计）
    public private(set) var bigramTallies: [String: BigramTally] = [:]
    /// 双字计时有效区间：更快的样本视为连击/粘贴伪迹，更慢的视为分心/暂停，
    /// 两者都计入命中但不计入计时均值（保护速度估计不失真）
    public static let minPlausibleMs: Double = 40
    public static let maxPlausibleMs: Double = 12_000
    /// 当前单元内已输入字符（宽松模式标红渲染用；严格模式下恒等于正确前缀）
    public private(set) var typedChars: [TypedChar] = []
    /// 自开局起每个正确键的时间偏移，用于滑动 CPM
    private var correctOffsets: [TimeInterval] = []
    /// 上一单元完成的时间偏移（词距基线；首单元在首个正确键处立基线）
    private var unitBoundaryOffset: TimeInterval?
    /// 已完成单元的逐词节奏（每词速度点数据源）
    public private(set) var unitTimings: [UnitTiming] = []
    /// 相邻正确键的时间间隔（用于节奏分析）
    public private(set) var charTimings: [Double] = []
    /// 上一次正确击键的时间偏移（用于计算间隔）
    private var lastCorrectOffset: TimeInterval?
    /// 最近一次被接受击键的对错。收尾键（最后一词的最后一字符）随
    /// `.sessionCompleted` 返回、不经过 `.correct`/`.unitCompleted`——
    /// 游戏场景靠它把收尾键照常入账（键分/连击），否则每局最后一键
    /// 与最后一词永远丢失、两套连击口径逐词漂移
    public private(set) var lastKeyWasCorrect: Bool?

    public private(set) var result: SessionResult?

    /// 同键连击节流阈值：按住键不放的系统自动重复（key repeat）不算真实击键。
    /// SwiftUI 的 KeyPress 拿不到 NSEvent.isARepeat，用"同字符 + 间隔"启发式近似：
    /// 100ms（10 键/秒）覆盖系统 repeat 档位的大部分区间（含默认档 ~90ms），
    /// 而儿童正常重按同键远慢于此；成人快速双写同字母（ll/ss）约 100-130ms，边界之上
    public static let keyRepeatThreshold: TimeInterval = 0.1
    private var lastInputChar: Character?
    private var lastInputOffset: TimeInterval?

    public init(units: [String], goals: StageGoals = StageGoals(),
                mode: ValidationMode = .blockOnError, clock: (() -> Date)? = nil) {
        self.units = units.filter { !$0.isEmpty }
        self.goals = goals
        self.validationMode = mode
        self.clock = clock ?? Date.init
    }

    /// 严格模式的容错档（TypingClub "Block on error(s)" 的 1st/2nd/3rd）：
    /// 0 = 打错立即阻断；N = 连续第 N 次打错前照常推进（标红），第 N+1 次阻断等重打。
    /// 只在 blockOnError 下生效；宽松模式打错天然全推进。
    public private(set) var wrongTolerance: Int = 0
    /// 连续打错计数（打对/退格归零或回退）
    private var wrongStreak = 0

    /// 带容错档的初始化
    public static func make(units: [String], goals: StageGoals = StageGoals(),
                            mode: ValidationMode = .blockOnError,
                            wrongTolerance: Int = 0,
                            clock: (() -> Date)? = nil) -> TypingEngine {
        let engine = TypingEngine(units: units, goals: goals, mode: mode, clock: clock)
        engine.wrongTolerance = max(0, wrongTolerance)
        return engine
    }

    // MARK: 状态查询

    public var isFinished: Bool { result != nil }
    public var isEmpty: Bool { units.isEmpty }
    /// 是否已经打出第一键（计时已开始）
    public var hasStarted: Bool { startDate != nil }

    /// 当前应打的字符；结束或无内容时为 nil
    public var expected: Character? {
        guard !isFinished, unitIndex < units.count else { return nil }
        let chars = Array(units[unitIndex])
        guard charIndex < chars.count else { return nil }
        return chars[charIndex]
    }

    public var currentUnit: String? {
        guard unitIndex < units.count else { return nil }
        return units[unitIndex]
    }

    /// 当前单元已打正确的前缀
    public var typedPrefix: String {
        guard let unit = currentUnit else { return "" }
        return String(unit.prefix(charIndex))
    }

    public var progressFraction: Double {
        guard !units.isEmpty else { return 0 }
        let done = units[..<unitIndex].reduce(0) { $0 + $1.count } + charIndex
        let total = units.reduce(0) { $0 + $1.count }
        guard total > 0 else { return 0 }
        return Double(done) / Double(total)
    }

    /// 距首键的秒数（未开始为 0；暂停期间冻结）
    public var elapsed: TimeInterval {
        guard let start = startDate else { return 0 }
        let now = isPaused ? pausedAt! : (endDate ?? clock())
        return max(0, now.timeIntervalSince(start) - totalPaused)
    }

    // MARK: 暂停

    /// 暂停计时（窗口失焦/切走时调用；未开始或已结束则忽略）
    public func pause() {
        guard !isPaused, result == nil, startDate != nil else { return }
        pausedAt = clock()
        isPaused = true
    }

    public func resume() {
        guard isPaused, let p = pausedAt else { return }
        totalPaused += clock().timeIntervalSince(p)
        pausedAt = nil
        isPaused = false
        // 暂停后的第一个键不与暂停前的键构成计时样本（间隔被暂停污染）
        lastCorrectOffset = nil
    }

    // MARK: 输入

    @discardableResult
    public func input(_ char: Character) -> KeyResult? {
        guard !isPaused, !isFinished, let expected else { return nil }
        let now = clock()
        if startDate == nil { startDate = now }
        let offset = now.timeIntervalSince(startDate!)
        // 按住不放的自动重复：同字符且间隔近到不可能是两次按压 → 忽略，
        // 不计 keystrokes、不推进、不入统计（否则孩子手压住键会瞬间刷爆误击）。
        // 这里的间隔保持墙钟口径：跨暂停的同键重按（间隔含暂停）不该被判成 repeat
        if char == lastInputChar, let last = lastInputOffset,
           offset - last < Self.keyRepeatThreshold {
            return nil
        }
        lastInputChar = char
        lastInputOffset = offset
        // 统计一律用净偏移（扣除暂停），与 elapsed/advanceUnit 同口径——
        // 混用墙钟偏移会让恢复后的键越过 CPM 曲线的桶界（全部挤进最后一桶，
        // 稳定性失真）、滚动窗口算入暂停前的旧键、首词节奏被 max(0,…)
        // 钳成 0。pause() 只在首键后生效，净偏移恒非负
        let netOffset = max(0, offset - totalPaused)
        keystrokes += 1
        let unitChars = Array(units[unitIndex])

        if char == expected {
            correctCount += 1
            lastKeyWasCorrect = true
            wrongStreak = 0
            correctByChar[char, default: 0] += 1
            correctOffsets.append(netOffset)
            // 首个正确键即词距计时基线（避免"开始前的犹豫"算进第一个词）
            if unitBoundaryOffset == nil { unitBoundaryOffset = netOffset }
            // 记录与上一次正确击键的时间间隔
            let intervalMs: Double?
            if let last = lastCorrectOffset {
                let dt = (netOffset - last) * 1000
                charTimings.append(netOffset - last)
                intervalMs = dt
            } else {
                intervalMs = nil
            }
            lastCorrectOffset = netOffset
            recordBigram(unitChars: unitChars, position: charIndex,
                         timedMs: charIndex > 0 ? intervalMs : nil, miss: false)
            typedChars.append(TypedChar(char: char, correct: true))
            charIndex += 1

            if charIndex >= units[unitIndex].count {
                return advanceUnit(now: now)
            }
            return .correct
        } else {
            wrongCount += 1
            lastKeyWasCorrect = false
            wrongStreak += 1
            mistypes[expected, default: 0] += 1
            mistypedPairs["\(expected)→\(char)", default: 0] += 1
            // 误击计入对应双字转移的 miss（键位按期望文本对，与实际打错的键无关）
            if charIndex > 0 {
                recordBigram(unitChars: unitChars, position: charIndex, timedMs: nil, miss: true)
            }

            // 宽松模式全推进；严格+容错档时连续前 N 次打错也推进（标红），
            // 第 N+1 次起阻断等重打——打错的收尾键同样会随 unitCompleted 返回
            let allowAdvance = validationMode == .freeTyping
                || (validationMode == .blockOnError && wrongStreak <= wrongTolerance)
            if allowAdvance {
                typedChars.append(TypedChar(char: char, correct: false))
                charIndex += 1
                if charIndex >= units[unitIndex].count {
                    return advanceUnit(now: now)
                }
            }
            return .wrong(expected: expected)
        }
    }

    // MARK: 退格

    /// 退格：宽松模式下撤销当前单元内最后一个已记录的字符（光标回退一位，可重打）。
    /// 只回退「用户打出的字符」：不跨单元边界（打完的词不可反悔）、不动题目本身；
    /// 已计入的统计（误击/正确数/生词本）不回滚——错误发生过就留在账上，
    /// 退格只是改写当前词面，让这一词能以正确的拼写收尾。
    /// 严格模式打错本就不推进（屏上永远是正确前缀），无可回退，恒为空操作。
    @discardableResult
    public func backspace() -> Bool {
        guard validationMode == .freeTyping || wrongTolerance > 0,
              !isPaused, !isFinished,
              charIndex > 0, typedChars.count == charIndex else { return false }
        // 退掉一个打错的字符时同步回退连错计数，容错额度得以重用
        if let last = typedChars.last, !last.correct {
            wrongStreak = max(0, wrongStreak - 1)
        }
        typedChars.removeLast()
        charIndex -= 1
        return true
    }

    /// 记录 position 处字符的双字转移（前字符取自单元内文本）。
    /// 单元首字符无前驱（且跨单元的间隔混入换词延迟），不计入。
    private func recordBigram(unitChars: [Character], position: Int,
                              timedMs: Double?, miss: Bool) {
        guard position > 0, position < unitChars.count else { return }
        let key = String(unitChars[position - 1]) + String(unitChars[position])
        var tally = bigramTallies[key] ?? BigramTally()
        if miss {
            tally.missCount += 1
        } else {
            tally.hitCount += 1
            if let ms = timedMs,
               ms >= Self.minPlausibleMs, ms <= Self.maxPlausibleMs {
                tally.timeSum += ms
                tally.timeCount += 1
            }
        }
        bigramTallies[key] = tally
    }

    /// 单元完成推进（正确打完或宽松模式打满）
    private func advanceUnit(now: Date) -> KeyResult {
        // 词距记录：完成时刻 − 上一单元完成时刻（offsets 已剔暂停，与 CPM 同口径）
        if let start = startDate {
            let offset = max(0, now.timeIntervalSince(start) - totalPaused)
            let duration = unitBoundaryOffset.map { max(0, offset - $0) } ?? 0
            unitBoundaryOffset = offset
            unitTimings.append(UnitTiming(index: unitIndex,
                                          charCount: units[unitIndex].count,
                                          duration: duration))
        }
        unitIndex += 1
        charIndex = 0
        typedChars = []
        if unitIndex >= units.count {
            let r = makeResult(end: now)
            result = r
            return .sessionCompleted(r)
        }
        return .unitCompleted
    }

    // MARK: 统计

    /// 每秒正确击键数 → CPM 序列（结算曲线图 / 稳定性计算共用）
    public func cpmSeries() -> [Double] {
        let total = Int(elapsed.rounded(.up))
        guard total > 0 else { return [] }
        let bins = Metrics.binBySecond(offsets: correctOffsets, totalSeconds: total)
        return bins.map { Double($0) * 60 }
    }

    public func liveStats() -> LiveStats {
        let time = elapsed
        let acc = keystrokes > 0 ? Double(correctCount) / Double(keystrokes) : 1
        let oCPM = cpm(window: nil, elapsed: time)
        let rCPM = cpm(window: 10, elapsed: time)
        return LiveStats(
            elapsed: time,
            overallCPM: oCPM,
            rollingCPM: rCPM,
            overallWPM: oCPM / 5.0,
            rollingWPM: rCPM / 5.0,
            accuracy: acc,
            keystrokes: keystrokes,
            correct: correctCount,
            wrong: wrongCount,
            mistypes: mistypes.sorted { $0.value > $1.value }
        )
    }

    /// CPM：window 为 nil 时为全程平均；否则为最近 window 秒滑动值
    private func cpm(window: TimeInterval?, elapsed: TimeInterval) -> Double {
        guard elapsed > 0.15 else { return 0 }
        let count: Int
        if let window {
            let cutoff = elapsed - window
            // correctOffsets 按时间升序：二分找第一个 > cutoff 的下标。
            // 实时统计每秒轮询一次，线性扫描会随局长越来越慢
            var lo = 0, hi = correctOffsets.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if correctOffsets[mid] <= cutoff { lo = mid + 1 } else { hi = mid }
            }
            count = correctOffsets.count - lo
            // 窗口未满时按实际时长折算，避免开局虚高
            let span = min(elapsed, window)
            guard span > 0.15 else { return 0 }
            return Double(count) / span * 60
        } else {
            count = correctCount
            return Double(count) / elapsed * 60
        }
    }

    private func makeResult(end: Date) -> SessionResult {
        endDate = end
        let duration = elapsed
        let acc = keystrokes > 0 ? Double(correctCount) / Double(keystrokes) : 0
        let overall = duration > 0 ? Double(correctCount) / duration * 60 : 0
        let wpm = duration > 0 ? Double(correctCount) / 5.0 / (duration / 60.0) : 0
        let consistency = Metrics.consistency(perSecondCPM: cpmSeries())
        return SessionResult(
            duration: duration,
            keystrokes: keystrokes,
            correct: correctCount,
            wrong: wrongCount,
            accuracy: acc,
            cpm: overall,
            wpm: wpm,
            stars: goals.stars(accuracy: acc, cpm: overall),
            consistency: consistency
        )
    }

    /// 提前结束并结算（基准测试计时到点由外部调用；未开始或已结束则无效）
    @discardableResult
    public func finish() -> KeyResult? {
        guard result == nil, startDate != nil else { return nil }
        let r = makeResult(end: clock())
        result = r
        return .sessionCompleted(r)
    }
}
