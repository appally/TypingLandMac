import Foundation

// MARK: - 学习目标

/// 档案的学习目标：决定启动落点 Tab，不做功能隔离——所有模块对所有档案可达
/// （导航层重构，见 docs/ia-restructure-plan.md）。
public enum LearningGoal: String, Codable, Hashable, CaseIterable, Sendable {
    case typing   // 学打字（儿童主线，默认）
    case vocab    // 背单词（词书馆应试）
    case speed    // 提速（键位训练 / 基准测试）

    public var displayName: String {
        switch self {
        case .typing: return "学打字"
        case .vocab: return "背单词"
        case .speed: return "提速"
        }
    }
}

// MARK: - 档案受众

/// 档案受众：儿童 / 成人。与学习目标解耦——LearningGoal 只回答"想学什么"，
/// 受众回答"这是谁的档案"，是儿童保护行为（分享成绩卡先过家长门等）的唯一判定依据。
/// 旧存档缺省时按 learningGoal 推导（.typing → 儿童，其余 → 成人），与迁移前
/// "goal == .typing 过家长门"的行为逐字一致。
public enum Audience: String, Codable, Hashable, CaseIterable, Sendable {
    case child
    case adult

    public var displayName: String {
        switch self {
        case .child: return "孩子"
        case .adult: return "大人"
        }
    }
}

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
    public var learningGoal: LearningGoal    // 学习目标（旧存档缺省为 .typing）
    /// 档案受众（儿童保护判定依据；旧存档缺省按学习目标推导，见 Audience 注释）
    public var audience: Audience
    public var stardust: StardustLedger      // 星尘账本（旧存档缺省为空账本）
    /// 词级 FSRS-6 记忆状态（打字单元 → 调度状态；旧存档缺省为空表）。
    /// 键 = 打字单元（英文单词或诗词拼音串，与生词本同一口径）
    public var vocabFSRS: [String: FSRSState]
    /// 年级（1-12；家长周报的达标线锚点。nil = 未设置不显示达标线）
    public var grade: Int?
    /// 兴趣档案（v1.3「我的句子」的原料：名字/宠物/爱好/喜欢的事物，纯本地）
    public var interests: InterestProfile?
    /// 星乐场账本：高分（GameKind rawValue → 局分）。游戏进度原本存 UserDefaults，
    /// 导出/导入带不走、删档案清不掉——现在随档案走；读侧兜底旧键迁移（见 GameScoreboard）
    public var gameRecords: [String: Int]
    /// 星乐场累计技能点（SP = min(50, 1.5×ceil(局分/K))，破纪录 +3；见 GameScoreKit）
    public var gameSP: Int
    /// 星乐场完成局数
    public var gameSessions: Int
    /// 星乐场破纪录次数
    public var gameRecordBreaks: Int

    /// 练习历史上限
    public static let maxHistory = 500

    public init(name: String, learningGoal: LearningGoal = .typing,
                audience: Audience = .child, grade: Int? = nil) {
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
        self.learningGoal = learningGoal
        self.audience = audience
        stardust = StardustLedger()
        vocabFSRS = [:]
        self.grade = grade
        interests = nil
        gameRecords = [:]
        gameSP = 0
        gameSessions = 0
        gameRecordBreaks = 0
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
        learningGoal = try c.decodeIfPresent(LearningGoal.self, forKey: .learningGoal) ?? .typing
        audience = try c.decodeIfPresent(Audience.self, forKey: .audience)
            ?? (learningGoal == .typing ? .child : .adult)
        stardust = try c.decodeIfPresent(StardustLedger.self, forKey: .stardust) ?? StardustLedger()
        vocabFSRS = try c.decodeIfPresent([String: FSRSState].self, forKey: .vocabFSRS) ?? [:]
        grade = try c.decodeIfPresent(Int.self, forKey: .grade)
        interests = try c.decodeIfPresent(InterestProfile.self, forKey: .interests)
        gameRecords = try c.decodeIfPresent([String: Int].self, forKey: .gameRecords) ?? [:]
        gameSP = try c.decodeIfPresent(Int.self, forKey: .gameSP) ?? 0
        gameSessions = try c.decodeIfPresent(Int.self, forKey: .gameSessions) ?? 0
        gameRecordBreaks = try c.decodeIfPresent(Int.self, forKey: .gameRecordBreaks) ?? 0
    }

    public var accuracy: Double {
        totalKeystrokes > 0 ? Double(totalCorrect) / Double(totalKeystrokes) : 1
    }

    /// 一局练习结束后按词入账 FSRS 记忆状态：每词一个评分（打字结果 → 四档的
    /// 映射由调用方决定），与生词本同一键口径（打字单元原文）。只更新练过的词。
    public mutating func applyVocabSchedule(_ ratings: [String: FSRSRating],
                                            scheduler: FSRSScheduler = FSRSScheduler(),
                                            now: Date = Date()) {
        for (word, rating) in ratings {
            vocabFSRS[word] = scheduler.review(vocabFSRS[word], rating: rating, now: now)
        }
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
    public let stardustEarned: Int           // 本局星尘入账（0 = 不展示）
    /// 本局触发小星进化时，进化前的阶段（nil = 未进化）。结算层据此播 2 秒仪式
    public let evolvedFrom: MascotStage?

    public init(stars: Int, previousBest: Int, improved: Bool,
                newBadges: [Badge], oldLevel: Int, newLevel: Int,
                stardustEarned: Int,
                evolvedFrom: MascotStage? = nil) {
        self.stars = stars
        self.previousBest = previousBest
        self.improved = improved
        self.newBadges = newBadges
        self.oldLevel = oldLevel
        self.newLevel = newLevel
        self.stardustEarned = stardustEarned
        self.evolvedFrom = evolvedFrom
    }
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

        // 生成练习记录（指键统计由调用方在外部补充）。
        // 记录里存本局实际星级（不是合并后的历史最佳）：练习历史/CSV 反映"当时打了几星"；
        // 关卡标题现在就回填（课程库在参数里），CSV 的「关卡」列不再恒为空
        let record = SessionRecord(
            mode: mode,
            stageId: stageId,
            stageTitle: stageId.flatMap { curriculum?.stage(id: $0)?.title },
            duration: result.duration,
            keystrokes: result.keystrokes,
            correct: result.correct,
            wrong: result.wrong,
            accuracy: result.accuracy,
            cpm: result.cpm,
            wpm: result.wpm,
            stars: result.stars
        )
        sessionHistory.insert(record, at: 0)
        if sessionHistory.count > Self.maxHistory {
            sessionHistory = Array(sessionHistory.prefix(Self.maxHistory))
        }

        // 更新每日连续天数
        updateDailyStreak()

        // 星尘入账：正确键 × 准确率，纯挣取（红线见 StardustLedger）。
        // 入账前后各判一次进化阶段：跨阈值 = 本局触发了小星进化（结算层播仪式）
        let beforeStage = MascotStage.stage(lifetime: stardust.lifetime)
        let stardustEarned = StardustLedger.award(correct: result.correct,
                                                  keystrokes: result.keystrokes)
        if stardustEarned > 0 {
            stardust.earn(stardustEarned)
        }
        let afterStage = MascotStage.stage(lifetime: stardust.lifetime)
        let evolvedFrom = afterStage.rawValue > beforeStage.rawValue ? beforeStage : nil

        return SessionOutcome(stars: stars, previousBest: previousBest,
                              improved: result.stars > previousBest,
                              newBadges: earned, oldLevel: oldLevel, newLevel: newLevel,
                              stardustEarned: stardustEarned,
                              evolvedFrom: evolvedFrom)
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
    mutating func enrichLastRecord(_ diagnostics: SessionDiagnostics) {
        guard !sessionHistory.isEmpty else { return }
        // 由于 SessionRecord 是 let 字段，需要替换整条记录
        let record = sessionHistory[0]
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
            keyMistypes: diagnostics.keyMistypes,
            fingerErrorCounts: diagnostics.fingerErrors,
            fingerHitCounts: diagnostics.fingerHits,
            confusionPairs: diagnostics.confusionPairs,
            bigramHistogram: diagnostics.bigramHistogram,
            consistency: record.consistency,
            wordMistakes: diagnostics.wordMistakes
        )
        sessionHistory[0] = enriched
    }
}

