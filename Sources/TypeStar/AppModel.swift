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
    /// 最近一次存档写入失败原因（nil = 正常）；根视图显示横幅
    private(set) var saveError: String?
    /// 启动时发现档案存档损坏的提示（nil = 正常）；原件已自动备份。
    /// 用户点关闭后置 nil，不再打扰。
    var archiveCorruptNotice: String?

    func clearSaveError() {
        saveError = nil
    }

    /// Tab 导航回退通知：重复点击当前活跃 Tab 时重置该 Tab 的 NavigationStack 回到根视图
    private(set) var tabResetTick: [String: Int] = [:]

    func popToRoot(tab: String) {
        tabResetTick[tab, default: 0] += 1
    }

    /// 布局解码缓存：keyboardLayout 在渲染路径（报告页指法换算）与练习进场时访问，
    /// UserDefaults 读取 + Bundle 查找 + JSON 解码不能每次都来。同名资源内容不变，可放心缓存。
    private static let layoutLock = NSLock()
    private static var layoutCache: [String: KeyboardLayout] = [:]

    /// 当前键盘布局（运行时可切换）
    var keyboardLayout: KeyboardLayout {
        let name = UserDefaults.standard.string(forKey: "TypingLand.keyboardLayout") ?? "KeyboardUS"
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
        // 诊断隔离：TYPINGLAND_STORE=<目录> 把存档指到临时目录（测试/自动打分
        // 专用），配合 TYPINGLAND_DIAG_AUTOPLAY 跑整局也不会污染真实进度
        let diagStoreDir = ProcessInfo.processInfo.environment["TYPINGLAND_STORE"]
            .map(URL.init(fileURLWithPath:))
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

    func addProfile(name: String, learningGoal: LearningGoal = .typing) {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.addProfile(name: name.trimmingCharacters(in: .whitespaces),
                         learningGoal: learningGoal)
        if activeId == nil { store.activeId = store.profiles.last?.id }
        sync()
        persist()
    }

    /// 修改当前档案的学习目标（设置页 / 档案创建后的调整入口）
    func setLearningGoal(_ goal: LearningGoal) {
        guard var profile = current else { return }
        profile.learningGoal = goal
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

    /// 记账目标档案：优先快照 id（练习开始者），无快照回退当前档案
    private func targetProfile(_ profileId: UUID?) -> PlayerProfile? {
        if let profileId {
            return profiles.first { $0.id == profileId }
        }
        return current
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
    /// 刚打完/正在打的课时 id：结算层「下一课」直达用它定位课程位置
    var lessonId: String? = nil
    /// 逐单元学习提示（键 = 打字单元：单词或例句）。nil = 无词书提示
    var unitHints: [String: WordMeta]? = nil
}

// MARK: - 练习计划组装与「下一站」推进
// 详情页只负责挑课时；计划组装统一收口到 AppModel，结算层的直达按钮
// 才能组出与手动开始完全一致的计划（模式/游戏形式/逐词提示不跑偏）。

extension AppModel {
    /// 主线关卡课时 → 练习计划（关卡详情页与「下一关」直达共用）
    func stagePlan(stage: StageData, lesson: LessonData) -> SessionPlan {
        // 句子课时用宽松模式：长文本打错标红继续，贴近真实打字
        var mode: ValidationMode = .blockOnError
        if case .wordSet(let id, _) = lesson.content, id == "sentences" {
            mode = .freeTyping
        }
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

    /// 词书课时 → 练习计划：按练习形式组装单元与逐词提示（书架详情页与「下一课」直达共用）
    func vocabPlan(world: WorldData, stage: StageData, lesson: LessonData,
                   drill: VocabDrill) -> SessionPlan {
        let curriculum = self.curriculum
        // 回忆型练习（看义/听写/例句）用宽松模式：拼错标红继续，不卡死在严关里
        var mode: ValidationMode = .blockOnError
        var units = curriculum.makeUnits(for: lesson)
        var hints: [String: WordMeta] = [:]
        switch drill {
        case .seeWord, .seeMeaning, .dictation:
            if drill != .seeWord { mode = .freeTyping }
            for word in units {
                hints[word] = curriculum.meta(for: word) ?? WordMeta()
            }
        case .sentence:
            mode = .freeTyping
            // 例句单元：本课时词表的例句（词书原始顺序），提示为句子翻译
            var words: [String] = []
            if case .wordSet(let id, _) = lesson.content {
                words = curriculum.wordSets[id] ?? []
            }
            var sentenceUnits: [(String, WordMeta)] = []
            for word in words {
                if let m = curriculum.meta(for: word), let s = m.sentence {
                    sentenceUnits.append((s, WordMeta(translation: m.sentenceCn ?? m.translation)))
                }
            }
            units = sentenceUnits.map(\.0)
            hints = Dictionary(sentenceUnits, uniquingKeysWith: { a, _ in a })
        }
        return SessionPlan(
            title: "\(world.name) · \(stage.title)",
            subtitle: "\(lesson.title) · \(drill.rawValue)",
            units: units,
            goals: curriculum.resolvedGoals(for: stage),
            stageId: stage.id,
            game: vocabGame(lesson: lesson, drill: drill),
            mode: mode,
            profileId: current?.id,
            drill: drill,
            lessonId: lesson.id,
            unitHints: hints.isEmpty ? nil : hints)
    }

    /// 词书「下一课」：同一练习形式下本书后续章节的第一个可练课时；全书尽头 nil
    func nextVocabPlan(after plan: SessionPlan) -> SessionPlan? {
        guard let stageId = plan.stageId,
              let world = curriculum.vocabWorlds.first(where: { w in
                  w.stages.contains { $0.id == stageId }
              })
        else { return nil }
        var passedCurrent = false
        for stage in world.stages {
            for lesson in stage.lessons {
                if !passedCurrent {
                    if stage.id == stageId, isCurrentLesson(lesson, plan) { passedCurrent = true }
                    continue
                }
                guard vocabLessonReady(lesson, drill: plan.drill) else { continue }
                let candidate = vocabPlan(world: world, stage: stage, lesson: lesson, drill: plan.drill)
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
        }
    }

    /// 定位「刚打完的课时」：优先课时 id，未带 id 的旧入口兜底按课时标题
    private func isCurrentLesson(_ lesson: LessonData, _ plan: SessionPlan) -> Bool {
        if let id = plan.lessonId { return lesson.id == id }
        return lesson.title == plan.subtitle
    }
}

/// 词书练习形式——全部是显示层行为（提示内容/目标词是否隐藏），TypingEngine 零感知
enum VocabDrill: String, Hashable, CaseIterable, Identifiable {
    case seeWord = "看词打字"      // 看英文拼写 + 释义/音标辅助
    case seeMeaning = "看义打词"   // 看中文释义 + 音标，拼出英文（主动回忆）
    case dictation = "听写"        // TTS 读词，听音拼写
    case sentence = "例句"         // 打单词的真题例句（上下文练习）
    var id: String { rawValue }

    /// 未拼出的字符渲染为占位下划线（不泄露目标词）
    var hidesTarget: Bool { self == .seeMeaning || self == .dictation }
    /// 打字卡下一键蓝色提示关掉（防止照着键盘提示"抄"词，失去回忆价值）
    var hidesKeyHint: Bool { hidesTarget }
}
