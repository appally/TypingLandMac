import SwiftUI
import TypeStarCore

/// 全局应用状态：课程库 + 多玩家档案 + 结算入账
@Observable
final class AppModel {

    private(set) var curriculum: CurriculumStore
    /// 课程加载失败原因（nil = 正常）；空课程兜底，由根视图提示
    private(set) var curriculumLoadError: (any Error)?

    private var store: ProgressStore
    private(set) var profiles: [PlayerProfile]
    private(set) var activeId: UUID?
    /// 书店（书房付费书的内购服务）：课程与全部功能免费，付费边界只在书房
    let bookStore = BookStore()
    /// 最近一次存档写入失败原因（nil = 正常）；根视图显示横幅
    private(set) var saveError: String?
    /// 启动时发现档案存档损坏的提示（nil = 正常）；原件已自动备份。
    /// 用户点关闭后置 nil，不再打扰。
    var archiveCorruptNotice: String?

    func clearSaveError() {
        saveError = nil
    }

    // 导航回退不再走 AppModel：全 App 只有一个 NavigationStack（MainView 持有
    // AppRoute 路径），重复点击模块药丸直接清空路径回根页，旧的
    // popToRoot/tabResetTick 通知机制随四个独立栈一并移除。

    /// 布局解码缓存：keyboardLayout 在渲染路径（报告页指法换算）与练习进场时访问，
    /// UserDefaults 读取 + Bundle 查找 + JSON 解码不能每次都来。同名资源内容不变，可放心缓存。
    private static let layoutLock = NSLock()
    private static var layoutCache: [String: KeyboardLayout] = [:]

    /// 当前键盘布局（运行时可切换）
    var keyboardLayout: KeyboardLayout {
        let name = AppPreferences.string(forKey: AppPreferences.keyboardLayout) ?? "KeyboardUS"
        Self.layoutLock.lock()
        if let cached = Self.layoutCache[name] {
            Self.layoutLock.unlock()
            return cached
        }
        Self.layoutLock.unlock()
        let layout = (try? KeyboardLayout.load(named: name))
            ?? (try? KeyboardLayout.load(named: "KeyboardUS"))
            ?? KeyboardLayout(name: "Empty", rows: [])
        Self.layoutLock.lock()
        Self.layoutCache[name] = layout
        Self.layoutLock.unlock()
        return layout
    }

    init() {
        // 诊断隔离：TYPESTAR_STORE=<目录> 把存档指到临时目录（测试/自动打分
        // 专用，仅 DEBUG），配合 TYPESTAR_DIAG_AUTOPLAY 跑整局也不会污染真实进度
        #if DEBUG
        let diagStoreDir = ProcessInfo.processInfo.environment[AppDiagnostics.store]
            .map(URL.init(fileURLWithPath:))
        #else
        let diagStoreDir: URL? = nil
        #endif
        let loaded = ProgressStore(directory: diagStoreDir)
        // 内置课程损坏也不闪退：空课程兜底 + 界面提示（启动即崩溃过不了审核）
        let curriculum = CurriculumStore.makeResilient()
        self.curriculum = curriculum
        curriculumLoadError = curriculum.loadError
        if let error = curriculum.loadError {
            FileHandle.standardError.write(("!! 课程加载失败，空课程兜底: \(error)\n").data(using: .utf8)!)
        }
        store = loaded
        profiles = loaded.profiles
        activeId = loaded.activeId
        // 游戏纪录按档案隔离：记分板读写纪录时经这里取档案 id（weak 防环）。
        // 优先本局所有者（scope，开始这一局的人），nil 回退当前档案——曾按设备
        // 全局存纪录，多孩共机时二宝永远在挑战大宝的分数
        GameScoreboard.scoreScopeProvider = { [weak self] in self?.current?.id.uuidString }
        // 游戏账本入档案（profiles.json）：高分读写 + 每局结算（SP/局数/破纪录）。
        // provider 返回 nil 时 GameScoreboard 自行回退 UserDefaults 旧键（迁移前兜底）
        GameScoreboard.recordProvider = { [weak self] kind, scope in
            self?.profileForGameScope(scope)?.gameRecords[kind.rawValue]
        }
        GameScoreboard.recordSaver = { [weak self] kind, value, scope in
            guard let self, var profile = self.profileForGameScope(scope) else { return }
            profile.gameRecords[kind.rawValue] = value
            self.store.update(profile)
            sync()
            persist()
        }
        GameScoreboard.settlementSink = { [weak self] kind, score, sp, brokeRecord, owner in
            self?.recordArcadeSettlement(kind: kind, score: score,
                                         sp: sp, brokeRecord: brokeRecord,
                                         forProfile: owner.flatMap(UUID.init(uuidString:)))
        }
        #if DEBUG
        // 隔离目录必然是空存档：自动建一个临时档案，诊断流才能直达地图/练习场
        if diagStoreDir != nil, profiles.isEmpty {
            addProfile(name: "诊断")
        }
        #endif
        if case .corrupt(let reason) = loaded.lastLoadResult {
            let backup = loaded.corruptBackupURL.map { "已备份到 \($0.lastPathComponent)" }
                ?? "备份失败"
            archiveCorruptNotice = "档案存档损坏（\(reason)），历史进度无法读取，\(backup)。"
        }
        #if DEBUG
        // 截图种子（详见 seedDemoData）：仅诊断流程使用
        if ProcessInfo.processInfo.environment[AppDiagnostics.diagSeed] == "1" {
            seedDemoData()
        }
        #endif
    }

