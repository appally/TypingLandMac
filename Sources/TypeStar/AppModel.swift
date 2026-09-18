import SwiftUI
import TypingLandCore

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
        let loaded = ProgressStore()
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
    /// 逐单元学习提示（键 = 打字单元：单词或例句）。nil = 无词书提示
    var unitHints: [String: WordMeta]? = nil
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
