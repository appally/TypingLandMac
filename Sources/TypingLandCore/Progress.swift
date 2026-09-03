import Foundation

// MARK: - 玩家档案

public struct PlayerProfile: Codable, Identifiable, Hashable {
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var totalCorrect: Int
    public var totalKeystrokes: Int
    public var totalWrong: Int
    public var totalSeconds: Double
    public var stageStars: [Int: Int]        // 关卡 id → 历史最佳星级
    public var badges: [String]              // 已获得徽章 id
    public var sessionHistory: [SessionRecord] // 最近练习记录
    public var dailyStreak: Int              // 当前连续天数
    public var lastPracticeDate: Date?       // 上次练习日期

    /// 练习历史上限
    public static let maxHistory = 500

    public init(name: String) {
        id = UUID()
        self.name = name
        createdAt = Date()
        totalCorrect = 0
        totalKeystrokes = 0
        totalWrong = 0
        totalSeconds = 0
        stageStars = [:]
        badges = []
        sessionHistory = []
        dailyStreak = 0
        lastPracticeDate = nil
    }

    /// 向后兼容：旧存档缺少新字段时使用默认值
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        totalCorrect = try c.decode(Int.self, forKey: .totalCorrect)
        totalKeystrokes = try c.decode(Int.self, forKey: .totalKeystrokes)
        totalWrong = try c.decode(Int.self, forKey: .totalWrong)
        totalSeconds = try c.decode(Double.self, forKey: .totalSeconds)
        stageStars = try c.decode([Int: Int].self, forKey: .stageStars)
        badges = try c.decode([String].self, forKey: .badges)
        sessionHistory = try c.decodeIfPresent([SessionRecord].self, forKey: .sessionHistory) ?? []
        dailyStreak = try c.decodeIfPresent(Int.self, forKey: .dailyStreak) ?? 0
        lastPracticeDate = try c.decodeIfPresent(Date.self, forKey: .lastPracticeDate)
    }

    public var accuracy: Double {
        totalKeystrokes > 0 ? Double(totalCorrect) / Double(totalKeystrokes) : 1
    }
}

// MARK: - 结算入账

/// 一局练习对档案的影响
public struct SessionOutcome: Equatable {
    public let stars: Int                    // 本局星级
    public let previousBest: Int             // 此前最佳（无则 0）
    public let improved: Bool                // 是否刷新纪录
    public let newBadges: [Badge]            // 新获得徽章
    public let oldLevel: Int
    public let newLevel: Int
}

public extension PlayerProfile {

    /// 把一局结果记入档案（星级取历史最高、累计统计、结算徽章与等级）。
    /// 自由练习传 stageId = nil。
    mutating func apply(_ result: SessionResult,
                        stageId: Int?,
                        mode: PracticeMode = .stage,
                        curriculum: CurriculumStore? = nil) -> SessionOutcome {
        let oldLevel = LevelCurve.level(forCorrect: totalCorrect)

        totalCorrect += result.correct
        totalKeystrokes += result.keystrokes
        totalWrong += result.wrong
        totalSeconds += result.duration

        let stars: Int
        let previousBest: Int
        if let stageId {
            previousBest = stageStars[stageId] ?? 0
            stars = max(previousBest, result.stars)
            stageStars[stageId] = stars
        } else {
            stars = result.stars
            previousBest = result.stars
        }

        let newLevel = LevelCurve.level(forCorrect: totalCorrect)
        let context = BadgeEngine.Context(profile: self, session: result, stageId: stageId,
                                          curriculum: curriculum)
        let earned = BadgeEngine.earned(context: context).filter { !badges.contains($0.id) }
        badges.append(contentsOf: earned.map(\.id))

        // 生成练习记录（指键统计由调用方在外部补充）
        let record = SessionRecord(
            mode: mode,
            stageId: stageId,
            stageTitle: nil,
            duration: result.duration,
            keystrokes: result.keystrokes,
            correct: result.correct,
            wrong: result.wrong,
            accuracy: result.accuracy,
            cpm: result.cpm,
            wpm: result.wpm,
            stars: stars
        )
        sessionHistory.insert(record, at: 0)
        if sessionHistory.count > Self.maxHistory {
            sessionHistory = Array(sessionHistory.prefix(Self.maxHistory))
        }

        // 更新每日连续天数
        updateDailyStreak()

        return SessionOutcome(stars: stars, previousBest: previousBest,
                              improved: result.stars > previousBest,
                              newBadges: earned, oldLevel: oldLevel, newLevel: newLevel)
    }