    var current: PlayerProfile? {
        profiles.first { $0.id == activeId }
    }

    // MARK: 档案管理

    func select(_ id: UUID) {
        store.activeId = id
        sync()
        persist()
    }

    func addProfile(name: String, learningGoal: LearningGoal = .typing,
                    audience: Audience = .child, grade: Int? = nil) {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.addProfile(name: name.trimmingCharacters(in: .whitespaces),
                         learningGoal: learningGoal, audience: audience, grade: grade)
        if activeId == nil { store.activeId = store.profiles.last?.id }
        sync()
        persist()
    }

    #if DEBUG
    /// 截图种子：TYPESTAR_DIAG_SEED=1 时给空存档灌入真实感的进度与练习记录，
    /// 让成长页/报告页/键盘热力图在无头截图里呈现有数据的状态。release 不参与编译。
    func seedDemoData() {
        if profiles.isEmpty {
            addProfile(name: "演示", learningGoal: .vocab, audience: .adult)
        }
        guard let idx = profiles.firstIndex(where: { $0.id == activeId }) else { return }
        profiles[idx].name = "演示"   // 诊断流程自动建的档案叫「诊断」，截图里换成体面的名字
        profiles[idx].learningGoal = .vocab
        // 成人受众：隔离目录下 init 先自动建「诊断」档（默认 child），种子必须显式覆盖，
        // 否则成人机位（星乐场全解锁等）会渲染成儿童门槛
        profiles[idx].audience = .adult
        // 兴趣档案种子：例句模式的「我的句子」无头验证用
        profiles[idx].interests = InterestProfile(name: "lily", pet: "a cat named mango",
                                                  hobby: "playing soccer", favorite: "very cool")
        // 儿童主线前两世界 + 内置四级书前两个 List 的星级
        profiles[idx].stageStars = [101: 3, 102: 3, 103: 2, 201: 2, 12001: 3, 12002: 1]
        // 诊断钩子：TYPESTAR_DIAG_AUDIENCE=child 切儿童档（主线零进度 → 星乐场 3/14
        // 解锁机位；解锁门槛视觉的无头回归用，与成人全开档互补）
        if ProcessInfo.processInfo.environment[AppDiagnostics.diagAudience] == "child" {
            profiles[idx].audience = .child
            profiles[idx].stageStars = [:]
        }

        // 指法画像：基准/上排多数达标，r 待加强、e/l 接近（弱点特训与键帽热力点有机位可画；
        // 时间须跨过掌握线——60 CPM 目标下 ≥1.18s 才离开 mastered，太快的"慢键"不显示热力点）
        var bigrams: [String: BigramHit] = [:]
        let samples = ["as": 168, "sd": 175, "df": 182, "fj": 171, "jk": 188, "kl": 195,
                       "dk": 202, "sl": 210, "th": 158, "he": 165, "in": 172, "er": 231,
                       "an": 178, "re": 246, "ou": 214, "on": 189]
        for (bigram, ms) in samples {
            var hitCount = 48, missCount = 1, timeToType = Double(ms)
            switch bigram {
            // er 结尾 → r 键：唯一以 r 结尾的样本，直接决定 r 的均值 → 待加强
            case "er": hitCount = 40; missCount = 10; timeToType = 2100
            // re 结尾 → e 键：he 的快样本（48×165ms）会稀释均值，命中数必须碾压
            //   (165×48 + 1700×90)/138 ≈ 1.13s → 置信度 ~0.71 → 接近档
            case "re": hitCount = 90; missCount = 14; timeToType = 1700
            // sl 结尾 → l 键：与 kl 加权后 ~1.3s → 接近档
            case "sl": hitCount = 80; missCount = 12; timeToType = 2000
            default: break
            }
            bigrams[bigram] = BigramHit(hitCount: hitCount,
                                        missCount: missCount,
                                        timeToType: timeToType)
        }
        func record(_ daysAgo: Int, mode: PracticeMode, stageId: Int?, title: String?,
                    accuracy: Double, duration: TimeInterval) -> SessionRecord {
            let keystrokes = 320
            let wrong = Int(Double(keystrokes) * (1 - accuracy))
            let correct = keystrokes - wrong
            // cpm 由 correct/duration 推导：与 lifetime 统计同口径，
            // 成长页「近 10 局 vs 历史」的对比才自洽
            let cpm = Double(correct) / (duration / 60)
            return SessionRecord(
                date: Date().addingTimeInterval(-Double(daysAgo) * 86_400),
                mode: mode, stageId: stageId, stageTitle: title,
                duration: duration, keystrokes: keystrokes, correct: correct, wrong: wrong,
                accuracy: accuracy, cpm: cpm, wpm: cpm / 5,
                stars: accuracy > 0.94 ? 3 : accuracy > 0.9 ? 2 : 1,
                keyMistypes: ["l": 3, "r": 2, "o": 1],
                fingerErrorCounts: [5: 4, 6: 2, 0: 1],
                fingerHitCounts: [0: 22, 1: 18, 2: 20, 3: 34, 4: 36, 5: 30, 6: 24, 7: 16],
                confusionPairs: ["r→e": 4, "e→r": 3, "o→i": 2, "l→k": 2, "s→d": 1],
                bigramHistogram: bigrams,
                consistency: 78,
                wordMistakes: ["because": 3, "through": 2, "friend": 1, "beautiful": 1])
        }
        // 新记录在前（与 apply 的插入顺序一致）；速度整体呈上升趋势（越练越快）
        profiles[idx].sessionHistory = [
            record(1, mode: .benchmark, stageId: nil, title: "基准测试",
                   accuracy: 0.96, duration: 155),
            record(2, mode: .vocab, stageId: 12001, title: "四级高频 List 1 学词 A",
                   accuracy: 0.95, duration: 170),
            record(4, mode: .stage, stageId: 102, title: "H E 与换行",
                   accuracy: 0.93, duration: 200),
            record(6, mode: .stage, stageId: 101, title: "基准键位",
                   accuracy: 0.90, duration: 290),
        ]
        // lifetime 统计 / 连续天数 / 星尘 / 徽章由记录推导，与真实入账同一套口径
        let history = profiles[idx].sessionHistory
        profiles[idx].totalKeystrokes = history.reduce(0) { $0 + $1.keystrokes }
        profiles[idx].totalCorrect = history.reduce(0) { $0 + $1.correct }
        profiles[idx].totalWrong = history.reduce(0) { $0 + $1.wrong }
        profiles[idx].totalSeconds = history.reduce(0) { $0 + $1.duration }
        profiles[idx].dailyStreak = 3
        profiles[idx].lastPracticeDate = history.first?.date
        // 星乐场账本种子：成就卡/游戏徽章的无头截图有内容可画
        profiles[idx].gameRecords = ["appleCatch": 1560, "whackMoles": 890, "sword": 2310]
        profiles[idx].gameSP = 34
        profiles[idx].gameSessions = 11
        profiles[idx].gameRecordBreaks = 4
        profiles[idx].badges = ["first-star", "three-stars", "flawless",
                                "speed-40", "speed-70", "correct-100", "world-1-clear",
                                "arcade-first", "arcade-record-5"]
        for record in history {
            let earned = StardustLedger.award(correct: record.correct,
                                              keystrokes: record.keystrokes)
            if earned > 0 { profiles[idx].stardust.earn(earned) }
        }
        // 必须经 store.update 落账再 sync：sync() 是 store → profiles 单向拷贝，
        // 直接改 profiles 会被自己的 sync 用 store 旧值覆盖（种子曾因此整体失效）
        store.update(profiles[idx])
        sync()
        persist()
    }
    #endif

