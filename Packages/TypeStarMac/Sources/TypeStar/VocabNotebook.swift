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

    /// 复习卡词条：在队列口径上附带 FSRS 元数据（供 hero 卡星光/天后角标）
    struct ReviewWord: Identifiable {
        let word: String
        /// FSRS 可提取性（0-1，越小越濒危）；nil = 尚无调度数据的老生词
        let retrievability: Double?
        /// 下次到期时间；nil = 老生词
        let due: Date?
        var id: String { word }
    }

    /// 记忆三段统计（hero 卡）：已学 = 有调度状态 ∪ 生词；待复习 = 复习队列；
    /// 记忆中 = 已学 − 待复习（口径自洽）
    struct MemoryStats {
        let learned: Int
        let inMemory: Int
        let due: Int
    }

    /// 复习队列的带元数据版本（与 reviewQueue 同序同口径）
    static func reviewWords(profile: PlayerProfile) -> [ReviewWord] {
        let now = Date()
        let scheduler = FSRSScheduler()
        var words: [ReviewWord] = []
        var queued = Set<String>()
        for (word, state) in profile.vocabFSRS where state.isDue(now: now) {
            words.append(ReviewWord(
                word: word,
                retrievability: scheduler.retrievability(of: state, at: now),
                due: state.due))
            queued.insert(word)
        }
        words.sort { ($0.retrievability ?? 0) < ($1.retrievability ?? 0) }
        for entry in mistakes(profile: profile) where !queued.contains(entry.word) {
            words.append(ReviewWord(word: entry.word, retrievability: nil, due: nil))
        }
        return words
    }

    /// 记忆三段统计
    static func memoryStats(profile: PlayerProfile) -> MemoryStats {
        let legacy = mistakes(profile: profile).map(\.word)
        let learned = Set(profile.vocabFSRS.keys).union(legacy).count
        let due = reviewQueue(profile: profile).count
        return MemoryStats(learned: learned, inMemory: learned - due, due: due)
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
        reviewWords(profile: profile).map { Entry(word: $0.word, score: $0.retrievability ?? 0) }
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
        // 诊断钩子：TYPESTAR_DIAG_REVIEW_WORD=<word> 把指定词钉在队首且不打乱。
        // 首词决定复习卡上的近义行（SynonymIndex/NLEmbedding 邻居随词而异，
        // friend 会拿到 daughter 这类坏邻居），无头截图机位必须可复现
        #if DEBUG
        if let pin = ProcessInfo.processInfo.environment["TYPESTAR_DIAG_REVIEW_WORD"],
           words.contains(pin) {
            return SessionPlan(title: "生词本复习",
                               subtitle: "看意思，打单词 · 复习时间已排好",
                               units: [pin] + words.filter { $0 != pin },
                               goals: StageGoals(),
                               stageId: nil,
                               game: .plain,
                               mode: .freeTyping,
                               profileId: profile.id,
                               drill: .seeMeaning,
                               unitHints: hints)
        }
        #endif
        return SessionPlan(title: "生词本复习",
                           subtitle: "看意思，打单词 · 复习时间已排好",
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
