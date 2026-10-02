import Foundation

// MARK: - 课程数据模型
// 课程 = 世界(Theme) → 关卡(Stage) → 课时(Lesson) → 内容(词表/字符对)。
// 全部来自 Curriculum/*.json，改课程不用改代码。

/// 内容类型：书房分馆的依据（词汇/诗词/文库/语文）。
/// 词包可选标注 `kind`；未标注时按 category 推断（poem → 诗词馆，其余 → 词汇馆），
/// 旧词包零迁移。kind 决定进哪个馆、用哪套学法与术语，category 只做馆内分组。
public enum ContentKind: String, Codable, Hashable, Sendable {
    case vocab
    case poem
    /// 文库馆（整本书打字）：公版名著按页切片，逐页连打，读完整本书
    case library
    case chinese

    /// 章节量词（进度文案：「12/52 课」vs「9/24 首」vs「45/180 页」）
    public var stageNoun: String {
        switch self {
        case .poem: return "首"
        case .library: return "页"
        case .vocab, .chinese: return "课"
        }
    }

    /// 内容单元量词（书卡信息带：「323 词」vs「3278 句」）
    public var unitNoun: String {
        switch self {
        case .poem, .library: return "句"
        case .vocab, .chinese: return "词"
        }
    }
}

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
    /// 内容类型（vocab/poem/chinese/library）；nil = 未标注，按 category 推断
    public let kind: ContentKind?
    /// 受众标记（"child"/"adult"；nil = 儿童默认）。文库馆成人书在儿童档案
    /// 前必须过家长门（4+ 分级承诺的唯一守门位），其余馆不读此字段
    public let audience: String?

    public init(id: Int, name: String, subtitle: String, colorHex: String,
                goalDefaults: StageGoals?, stages: [StageData],
                hidden: Bool? = nil, category: String? = nil, kind: ContentKind? = nil,
                audience: String? = nil) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.colorHex = colorHex
        self.goalDefaults = goalDefaults
        self.stages = stages
        self.hidden = hidden
        self.category = category
        self.kind = kind
        self.audience = audience
    }

    /// 分馆类型（解析后的确定值）：显式 kind 优先，未标注按 category 推断
    public var contentKind: ContentKind {
        kind ?? (category == "poem" ? .poem : .vocab)
    }

    /// 成人书（文库馆用）：儿童档案进入前须过家长门
    public var isAdultOnly: Bool { audience == "adult" }
}

/// 词条学习元数据（释义/音标/例句）。来自外部词汇包的 translations/phonetics/
/// sentences 字段（键为小写单词）；内置课程无元数据。中文只做提示侧，永不进输入侧。
public struct WordMeta: Codable, Hashable, Sendable {
    public var translation: String?
    public var phonetic: String?
    public var sentence: String?
    public var sentenceCn: String?
    /// 「我的句子」标记（v1.3）：true = 此例句由个人化引擎生成（UI 以 aiViolet 标记）
    public var isPersonal: Bool?

    public init(translation: String? = nil, phonetic: String? = nil,
                sentence: String? = nil, sentenceCn: String? = nil,
                isPersonal: Bool? = nil) {
        self.translation = translation
        self.phonetic = phonetic
        self.sentence = sentence
        self.sentenceCn = sentenceCn
        self.isPersonal = isPersonal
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
    /// 结构化分组标签（诗词书 = 体裁/学段，如「五言绝句」「小学必背」）。
    /// 可选字段：旧词包/主线课程无此值，章节列表退化为平铺。
    public let genre: String?
    public let lessons: [LessonData]

    public var isBoss: Bool { title.contains("测验") || title.contains("毕业考") }

    private enum CodingKeys: String, CodingKey {
        case id, index, x, y, title, requires, goals, genre, lessons
    }

    public init(id: Int, index: Int, x: Double, y: Double, title: String,
                requires: [Int], goals: StageGoals? = nil,
                genre: String? = nil, lessons: [LessonData]) {
        self.id = id
        self.index = index
        self.x = x
        self.y = y
        self.title = title
        self.requires = requires
        self.goals = goals
        self.genre = genre
        self.lessons = lessons
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        index = try c.decode(Int.self, forKey: .index)
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        title = try c.decode(String.self, forKey: .title)
        requires = try c.decode([Int].self, forKey: .requires)
        goals = try c.decodeIfPresent(StageGoals.self, forKey: .goals)
        genre = try c.decodeIfPresent(String.self, forKey: .genre)
        lessons = try c.decode([LessonData].self, forKey: .lessons)
    }
}

/// 课时（一次练习的内容单元）
public struct LessonData: Codable, Identifiable, Hashable {
    public let id: String
    public let title: String
    /// 练习形式 id（appleCatch / whackMoles / sword / balloons / plain）。
    /// 游戏形式与课时绑定，由课程数据决定，用户不可选。
    public let game: String?
    /// 宽松模式（打错标红继续，贴近真实打字）：长文本课时（句子/文库）在课程
    /// 数据里声明。缺省 nil = 严格模式。课程行为由数据决定，不在代码里按
    /// 词表 id 硬编码（旧版曾以 id == "sentences" 特判，已迁移到该字段）
    public let freeTyping: Bool? = nil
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
    /// 文库馆世界（hidden == true 且 kind == library 的整本书）
    public var libraryWorlds: [WorldData] {
        vocabWorlds.filter { $0.contentKind == .library }
    }
    /// 可见世界的全部关卡（徽章/全三星判定只看儿童主线，词书不抬高门槛）
    public var visibleStages: [StageData] { visibleWorlds.flatMap(\.stages) }