    /// 修改当前档案的学习目标（设置页 / 档案创建后的调整入口）
    func setLearningGoal(_ goal: LearningGoal) {
        guard var profile = current else { return }
        profile.learningGoal = goal
        store.update(profile)
        sync()
        persist()
    }

    /// 修改当前档案的受众（儿童保护判定依据；切到成人 = 家长级决定，UI 层须先过家长门）
    func setAudience(_ audience: Audience) {
        guard var profile = current, profile.audience != audience else { return }
        profile.audience = audience
        store.update(profile)
        sync()
        persist()
    }

    /// 设置当前档案的年级（家长周报达标线锚点；nil = 不显示）
    func setGrade(_ grade: Int?) {
        guard var profile = current,
              profile.grade != grade,
              grade == nil || (1...12).contains(grade!) else { return }
        profile.grade = grade
        store.update(profile)
        sync()
        persist()
    }

    /// 设置当前档案的兴趣档案（「我的句子」的原料；纯本地，不出设备）
    func setInterests(_ interests: InterestProfile) {
        guard var profile = current, profile.interests != interests else { return }
        profile.interests = interests
        store.update(profile)
        sync()
        persist()
    }

    func delete(_ id: UUID) {
        store.deleteProfile(id: id)
        sync()
        persist()
    }

