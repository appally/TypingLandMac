import NaturalLanguage

// MARK: - 近义提示索引
// 用系统自带的 NLEmbedding 英文词向量（离线、零依赖、300 维）给看义打词/听写
// 提供语义近邻提示：「看到中文想英文」时给 2-3 个近义 scaffold。
// 距离标定（实测）：同义 0.89-0.92、同根变形 ~0.93（噪声）、无关 ≥1.27。
// 首次访问系统向量索引约 60ms，之后每次查询亚毫秒；结果进程级缓存。

@MainActor
final class SynonymIndex {
    static let shared = SynonymIndex()

    private let embedding: NLEmbedding?
    private var cache: [String: [String]] = [:]

    private init() {
        embedding = NLEmbedding.wordEmbedding(for: .english)
    }

    /// 单词的近义提示词（已过滤同根变形；系统无词向量或无近邻时返回空）
    func synonyms(for word: String, limit: Int = 3) -> [String] {
        // 只对单词生效：诗词包的打字单元是多音节拼音串，例句更不是词
        guard let embedding, !word.isEmpty, !word.contains(" ") else { return [] }
        if let hit = cache[word] { return hit }
        let lower = word.lowercased()
        let picked = embedding.neighbors(for: lower, maximumCount: 12)
            .filter { $0.1 <= 0.92 }
            .filter { !isSameWordFamily($0.0, lower) }
            .prefix(limit)
            .map(\.0)
        cache[word] = picked
        return picked
    }

    /// 同根变形过滤：quietly/quieter 不是 quiet 的"近义词"，是同一个词
    private func isSameWordFamily(_ candidate: String, _ word: String) -> Bool {
        candidate == word || candidate.hasPrefix(word) || word.hasPrefix(candidate)
    }
}