    /// 更新每日连续天数
    private mutating func updateDailyStreak() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        if let last = lastPracticeDate {
            let lastDay = calendar.startOfDay(for: last)
            let diff = calendar.dateComponents([.day], from: lastDay, to: today).day ?? 0
            if diff == 0 {
                // 同一天，不改变 streak
            } else if diff == 1 {
                // 连续一天
                dailyStreak += 1
            } else {
                // 断了，重新开始
                dailyStreak = 1
            }
        } else {
            // 首次练习
            dailyStreak = 1
        }
        lastPracticeDate = Date()
    }

    /// 用指键统计数据补充最近一条 SessionRecord（由 AppModel 在引擎数据可用后调用）
    mutating func enrichLastRecord(keyMistypes: [String: Int],
                                   fingerErrors: [Int: Int],
                                   fingerHits: [Int: Int]) {
        guard !sessionHistory.isEmpty else { return }
        // 由于 SessionRecord 是 let 字段，需要替换整条记录
        var record = sessionHistory[0]
        let enriched = SessionRecord(
            id: record.id,
            date: record.date,
            mode: record.mode,
            stageId: record.stageId,
            stageTitle: record.stageTitle,
            duration: record.duration,
            keystrokes: record.keystrokes,
            correct: record.correct,
            wrong: record.wrong,
            accuracy: record.accuracy,
            cpm: record.cpm,
            wpm: record.wpm,
            stars: record.stars,
            keyMistypes: keyMistypes,
            fingerErrorCounts: fingerErrors,
            fingerHitCounts: fingerHits
        )
        sessionHistory[0] = enriched
    }
}

// MARK: - 档案持久化

/// 多玩家档案的 JSON 存档（Application Support/TypingLandMac/profiles.json）
public struct ProgressStore {

    public enum LoadResult {
        case loaded
        case createdFresh      // 无存档或存档损坏，从零开始
    }

    public private(set) var profiles: [PlayerProfile]
    public var activeId: UUID?

    private let fileURL: URL

    /// directory 传 nil 使用默认位置（App Support）；测试时传临时目录
    public init(directory: URL? = nil) {
        let dir = directory ?? Self.defaultDirectory()
        fileURL = dir.appendingPathComponent("profiles.json")
        profiles = []
        activeId = nil
        if let data = try? Data(contentsOf: fileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let saved = try? decoder.decode(SavedFile.self, from: data) {
                profiles = saved.profiles
                activeId = saved.activeId
            }
        }
    }

    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("TypingLandMac", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private struct SavedFile: Codable {
        var profiles: [PlayerProfile]
        var activeId: UUID?
    }

    public mutating func save() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(SavedFile(profiles: profiles, activeId: activeId))
        try data.write(to: fileURL, options: .atomic)
    }

    // MARK: 档案操作

    @discardableResult
    public mutating func addProfile(name: String) -> PlayerProfile {
        let profile = PlayerProfile(name: name)
        profiles.append(profile)
        return profile
    }

    public mutating func deleteProfile(id: UUID) {
        profiles.removeAll { $0.id == id }
        if activeId == id { activeId = profiles.first?.id }
    }

