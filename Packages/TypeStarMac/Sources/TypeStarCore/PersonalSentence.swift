import Foundation

// MARK: - 「我的句子」个人化语境引擎（v1.3 AI 之章）
// 化学反应的机制：自我参照效应 × 生成效应 × 打字的动作编码 = 三重编码。
// 把目标词织进孩子自己的世界（名字/宠物/爱好），每个词有唯一的情景记忆锚点。
// L0 = 本文件的确定性模板（无模型时体验即完整，铁律）；L1 = AISentenceProvider
//（App 层，端上 Foundation Models opportunistic 增强，本课预热下一课生效）。

/// 兴趣档案：家长填的孩子世界（字段为英语短语——它们要被打出来）
public struct InterestProfile: Codable, Hashable, Sendable {
    /// 孩子的英文名/昵称（如 "lily"）
    public var name: String
    /// 宠物（如 "cat" 或 "dog named beibei"）
    public var pet: String
    /// 爱好（如 "playing soccer"）
    public var hobby: String
    /// 喜欢的评价词（如 "very cool"）
    public var favorite: String

    public init(name: String = "", pet: String = "", hobby: String = "",
                favorite: String = "") {
        self.name = name
        self.pet = pet
        self.hobby = hobby
        self.favorite = favorite
    }

    public var isEmpty: Bool {
        name.isEmpty && pet.isEmpty && hobby.isEmpty && favorite.isEmpty
    }

    /// 槽位清洗：小写、去首尾空白（输入框容错）
    public var sanitized: InterestProfile {
        func clean(_ s: String) -> String {
            s.trimmingCharacters(in: .whitespaces).lowercased()
        }
        return InterestProfile(name: clean(name), pet: clean(pet),
                               hobby: clean(hobby), favorite: clean(favorite))
    }
}

/// L0 模板引擎：目标词 × 兴趣档案 → 个人句（英/中双语，同一词恒定同一句——
/// 复习时语境一致本身利于记忆）
public enum PersonalSentenceEngine {

    /// 模板（en, zh）：{name} {pet} {hobby} {favorite} {word} {meaning} 槽。
    /// 目标词一律落在名词位——不假设词性，任何词塞进去都不至于病句
    private static let templates: [(en: String, zh: String, needs: [String])] = [
        ("{name} says {word} again and again",
         "{name} 一遍又一遍地说{meaning}", ["name"]),
        ("my {pet} knows the word {word}",
         "我家的{pet}认识{meaning}这个词", ["pet"]),
        ("{name} and i like {word}",
         "{name}和我都喜欢{meaning}", ["name"]),
        ("i think {word} is {favorite}",
         "我觉得{meaning}{favorite}", ["favorite"]),
        ("{name} likes {word} and {hobby}",
         "{name}喜欢{meaning}，也喜欢{hobby}", ["name", "hobby"]),
        ("{word} makes {name} happy",
         "{meaning}让{name}很开心", ["name"]),
    ]

    /// 组一句：返回 (en, zh)；档案为空或无可用模板返回 nil（调用方回落通用例句）
    public static func sentence(for word: String, interest: InterestProfile?,
                                meaning: String?) -> (en: String, zh: String)? {
        guard let interest, !interest.sanitized.isEmpty else { return nil }
        let profile = interest.sanitized
        let slots: [String: String] = [
            "name": profile.name,
            "pet": profile.pet,
            "hobby": profile.hobby,
            "favorite": profile.favorite,
            "word": word.lowercased(),
            "meaning": meaning?.isEmpty == false ? meaning! : word,
        ]
        let usable = templates.filter { template in
            template.needs.allSatisfy { !(slots[$0] ?? "").isEmpty }
        }
        guard !usable.isEmpty else { return nil }
        // 稳定选择：同一词永远同一句（哈希取模，不做随机）
        let pick = usable[abs(word.lowercased().unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }) % usable.count]
        return (polishEnglish(fill(pick.en, slots)), fill(pick.zh, slots))
    }

    /// 例句会原样展示并被逐字打出：句首与独立的 i 必须大写（档案槽位经 sanitized 全小写，
    /// 不能靠模板自身保证，统一在拼句后规范化）
    private static func polishEnglish(_ sentence: String) -> String {
        var result = sentence.replacingOccurrences(of: " i ", with: " I ")
        if let first = result.first {
            result = String(first).uppercased() + result.dropFirst()
        }
        return result
    }

    private static func fill(_ template: String, _ slots: [String: String]) -> String {
        var result = template
        for (key, value) in slots where !value.isEmpty {
            result = result.replacingOccurrences(of: "{\(key)}", with: value)
        }
        return result
    }
}
