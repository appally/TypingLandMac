import Foundation
import TypeStarCore

// MARK: - 生词本：词书练习中打错的词 + FSRS 间隔复习调度
// 成员资格沿用「近 50 局加权错分」窗口；复习时机由 FSRS-6 调度（TypeStarCore.FSRSScheduler，
// 算法移植自 open-spaced-repetition/py-fsrs，MIT）：
//   * 有记忆状态的词：到期（due ≤ now）才进队列，按可提取性升序——最濒危的先复习；
//     当天打错的词例外，立即入队（当次会话内已过，FSRS-6 同日公式兜住连练增益）；
//   * 尚无记忆状态的老生词：沿用加权错分排序（渐进迁移——复习一次即入 FSRS 轨道）；
//   * 打对过的词不进生词本，但同样有 FSRS 状态：到期后自然进入复习队列（主动回忆）。
// 计算与复习计划集中在这里，背单词 Tab（复习入口）与报告页（只读明细）共用。

enum VocabNotebook {

    struct Entry: Identifiable {
        let word: String
        let score: Double
        var id: String { word }
    }

    /// 生词本词条：累计加权错误分（每 20 局权重减半），分数低于 0.5 视为已掌握。
    /// 报告页明细与星光记忆强度仍用它（描述"最近错在哪"）；复习时机看 reviewQueue。
    static func mistakes(profile: PlayerProfile) -> [Entry] {
        var scores: [String: Double] = [:]
        for (index, record) in profile.sessionHistory.prefix(50).enumerated() {
            guard !record.wordMistakes.isEmpty else { continue }
            let weight = pow(0.5, Double(index) / 20.0)
            for (word, count) in record.wordMistakes {
                scores[word, default: 0] += Double(count) * weight
            }
        }
        return scores
            .map { Entry(word: $0.key, score: $0.value) }
            .filter { $0.score >= 0.5 }
            .sorted { $0.score > $1.score }
    }

    /// FSRS 待复习队列（复习计划的数据源）：
    /// ① 有记忆状态且到期的词，按可提取性升序（score = 当前可提取性，越小越濒危）；
    /// ② 其余生词（含当天打错尚未到期的），按加权错分（score = 错分）。
    static func reviewQueue(profile: PlayerProfile) -> [Entry] {
        let now = Date()
        let scheduler = FSRSScheduler()

        var queue: [Entry] = []
        var queued = Set<String>()
        for (word, state) in profile.vocabFSRS where state.isDue(now: now) {
            let retrievability = scheduler.retrievability(of: state, at: now) ?? 0
            queue.append(Entry(word: word, score: retrievability))
            queued.insert(word)
        }
        // FSRS 段内：可提取性升序 = 最先忘的先复习
        queue.sort { $0.score < $1.score }

        // 老生词兜底（含当天刚错、还没到期的）：沿用加权错分
        for entry in mistakes(profile: profile) where !queued.contains(entry.word) {
            queue.append(entry)
        }
        return queue
    }

    /// 待复习词数（Tab 角标用）
    static func reviewCount(profile: PlayerProfile) -> Int {
        reviewQueue(profile: profile).count
    }

    /// 生词复习计划：FSRS 到期词优先（最濒危在前），老生词按错分补位，
    /// 看义打词宽松模式（不计星级，只累计统计）
    static func reviewPlan(profile: PlayerProfile,
                           curriculum: CurriculumStore,
                           limit: Int = 15) -> SessionPlan? {
        let words = reviewQueue(profile: profile).prefix(limit).map(\.word)
        guard !words.isEmpty else { return nil }
        var hints: [String: WordMeta] = [:]
        for word in words {
            hints[word] = curriculum.meta(for: word) ?? WordMeta()
        }
        return SessionPlan(title: "生词本复习",
                           subtitle: "FSRS 记忆调度 · 看义打词",
                           units: words.shuffled(),
                           goals: StageGoals(),
                           stageId: nil,
                           game: .plain,
                           mode: .freeTyping,
                           profileId: profile.id,
                           drill: .seeMeaning,
                           unitHints: hints)
    }

    // MARK: 一局结果 → FSRS 评分

    /// 打字结果映射 FSRS 四档（宽松口径：词书打字是"带提示的拼写"，比翻卡片容易）：
    /// 全对 → good；错 1 键 → hard；错 2 键及以上 → again。easy 留给未来的免提示模式。
    static func ratings(units: [String], wordMistakes: [String: Int]) -> [String: FSRSRating] {
        var result: [String: FSRSRating] = [:]
        for unit in units where !unit.isEmpty {
            switch wordMistakes[unit] ?? 0 {
            case 0: result[unit] = .good
            case 1: result[unit] = .hard
            default: result[unit] = .again
            }
        }
        return result
    }
}
