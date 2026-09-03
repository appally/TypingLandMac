import Foundation

// MARK: - 练习模式

/// 练习模式枚举：标识一次练习的类型
public enum PracticeMode: String, Codable, Hashable, Sendable {
    case stage           // 世界制课程
    case freePractice    // 自由练习
    case adaptive        // 自适应（预留）
    case benchmark       // 基准测试（预留）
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

    public init(id: UUID = UUID(), date: Date = Date(), mode: PracticeMode,
                stageId: Int?, stageTitle: String?,
                duration: TimeInterval, keystrokes: Int, correct: Int, wrong: Int,
                accuracy: Double, cpm: Double, wpm: Double, stars: Int,
                keyMistypes: [String: Int] = [:],
                fingerErrorCounts: [Int: Int] = [:],
                fingerHitCounts: [Int: Int] = [:],
                confusionPairs: [String: Int] = [:]) {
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
    }

    private enum CodingKeys: String, CodingKey {
        case id, date, mode, stageId, stageTitle, duration, keystrokes
        case correct, wrong, accuracy, cpm, wpm, stars
        case keyMistypes, fingerErrorCounts, fingerHitCounts, confusionPairs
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

    public init(confusionPairs: [String: Int] = [:], keyMistypes: [String: Int] = [:],
                fingerErrors: [Int: Int] = [:], fingerHits: [Int: Int] = [:]) {
        self.confusionPairs = confusionPairs
        self.keyMistypes = keyMistypes
        self.fingerErrors = fingerErrors
        self.fingerHits = fingerHits
    }
}
