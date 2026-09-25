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
    /// true = 词书馆世界：进度/星级照常记账，但不出现在世界地图（词书馆界面呈现）
    public let hidden: Bool?
    /// 词书分类（junior/senior/cet4/cet6/kaoyan/tem/abroad/business），词书馆书架分组用
    public let category: String?

    public init(id: Int, name: String, subtitle: String, colorHex: String,
                goalDefaults: StageGoals?, stages: [StageData],
                hidden: Bool? = nil, category: String? = nil) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.colorHex = colorHex
        self.goalDefaults = goalDefaults
        self.stages = stages
        self.hidden = hidden
        self.category = category
    }
}

/// 词条学习元数据（释义/音标/例句）。来自外部词汇包的 translations/phonetics/
/// sentences 字段（键为小写单词）；内置课程无元数据。中文只做提示侧，永不进输入侧。
public struct WordMeta: Codable, Hashable, Sendable {
    public var translation: String?
    public var phonetic: String?
    public var sentence: String?
    public var sentenceCn: String?

    public init(translation: String? = nil, phonetic: String? = nil,
                sentence: String? = nil, sentenceCn: String? = nil) {
        self.translation = translation
        self.phonetic = phonetic
        self.sentence = sentence
        self.sentenceCn = sentenceCn
    }

    /// 例句模式的打字单元（例句偏长，直接用整句）
    public var hasSentence: Bool { !(sentence ?? "").isEmpty }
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

/// 课时内容：词表 / 指定字符 / 基准键随机对 / 新键热身
public enum LessonContent: Codable, Hashable {
    case wordSet(id: String, count: Int)
    case characters(chars: String, count: Int)
    case pairs(count: Int)
    /// 新键介绍课（TypingClub 式 Key Introduction）：chars 逐个单键热身，
    /// 无计分不评星，练习场渲染专用介绍界面（大键帽 + 手型聚光 + 指法说明）
    case keyIntro(chars: String, count: Int)

