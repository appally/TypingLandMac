import SwiftUI
import TypingLandCore

/// 全局应用状态：课程库 + 多玩家档案 + 结算入账
@Observable
final class AppModel {

    let curriculum: CurriculumStore

    private var store: ProgressStore
    private(set) var profiles: [PlayerProfile]
    private(set) var activeId: UUID?

    init() {
        // 课程是内置资源，加载失败属于构建问题，直接崩溃暴露
        let loaded = ProgressStore()
        curriculum = try! CurriculumStore()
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

    /// 课程关卡练习：记录星级 + 统计 + 徽章
    func record(_ result: SessionResult, stageId: Int) -> SessionOutcome? {
        guard var profile = current else { return nil }
        let outcome = profile.apply(result, stageId: stageId, curriculum: curriculum)
        store.update(profile)
        sync()
        persist()
        return outcome
    }

    /// 自由练习：只累计统计与徽章
    func recordFree(_ result: SessionResult) -> SessionOutcome? {
        guard var profile = current else { return nil }
        let outcome = profile.apply(result, stageId: nil, curriculum: curriculum)
        store.update(profile)
        sync()
        persist()
        return outcome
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
}
