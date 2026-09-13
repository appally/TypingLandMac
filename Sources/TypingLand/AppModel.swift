import SwiftUI
import TypingLandCore

/// 全局应用状态：课程库 + 多玩家档案 + 结算入账
@Observable
final class AppModel {

    let curriculum: CurriculumStore
    /// 课程加载失败原因（nil = 正常）；空课程兜底，由根视图提示
    private(set) var curriculumLoadError: (any Error)?

    private var store: ProgressStore
    private(set) var profiles: [PlayerProfile]
    private(set) var activeId: UUID?

    /// 当前键盘布局（运行时可切换）
    var keyboardLayout: KeyboardLayout {
        let name = UserDefaults.standard.string(forKey: "TypingLand.keyboardLayout") ?? "KeyboardUS"
        return (try? KeyboardLayout.load(named: name))
            ?? (try? KeyboardLayout.load(named: "KeyboardUS"))
            ?? KeyboardLayout(name: "Empty", rows: [])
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

    func addProfile(name: String) {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.addProfile(name: name.trimmingCharacters(in: .whitespaces))
        if activeId == nil { store.activeId = store.profiles.last?.id }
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
    func record(_ result: SessionResult, stageId: Int,
                diagnostics: SessionDiagnostics? = nil) -> SessionOutcome? {
        guard var profile = current else { return nil }
        let outcome = profile.apply(result, stageId: stageId, mode: .stage, curriculum: curriculum)
        if let diagnostics {
            profile.enrichLastRecord(diagnostics)
        }
        store.update(profile)
        sync()
        persist()
        return outcome
    }

    /// 自由练习：只累计统计与徽章 + 指键诊断
    func recordFree(_ result: SessionResult,
                    diagnostics: SessionDiagnostics? = nil) -> SessionOutcome? {
        guard var profile = current else { return nil }
        let outcome = profile.apply(result, stageId: nil, mode: .freePractice, curriculum: curriculum)
        if let diagnostics {
            profile.enrichLastRecord(diagnostics)
        }
        store.update(profile)
        sync()
        persist()
        return outcome
    }

    // MARK: 数据导出/导入

    func exportData() throws -> Data {
        try store.exportData()
    }

    func importData(from data: Data, merge: Bool) throws {
        try store.importData(from: data, merge: merge)
        sync()
    }

    // MARK: 课程辅助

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

    private func persist() {
        try? store.save()
    }
}

/// 一次练习的完整上下文（课程关卡或自由练习）
struct SessionPlan: Hashable {
    let title: String
    let subtitle: String
    let units: [String]
    let goals: StageGoals
    let stageId: Int?          // nil = 自由练习
    let game: GameKind         // 练习形式（标准 / 小游戏）
    var mode: ValidationMode = .blockOnError   // 严格 / 宽松
}
