import Foundation
import TypeStarCore
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - L1 端上个人句（Foundation Models · opportunistic）
// v1.3 AI 之章的增强层：SystemLanguageModel 端上生成「我的句子」变体。
// 投入产出铁律（openness-ai-beauty-design-plan §2.3）：
//   ① 三条件启用：macOS 26+ ∧ 模型可用 ∧ 家长在设置页开启（=真机验证的人工代理，
//      生成质量/延迟由开启这个动作背书）；
//   ② 失败/超时 2s 无感回退——L0 模板句已保证体验完整，AI 只锦上添花；
//   ③ 渐进增强：练习组装时读缓存（上一课预热的结果），预热在后台跑，零阻塞；
//   ④ 只生成英文（打的是英语）——端上模型的中文输出限制与本功能无关；
//   ⑤ 零上传：端上推理，兴趣档案不出设备。

final class AISentenceProvider {

    static let shared = AISentenceProvider()

    /// word → AI 生成的个人句（内存缓存；本次运行内有效）
    private var cache: [String: String] = [:]
    /// 已预热过的词（避免重复生成浪费电量）
    private var prewarmed: Set<String> = []

    private init() {}

    var isEnabled: Bool {
        guard AppPreferences.bool(forKey: AppPreferences.aiSentencesEnabled) == true else {
            return false
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return SystemLanguageModel.default.availability == .available
        }
        #endif
        return false
    }

    /// 计划组装时的同步读路径：只有缓存命中才参与（AI 句永远来自上一课的预热）
    func cachedSentence(for word: String) -> String? {
        guard isEnabled else { return nil }
        return cache[word.lowercased()]
    }

    /// 后台预热：为一批词生成个人句（进缓存，下一课生效）。
    /// 静默失败是常态（不可用/超时/生成不合约束全部吞掉，L0 兜底）
    func prewarm(words: [String], interest: InterestProfile?) {
        guard isEnabled, let interest, !interest.sanitized.isEmpty else { return }
        let todo = words.filter { !$0.isEmpty && cache[$0.lowercased()] == nil
                                  && !prewarmed.contains($0.lowercased()) }
        guard !todo.isEmpty else { return }
        todo.forEach { prewarmed.insert($0.lowercased()) }
        Task.detached(priority: .utility) { [weak self] in
            for word in todo.prefix(8) {   // 一课最多预热 8 词：电量的温柔边界
                guard let self else { return }
                #if canImport(FoundationModels)
                if #available(macOS 26.0, *) {
                    _ = await self.generate(word: word, interest: interest)
                }
                #endif
            }
        }
    }

    // MARK: 生成（macOS 26 FoundationModels；旧系统 canImport 分支为空实现）

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private func generate(word: String, interest: InterestProfile) async -> String? {
        let profile = interest.sanitized
        let session = LanguageModelSession(instructions: Self.instructions)
        let prompt = Self.prompt(word: word, profile: profile)
        // 2 秒预算：打字练习的节奏里，迟到的 AI 句等于没有
        let sentence: String? = await withTaskGroup(of: String?.self) { group in
            group.addTask {
                if let response = try? await session.respond(to: prompt) {
                    return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let sentence, Self.isValid(sentence, containing: word) else { return nil }
        cache[word.lowercased()] = sentence
        return sentence
    }
    #endif

    /// 生成指引：儿童打字约束写死在 instructions（小写、短句、简单词）
    private static let instructions = """
    You write typing-practice sentences for a child aged 6-12 learning English. \
    Rules: use ONLY lowercase letters, spaces, and periods; 6 to 10 words; \
    simple everyday vocabulary; warm and playful tone; output the sentence \
    itself with no quotes and no explanation. NEVER use uppercase letters, \
    because the child has not learned the shift key yet.
    """

    private static func prompt(word: String, profile: InterestProfile) -> String {
        var bits: [String] = []
        if !profile.name.isEmpty { bits.append("the child's name is \(profile.name)") }
        if !profile.pet.isEmpty { bits.append("their pet: a \(profile.pet)") }
        if !profile.hobby.isEmpty { bits.append("their hobby: \(profile.hobby)") }
        if !profile.favorite.isEmpty { bits.append("they describe favorites as \(profile.favorite)") }
        let context = bits.isEmpty ? "a child" : bits.joined(separator: "; ")
        return "Write one sentence containing the word \"\(word)\". Context: \(context)."
    }

    /// 结果校验：包含目标词、全小写、长度温和——不合规直接弃（L0 兜底）
    private static func isValid(_ sentence: String, containing word: String) -> Bool {
        let words = sentence.lowercased()
            .split(whereSeparator: { $0 == " " || $0 == "." })
            .map(String.init)
        guard words.count >= 4, words.count <= 14,
              sentence == sentence.lowercased(),
              words.contains(word.lowercased()) else { return false }
        // 只允许孩子打得动的字符：小写字母/空格/句点/逗号/撇号
        return sentence.allSatisfy { "abcdefghijklmnopqrstuvwxyz .,'".contains($0) }
    }
}
