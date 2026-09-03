import Foundation

// MARK: - 课程数据模型
// 课程 = 世界(Theme) → 关卡(Stage) → 课时(Lesson) → 内容(词表/字符对)。
// 全部来自 Curriculum/*.json，改课程不用改代码。

/// 世界（主题岛屿）
public struct WorldData: Codable, Identifiable, Hashable {
    public let id: Int
    public let name: String
    public let subtitle: String
    public let colorHex: String
    public let goalDefaults: StageGoals?     // 本世界关卡的目标缺省值
    public let stages: [StageData]
}

/// 关卡（世界地图上的一个节点）
public struct StageData: Codable, Identifiable, Hashable {
    public let id: Int
    public let index: Int                    // 世界内序号（1 起）
    public let x: Double                     // 世界卡片内归一化坐标 0...1
    public let y: Double
    public let title: String
    public let requires: [Int]               // 前置关卡 id（需 ≥1 星解锁）
    public let goals: StageGoals?            // 覆盖世界缺省
    public let lessons: [LessonData]

    public var isBoss: Bool { title.contains("测验") || title.contains("毕业考") }
}

/// 课时（一次练习的内容单元）
public struct LessonData: Codable, Identifiable, Hashable {
    public let id: String
    public let title: String
    /// 练习形式 id（appleCatch / whackMoles / sword / balloons / plain）。
    /// 游戏形式与课时绑定，由课程数据决定，用户不可选。
    public let game: String?
    public let content: LessonContent
}

/// 课时内容：词表 / 指定字符 / 基准键随机对
public enum LessonContent: Codable, Hashable {
    case wordSet(id: String, count: Int)
    case characters(chars: String, count: Int)
    case pairs(count: Int)

    private enum CodingKeys: String, CodingKey { case wordSet, characters, pairs }
    private struct WordSetPayload: Codable { let id: String; let count: Int }
    private struct CharactersPayload: Codable { let chars: String; let count: Int }
    private struct CountPayload: Codable { let count: Int }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let p = try c.decodeIfPresent(WordSetPayload.self, forKey: .wordSet) {
            self = .wordSet(id: p.id, count: p.count)
        } else if let p = try c.decodeIfPresent(CharactersPayload.self, forKey: .characters) {
            self = .characters(chars: p.chars, count: p.count)
        } else if let p = try c.decodeIfPresent(CountPayload.self, forKey: .pairs) {
            self = .pairs(count: p.count)
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                debugDescription: "未知课时内容类型"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .wordSet(let id, let count):
            try c.encode(WordSetPayload(id: id, count: count), forKey: .wordSet)
        case .characters(let chars, let count):
            try c.encode(CharactersPayload(chars: chars, count: count), forKey: .characters)
        case .pairs(let count):
            try c.encode(CountPayload(count: count), forKey: .pairs)
        }
    }
}

// MARK: - 课程库

/// 加载并索引课程数据；提供解锁判定与课时 → 打字单元的转换。
public final class CurriculumStore {

    public let worlds: [WorldData]
    public let wordSets: [String: [String]]
    private let stageIndex: [Int: (world: WorldData, stage: StageData)]

    /// 基准键（主键行），pairs 内容的字符来源
    public static let baseKeys = Array("asdfjkl;")

    public convenience init() throws {
        try self.init(bundle: .module)
    }

    init(bundle: Bundle) throws {
        struct WorldsFile: Codable { let worlds: [WorldData] }
        struct SetsFile: Codable {
            let sets: [SetEntry]
            struct SetEntry: Codable { let id: String; let words: [String] }
        }

        guard let worldsURL = bundle.url(forResource: "Worlds", withExtension: "json"),
              let setsURL = bundle.url(forResource: "WordSets", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        worlds = try JSONDecoder().decode(WorldsFile.self, from: Data(contentsOf: worldsURL)).worlds
        wordSets = try JSONDecoder().decode(SetsFile.self, from: Data(contentsOf: setsURL))
            .sets.reduce(into: [:]) { $0[$1.id] = $1.words }

        var idx: [Int: (WorldData, StageData)] = [:]
        for world in worlds {
            for stage in world.stages {
                guard idx[stage.id] == nil else {
                    throw CocoaError(.fileReadCorruptFile,
                                     userInfo: [NSLocalizedDescriptionKey: "关卡 id 重复: \(stage.id)"])
                }
                idx[stage.id] = (world, stage)
            }
        }
        stageIndex = idx
    }

    // MARK: 查询

    public var allStages: [StageData] { worlds.flatMap(\.stages) }

    public func stage(id: Int) -> StageData? { stageIndex[id]?.stage }
    public func world(of stageID: Int) -> WorldData? { stageIndex[stageID]?.world }

    /// 关卡的生效目标：关卡覆盖 > 世界缺省 > 默认
    public func resolvedGoals(for stage: StageData) -> StageGoals {
        stage.goals ?? world(of: stage.id)?.goalDefaults ?? StageGoals()
    }

    /// 解锁：所有前置关卡至少 1 星
    public func isUnlocked(_ stage: StageData, stars: [Int: Int]) -> Bool {
        stage.requires.allSatisfy { (stars[$0] ?? 0) >= 1 }
    }

    /// 世界是否可进入：世界内第一个关卡已解锁
    public func isWorldUnlocked(_ world: WorldData, stars: [Int: Int]) -> Bool {
        guard let first = world.stages.first else { return false }
        return isUnlocked(first, stars: stars)
    }

    /// 从词表抽取一局单元（乱序不重复；词表不足时允许重复补齐）
    public static func session(from words: [String], count: Int) -> [String] {
        let shuffled = words.shuffled()
        if shuffled.count >= count { return Array(shuffled.prefix(count)) }
        return (0..<count).map { shuffled[$0 % max(1, shuffled.count)] }
    }

    /// 课时 → 打字单元序列
    public func makeUnits(for lesson: LessonData) -> [String] {
        switch lesson.content {
        case .wordSet(let id, let count):
            let words = wordSets[id] ?? []
            return Array(words.shuffled().prefix(count))
        case .characters(let chars, let count):
            let pool = Array(chars)
            guard !pool.isEmpty else { return [] }
            return (0..<count).map { _ in
                String((0..<2).map { _ in pool.randomElement()! })
            }
        case .pairs(let count):
            return (0..<count).map { _ in
                String((0..<2).map { _ in Self.baseKeys.randomElement()! })
            }
        }
    }
}
