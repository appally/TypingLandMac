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

    public init(id: UUID = UUID(), date: Date = Date(), mode: PracticeMode,
                stageId: Int?, stageTitle: String?,
                duration: TimeInterval, keystrokes: Int, correct: Int, wrong: Int,
                accuracy: Double, cpm: Double, wpm: Double, stars: Int,
                keyMistypes: [String: Int] = [:],
                fingerErrorCounts: [Int: Int] = [:],
                fingerHitCounts: [Int: Int] = [:]) {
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
    }
}
