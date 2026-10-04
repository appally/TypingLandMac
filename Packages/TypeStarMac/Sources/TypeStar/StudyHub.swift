import SwiftUI
import TypeStarCore

// MARK: - 今日书房（书房首屏 Dashboard，书房重设计 P1）
// 一屏一任务的多内容版本：打开书房先回答「今天做什么」——
//   ① 复习到期词（FSRS，vocabNotebookCard 承接）② 继续上次（任意内容类型的书）
//   ③ 每日一诗（日期确定性选诗，零后台零状态的轻钩子）+ 一览条。
// 数据全部来自现有管线（sessionHistory / stageStars / 生词本），无新增存储。

extension AppModel {

    /// 本周打字量（近 7 天正确键数，一览条用）
    func studyWeeklyKeystrokes() -> Int {
        guard let profile = current else { return 0 }
        let weekAgo = Date().addingTimeInterval(-7 * 86400)
        return profile.sessionHistory
            .filter { $0.date >= weekAgo }
            .reduce(0) { $0 + $1.correct }
    }

    /// 已背诗数：诗词馆所有拿过星（≥1 星）的章节
    func studyPoemsDone() -> Int {
        guard let profile = current else { return 0 }
        let stars = profile.stageStars
        return curriculum.vocabWorlds
            .filter { $0.contentKind == .poem }
            .reduce(0) { $0 + $1.stages.filter { (stars[$0.id] ?? 0) >= 1 }.count }
    }

    /// 分馆学法偏好（与 BookDetailView 同源：按馆读取，越界回落本馆第一式）
    func storedDrill(for kind: ContentKind) -> VocabDrill {
        let key: String
        switch kind {
        case .poem: key = AppPreferences.poemDrill
        case .library: key = AppPreferences.libraryDrill
        default: key = AppPreferences.vocabDrill
        }
        let stored = VocabDrill(rawValue: AppPreferences.string(forKey: key) ?? "")
        let modes = VocabDrill.modes(for: kind)
        return stored.flatMap { modes.contains($0) ? $0 : nil } ?? (modes.first ?? .seeWord)
    }

    /// 继续学习：最近一次书房练习（任意内容类型）所在的书，
    /// 从该书当前进度点组一局——书房版的「接着上次打」
    func continueVocabPlan() -> SessionPlan? {
        guard let profile = current,
              let record = profile.sessionHistory.first(where: {
                  ($0.mode == .vocab || $0.mode == .library) && $0.stageId != nil
              }),
              let stageId = record.stageId,
              let world = curriculum.vocabWorlds.first(where: { w in
                  w.stages.contains { $0.id == stageId }
              })
        else { return nil }
        return continuePlan(in: world)
    }

    /// 书内进度点：第一个没拿星的章节的第一节可练课时；全书打完则从头再刷。
    /// 付费边界：跳过锁定章节（试读书读完后「继续学习」自然消失，
    /// 书架上的解锁入口接管）
    private func continuePlan(in world: WorldData) -> SessionPlan? {
        let stars = current?.stageStars ?? [:]
        let drill = storedDrill(for: world.contentKind)
        let entitlements = bookStore.entitlements
        let remaining = world.stages.drop { (stars[$0.id] ?? 0) != 0 }
        let order = remaining.isEmpty ? Array(world.stages) : Array(remaining)
        for stage in order {
            guard BookCatalog.shared.isStageAccessible(stage, worldId: world.id,
                                                        owned: entitlements) else { continue }
            if let lesson = stage.lessons.first(where: { vocabLessonReady($0, drill: drill) }) {
                return bookPlan(world: world, stage: stage, lesson: lesson, drill: drill)
            }
        }
        return nil
    }

    /// 新读者起步计划：第一本词汇书的第一个可练课时（文库/诗词不算——
    /// 起步卡必须是「学打字/背单词」的第一站，整本书是进阶玩法）
    func starterVocabPlan() -> SessionPlan? {
        guard let world = curriculum.vocabWorlds.first(where: { $0.contentKind == .vocab })
        else { return nil }
        return continuePlan(in: world)
    }

    /// 每日一诗：按日期确定性选诗（每天翻一首，无需后台/状态）。
    /// 诗词已拆成按体裁/学段的小书群——翻页范围是全部诗集的并集
    /// （课程序 = 小书群陈列序），不会永远停在第一本；返回诗所在的小书
    /// （馆色）、章节、首句（词表首单元的释义位 = 汉字句）与开打计划（跟练）。
    func dailyPoem() -> (world: WorldData, stage: StageData, firstLine: String?,
                         plan: SessionPlan)? {
        let poemStages = curriculum.vocabWorlds
            .filter { $0.contentKind == .poem }
            .flatMap { world in world.stages.map { (world: world, stage: $0) } }
        guard !poemStages.isEmpty else { return nil }
        // 当日索引：Unix 天数（每天稳定 +1，确定性翻页，避开日历 API 差异）
        let epochDay = Int(Date().timeIntervalSince1970) / 86400
        let picked = poemStages[epochDay % poemStages.count]
        let world = picked.world
        let stage = picked.stage
        // 首句：第一课词表的第一个单元（无声调拼音）取释义位（汉字原句）
        let firstLine: String? = stage.lessons.first.flatMap { lesson -> String? in
            guard case .wordSet(let id, _) = lesson.content,
                  let first = curriculum.wordSets[id]?.first else { return nil }
            return curriculum.meta(for: first)?.translation
        }
        guard let lesson = stage.lessons.first(where: { vocabLessonReady($0, drill: .seeWord) })
        else { return nil }
        return (world, stage, firstLine, bookPlan(world: world, stage: stage,
                                                   lesson: lesson, drill: .seeWord))
    }
}

// MARK: - 今日书房卡片组（BookshelfView 首屏装配）

/// 今日任务卡（统一卡型）：复习 / 继续学习 / 从第一课开始 / 每日一诗共用同一副骨架——
/// 标签行（图标 + 任务名）+ 主标题 + 副行（左说明，右时长）。整卡可点，悬停描边染色。
/// 卡片之间只允许内容不同，不允许形态不同：扫读时差异信息才能跳出来。
struct TodayTaskCard: View {
    let icon: String
    /// 任务色：复习 = 红、继续 = 书色、起步 = 叶绿、每日一诗 = 诗集馆色
    let tint: Color
    let label: String
    let title: String
    let sub: String
    let meta: String
    var helpText: String = ""
    let onStart: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: onStart) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(tint)
                    Text(label)
                        .font(.system(size: DS.FontSize.footnote, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Duo.dim)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(hovered ? tint : Duo.lockedIcon.opacity(0.6))
                }
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Duo.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(sub)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Duo.dim)
                        .lineLimit(1)
                    Spacer()
                    Text(meta)
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(tint.darkened(0.12))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(DS.surface))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(hovered ? tint.opacity(0.55) : DS.line, lineWidth: 1.5))
            .scaleEffect(hovered ? 1.015 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: hovered)
        }
        .buttonStyle(.plain)
        .cursor(.pointingHand)
        .onHover { hovered = $0 }
        .help(helpText)
    }
}

/// 今日日期文案：「9月27日 周日」（书房页头与每日一诗共用）
func studyTodayText() -> String {
    let comps = Calendar.current.dateComponents([.month, .day, .weekday], from: Date())
    let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
    let week = comps.weekday.flatMap { weekdays.indices.contains($0 - 1) ? weekdays[$0 - 1] : nil } ?? ""
    return "\(comps.month ?? 0)月\(comps.day ?? 0)日 周\(week)"
}