// MARK: - 档案持久化

/// 存档解码失败的载体（Result 的 Failure 必须遵循 Error）；reason 面向用户展示
public struct ArchiveDecodeError: Error {
    public let reason: String
}

/// 多玩家档案的 JSON 存档（Application Support/TypeStarMac/profiles.json；
/// 旧 TypingLandMac 目录在 defaultDirectory() 首次访问时自动搬迁）
public struct ProgressStore {

    /// 读档结果三态：「无存档」与「存档坏了」必须区分——损坏意味着用户数据丢了，
    /// 界面要显式告知（原件已备份），绝不能让用户误以为存档还在。
    public enum LoadResult: Equatable {
        case loaded               // 正常读档
        case createdFresh         // 无存档（首次启动），从零开始
        case corrupt(String)      // 存档损坏/版本无法迁移；原文已备份，从零开始
    }

    public private(set) var profiles: [PlayerProfile]
    public var activeId: UUID?
    /// 最近一次读档结果（启动后可查询，用于界面提示）
    public private(set) var lastLoadResult: LoadResult
    /// 损坏存档的备份位置（仅 lastLoadResult == .corrupt 时可能非 nil）
    public private(set) var corruptBackupURL: URL?

    private let fileURL: URL

    /// directory 传 nil 使用默认位置（App Support）；测试时传临时目录
    public init(directory: URL? = nil) {
        let dir = directory ?? Self.defaultDirectory()
        fileURL = dir.appendingPathComponent("profiles.json")
        profiles = []
        activeId = nil
        lastLoadResult = .createdFresh
        guard let data = try? Data(contentsOf: fileURL) else { return }
        switch Self.decode(data) {
        case .success(let saved):
            profiles = saved.profiles
            activeId = saved.activeId
            lastLoadResult = .loaded
        case .failure(let failure):
            let reason = failure.reason
            corruptBackupURL = Self.backupCorrupt(data, original: fileURL)
            lastLoadResult = .corrupt(reason)
            FileHandle.standardError.write(
                ("!! 档案存档无法读取（已备份），从零开始：\(reason)\n").data(using: .utf8)!)
        }
    }