    /// 基准键（主键行），pairs 内容的字符来源
    public static let baseKeys = Array("asdfjkl;")

    /// 外部词汇包目录（与 ProgressStore 同根）
    public static func defaultVocabPacksDirectory() -> URL {
        ProgressStore.defaultDirectory().appendingPathComponent("VocabPacks", isDirectory: true)
    }

    /// 用户导入的整本书目录（文库馆「导入整本文本」产物；与 ProgressStore 同根）
    public static func defaultLibraryPacksDirectory() -> URL {
        ProgressStore.defaultDirectory().appendingPathComponent("LibraryPacks", isDirectory: true)
    }

    public convenience init() throws {
        try self.init(vocabPacksDirectory: Self.defaultVocabPacksDirectory())
    }

    /// vocabPacksDirectory/libraryPacksDirectory 传 nil 跳过外部包（测试需要确定性时用）
    public convenience init(vocabPacksDirectory: URL?) throws {
        try self.init(bundle: .module, vocabPacksDirectory: vocabPacksDirectory,
                      libraryPacksDirectory: Self.defaultLibraryPacksDirectory())
    }

    init(bundle: Bundle, vocabPacksDirectory: URL?,
         libraryPacksDirectory: URL? = nil) throws {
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
        if let libraryDir = libraryPacksDirectory {
            Self.mergeLibraryPacks(from: libraryDir, into: &loadedWorlds,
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
    /// sentenceCns 是逐词学习元数据（旧包可以只有前两项甚至没有）。
    /// internal：LibraryImporter（文库馆 txt 导入）产出同一 schema 的包文件
    struct PackFile: Codable {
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
        mergePackFiles(in: dir, into: &worlds, sets: &sets, meta: &meta)
    }

    /// 叠加用户导入的整本书（文库馆）：与词包同一包格式与同一容错纪律
    /// （坏文件整包跳过，绝不拖垮启动/课程）。
    private static func mergeLibraryPacks(from dir: URL,
                                          into worlds: inout [WorldData],
                                          sets: inout [String: [String]],
                                          meta: inout [String: WordMeta]) {
        mergePackFiles(in: dir, into: &worlds, sets: &sets, meta: &meta)
    }

    /// 目录下所有 .json 按 文件名序 依次合并（词包/文库包共用）
    private static func mergePackFiles(in dir: URL,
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
        // world id 也必须不相撞：外部词包若声明了内置书的 id（如付费书 12/13），
        // stage id 不撞也能合并成功 → 同 id 两个世界 + 免费书被 BookGate 误判成付费书
        let existingWorldIds = Set(worlds.map(\.id))
        let packWorldIds = (pack.worlds ?? []).map(\.id)
        guard Set(packStageIds).count == packStageIds.count,
              Set(packSetIds).count == packSetIds.count,
              Set(packWorldIds).count == packWorldIds.count,
              Set(packStageIds).isDisjoint(with: existingStages),
              Set(packSetIds).isDisjoint(with: Set(sets.keys)),
              Set(packWorldIds).isDisjoint(with: existingWorldIds) else { return false }
        // 课时引用的词表、前置关卡必须能解析且词表非空，否则跳过。
        // 空 词表 课时组不出任何打字单元 → 永远拿不到星 → requires 链后的
        // 全部章节永久锁死（「死书」）；id 可解析不够，必须内容也非空
        let packSets = Dictionary((pack.sets ?? []).map { ($0.id, $0.words) },
                                  uniquingKeysWith: { first, _ in first })
        func resolvableWords(_ id: String) -> Bool {
            if let words = packSets[id] { return !words.isEmpty }
            if let words = sets[id] { return !words.isEmpty }
            return false
        }
        let resolvableStages = existingStages.union(packStageIds)
        let refsResolvable = (pack.worlds ?? []).allSatisfy { world in
            world.stages.allSatisfy { stage in
                stage.requires.allSatisfy { resolvableStages.contains($0) } &&
                stage.lessons.allSatisfy { lesson in
                    if case .wordSet(let id, _) = lesson.content { return resolvableWords(id) }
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

    /// 文库书的句子总数（不去重——「Yes.」出现 20 次就是 20 句）。
    /// 词书世界请用 wordCount(of:)，两者语义不同
    public func sentenceCount(of world: WorldData) -> Int {
        var total = 0
        for stage in world.stages {
            for lesson in stage.lessons {
                if case .wordSet(let id, let count) = lesson.content {
                    // 以词表实际句数为准（count 只是课时声明；截断的尾部页可能更少）
                    let words = wordSets[id] ?? []
                    total += words.isEmpty ? count : words.count
                }
            }
        }
        return total
    }

    /// 书卡信息带的内容单元数：文库馆显示句数，其余馆显示词数
    public func unitTotal(of world: WorldData) -> Int {
        world.contentKind == .library ? sentenceCount(of: world) : wordCount(of: world)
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

    /// 综合词池是否非空（训练页/星乐场共用的就绪判断，两处曾各写一份且口径
    /// 已分叉——训练版漏了数字词）。内置课程损坏/词包整包跳过时置灰，
    /// 不把空场推进练习场
    public static func compositeWordPoolAvailable(_ sets: [String: [String]]) -> Bool {
        let keys = ["homeShort", "topShort", "topMix", "bottomShort", "bottomMix",
                    "commonBasic", "commonMid", "numberWords"]
        return keys.contains { !(sets[$0] ?? []).isEmpty }
    }

    // MARK: 星乐场词池分层（与课程世界同序）

    /// 星乐场的分层词池：第 N 层 = 玩家推进到世界 N 时可用的词集。
    /// 层与儿童主线世界一一对应——草原=主键行、山丘=上排(+跨排词)、
    /// 海岸=下排、词语之城=全键盘词汇(+常用词+Shift 词)、数字群岛=字母数字词。
    /// 游戏不该让孩子打没学过的键：commonBasic 混有大量下排字母（can/man/now），
    /// 只能进全键盘层；numberWords 混有数字行，只能进数字层。
    public static let arcadeTiers: [[String]] = [
        ["homeShort"],
        ["topShort", "topMix"],
        ["bottomShort", "bottomMix"],
        ["commonBasic", "commonMid", "shiftWords"],
        ["numberWords"],
    ]

    /// 星乐场词池所依据的"推进世界"（1-5）：有星关卡所属的最深主线世界；
    /// 无任何进度返回 1（起步层）。词书世界的 stageId（worldId×1000+List）
    /// 只证明全键盘字母能力（不含数字行），返回 4。
    public static func arcadeReachedWorld(stars: [Int: Int]) -> Int {
        var deepest = 0
        for stageId in stars.keys where (stars[stageId] ?? 0) >= 1 {
            if stageId >= 1000 {
                deepest = max(deepest, 4)          // 词书世界：全键盘字母（无数字层）
            } else if (101...699).contains(stageId) {
                deepest = max(deepest, stageId / 100)   // 主线 1-6 → clamp 1-5
            }
        }
        return min(max(deepest, 1), 5)
    }

    /// 星乐场词池：按推进世界分层展开的词集并集（保持分层顺序去重）。
    /// 层词集缺失（词库损坏）时回退全词池——宁可打难词也不开空场。
    public func arcadeWordPool(reachedWorld: Int) -> [String] {
        let tierSets = Self.arcadeTiers.prefix(max(1, reachedWorld)).flatMap { $0 }
        var pool: [String] = []
        var seen = Set<String>()
        for setId in tierSets {
            for word in wordSets[setId] ?? [] where seen.insert(word).inserted {
                pool.append(word)
            }
        }
        if pool.isEmpty {
            for words in wordSets.values {
                pool.append(contentsOf: words)
            }
        }
        return pool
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