    private enum CodingKeys: String, CodingKey { case wordSet, characters, pairs, keyIntro }
    private struct WordSetPayload: Codable { let id: String; let count: Int }
    private struct CharactersPayload: Codable { let chars: String; let count: Int }
    private struct CountPayload: Codable { let count: Int }
    private struct KeyIntroPayload: Codable { let chars: String; let count: Int }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let p = try c.decodeIfPresent(WordSetPayload.self, forKey: .wordSet) {
            self = .wordSet(id: p.id, count: p.count)
        } else if let p = try c.decodeIfPresent(CharactersPayload.self, forKey: .characters) {
            self = .characters(chars: p.chars, count: p.count)
        } else if let p = try c.decodeIfPresent(CountPayload.self, forKey: .pairs) {
            self = .pairs(count: p.count)
        } else if let p = try c.decodeIfPresent(KeyIntroPayload.self, forKey: .keyIntro) {
            self = .keyIntro(chars: p.chars, count: p.count)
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
        case .keyIntro(let chars, let count):
            try c.encode(KeyIntroPayload(chars: chars, count: count), forKey: .keyIntro)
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
    /// 逐词学习元数据（释义/音标/例句；键为小写单词），跨所有词包按字段合并
    public private(set) var wordMeta: [String: WordMeta] = [:]
    /// 非 nil 表示课程加载失败（此时为空课程兜底）；调用方应展示错误而不是崩溃
    public private(set) var loadError: (any Error)?
    private let stageIndex: [Int: (world: WorldData, stage: StageData)]

    /// 世界地图可见世界（词书馆的隐藏世界不进地图，避免上百节点淹没儿童主线）
    public var visibleWorlds: [WorldData] { worlds.filter { $0.hidden != true } }
    /// 词书馆世界（hidden == true 的词包世界）
    public var vocabWorlds: [WorldData] { worlds.filter { $0.hidden == true } }
    /// 可见世界的全部关卡（徽章/全三星判定只看儿童主线，词书不抬高门槛）
    public var visibleStages: [StageData] { visibleWorlds.flatMap(\.stages) }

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
        var loadedMeta: [String: WordMeta] = [:]
        // 内置原创词书（随应用分发的 bundle 资源）先于外部词包合并，
        // 保证全新安装/审核环境的首启书架就是满的
        Self.mergeBuiltinPacks(from: bundle, into: &loadedWorlds,
                               sets: &loadedSets, meta: &loadedMeta)
        if let packsDir = vocabPacksDirectory {
            Self.mergeVocabPacks(from: packsDir, into: &loadedWorlds,
                                 sets: &loadedSets, meta: &loadedMeta)
        }
        worlds = loadedWorlds
        wordSets = loadedSets
        wordMeta = loadedMeta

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

    /// 词包文件 schema：worlds/sets 参与合并；translations/phonetics/sentences/
    /// sentenceCns 是逐词学习元数据（旧包可以只有前两项甚至没有）
    private struct PackFile: Codable {
        let format: Int
        let name: String?
        let worlds: [WorldData]?
        let sets: [SetEntry]?
        let translations: [String: String]?
        let phonetics: [String: String]?
        let sentences: [String: String]?
        let sentenceCns: [String: String]?
    }

    /// 叠加外部词汇包：目录下所有 .json，按文件名排序依次合并。
    /// 词包是锦上添花——解析失败、id 冲突、引用悬空一律整包跳过，绝不拖垮启动。
    private static func mergeVocabPacks(from dir: URL,
                                        into worlds: inout [WorldData],
                                        sets: inout [String: [String]],
                                        meta: inout [String: WordMeta]) {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))
            .map { $0.filter { $0.pathExtension.lowercased() == "json" }
                      .sorted { $0.lastPathComponent < $1.lastPathComponent } } ?? []

        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let pack = try? JSONDecoder().decode(PackFile.self, from: data),
                  pack.format == 1 else { continue }
            mergePack(pack, into: &worlds, sets: &sets, meta: &meta)
        }
    }

    /// 合并随应用分发的内置原创词书（BuiltinPacks/builtin_*.json 资源）。
    /// 这些书让首启书架即为满的；解析失败的书同样整本跳过，不拖垮启动。
    private static func mergeBuiltinPacks(from bundle: Bundle,
                                          into worlds: inout [WorldData],
                                          sets: inout [String: [String]],
                                          meta: inout [String: WordMeta]) {
        let urls = bundle.urls(forResourcesWithExtension: "json", subdirectory: nil)?
            .filter { $0.lastPathComponent.hasPrefix("builtin_") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []

        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let pack = try? JSONDecoder().decode(PackFile.self, from: data),
                  pack.format == 1 else { continue }
            mergePack(pack, into: &worlds, sets: &sets, meta: &meta)
        }
    }

    /// 单包合并：包内 id 不自撞、不与已有内容冲突、引用必须可解析，
    /// 任一不满足整包放弃并返回 false，保证世界完整。
    @discardableResult
    private static func mergePack(_ pack: PackFile,
                                  into worlds: inout [WorldData],
                                  sets: inout [String: [String]],
                                  meta: inout [String: WordMeta]) -> Bool {
        let packStageIds = (pack.worlds ?? []).flatMap { $0.stages.map(\.id) }
        let packSetIds = (pack.sets ?? []).map(\.id)
        let existingStages = Set(worlds.flatMap { $0.stages.map(\.id) })
        guard Set(packStageIds).count == packStageIds.count,
              Set(packSetIds).count == packSetIds.count,
              Set(packStageIds).isDisjoint(with: existingStages),
              Set(packSetIds).isDisjoint(with: Set(sets.keys)) else { return false }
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
        guard refsResolvable else { return false }

        worlds.append(contentsOf: pack.worlds ?? [])
        for entry in pack.sets ?? [] { sets[entry.id] = entry.words }
        mergeMeta(from: pack, into: &meta)
        return true
    }

    /// 词包的 translations/phonetics/sentences（旧包可以只有前两项甚至没有）按字段
    /// 并入全局 meta；键统一小写，同词多包时后包只补空字段不覆盖已有值
    private static func mergeMeta(from pack: PackFile, into meta: inout [String: WordMeta]) {
        var keys: Set<String> = []
        if let t = pack.translations { keys.formUnion(t.keys) }
        if let p = pack.phonetics { keys.formUnion(p.keys) }
        if let s = pack.sentences { keys.formUnion(s.keys) }
        if let sc = pack.sentenceCns { keys.formUnion(sc.keys) }
        for key in keys {
            let k = key.lowercased()
            var m = meta[k] ?? WordMeta()
            if let v = pack.translations?[key], !v.isEmpty { m.translation = v }
            if let v = pack.phonetics?[key], !v.isEmpty { m.phonetic = v }
            if let v = pack.sentences?[key], !v.isEmpty { m.sentence = v }
            if let v = pack.sentenceCns?[key], !v.isEmpty { m.sentenceCn = v }
            meta[k] = m
        }
    }

    // MARK: 查询

    public var allStages: [StageData] { worlds.flatMap(\.stages) }

    /// 词条元数据查询（键小写；大小写混打的词也能命中）
    public func meta(for word: String) -> WordMeta? {
        wordMeta[word.lowercased()]
    }

    /// 词书世界的词条总数：世界内所有课时引用词表的词做并集（分块 + 全列表
    /// 引用同一批词，天然去重）
    public func wordCount(of world: WorldData) -> Int {
        var setIds: [String] = []
        for stage in world.stages {
            for lesson in stage.lessons {
                if case .wordSet(let id, _) = lesson.content { setIds.append(id) }
            }
        }
        return Set(setIds.flatMap { wordSets[$0] ?? [] }).count
    }

    /// 词书世界的章节进度：已拿星章节数 / 总章节数
    public func bookProgress(of world: WorldData, stars: [Int: Int]) -> (done: Int, total: Int) {
        let total = world.stages.count
        let done = world.stages.filter { (stars[$0.id] ?? 0) >= 1 }.count
        return (done, total)
    }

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
        let pool = words.filter { !$0.isEmpty }
        guard !pool.isEmpty else { return [] }
        let shuffled = pool.shuffled()
        if shuffled.count >= count { return Array(shuffled.prefix(count)) }
        return (0..<count).map { shuffled[$0 % shuffled.count] }
    }

    /// 课时 → 打字单元序列
    public func makeUnits(for lesson: LessonData) -> [String] {
        switch lesson.content {
        case .wordSet(let id, let count):
            // 词表不足 count 时循环补齐（与 session(from:count:) 同口径）——
            // 否则"句子 ×10"这类课时会随词表大小缩水（sentences 只有 8 句就只出 8 个单元）
            return Self.session(from: wordSets[id] ?? [], count: count)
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
        case .keyIntro(let chars, let count):
            // 新键热身：chars 轮流各打一次单键（fj ×8 → f j f j …），配合介绍屏
            let pool = Array(chars)
            guard !pool.isEmpty else { return [] }
            return (0..<count).map { String(pool[$0 % pool.count]) }
        }
    }
}

