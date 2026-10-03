import Foundation

// MARK: - 弱点特训规划器
// 思路移植自 type.review 的自适应课时规划（MIT）：
//   特训范围 = 已经练过的键（不引入没学过的键），重点 = 当前置信度最低的 1-2 键；
//   课文优先从课程词表里挑「只含已练字母且覆盖重点键」的词，词不够时用键位组合补。
//   与 type.review 不同：字母不出自频率表，而来自孩子实际练过的范围——
//   触打教学法（基准键先行）决定学什么，掌握度模型只决定练什么。

/// 一次弱点特训的计划
public struct AdaptiveDrillPlan: Sendable, Equatable {
    /// 重点特训键（当前最弱，通常 1-2 个）
    public let focusKeys: [Character]
    /// 参训字母池（已练过的键）
    public let includedKeys: Set<Character>
    /// 特训课文（词或键位组合）
    public let units: [String]
    /// 特训名义（弱点特训 = 掌握度模型挑的长期弱项；错键特训 = 本局刚错的键）
    public let label: String
    /// 界面副标题（如 "弱点特训 · 重点 t·h"）
    public var subtitle: String {
        label + " · 重点 " + focusKeys.map(String.init).joined(separator: "·")
    }

    public init(focusKeys: [Character], includedKeys: Set<Character>, units: [String],
                label: String = "弱点特训") {
        self.focusKeys = focusKeys
        self.includedKeys = includedKeys
        self.units = units
        self.label = label
    }
}

public enum AdaptivePlanner {

    /// 键被视为「练过」所需的最少正确次数（过滤单次偶然）
    static let practicedMinHits = 3
    /// 词表候选的长度范围
    static let wordLengthRange = 2...8

    /// 生成特训计划。练习数据太少（不足 minPracticedKeys 个键）返回 nil，
    /// 调用方应引导先完成常规练习。
    public static func plan(records: [SessionRecord],
                            wordPool: [String],
                            targetCPM: Double = MasteryModel.defaultTargetCPM,
                            unitCount: Int = 15) -> AdaptiveDrillPlan? {
        let mastery = MasteryModel.keyMastery(records: records)

        // 只看小写字母键；按当前置信度升序（无计时数据视为最弱），错误率、键名做次序。
        // 键名作最终次序保证全序——mastery 是字典，并列时没有稳定顺序会破坏确定性。
        let practiced: [KeyMastery] = mastery.values
            .filter { $0.key.isLetter && $0.key.isASCII && $0.hitCount >= practicedMinHits }
            .sorted { a, b in
                let ca = a.confidence(targetCPM: targetCPM) ?? -1
                let cb = b.confidence(targetCPM: targetCPM) ?? -1
                if ca != cb { return ca < cb }
                let ea = a.hitCount > 0 ? Double(a.missCount) / Double(a.hitCount) : 0
                let eb = b.hitCount > 0 ? Double(b.missCount) / Double(b.hitCount) : 0
                if ea != eb { return ea > eb }
                return a.key < b.key
            }
        guard practiced.count >= 4 else { return nil }

        let focusCount = min(2, max(1, practiced.count / 4))
        let focus = practiced.prefix(focusCount).map(\.key)
        let included = Set(practiced.map(\.key))

        // 词表候选：纯 ASCII 字母、长度合适、所有字母都在参训池内
        let candidates = wordPool.filter { word in
            guard wordLengthRange.contains(word.count) else { return false }
            return word.lowercased().allSatisfy { included.contains($0) }
        }
        // 含重点键的词排前（重点键越多越靠前），其余按字母序保证确定性的同时凑量
        func focusScore(_ word: String) -> Int {
            word.lowercased().reduce(0) { focus.contains($1) ? $0 + 1 : $0 }
        }
        var units = Array(
            candidates
                .sorted { a, b in
                    let fa = focusScore(a), fb = focusScore(b)
                    if fa != fb { return fa > fb }
                    return a.lowercased() < b.lowercased()
                }
                .prefix(unitCount)
        )

        // 词不够（参训池太小）→ 键位组合补足：重点键 × 参训键，循环填满
        if units.count < unitCount {
            let others = practiced.map(\.key).filter { !focus.contains($0) }
            var combos: [String] = []
            for f in focus {
                for o in others {
                    combos.append(String(f) + String(o))
                    combos.append(String(o) + String(f))
                }
            }
            if !combos.isEmpty {
                var i = 0
                while units.count < unitCount {
                    units.append(combos[i % combos.count])
                    i += 1
                }
            }
        }
        guard !units.isEmpty else { return nil }

        return AdaptiveDrillPlan(focusKeys: focus,
                                 includedKeys: included,
                                 units: units)
    }

    /// 本局错键特训：focus = 本局误击的字母键（调用方按误击次数降序传入），
    /// context = 本局课文里出现过的字母。参训池不超出「孩子刚打过的范围」，
    /// 与 plan() 同一教学纪律（不引入没学过的键）；词表不够时用 错键×上下文
    /// 组合补足。结算页「去特训」用这里把刚暴露的弱点变成下一局——
    /// 诊断不停在只读。focus 无有效字母键返回 nil
    public static func sessionDrill(focus: [Character],
                                    context: Set<Character>,
                                    wordPool: [String],
                                    unitCount: Int = 15) -> AdaptiveDrillPlan? {
        let focusKeys = focus.filter { $0.isLetter && $0.isASCII }
        guard !focusKeys.isEmpty else { return nil }
        let included = context.union(focusKeys).filter { $0.isLetter && $0.isASCII }

        // 词表候选与排序规则同 plan()：含重点键多的词排前，同分按字母序保确定性
        let candidates = wordPool.filter { word in
            guard wordLengthRange.contains(word.count) else { return false }
            return word.lowercased().allSatisfy { included.contains($0) }
        }
        func focusScore(_ word: String) -> Int {
            word.lowercased().reduce(0) { focusKeys.contains($1) ? $0 + 1 : $0 }
        }
        var units = Array(
            candidates
                .sorted { a, b in
                    let fa = focusScore(a), fb = focusScore(b)
                    if fa != fb { return fa > fb }
                    return a.lowercased() < b.lowercased()
                }
                .prefix(unitCount)
        )

        // 组合补足：错键 × 上下文键（双向），排序保证确定性
        if units.count < unitCount {
            let others = included.filter { !focusKeys.contains($0) }.sorted()
            var combos: [String] = []
            for f in focusKeys {
                for o in others {
                    combos.append(String(f) + String(o))
                    combos.append(String(o) + String(f))
                }
            }
            if !combos.isEmpty {
                var i = 0
                while units.count < unitCount {
                    units.append(combos[i % combos.count])
                    i += 1
                }
            }
        }
        guard !units.isEmpty else { return nil }

        return AdaptiveDrillPlan(focusKeys: focusKeys,
                                 includedKeys: Set(included),
                                 units: units,
                                 label: "错键特训")
    }
}