    public mutating func renameProfile(id: UUID, to name: String) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[i].name = name
    }

    /// 回写入档（练习结算后调用）
    public mutating func update(_ profile: PlayerProfile) {
        guard let i = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[i] = profile
    }

    // MARK: 数据导出/导入

    /// 导出全部数据为 JSON Data
    public func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(SavedFile(profiles: profiles, activeId: activeId))
    }

    /// 从 JSON Data 导入（replace 模式直接替换，merge 模式按 UUID 合并）
    public mutating func importData(from data: Data, merge: Bool) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let imported = try decoder.decode(SavedFile.self, from: data)
        if merge {
            for profile in imported.profiles {
                if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
                    // 合并：取 sessionHistory 并集、星级取 max、徽章取并集
                    var existing = profiles[idx]
                    existing.stageStars = existing.stageStars.merging(profile.stageStars) { max($0, $1) }
                    existing.badges = Array(Set(existing.badges).union(profile.badges))
                    existing.sessionHistory = (existing.sessionHistory + profile.sessionHistory)
                        .sorted { $0.date > $1.date }
                    if existing.sessionHistory.count > PlayerProfile.maxHistory {
                        existing.sessionHistory = Array(existing.sessionHistory.prefix(PlayerProfile.maxHistory))
                    }
                    existing.totalCorrect = max(existing.totalCorrect, profile.totalCorrect)
                    existing.totalKeystrokes = max(existing.totalKeystrokes, profile.totalKeystrokes)
                    existing.totalWrong = max(existing.totalWrong, profile.totalWrong)
                    existing.totalSeconds = max(existing.totalSeconds, profile.totalSeconds)
                    existing.dailyStreak = max(existing.dailyStreak, profile.dailyStreak)
                    profiles[idx] = existing
                } else {
                    profiles.append(profile)
                }
            }
        } else {
            profiles = imported.profiles
        }
        activeId = imported.activeId
    }
}

// MARK: - 等级曲线

/// 等级门槛（累计正确键数）：threshold(n) = 20(n-1)² + 30(n-1)，封顶 99 级。
/// 与原版"按正确键数升级"的语义一致，数值为平滑二次曲线。
public enum LevelCurve {

    public static let maxLevel = 99

    /// 达到 level 所需累计正确数（level 1 → 0）
    public static func threshold(for level: Int) -> Int {
        let n = max(1, min(level, maxLevel)) - 1
        return 20 * n * n + 30 * n
    }

    public static func level(forCorrect correct: Int) -> Int {
        var lv = 1
        while lv < maxLevel && correct >= threshold(for: lv + 1) { lv += 1 }
        return lv
    }

    /// 升级进度：当前等级、本级已得、升下一级还需
    public static func progress(forCorrect correct: Int) -> (level: Int, current: Int, needed: Int) {
        let lv = level(forCorrect: correct)
        guard lv < maxLevel else { return (lv, 0, 0) }
        let base = threshold(for: lv)
        let next = threshold(for: lv + 1)
        return (lv, correct - base, next - base)
    }
}

// MARK: - 徽章

public struct Badge: Codable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let detail: String
    public let icon: String        // SF Symbol 名称
}

public enum BadgeEngine {

