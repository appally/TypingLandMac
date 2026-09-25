import Foundation

// MARK: - 英文词频层级
// 数据：wordfreq 项目（github.com/rspeer/wordfreq）英文 Zipf 频率 top 12000，
// 数据 CC BY-SA 4.0（署名见 WordFrequency/README.md 与 README「版权注意」），
// 由 Scripts/make-wordfreq-resource.py 导出、随应用分发，完全离线。
// 用途：练习页词频层级提示、词书「按词频分级」的运行时依据（List 排序在生成期完成）。

/// 词频层级（按 Zipf 频率划分，边界对应 top_n_list 排名）
public enum WordFrequencyTier: Sendable {
    /// 核心高频（约 top 3000，Zipf ≥ 4.5）——儿童与入门词的主体
    case core
    /// 高频常用（约 top 8000，Zipf ≥ 3.9）——应试词书主体
    case common
    /// 扩展词（top 12000 以内）
    case extended

    public var displayName: String {
        switch self {
        case .core: return "核心高频"
        case .common: return "高频常用"
        case .extended: return "低频扩展"
        }
    }
}

public final class WordFrequency: @unchecked Sendable {
    public static let shared = WordFrequency()

    /// 词（小写）→ Zipf 频率；表为构建期快照，运行期只读
    private let table: [String: Double]

    init() {
        guard let url = Bundle.module.url(forResource: "wordfreq_top12k",
                                          withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data)
        else {
            table = [:]
            return
        }
        table = decoded
    }

    /// Zipf 频率（1-7+，越大越常用）；表外词返回 nil
    public func zipf(_ word: String) -> Double? {
        table[word.lowercased()]
    }

    /// 词频层级；表外词（专名/超纲词）返回 nil
    public func tier(_ word: String) -> WordFrequencyTier? {
        guard let z = zipf(word) else { return nil }
        if z >= 4.5 { return .core }
        if z >= 3.9 { return .common }
        return .extended
    }
}
