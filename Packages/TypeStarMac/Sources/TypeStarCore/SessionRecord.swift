import Foundation

// MARK: - 练习模式

/// 练习模式枚举：标识一次练习的类型
public enum PracticeMode: String, Codable, Hashable, Sendable {
    case stage           // 世界制课程
    case freePractice    // 自由练习
    case adaptive        // 弱点特训（AdaptivePlanner 挑最弱键）
    case benchmark       // 基准测试（限时测速）
    case vocab           // 词书馆练习（挂 stageId 记星级，成长页按词书维度统计）
    case library         // 文库馆整本书练习（按页记星；句子不进英语生词本）
    case arcade          // 星乐场小游戏局（成长页能力速览默认排除：短局冲刺不代表稳定水平）
}

// MARK: - 双字直方图

/// 单局内一个双字转移的聚合（键 = 文本相邻两字符，"th" = 给定 t 打 h）。
/// 可跨局回放构建按局 EMA → 每键掌握度（速度画像 / 键盘热力图 / 弱点特训的数据源）。
public struct BigramHit: Codable, Hashable, Sendable {
    public var hitCount: Int
    public var missCount: Int
    /// 有效计时的平均毫秒；0 = 该局无有效计时样本
    public var timeToType: Double

    public init(hitCount: Int, missCount: Int, timeToType: Double) {
        self.hitCount = hitCount
        self.missCount = missCount
        self.timeToType = timeToType
    }
}

// MARK: - 练习记录

/// 单次练习的完整记录，存入 PlayerProfile.sessionHistory
public struct SessionRecord: Codable, Identifiable, Hashable {
    public let id: UUID
    public let date: Date
    public let mode: PracticeMode
    public let stageId: Int?
    public let stageTitle: String?
    public let duration: TimeInterval
    public let keystrokes: Int
    public let correct: Int
    public let wrong: Int
    public let accuracy: Double       // 0...1
    public let cpm: Double            // 每分钟正确字符数
    public let wpm: Double            // 每分钟正确词数（5 字符 = 1 词）
    public let stars: Int
    /// per-key 错误计数：["a": 3] 表示期望字符 'a' 被误击 3 次
    public let keyMistypes: [String: Int]
    /// per-finger 错误计数：Finger.rawValue → 错误次数
    public let fingerErrorCounts: [Int: Int]
    /// per-finger 正确计数：Finger.rawValue → 正确次数
    public let fingerHitCounts: [Int: Int]
    /// 混淆键对计数（"期望→实际"）：指法诊断的数据源
    public let confusionPairs: [String: Int]
    /// 双字转移直方图（"th" → 命中/误击/均时）：速度画像与掌握度模型的数据源
    public let bigramHistogram: [String: BigramHit]
    /// 节奏稳定性 0...100（按秒 CPM 的 kogasa 变异）；旧记录缺省 0
    public let consistency: Double
    /// 逐词错误计数（"cancel" → 3）：词书生词本的数据源；旧记录缺省空
    public let wordMistakes: [String: Int]

    public init(id: UUID = UUID(), date: Date = Date(), mode: PracticeMode,
                stageId: Int?, stageTitle: String?,
                duration: TimeInterval, keystrokes: Int, correct: Int, wrong: Int,
                accuracy: Double, cpm: Double, wpm: Double, stars: Int,
                keyMistypes: [String: Int] = [:],
                fingerErrorCounts: [Int: Int] = [:],
                fingerHitCounts: [Int: Int] = [:],
                confusionPairs: [String: Int] = [:],
                bigramHistogram: [String: BigramHit] = [:],
                consistency: Double = 0,
                wordMistakes: [String: Int] = [:]) {
        self.id = id
        self.date = date
        self.mode = mode
        self.stageId = stageId
        self.stageTitle = stageTitle
        self.duration = duration
        self.keystrokes = keystrokes
        self.correct = correct
        self.wrong = wrong
        self.accuracy = accuracy
        self.cpm = cpm
        self.wpm = wpm
        self.stars = stars
        self.keyMistypes = keyMistypes
        self.fingerErrorCounts = fingerErrorCounts
        self.fingerHitCounts = fingerHitCounts
        self.confusionPairs = confusionPairs
        self.bigramHistogram = bigramHistogram
        self.consistency = consistency
        self.wordMistakes = wordMistakes
    }

    private enum CodingKeys: String, CodingKey {
        case id, date, mode, stageId, stageTitle, duration, keystrokes
        case correct, wrong, accuracy, cpm, wpm, stars
        case keyMistypes, fingerErrorCounts, fingerHitCounts, confusionPairs
        case bigramHistogram, consistency, wordMistakes
    }

    /// 向后兼容：旧存档缺少的统计字段一律取空字典
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        date = try c.decode(Date.self, forKey: .date)
        mode = try c.decode(PracticeMode.self, forKey: .mode)
        stageId = try c.decodeIfPresent(Int.self, forKey: .stageId)
        stageTitle = try c.decodeIfPresent(String.self, forKey: .stageTitle)
        duration = try c.decode(TimeInterval.self, forKey: .duration)
        keystrokes = try c.decode(Int.self, forKey: .keystrokes)
        correct = try c.decode(Int.self, forKey: .correct)
        wrong = try c.decode(Int.self, forKey: .wrong)
        accuracy = try c.decode(Double.self, forKey: .accuracy)
        cpm = try c.decode(Double.self, forKey: .cpm)
        wpm = try c.decodeIfPresent(Double.self, forKey: .wpm) ?? cpm / 5.0
        stars = try c.decode(Int.self, forKey: .stars)
        keyMistypes = try c.decodeIfPresent([String: Int].self, forKey: .keyMistypes) ?? [:]
        fingerErrorCounts = try c.decodeIfPresent([Int: Int].self, forKey: .fingerErrorCounts) ?? [:]
        fingerHitCounts = try c.decodeIfPresent([Int: Int].self, forKey: .fingerHitCounts) ?? [:]
        confusionPairs = try c.decodeIfPresent([String: Int].self, forKey: .confusionPairs) ?? [:]
        bigramHistogram = try c.decodeIfPresent([String: BigramHit].self, forKey: .bigramHistogram) ?? [:]
        consistency = try c.decodeIfPresent(Double.self, forKey: .consistency) ?? 0
        wordMistakes = try c.decodeIfPresent([String: Int].self, forKey: .wordMistakes) ?? [:]
    }
}

// MARK: - 一局诊断快照

/// 引擎 → 档案的一次性诊断数据（结算时由练习场收集传入）
public struct SessionDiagnostics: Sendable {
    /// 混淆键对（"期望→实际"）
    public let confusionPairs: [String: Int]
    /// per-key 错误计数
    public let keyMistypes: [String: Int]
    /// per-finger 错误计数
    public let fingerErrors: [Int: Int]
    /// per-finger 正确计数
    public let fingerHits: [Int: Int]
    /// 双字转移直方图（含计时）
    public let bigramHistogram: [String: BigramHit]
    /// 逐词错误计数（词书生词本的数据源）
    public let wordMistakes: [String: Int]

    public init(confusionPairs: [String: Int] = [:], keyMistypes: [String: Int] = [:],
                fingerErrors: [Int: Int] = [:], fingerHits: [Int: Int] = [:],
                bigramHistogram: [String: BigramHit] = [:],
                wordMistakes: [String: Int] = [:]) {
        self.confusionPairs = confusionPairs
        self.keyMistypes = keyMistypes
        self.fingerErrors = fingerErrors
        self.fingerHits = fingerHits
        self.bigramHistogram = bigramHistogram
        self.wordMistakes = wordMistakes
    }
}
