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

    public init(duration: TimeInterval, keystrokes: Int, correct: Int, wrong: Int,
                accuracy: Double, cpm: Double, wpm: Double = 0, stars: Int) {
        self.duration = duration
        self.keystrokes = keystrokes
        self.correct = correct
        self.wrong = wrong
        self.accuracy = accuracy
        self.cpm = cpm
        self.wpm = wpm
        self.stars = stars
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
    /// 当前单元内已输入字符（宽松模式标红渲染用；严格模式下恒等于正确前缀）
    public private(set) var typedChars: [TypedChar] = []
    /// 自开局起每个正确键的时间偏移，用于滑动 CPM
    private var correctOffsets: [TimeInterval] = []
    /// 相邻正确键的时间间隔（用于节奏分析）
    public private(set) var charTimings: [Double] = []
    /// 上一次正确击键的时间偏移（用于计算间隔）
    private var lastCorrectOffset: TimeInterval?

    public private(set) var result: SessionResult?

    public init(units: [String], goals: StageGoals = StageGoals(),
                mode: ValidationMode = .blockOnError, clock: (() -> Date)? = nil) {
        self.units = units.filter { !$0.isEmpty }
        self.goals = goals
        self.validationMode = mode
        self.clock = clock ?? Date.init
    }

    // MARK: 状态查询

    public var isFinished: Bool { result != nil }
    public var isEmpty: Bool { units.isEmpty }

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
    }

    // MARK: 输入

    @discardableResult
    public func input(_ char: Character) -> KeyResult? {
        guard !isPaused, !isFinished, let expected else { return nil }
        let now = clock()
        if startDate == nil { startDate = now }
        keystrokes += 1

        if char == expected {
            correctCount += 1
            correctByChar[char, default: 0] += 1
            let offset = now.timeIntervalSince(startDate!)
            correctOffsets.append(offset)
            // 记录与上一次正确击键的时间间隔
            if let last = lastCorrectOffset {
                charTimings.append(offset - last)
            }
            lastCorrectOffset = offset
            typedChars.append(TypedChar(char: char, correct: true))
            charIndex += 1

            if charIndex >= units[unitIndex].count {
                return advanceUnit(now: now)
            }
            return .correct
        } else {
            wrongCount += 1
            mistypes[expected, default: 0] += 1
            mistypedPairs["\(expected)→\(char)", default: 0] += 1

            if validationMode == .freeTyping {
                // 宽松模式：标红记录后照常推进
                typedChars.append(TypedChar(char: char, correct: false))
                charIndex += 1
                if charIndex >= units[unitIndex].count {
                    return advanceUnit(now: now)
                }
            }
            return .wrong(expected: expected)
        }
    }

    /// 单元完成推进（正确打完或宽松模式打满）
    private func advanceUnit(now: Date) -> KeyResult {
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
            count = correctOffsets.filter { $0 > cutoff }.count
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
        return SessionResult(
            duration: duration,
            keystrokes: keystrokes,
            correct: correctCount,
            wrong: wrongCount,
            accuracy: acc,
            cpm: overall,
            wpm: wpm,
            stars: goals.stars(accuracy: acc, cpm: overall)
        )
    }
}