    /// 徽章目录（顺序即图鉴展示顺序）
    public static let catalog: [Badge] = [
        Badge(id: "first-star", name: "初露锋芒", detail: "首次获得关卡星级", icon: "star.leadinghalf.filled"),
        Badge(id: "three-stars", name: "三星闪耀", detail: "首次获得三星评价", icon: "star.fill"),
        Badge(id: "flawless", name: "零误击", detail: "一局没有任何打错", icon: "sparkles"),
        Badge(id: "speed-40", name: "小有速度", detail: "单局 CPM 达到 40", icon: "hare"),
        Badge(id: "speed-70", name: "顺风疾驰", detail: "单局 CPM 达到 70", icon: "bolt"),
        Badge(id: "speed-100", name: "闪电手", detail: "单局 CPM 达到 100", icon: "bolt.fill"),
        Badge(id: "stages-10", name: "关卡猎人", detail: "累计通关 10 个关卡", icon: "flag.2.crossed"),
        Badge(id: "correct-100", name: "百键里程碑", detail: "累计正确 100 键", icon: "100.circle"),
        Badge(id: "correct-1000", name: "千键俱乐部", detail: "累计正确 1000 键", icon: "gauge.with.needle"),
        Badge(id: "correct-5000", name: "五千行者", detail: "累计正确 5000 键", icon: "mountain.2"),
        Badge(id: "level-10", name: "十级 typing 手", detail: "玩家等级达到 10", icon: "arrow.up.circle"),
        Badge(id: "level-25", name: "二十五级达人", detail: "玩家等级达到 25", icon: "arrow.up.square"),
        Badge(id: "world-1-clear", name: "草原毕业", detail: "通关起步草原", icon: "leaf"),
        Badge(id: "world-2-clear", name: "山丘毕业", detail: "通关上排山丘", icon: "sun.max"),
        Badge(id: "world-3-clear", name: "海岸毕业", detail: "通关下排海岸", icon: "water.waves"),
        Badge(id: "world-4-clear", name: "城市毕业", detail: "通关词语之城", icon: "building.2"),
        Badge(id: "all-three-stars", name: "满星大师", detail: "所有关卡三星", icon: "crown"),
    ]

    public struct Context {
        public let profile: PlayerProfile          // 已计入本局的档案
        public let session: SessionResult?
        public let stageId: Int?
        public let curriculum: CurriculumStore?

        public init(profile: PlayerProfile, session: SessionResult?,
                    stageId: Int?, curriculum: CurriculumStore?) {
            self.profile = profile
            self.session = session
            self.stageId = stageId
            self.curriculum = curriculum
        }
    }

    /// 求当前满足条件的徽章（是否"新获得"由调用方对照 profile.badges 过滤）
    public static func earned(context: Context) -> [Badge] {
        catalog.filter { condition($0.id, context) }
    }

    private static func condition(_ id: String, _ c: Context) -> Bool {
        let s = c.session
        let stars = c.profile.stageStars
        switch id {
        case "first-star":  return stars.values.contains { $0 >= 1 }
        case "three-stars": return stars.values.contains { $0 >= 3 }
        case "flawless":    return s.map { $0.wrong == 0 && $0.correct >= 10 } ?? false
        case "speed-40":    return s.map { $0.cpm >= 40 } ?? false
        case "speed-70":    return s.map { $0.cpm >= 70 } ?? false
        case "speed-100":   return s.map { $0.cpm >= 100 } ?? false
        case "stages-10":   return stars.values.filter { $0 >= 1 }.count >= 10
        case "correct-100": return c.profile.totalCorrect >= 100
        case "correct-1000": return c.profile.totalCorrect >= 1000
        case "correct-5000": return c.profile.totalCorrect >= 5000
        case "level-10":    return LevelCurve.level(forCorrect: c.profile.totalCorrect) >= 10
        case "level-25":    return LevelCurve.level(forCorrect: c.profile.totalCorrect) >= 25
        case "world-1-clear": return worldCleared(1, stars, c)
        case "world-2-clear": return worldCleared(2, stars, c)
        case "world-3-clear": return worldCleared(3, stars, c)
        case "world-4-clear": return worldCleared(4, stars, c)
        case "all-three-stars":
            guard let cur = c.curriculum, !stars.isEmpty else { return false }
            return cur.allStages.allSatisfy { (stars[$0.id] ?? 0) >= 3 }
        default: return false
        }
    }

    private static func worldCleared(_ worldId: Int, _ stars: [Int: Int], _ c: Context) -> Bool {
        guard let cur = c.curriculum,
              let world = cur.worlds.first(where: { $0.id == worldId }) else { return false }
        return world.stages.allSatisfy { (stars[$0.id] ?? 0) >= 1 }
    }
}
