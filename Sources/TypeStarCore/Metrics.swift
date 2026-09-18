import Foundation

// MARK: - 纯数值指标
// 一致的节奏往往比一时的快更值得表扬——给孩子看「稳不稳」，不只看「快不快」。

public enum Metrics {

    public static func mean(_ xs: [Double]) -> Double {
        guard !xs.isEmpty else { return 0 }
        return xs.reduce(0, +) / Double(xs.count)
    }

    /// 总体标准差
    public static func stdDev(_ xs: [Double]) -> Double {
        guard !xs.isEmpty else { return 0 }
        let m = mean(xs)
        let acc = xs.reduce(0) { $0 + ($1 - m) * ($1 - m) }
        return (acc / Double(xs.count)).squareRoot()
    }

    /// 变异系数（标准差 ÷ 均值）→ 0...100 的稳定性分。
    /// kogasa 映射（tanh 级数）：越稳越接近 100，波动大时快速饱和下探。
    public static func kogasa(_ cov: Double) -> Double {
        100 * (1 - tanh(cov + cov * cov * cov / 3 + pow(cov, 5) / 5))
    }

    /// 稳定性：按秒 CPM 序列的 kogasa 变异系数。序列不足两桶或均值为 0 → 0。
    public static func consistency(perSecondCPM bins: [Double]) -> Double {
        let m = mean(bins)
        guard bins.count > 1, m > 0 else { return 0 }
        return kogasa(stdDev(bins) / m)
    }

    /// 把正确击键的时间偏移按秒分桶（每桶 = 该秒正确键数）
    public static func binBySecond(offsets: [TimeInterval], totalSeconds: Int) -> [Int] {
        guard totalSeconds > 0 else { return [] }
        var bins = [Int](repeating: 0, count: totalSeconds)
        for offset in offsets {
            let idx = min(Int(offset), totalSeconds - 1)
            guard idx >= 0 else { continue }
            bins[idx] += 1
        }
        return bins
    }
}