    func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        store.renameProfile(id: id, to: trimmed)
        sync()
        persist()
    }

    // MARK: 结算入账

    /// 课程关卡练习：记录星级 + 统计 + 徽章 + 指键诊断
    /// - Parameter forProfile: 会话开始时的档案快照；多窗口切换档案后成绩仍记给开始练习的人
    func record(_ result: SessionResult, stageId: Int,
                mode: PracticeMode = .stage,
                diagnostics: SessionDiagnostics? = nil,
                forProfile profileId: UUID? = nil) -> SessionOutcome? {
        guard var profile = targetProfile(profileId) else { return nil }
        let outcome = profile.apply(result, stageId: stageId, mode: mode, curriculum: curriculum)
        if let diagnostics {
            profile.enrichLastRecord(diagnostics)
        }
        store.update(profile)
        sync()
        persist()
        return outcome
    }

    /// 自由练习/弱点特训/基准测试：只累计统计与徽章 + 指键诊断
    func recordFree(_ result: SessionResult,
                    diagnostics: SessionDiagnostics? = nil,
                    mode: PracticeMode = .freePractice,
                    forProfile profileId: UUID? = nil) -> SessionOutcome? {
        guard var profile = targetProfile(profileId) else { return nil }
        let outcome = profile.apply(result, stageId: nil, mode: mode, curriculum: curriculum)
        if let diagnostics {
            profile.enrichLastRecord(diagnostics)
        }
        store.update(profile)
        sync()
        persist()
        return outcome
    }

    /// 星乐场一局结算：高分、技能点、局数、破纪录次数入档案账本（GameScoreboard
    /// settlementSink 回调；sp 已含破纪录 +3）。打字统计本身仍走 recordFree(.arcade)，
    /// 两条入账各自独立——账本是游戏维度，练习历史是打字维度。
    /// forProfile = 本局所有者（练习开始时的档案）：与 record/recordFree 同口径，
    /// 多窗口切换档案后游戏成绩仍记给开始这一局的人，不再与打字统计分裂
    private func recordArcadeSettlement(kind: GameKind, score: Int,
                                        sp: Int, brokeRecord: Bool,
                                        forProfile profileId: UUID? = nil) {
        guard var profile = targetProfile(profileId) else { return }
        profile.gameRecords[kind.rawValue] = max(profile.gameRecords[kind.rawValue] ?? 0, score)
        profile.gameSP += sp
        profile.gameSessions += 1
        if brokeRecord { profile.gameRecordBreaks += 1 }
        store.update(profile)
        sync()
        persist()
    }

    /// 词书一局结束：按词入账 FSRS-6 记忆状态（打字结果 → 四档映射见 VocabNotebook.ratings）。
    /// 与 record/recordFree 分开调用——本方法需要 plan.units 才能给打对的词也记账。
    /// 诗词局不入账：拼音句不是英语词，混进生词本会污染记忆统计与复习队列
    /// （诗词自己的记忆线按书房方案 P3 立项）。文库局同样不入账：整句不是生词单位。
    func applyVocabSchedule(plan: SessionPlan,
                            diagnostics: SessionDiagnostics?,
                            forProfile profileId: UUID? = nil) {
        guard plan.kind != .poem,
              plan.kind != .library,
              plan.drill != .sentence, // 例句模式错词不归属到词，评分无意义
              var profile = targetProfile(profileId) else { return }
        let ratings = VocabNotebook.ratings(units: plan.units,
                                            wordMistakes: diagnostics?.wordMistakes ?? [:])
        guard !ratings.isEmpty else { return }
        profile.applyVocabSchedule(ratings)
        store.update(profile)
        sync()
        persist()
    }

    /// 记账目标档案：优先快照 id（练习开始者），无快照回退当前档案
    private func targetProfile(_ profileId: UUID?) -> PlayerProfile? {
        if let profileId {
            return profiles.first { $0.id == profileId }
        }
        return current
    }

    /// 游戏记分板的作用域解析：scope = 本局所有者的 UUID 串；解析不到
    /// （nil/非法/档案已删）回退当前档案——记分板只关心「记到谁头上」
    private func profileForGameScope(_ scope: String?) -> PlayerProfile? {
        scope.flatMap(UUID.init(uuidString:)).flatMap { id in
            profiles.first { $0.id == id }
        } ?? current
    }

    // MARK: 数据导出/导入

    func exportData() throws -> Data {
        try store.exportData()
    }

    func importData(from data: Data, merge: Bool) throws {
        try store.importData(from: data, merge: merge)
        sync()
        persist()
    }

    // MARK: 课程辅助

    /// 词库包导入/移除后重建课程库（@Observable 属性变更会刷新所有相关界面）
    func reloadCurriculum() {
        let rebuilt = CurriculumStore.makeResilient()
        curriculum = rebuilt
        curriculumLoadError = rebuilt.loadError
        if let error = rebuilt.loadError {
            FileHandle.standardError.write(("!! 课程重载失败，空课程兜底: \(error)\n").data(using: .utf8)!)
        }
    }

    func isUnlocked(_ stage: StageData) -> Bool {
        curriculum.isUnlocked(stage, stars: current?.stageStars ?? [:])
    }

    /// 一本书的付费访问权（免费书 / 试读前 N 章 / 已购全开）。
    /// UI 层一律走这里，禁止散落 entitlements 判断
    func bookAccess(_ world: WorldData) -> BookAccess {
        BookCatalog.shared.access(forWorld: world.id, owned: bookStore.entitlements)
    }

    /// 章节是否可练：进度解锁链 ∧ 付费边界（trial 书只放行前 N 章）
    func isStagePlayable(_ stage: StageData, in world: WorldData) -> Bool {
        curriculum.isUnlocked(stage, stars: current?.stageStars ?? [:])
            && BookCatalog.shared.isStageAccessible(stage, worldId: world.id,
                                                    owned: bookStore.entitlements)
    }

    func stars(for stage: StageData) -> Int {
        current?.stageStars[stage.id] ?? 0
    }

    private func sync() {
        profiles = store.profiles
        activeId = store.activeId
    }

    /// 存档失败必须可见——静默丢进度是最伤用户的故障（只写 stderr 等于没写）
    private func persist() {
        do {
            try store.save()
            saveError = nil
        } catch {
            saveError = "进度保存失败：\(error.localizedDescription)"
            FileHandle.standardError.write(
                ("!! 存档写入失败: \(error)\n").data(using: .utf8)!)
        }
    }
}

