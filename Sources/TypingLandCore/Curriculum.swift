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

/// WordSets.json 的词条目（也用于外部词汇包）
struct SetEntry: Codable { let id: String; let words: [String] }

/// 加载并索引课程数据；提供解锁判定与课时 → 打字单元的转换。
/// 内置课程来自 bundle 资源；App Support 下的外部词汇包会叠加进来
/// （家长用 Scripts/import-vocab.py 生成，第三方词书数据不进仓库）。
public final class CurriculumStore {

    public let worlds: [WorldData]
    public let wordSets: [String: [String]]
    /// 非 nil 表示课程加载失败（此时为空课程兜底）；调用方应展示错误而不是崩溃
    public private(set) var loadError: (any Error)?
    private let stageIndex: [Int: (world: WorldData, stage: StageData)]

    /// 基准键（主键行），pairs 内容的字符来源
    public static let baseKeys = Array("asdfjkl;")

    /// 外部词汇包目录（与 ProgressStore 同根）
    public static func defaultVocabPacksDirectory() -> URL {
        ProgressStore.defaultDirectory().appendingPathComponent("VocabPacks", isDirectory: true)
    }

    public convenience init() throws {
        try self.init(vocabPacksDirectory: Self.defaultVocabPacksDirectory())
    }

    /// vocabPacksDirectory 传 nil 跳过外部词包（测试需要确定性时用）
    public convenience init(vocabPacksDirectory: URL?) throws {
        try self.init(bundle: .module, vocabPacksDirectory: vocabPacksDirectory)
    }

    init(bundle: Bundle, vocabPacksDirectory: URL?) throws {
        struct WorldsFile: Codable { let worlds: [WorldData] }
        struct SetsFile: Codable { let sets: [SetEntry] }

        loadError = nil
        guard let worldsURL = bundle.url(forResource: "Worlds", withExtension: "json"),
              let setsURL = bundle.url(forResource: "WordSets", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        var loadedWorlds = try JSONDecoder().decode(WorldsFile.self, from: Data(contentsOf: worldsURL)).worlds
        var loadedSets = try JSONDecoder().decode(SetsFile.self, from: Data(contentsOf: setsURL))
            .sets.reduce(into: [:]) { $0[$1.id] = $1.words }
        if let packsDir = vocabPacksDirectory {
            Self.mergeVocabPacks(from: packsDir, into: &loadedWorlds, sets: &loadedSets)
        }
        worlds = loadedWorlds
        wordSets = loadedSets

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

    /// 弹性加载工厂：内置课程损坏/缺失时不抛错，回落到空课程并把原因记在
    /// `loadError`。启动即崩溃在 App Store 审核期会被拒，兜底交给界面提示。
    public static func makeResilient(
        vocabPacksDirectory: URL? = CurriculumStore.defaultVocabPacksDirectory()
    ) -> CurriculumStore {
        do {
            return try CurriculumStore(vocabPacksDirectory: vocabPacksDirectory)
        } catch {
            return CurriculumStore(fallbackError: error)
        }
    }

    /// 空课程兜底：全部索引为空，loadError 记录失败原因
    init(fallbackError: any Error) {
        worlds = []
        wordSets = [:]
        stageIndex = [:]
        loadError = fallbackError
    }

    /// 叠加外部词汇包：目录下所有 .json，按文件名排序依次合并。
    /// 词包是锦上添花——解析失败、id 冲突、引用悬空一律整包跳过，绝不拖垮启动。
    private static func mergeVocabPacks(from dir: URL,
                                        into worlds: inout [WorldData],
                                        sets: inout [String: [String]]) {
        struct PackFile: Codable {
            let format: Int
            let name: String?
            let worlds: [WorldData]?
            let sets: [SetEntry]?
        }
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))
            .map { $0.filter { $0.pathExtension.lowercased() == "json" }
                      .sorted { $0.lastPathComponent < $1.lastPathComponent } } ?? []

        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let pack = try? JSONDecoder().decode(PackFile.self, from: data),
                  pack.format == 1 else { continue }

            let packStageIds = (pack.worlds ?? []).flatMap { $0.stages.map(\.id) }
            let packSetIds = (pack.sets ?? []).map(\.id)
            let existingStages = Set(worlds.flatMap { $0.stages.map(\.id) })
            // 包内 id 不自撞、不与已有内容冲突，否则整包放弃保证世界完整
            guard Set(packStageIds).count == packStageIds.count,
                  Set(packSetIds).count == packSetIds.count,
                  Set(packStageIds).isDisjoint(with: existingStages),
                  Set(packSetIds).isDisjoint(with: Set(sets.keys)) else { continue }
            // 课时引用的词表、前置关卡必须能解析，否则跳过（避免空关卡/永久锁死）
            let resolvableSets = Set(sets.keys).union(packSetIds)
            let resolvableStages = existingStages.union(packStageIds)
            let refsResolvable = (pack.worlds ?? []).allSatisfy { world in
                world.stages.allSatisfy { stage in
                    stage.requires.allSatisfy { resolvableStages.contains($0) } &&
                    stage.lessons.allSatisfy { lesson in
                        if case .wordSet(let id, _) = lesson.content { return resolvableSets.contains(id) }
                        return true
                    }
                }
            }
            guard refsResolvable else { continue }

            worlds.append(contentsOf: pack.worlds ?? [])
            for entry in pack.sets ?? [] { sets[entry.id] = entry.words }
        }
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