    /// 统一的存档解码入口：宽松解出 → 按迁移器表逐级升级 → 校验必需字段。
    /// 导入的存档文件也走这条路，保证「不认识的数据一律报损坏，绝不静默清档」。
    private static func decode(_ data: Data) -> Result<SavedFile, ArchiveDecodeError> {
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var raw = try decoder.decode(RawArchive.self, from: data)
            var version = raw.schemaVersion ?? 1
            if version > SavedFile.currentVersion {
                return .failure(ArchiveDecodeError(
                    reason: "存档版本 v\(version) 由更新版本的应用写入，请升级应用后重试"))
            }
            while version < SavedFile.currentVersion {
                guard let migrate = Self.migrators[version] else {
                    return .failure(ArchiveDecodeError(
                        reason: "存档版本 v\(version) 缺少迁移路径"))
                }
                migrate(&raw)
                version += 1
            }
            guard let profiles = raw.profiles else {
                return .failure(ArchiveDecodeError(reason: "存档缺少档案数据"))
            }
            return .success(SavedFile(schemaVersion: SavedFile.currentVersion,
                                      profiles: profiles, activeId: raw.activeId))
        } catch {
            return .failure(ArchiveDecodeError(
                reason: "无法解析存档：\(error.localizedDescription)"))
        }
    }

    /// 把损坏存档的原件备份到同目录，避免下次保存覆盖后丢失全部历史
    private static func backupCorrupt(_ data: Data, original: URL) -> URL? {
        let stamp = Int(Date().timeIntervalSince1970)
        let backup = original.deletingLastPathComponent()
            .appendingPathComponent("profiles.corrupt-\(stamp).json")
        do {
            try data.write(to: backup, options: .atomic)
            return backup
        } catch {
            return nil
        }
    }

    /// 存档目录（更名前为 `TypingLandMac`）。首次用新版启动时把旧目录整体搬迁到
    /// `TypeStarMac`（词包 VocabPacks 一并带走）；搬迁失败回落旧目录，绝不丢数据。
    public static func defaultDirectory() -> URL {
        // 诊断隔离：TYPESTAR_STORE=<目录> 时把存档整体指到该目录（仅 DEBUG 生效，
        // release 恒走默认目录——测试钩子不进发布版）。词包/文库包
        // 目录（CurriculumStore/LibraryImporter）都从本方法派生，所以隔离必须
        // 落在这里——只重定向 ProgressStore(directory:) init 会漏掉外部词包，
        // 无头截图会把开发机导入的第三方词书拍进「词库」与书房。
        #if DEBUG
        // （AppDiagnostics.store 在应用层 AppConfig，核心层用同一字面量并保持同步）
        if let override = ProcessInfo.processInfo.environment["TYPESTAR_STORE"],
           !override.isEmpty {
            let dir = URL(fileURLWithPath: override, isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        #endif
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return migratedStoreDirectory(in: base)
    }

    /// 存档目录解析（`base` 注入便于测试）：新目录存在或旧目录不存在 → 新目录；
    /// 否则把旧目录整体搬过来；搬迁失败回落旧目录。
    static func migratedStoreDirectory(in base: URL) -> URL {
        let dir = base.appendingPathComponent("TypeStarMac", isDirectory: true)
        let legacy = base.appendingPathComponent("TypingLandMac", isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path), fm.fileExists(atPath: legacy.path) {
            try? fm.moveItem(at: legacy, to: dir)
        }
        let resolved = fm.fileExists(atPath: dir.path) || !fm.fileExists(atPath: legacy.path)
            ? dir : legacy
        try? fm.createDirectory(at: resolved, withIntermediateDirectories: true)
        return resolved
    }

    /// 存档格式版本。字段有破坏性变化时 +1，并在 migrators 里补一条升级路径。
    private struct SavedFile: Codable {
        static let currentVersion = 2
        var schemaVersion: Int
        var profiles: [PlayerProfile]
        var activeId: UUID?
    }

    /// 松散读档中转：字段全部可选，供跨版本迁移（迁移器只动自己认识的部分）
    private struct RawArchive: Codable {
        var schemaVersion: Int?
        var profiles: [PlayerProfile]?
        var activeId: UUID?
    }

    /// 迁移器表：key = 存档版本，value = 把该版本升级到下一版本的闭包。
    /// 缺少迁移路径的版本会被判为 corrupt（报给用户），而不是静默丢弃。
    private static let migrators: [Int: (inout RawArchive) -> Void] = [
        1: { raw in raw.schemaVersion = 2 },   // v1 → v2：首次引入版本号，数据形态不变
    ]

    public mutating func save() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(
            SavedFile(schemaVersion: SavedFile.currentVersion,
                      profiles: profiles, activeId: activeId))
        try data.write(to: fileURL, options: .atomic)
    }

    // MARK: 档案操作

    @discardableResult
    public mutating func addProfile(name: String, learningGoal: LearningGoal = .typing,
                                    audience: Audience = .child, grade: Int? = nil) -> PlayerProfile {
        let profile = PlayerProfile(name: name, learningGoal: learningGoal,
                                    audience: audience, grade: grade)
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
        return try encoder.encode(
            SavedFile(schemaVersion: SavedFile.currentVersion,
                      profiles: profiles, activeId: activeId))
    }

    /// 从 JSON Data 导入（replace 模式直接替换，merge 模式按 UUID 合并）。
    /// 与启动读档共用同一解码/迁移入口，旧版本导出的文件也能导入。
    public mutating func importData(from data: Data, merge: Bool) throws {
        switch Self.decode(data) {
        case .failure(let failure):
            throw CocoaError(.coderReadCorrupt,
                             userInfo: [NSLocalizedDescriptionKey: failure.reason])
        case .success(let imported):
            if merge {
                for profile in imported.profiles {
                    if let idx = profiles.firstIndex(where: { $0.id == profile.id }) {
                        // 合并：星级/高分取 max、徽章/流水取并集；星尘账本、生词
                        // FSRS、星乐场账本必须入账——家庭两台 Mac 各练一半，
                        // 丢掉这些等于孩子的一半努力蒸发
                        var existing = profiles[idx]
                        existing.stageStars = existing.stageStars.merging(profile.stageStars) { max($0, $1) }
                        existing.badges = Array(Set(existing.badges).union(profile.badges))
                        let merged = existing.sessionHistory + profile.sessionHistory
                        existing.sessionHistory = merged
                            .sorted { (a, b) in a.date > b.date }
                        if existing.sessionHistory.count > PlayerProfile.maxHistory {
                            existing.sessionHistory = Array(existing.sessionHistory.prefix(PlayerProfile.maxHistory))
                        }
                        existing.totalCorrect = max(existing.totalCorrect, profile.totalCorrect)
                        existing.totalKeystrokes = max(existing.totalKeystrokes, profile.totalKeystrokes)
                        existing.totalWrong = max(existing.totalWrong, profile.totalWrong)
                        existing.totalSeconds = max(existing.totalSeconds, profile.totalSeconds)
                        existing.dailyStreak = max(existing.dailyStreak, profile.dailyStreak)
                        existing.lastPracticeDate = [existing.lastPracticeDate, profile.lastPracticeDate]
                            .compactMap { $0 }.max()
                        existing.stardust = existing.stardust.merging(profile.stardust)
                        // 生词记忆：同一词取最近复习过的状态（更新的证据更接近真实水平）
                        for (word, state) in profile.vocabFSRS {
                            switch existing.vocabFSRS[word] {
                            case let current?:
                                if (state.lastReview ?? .distantPast) > (current.lastReview ?? .distantPast) {
                                    existing.vocabFSRS[word] = state
                                }
                            case nil:
                                existing.vocabFSRS[word] = state
                            }
                        }
                        // 星乐场：高分逐项取 max，累计量取 max（与总量字段同策略，
                        // 重复导入同一份导出保持幂等）
                        for (kind, record) in profile.gameRecords {
                            existing.gameRecords[kind] = max(existing.gameRecords[kind] ?? 0, record)
                        }
                        existing.gameSP = max(existing.gameSP, profile.gameSP)
                        existing.gameSessions = max(existing.gameSessions, profile.gameSessions)
                        existing.gameRecordBreaks = max(existing.gameRecordBreaks, profile.gameRecordBreaks)
                        // 年级/兴趣等可空档案信息：本地缺才采纳导入值（本地优先）
                        if existing.grade == nil { existing.grade = profile.grade }
                        if existing.interests == nil { existing.interests = profile.interests }
                        profiles[idx] = existing
                    } else {
                        profiles.append(profile)
                    }
                }
            } else {
                profiles = imported.profiles
            }
            activeId = imported.activeId
            // 导入文件的 activeId 可能悬空（指向不存在的档案）：回落到第一个档案，
            // 否则启动后 current == nil 会把老玩家踢回档案选择页
            if let id = activeId, !profiles.contains(where: { $0.id == id }) {
                activeId = profiles.first?.id
            }
        }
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
        Badge(id: "platinum-star", name: "白金星！", detail: "首次获得白金星（五星）", icon: "sparkles"),
        Badge(id: "flawless", name: "零误击", detail: "一局没有任何打错", icon: "bolt.badge.checkmark"),
        Badge(id: "speed-40", name: "小有速度", detail: "单局速度达到 40 字/分", icon: "hare"),
        Badge(id: "speed-70", name: "顺风疾驰", detail: "单局速度达到 70 字/分", icon: "bolt"),
        Badge(id: "speed-100", name: "闪电手", detail: "单局速度达到 100 字/分", icon: "bolt.fill"),
        Badge(id: "stages-10", name: "关卡猎人", detail: "累计通关 10 个关卡", icon: "flag.2.crossed"),
        Badge(id: "correct-100", name: "百键里程碑", detail: "累计正确 100 键", icon: "medal.star.fill"),
        Badge(id: "correct-1000", name: "千键俱乐部", detail: "累计正确 1000 键", icon: "gauge.with.needle"),
        Badge(id: "correct-5000", name: "五千行者", detail: "累计正确 5000 键", icon: "mountain.2"),
        Badge(id: "level-10", name: "十级打字手", detail: "玩家等级达到 10", icon: "arrow.up.circle"),
        Badge(id: "level-25", name: "二十五级达人", detail: "玩家等级达到 25", icon: "arrow.up.square"),
        Badge(id: "world-1-clear", name: "草原毕业", detail: "通关起步草原", icon: "leaf"),
        Badge(id: "world-2-clear", name: "山丘毕业", detail: "通关上排山丘", icon: "sun.max"),
        Badge(id: "world-3-clear", name: "海岸毕业", detail: "通关下排海岸", icon: "water.waves"),
        Badge(id: "world-4-clear", name: "城市毕业", detail: "通关词语之城", icon: "building.2"),
        Badge(id: "world-5-clear", name: "群岛毕业", detail: "通关数字群岛", icon: "number.square"),
        Badge(id: "world-6-clear", name: "海湾毕业", detail: "通关标点海湾", icon: "text.quote"),
        Badge(id: "world-7-clear", name: "大陆毕业", detail: "通关拼音大陆", icon: "character.phonetic"),
        Badge(id: "all-three-stars", name: "满星大师", detail: "所有关卡三星", icon: "crown"),
        Badge(id: "all-platinum", name: "白金传奇", detail: "所有主线关卡白金星", icon: "seal.fill"),
        Badge(id: "arcade-first", name: "乐场首秀", detail: "完成第一局星乐场小游戏", icon: "gamecontroller"),
        Badge(id: "arcade-record-5", name: "纪录猎手", detail: "星乐场累计破纪录 5 次", icon: "trophy.fill"),
        Badge(id: "arcade-sp-200", name: "星光技能点", detail: "星乐场累计技能点达到 200", icon: "wand.and.stars"),
        Badge(id: "library-first-page", name: "开卷有益", detail: "完成文库馆第一页", icon: "book"),
        Badge(id: "library-50-pages", name: "手不释卷", detail: "文库馆累计完成 50 页", icon: "bookmark.fill"),
        Badge(id: "library-book-clear", name: "卷终有光", detail: "读完文库馆的一整本书", icon: "text.book.closed.fill"),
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
        case "platinum-star": return stars.values.contains { $0 >= 5 }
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
        case "world-5-clear": return worldCleared(5, stars, c)
        case "world-6-clear": return worldCleared(6, stars, c)
        case "world-7-clear": return worldCleared(7, stars, c)
        case "all-platinum":
            // 白金传奇：主线全白金星（与满星大师同源的空课程防御）
            guard let cur = c.curriculum, !stars.isEmpty, !cur.visibleStages.isEmpty else { return false }
            return cur.visibleStages.allSatisfy { (stars[$0.id] ?? 0) >= 5 }
        case "all-three-stars":
            // 只看可见世界（世界地图儿童主线）；隐藏的词书馆世界不参与全三星判定。
            // visibleStages 为空 = 课程加载失败的空课程兜底，此时 allSatisfy 恒真，
            // 任何一颗星都会误发皇冠——必须显式排除
            guard let cur = c.curriculum, !stars.isEmpty, !cur.visibleStages.isEmpty else { return false }
            return cur.visibleStages.allSatisfy { (stars[$0.id] ?? 0) >= 3 }
        case "arcade-first":     return c.profile.gameSessions >= 1
        case "arcade-record-5":  return c.profile.gameRecordBreaks >= 5
        case "arcade-sp-200":    return c.profile.gameSP >= 200
        case "library-first-page":
            return c.curriculum?.libraryWorlds.contains { world in
                world.stages.contains { (stars[$0.id] ?? 0) >= 1 }
            } ?? false
        case "library-50-pages":
            let done = c.curriculum?.libraryWorlds.reduce(0) { count, world in
                count + world.stages.filter { (stars[$0.id] ?? 0) >= 1 }.count
            } ?? 0
            return done >= 50
        case "library-book-clear":
            return c.curriculum?.libraryWorlds.contains { world in
                !world.stages.isEmpty && world.stages.allSatisfy { (stars[$0.id] ?? 0) >= 1 }
            } ?? false
        default: return false
        }
    }

    private static func worldCleared(_ worldId: Int, _ stars: [Int: Int], _ c: Context) -> Bool {
        guard let cur = c.curriculum,
              let world = cur.worlds.first(where: { $0.id == worldId }) else { return false }
        return world.stages.allSatisfy { (stars[$0.id] ?? 0) >= 1 }
    }
}