/// 一次练习的完整上下文（课程关卡或自由练习）
struct SessionPlan: Hashable, Identifiable {
    /// sheet(item:) 等场景用的稳定标识（同一计划的重复弹出无需全局唯一）
    var id: String { "\(title)-\(stageId.map(String.init) ?? "free")-\(subtitle)" }

    let title: String
    let subtitle: String
    let units: [String]
    let goals: StageGoals
    let stageId: Int?          // nil = 自由练习
    let game: GameKind         // 练习形式（标准 / 小游戏）
    var mode: ValidationMode = .blockOnError   // 严格 / 宽松
    /// 基准测试限时（秒）；nil = 常规模式。到点由练习场提前结算
    var benchmarkLimit: TimeInterval? = nil
    /// 开始练习时的档案快照：多窗口下切换档案后，成绩仍记给"开始练习的人"
    var profileId: UUID? = nil
    /// 词书练习形式（非词书课时一律 .seeWord，无感）
    var drill: VocabDrill = .seeWord
    /// 书房内容类型（词汇/诗词）：决定学法术语、提示文案与记账边界；nil = 非书房内容
    var kind: ContentKind? = nil
    /// 刚打完/正在打的课时 id：结算层「下一课」直达用它定位课程位置
    var lessonId: String? = nil
    /// 逐单元学习提示（键 = 打字单元：单词或例句）。nil = 无词书提示
    var unitHints: [String: WordMeta]? = nil
    /// 新键介绍课（TypingClub 式 Key Introduction）：无计分环境，练习场渲染
    /// 专用介绍屏（大键帽 + 手型聚光 + 指法说明），完成不评星、直接续下一课
    var keyIntro: Bool = false
}

// MARK: - 练习计划组装与「下一站」推进
// 计划组装统一收口到 AppModel：课程页一键开练与结算层的「下一关」直达
// 组出完全一致的计划（模式/游戏形式/逐词提示不跑偏）。

extension AppModel {
    /// 主线关卡课时 → 练习计划（关卡详情页与「下一关」直达共用）
    func stagePlan(stage: StageData, lesson: LessonData) -> SessionPlan {
        // 新键介绍课：无计分环境——accuracy 门槛设为不可达（>1）保证永远 0 星，
        // 关卡星级只由其后的练习课决定；练习场渲染专用介绍屏
        if case .keyIntro = lesson.content {
            return SessionPlan(
                title: stage.title,
                subtitle: lesson.title,
                units: curriculum.makeUnits(for: lesson),
                goals: StageGoals(accuracy: 1.01, cpm1: 0, cpm2: 0, cpmMax: 0),
                stageId: stage.id,
                game: .plain,
                mode: .blockOnError,
                profileId: current?.id,
                lessonId: lesson.id,
                keyIntro: true)
        }
        // 长文本课时（句子等）按课程数据声明用宽松模式：打错标红继续，贴近真实打字
        let mode: ValidationMode = lesson.freeTyping == true ? .freeTyping : .blockOnError
        return SessionPlan(
            title: stage.title,
            subtitle: lesson.title,
            units: curriculum.makeUnits(for: lesson),
            goals: curriculum.resolvedGoals(for: stage),
            stageId: stage.id,
            game: GameKind(id: lesson.game),
            mode: mode,
            profileId: current?.id,
            lessonId: lesson.id)
    }

    /// 课程页一键开练的课时选择：未通关关从首课时进（新键介绍课排在最前，
    /// 先认键再练，练完结算层「下一课」衔接计分课时）；已通关回刷跳过介绍课
    /// 直取计分课时；空词表课时顺延到下一个。nil = 整关无可练课时。
    func directStagePlan(stage: StageData) -> SessionPlan? {
        var lessons = stage.lessons
        if stars(for: stage) > 0 {
            let scored = lessons.filter { lesson in
                if case .keyIntro = lesson.content { return false }
                return true
            }
            if !scored.isEmpty { lessons = scored }
        }
        return lessons.map { stagePlan(stage: stage, lesson: $0) }.first { !$0.units.isEmpty }
    }

