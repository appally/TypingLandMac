import Foundation
import TypingLandCore

// MARK: - 生词本：词书练习中打错的词（近 50 局加权，越近越重，改正后自然淡出）
// 计算与复习计划集中在这里，背单词 Tab（复习入口）与报告页（只读明细）共用。

enum VocabNotebook {

    struct Entry: Identifiable {
        let word: String
        let score: Double
        var id: String { word }
    }

    /// 生词本词条：累计加权错误分（每 20 局权重减半），分数低于 0.5 视为已掌握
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

    /// 待复习词数（Tab 角标用）
    static func reviewCount(profile: PlayerProfile) -> Int {
        mistakes(profile: profile).count
    }

    /// 生词复习计划：错分最高的词，看义打词宽松模式（不计星级，只累计统计）
    static func reviewPlan(profile: PlayerProfile,
                           curriculum: CurriculumStore,
                           limit: Int = 15) -> SessionPlan? {
        let words = mistakes(profile: profile).prefix(limit).map(\.word)
        guard !words.isEmpty else { return nil }
        var hints: [String: WordMeta] = [:]
        for word in words {
            hints[word] = curriculum.meta(for: word) ?? WordMeta()
        }
        return SessionPlan(title: "生词本复习",
                           subtitle: "薄弱词 · 看义打词",
                           units: words.shuffled(),
                           goals: StageGoals(),
                           stageId: nil,
                           game: .plain,
                           mode: .freeTyping,
                           profileId: profile.id,
                           drill: .seeMeaning,
                           unitHints: hints)
    }
}