// MARK: - 词包文件管理（词库管理界面用）

/// 词包文件信息
public struct VocabPackFileInfo: Hashable, Sendable {
    public let url: URL
    public let name: String          // 包内声明的书名；损坏文件回落文件名
    public let worldIds: [Int]
    public let isReadable: Bool      // false = 解析失败/格式不符（启动时被跳过的包）
    public let isBuiltin: Bool       // true = 随应用分发的内置原创词书（不可移除）

    public init(url: URL, name: String, worldIds: [Int],
                isReadable: Bool, isBuiltin: Bool = false) {
        self.url = url
        self.name = name
        self.worldIds = worldIds
        self.isReadable = isReadable
        self.isBuiltin = isBuiltin
    }
}

extension CurriculumStore {

    /// 内置原创词书清单（BuiltinPacks/builtin_*.json bundle 资源）。
    /// 与 installedPacks 一起供词库管理界面展示；内置书不可移除。
    public static func builtinPackInfos(bundle: Bundle? = nil) -> [VocabPackFileInfo] {
        let resourceBundle = bundle ?? .module
        struct Probe: Codable {
            let format: Int?
            let name: String?
            let worlds: [WorldData]?
        }
        let urls = resourceBundle.urls(forResourcesWithExtension: "json", subdirectory: nil)?
            .filter { $0.lastPathComponent.hasPrefix("builtin_") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
        return urls.map { url in
            guard let data = try? Data(contentsOf: url),
                  let probe = try? JSONDecoder().decode(Probe.self, from: data),
                  probe.format == 1 else {
                return VocabPackFileInfo(url: url, name: url.lastPathComponent,
                                         worldIds: [], isReadable: false, isBuiltin: true)
            }
            return VocabPackFileInfo(url: url,
                                     name: probe.name ?? url.lastPathComponent,
                                     worldIds: (probe.worlds ?? []).map(\.id),
                                     isReadable: true, isBuiltin: true)
        }
    }

    /// 已安装词包文件清单（按文件名排序）。损坏文件也在列（标 isReadable=false），
    /// 让用户能在设置里看见并清掉它，而不是默默消失。
    public static func installedPacks(in dir: URL) -> [VocabPackFileInfo] {
        struct Probe: Codable {
            let format: Int?
            let name: String?
            let worlds: [WorldData]?
        }
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension.lowercased() == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
        return urls.map { url in
            guard let data = try? Data(contentsOf: url),
                  let probe = try? JSONDecoder().decode(Probe.self, from: data),
                  probe.format == 1 else {
                return VocabPackFileInfo(url: url, name: url.lastPathComponent,
                                         worldIds: [], isReadable: false)
            }
            return VocabPackFileInfo(url: url,
                                     name: probe.name ?? url.lastPathComponent,
                                     worldIds: (probe.worlds ?? []).map(\.id),
                                     isReadable: true)
        }
    }

    /// 移除词包文件
    public static func removePack(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}