    /// 主线「下一站」：同关下一课时优先，其后顺延到后续关卡（含后续世界）的首个
    /// 可练课时。跨关要求下一关已解锁、空词表课时跳过；主线尽头返回 nil（无直达按钮）
    func nextStagePlan(after plan: SessionPlan) -> SessionPlan? {
        guard plan.stageId != nil else { return nil }
        let stars = current?.stageStars ?? [:]
        var passedCurrent = false
        for world in curriculum.visibleWorlds {
            // 当前世界必然已解锁；其后的锁定世界不可能是下一站
            guard curriculum.isWorldUnlocked(world, stars: stars) else { continue }
            for stage in world.stages {
                let stageUnlocked = curriculum.isUnlocked(stage, stars: stars)
                for lesson in stage.lessons {
                    if !passedCurrent {
                        if stage.id == plan.stageId, isCurrentLesson(lesson, plan) { passedCurrent = true }
                        continue
                    }
                    guard stage.id == plan.stageId || stageUnlocked else { continue }
                    let candidate = stagePlan(stage: stage, lesson: lesson)
                    if !candidate.units.isEmpty { return candidate }
                }
            }
        }
        return nil
    }

    /// 词书课时 → 练习计划：按练习形式组装单元与逐词提示（书架详情页与「下一课」直达共用）。
    /// 文库世界分流到 libraryPlan（句子按序，不打乱）
    func bookPlan(world: WorldData, stage: StageData, lesson: LessonData,
                  drill: VocabDrill) -> SessionPlan {
        world.contentKind == .library
            ? libraryPlan(world: world, stage: stage, lesson: lesson, drill: drill)
            : vocabPlan(world: world, stage: stage, lesson: lesson, drill: drill)
    }

    /// 文库课时 → 练习计划：散文的句子顺序就是阅读顺序，绝不打乱——
    /// 单元直接按序取词表（词表 = 页内句子序列，与 makeUnits 的乱序抽词不同轨）。
    /// 宽松模式（长文打错标红继续）+ 标准打字卡之外的长文卡；游戏形式一律 .plain
    func libraryPlan(world: WorldData, stage: StageData, lesson: LessonData,
                     drill: VocabDrill) -> SessionPlan {
        let curriculum = self.curriculum
        var units: [String] = []
        switch drill {
        case .fullPoem:
            // 整章连打：同章（同 genre）所有页的句子按序拼接，一章一局
            let chapterTitle = stage.genre
            let chapterStages = chapterTitle == nil
                ? [stage]
                : world.stages.filter { $0.genre == chapterTitle }
            for pageStage in chapterStages {
                for lesson in pageStage.lessons {
                    if case .wordSet(let id, let count) = lesson.content {
                        units.append(contentsOf: (curriculum.wordSets[id] ?? []).prefix(count))
                    }
                }
            }
        default:
            // 逐页：当前页的句子按序
            if case .wordSet(let id, let count) = lesson.content {
                units = Array((curriculum.wordSets[id] ?? []).prefix(count))
            }
        }
        let chapterTitle = stage.genre ?? "正文"
        return SessionPlan(
            title: world.name,
            subtitle: "\(chapterTitle) · \(stage.title)",
            units: units,
            goals: curriculum.resolvedGoals(for: stage),
            stageId: stage.id,
            game: .plain,
            mode: .freeTyping,
            profileId: current?.id,
            drill: drill,
            kind: .library,
            lessonId: lesson.id)
    }

    func vocabPlan(world: WorldData, stage: StageData, lesson: LessonData,
                   drill: VocabDrill) -> SessionPlan {
        let curriculum = self.curriculum
        // 回忆型练习（看义/听写/例句/填空）用宽松模式：拼错标红继续，不卡死在严关里
        var mode: ValidationMode = .blockOnError
        var units = curriculum.makeUnits(for: lesson)
        var hints: [String: WordMeta] = [:]
        switch drill {
        case .seeWord, .seeMeaning, .dictation:
            if drill != .seeWord { mode = .freeTyping }
            for word in units {
                hints[word] = curriculum.meta(for: word) ?? WordMeta()
            }
        case .fillBlank:
            // 诗词填空：逐句挖字——目标 = 缺字的拼音段，题面 = 挖空后的汉字句。
            // 挖空位按句首字稳定取位（同一句挖法恒定）；目标串撞句时挪位重取
            mode = .freeTyping
            var used: Set<String> = []
            var blanked: [(target: String, hint: WordMeta)] = []
            for line in units {
                guard let meta = curriculum.meta(for: line), let han = meta.translation,
                      !han.isEmpty else {
                    blanked.append((line, curriculum.meta(for: line) ?? WordMeta()))
                    continue
                }
                let syllables = line.split(separator: " ").map(String.init)
                let chars = Array(han)
                guard syllables.count == chars.count, syllables.count >= 2 else {
                    // 拼音/汉字不对齐或句子过短：退化为整句默写
                    blanked.append((line, meta))
                    continue
                }
                let blankCount = syllables.count <= 3 ? 1 : 2
                let step = max(1, syllables.count / blankCount)
                let base = Int(chars[0].unicodeScalars.first?.value ?? 0) % syllables.count
                var picks: [Int] = []
                var target = ""
                var face = ""
                for attempt in 0..<syllables.count {
                    picks = (0..<blankCount).map {
                        (base + attempt + $0 * step) % syllables.count
                    }
                    target = picks.map { syllables[$0] }.joined(separator: " ")
                    guard !used.contains(target) else { continue }
                    break
                }
                used.insert(target)
                face = chars.enumerated().map { picks.contains($0.offset) ? "＿" : String($0.element) }
                    .joined()
                blanked.append((target, WordMeta(translation: face, phonetic: meta.phonetic)))
            }
            units = blanked.map(\.target)
            hints = Dictionary(blanked.map { ($0.target, $0.hint) },
                               uniquingKeysWith: { a, _ in a })
        case .fullPoem:
            // 整篇连打：全诗按序（不乱序）跟练，通关即「成诗时刻」
            if case .wordSet(let id, let count) = lesson.content {
                let lines = (curriculum.wordSets[id] ?? []).filter { !$0.isEmpty }
                if !lines.isEmpty { units = Array(lines.prefix(count)) }
            }
            for line in units {
                hints[line] = curriculum.meta(for: line) ?? WordMeta()
            }
        case .sentence:
            mode = .freeTyping
            // 例句单元：优先「我的句子」——L1 AI 缓存（上一课预热的结果）→
            // L0 兴趣模板 → 通用真题例句，三级回落；个人句以 isPersonal 标记，
            // UI 用 aiViolet 标出「这是为你的孩子写的句子」
            var words: [String] = []
            if case .wordSet(let id, _) = lesson.content {
                words = curriculum.wordSets[id] ?? []
            }
            let interest = current?.interests
            var sentenceUnits: [(String, WordMeta)] = []
            for word in words {
                if let ai = AISentenceProvider.shared.cachedSentence(for: word) {
                    sentenceUnits.append((ai, WordMeta(translation: curriculum.meta(for: word)?.translation,
                                                       isPersonal: true)))
                    continue
                }
                if let personal = PersonalSentenceEngine.sentence(
                    for: word, interest: interest,
                    meaning: curriculum.meta(for: word)?.translation) {
                    sentenceUnits.append((personal.en, WordMeta(translation: personal.zh,
                                                                isPersonal: true)))
                    continue
                }
                if let m = curriculum.meta(for: word), let s = m.sentence {
                    sentenceUnits.append((s, WordMeta(translation: m.sentenceCn ?? m.translation)))
                }
            }
            units = sentenceUnits.map(\.0)
            hints = Dictionary(sentenceUnits, uniquingKeysWith: { a, _ in a })
            // L1 渐进增强：后台预热本课生词的 AI 个人句（下一课生效，零阻塞）
            AISentenceProvider.shared.prewarm(words: words, interest: interest)
        }
        return SessionPlan(
            title: "\(world.name) · \(stage.title)",
            subtitle: "\(lesson.title) · \(drill.title(for: world.contentKind))",
            units: units,
            goals: curriculum.resolvedGoals(for: stage),
            stageId: stage.id,
            game: vocabGame(lesson: lesson, drill: drill),
            mode: mode,
            profileId: current?.id,
            drill: drill,
            kind: world.contentKind,
            lessonId: lesson.id,
            unitHints: hints.isEmpty ? nil : hints)
    }

    /// 词书「下一课」：同一练习形式下本书后续章节的第一个可练课时；全书尽头 nil。
    /// 付费边界：试读书推到试读末章为止——「下一课」绝不把用户带进锁定区
    func nextVocabPlan(after plan: SessionPlan) -> SessionPlan? {
        guard let stageId = plan.stageId,
              let world = curriculum.vocabWorlds.first(where: { w in
                  w.stages.contains { $0.id == stageId }
              })
        else { return nil }
        let entitlements = bookStore.entitlements
        var passedCurrent = false
        for stage in world.stages {
            guard BookCatalog.shared.isStageAccessible(stage, worldId: world.id,
                                                       owned: entitlements) else { continue }
            for lesson in stage.lessons {
                if !passedCurrent {
                    if stage.id == stageId, isCurrentLesson(lesson, plan) { passedCurrent = true }
                    continue
                }
                guard vocabLessonReady(lesson, drill: plan.drill) else { continue }
                let candidate = bookPlan(world: world, stage: stage, lesson: lesson, drill: plan.drill)
                if !candidate.units.isEmpty { return candidate }
            }
        }
        return nil
    }

    /// 课时在当前练习形式下是否可练：例句模式要求词表至少一个词带例句，
    /// 否则会组出 0 单元死局
    func vocabLessonReady(_ lesson: LessonData, drill: VocabDrill) -> Bool {
        if drill == .sentence && !lessonHasSentences(lesson) { return false }
        return lessonHasContent(lesson)
    }

    /// 看义打词/听写/例句必须用打字卡（游戏场景会亮出目标词，等于泄题）
    func vocabGame(lesson: LessonData, drill: VocabDrill) -> GameKind {
        drill.hidesTarget || drill == .sentence ? .plain : GameKind(id: lesson.game)
    }

    private func lessonHasSentences(_ lesson: LessonData) -> Bool {
        guard case .wordSet(let id, _) = lesson.content else { return false }
        return (curriculum.wordSets[id] ?? []).contains {
            curriculum.meta(for: $0)?.sentence != nil
        }
    }

    private func lessonHasContent(_ lesson: LessonData) -> Bool {
        switch lesson.content {
        case .wordSet(let id, _): return !(curriculum.wordSets[id] ?? []).isEmpty
        case .characters(let chars, _): return !chars.isEmpty
        case .pairs: return !CurriculumStore.baseKeys.isEmpty
        case .keyIntro(let chars, _): return !chars.isEmpty
        }
    }

    /// 定位「刚打完的课时」：优先课时 id，未带 id 的旧入口兜底按课时标题
    private func isCurrentLesson(_ lesson: LessonData, _ plan: SessionPlan) -> Bool {
        if let id = plan.lessonId { return lesson.id == id }
        return lesson.title == plan.subtitle
    }
}

/// 词书练习形式——全部是显示层行为（提示内容/目标词是否隐藏），TypingEngine 零感知。
/// 分馆学法集见 `modes(for:)`：词汇馆四式、诗词馆四式（跟练/默写/填空/整篇）。
enum VocabDrill: String, Hashable, CaseIterable, Identifiable {
    case seeWord = "看词打字"      // 看英文拼写 + 释义/音标辅助（诗词馆=跟练）
    case seeMeaning = "看义打词"   // 看中文释义 + 音标，拼出英文（主动回忆；诗词馆=默写）
    case dictation = "听写"        // TTS 读词，听音拼写（词汇馆专属）
    case sentence = "例句"         // 打单词的真题例句（上下文练习；词汇馆专属）
    case fillBlank = "填空"        // 诗句挖字补写：只打缺字的拼音（诗词馆专属）
    case fullPoem = "整篇"         // 全诗按序连打，通关即「成诗时刻」（诗词馆专属）
    var id: String { rawValue }

    /// 未拼出的字符渲染为占位下划线（不泄露目标词）
    var hidesTarget: Bool { self == .seeMeaning || self == .dictation || self == .fillBlank }
    /// 打字卡下一键蓝色提示关掉（防止照着键盘提示"抄"词，失去回忆价值）
    var hidesKeyHint: Bool { hidesTarget }

    /// 分馆学法集（书房重设计）：kind 决定可选的练习形式——
    /// 各馆只出现自己的学法，「给一首诗选听写」的错乱从可选集这层就不可能出现。
    /// 文库馆两式：逐页（一页一局）与整章（同章各页句子按序连打）。
    static func modes(for kind: ContentKind) -> [VocabDrill] {
        switch kind {
        case .poem: return [.seeWord, .seeMeaning, .fillBlank, .fullPoem]
        case .vocab: return [.seeWord, .seeMeaning, .dictation, .sentence]
        case .library: return [.seeWord, .fullPoem]
        case .chinese: return [.seeWord, .seeMeaning]
        }
    }

    /// 分馆术语：同一引擎行为，各馆说各的话（诗词馆：跟练/默写/填空/整篇）
    func title(for kind: ContentKind) -> String {
        guard kind == .poem || kind == .library else { return rawValue }
        switch kind {
        case .poem:
            switch self {
            case .seeWord: return "跟练"
            case .seeMeaning: return "默写"
            case .fillBlank: return "填空"
            case .fullPoem: return "整篇"
            default: return rawValue
            }
        case .library:
            switch self {
            case .seeWord: return "逐页"
            case .fullPoem: return "整章"
            default: return rawValue
            }
        default: return rawValue
        }
    }

    /// 学法一句话说明（书详情页练法行的随选解释，选中即换——
    /// 「看词打字/看义打词」对新用户是黑话，名字旁边永远有一句人话）。
    /// 回忆型学法（hidesTarget）带「宽松模式」标记，与原练法提示同文案
    func blurb(for kind: ContentKind) -> String {
        switch (kind, self) {
        case (.vocab, .seeWord), (.chinese, .seeWord):
            return "看词照打，熟悉拼写与键位"
        case (.vocab, .seeMeaning), (.chinese, .seeMeaning):
            return "看释义拼出词 · 宽松模式"
        case (.vocab, .dictation):
            return "听音拼写 · 宽松模式"
        case (.vocab, .sentence):
            return "整句跟打，在语境里记词"
        case (.poem, .seeWord):
            return "看着诗句跟打，熟悉字词与节奏"
        case (.poem, .seeMeaning):
            return "凭记忆默写全诗 · 宽松模式"
        case (.poem, .fillBlank):
            return "补写缺字 · 宽松模式"
        case (.poem, .fullPoem):
            return "全诗按序连打，通关即「成诗时刻」"
        case (.library, .seeWord):
            return "一页一局，句子按阅读顺序连打"
        case (.library, .fullPoem):
            return "同章各页句子按序连打，一章一局"
        default:
            return rawValue
        }
    }
}

/// 练习字号档（练习设置菜单；作用于打字卡与预览行）
enum PracticeFontScale: String, CaseIterable, Hashable {
    case small, normal, large

    var displayName: String {
        switch self {
        case .small: return "小"
        case .normal: return "标准"
        case .large: return "大"
        }
    }

    var multiplier: CGFloat {
        switch self {
        case .small: return 0.85
        case .normal: return 1.0
        case .large: return 1.18
        }
    }
}
