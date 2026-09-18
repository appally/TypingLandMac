import Foundation

// MARK: - 键位掌握度模型
// 移植自 type.review 的自适应引擎（MIT）：
//   按局回放双字直方图 → 每个双字维护一条 EMA（α=0.1，每局向新值靠拢 10%）
//   及历史最佳 EMA → 投影到单键（以该键为第二字符的转移，命中数加权）。
//   置信度 = 目标每键时间 ÷ 实际 EMA，≥1 即达标。
//   解锁/达标看历史最佳（学会不算退步），找弱项看当前值（练今天的短板）——双轴分离。

/// 跨局累计的单个双字统计
public struct BigramStats: Sendable {
    public let bigram: String
    public var hitCount = 0
    public var missCount = 0
    /// 按局 EMA 的平均毫秒（无有效计时样本为 nil）
    public var timeToType: Double?
    /// 历史最佳 EMA（个人纪录）
    public var bestTimeToType: Double?
}

/// 单键掌握度（由双字统计投影而来）
public struct KeyMastery: Sendable {
    public let key: Character
    public let hitCount: Int
    public let missCount: Int
    /// 双字 EMA 的命中数加权平均毫秒（该键为第二字符的转移）
    public let avgMs: Double?
    /// 历史最佳的同口径投影
    public let bestAvgMs: Double?

    /// 置信度 = 目标时间 ÷ 实际时间。≥1 达标；nil = 没有计时数据。
    public func confidence(targetCPM: Double) -> Double? {
        Self.confidence(avgMs: avgMs, targetCPM: targetCPM)
    }
    /// 用历史最佳计算的置信度（用于「是否达标」判定，课程不回退）
    public func bestConfidence(targetCPM: Double) -> Double? {
        Self.confidence(avgMs: bestAvgMs, targetCPM: targetCPM)
    }

    public static func confidence(avgMs: Double?, targetCPM: Double) -> Double? {
        guard let avgMs, avgMs > 0, targetCPM > 0 else { return nil }
        return (60_000 / targetCPM) / avgMs
    }
}

/// 掌握度分级（供热力图着色）：按当前置信度分三档
public enum MasteryLevel: Sendable, Equatable, Hashable {
    case mastered      // 达标（当前置信度 ≥ 0.85）
    case warming       // 接近（0.5 ... 0.85）
    case weak          // 待加强（< 0.5）

    /// 由置信度分级；nil（无数据）不参与
    public init(confidence: Double?) {
        guard let confidence else {
            self = .weak
            return
        }
        if confidence >= 0.85 {
            self = .mastered
        } else if confidence >= 0.5 {
            self = .warming
        } else {
            self = .weak
        }
    }
}

public enum MasteryModel {

    /// EMA 系数：每局把估计值向新样本移动 10%，平滑局间波动又跟得上进步
    public static let emaAlpha = 0.1
    /// 默认目标速度：儿童入门档（60 CPM = 每键 1 秒）。
    /// 正式课程星级由各关 StageGoals 决定，这里只驱动掌握度显示与弱点特训。
    public static let defaultTargetCPM = 60.0

    /// 回放练习记录（按日期升序）构建跨局双字统计。
    /// EMA 依赖顺序，乱序输入会得到不同结果——调用方无需排序，内部按 date 升序处理。
    public static func replay(_ records: [SessionRecord]) -> [String: BigramStats] {
        var stats: [String: BigramStats] = [:]
        for record in records.sorted(by: { $0.date < $1.date }) {
            for (bigram, hit) in record.bigramHistogram {
                var s = stats[bigram] ?? BigramStats(bigram: bigram)
                s.hitCount += hit.hitCount
                s.missCount += hit.missCount
                if hit.timeToType > 0 {
                    // 按局 EMA
                    let ema = s.timeToType.map { $0 + emaAlpha * (hit.timeToType - $0) } ?? hit.timeToType
                    s.timeToType = ema
                    // 历史最佳 EMA
                    if let best = s.bestTimeToType {
                        s.bestTimeToType = min(best, ema)
                    } else {
                        s.bestTimeToType = ema
                    }
                }
                stats[bigram] = s
            }
        }
        return stats
    }

    /// 把双字统计投影到单键：键 L 的计时 = 所有以 L 结尾的双字的命中数加权平均。
    /// 没出现在任何可计时转移里的键也会有条目（计时为 nil）。
    public static func keyMastery(from bigrams: [String: BigramStats]) -> [Character: KeyMastery] {
        // 先按第二字符聚拢
        var hits: [Character: Int] = [:]
        var misses: [Character: Int] = [:]
        var weightedMs: [Character: Double] = [:]
        var weightedBest: [Character: Double] = [:]
        for (_, s) in bigrams {
            let chars = Array(s.bigram)
            guard chars.count == 2 else { continue }
            let key = chars[1]
            hits[key, default: 0] += s.hitCount
            misses[key, default: 0] += s.missCount
            if let ms = s.timeToType {
                weightedMs[key, default: 0] += ms * Double(s.hitCount)
            }
            if let best = s.bestTimeToType {
                weightedBest[key, default: 0] += best * Double(s.hitCount)
            }
        }
        var result: [Character: KeyMastery] = [:]
        for (key, hit) in hits {
            let avg: Double? = hit > 0 ? (weightedMs[key] ?? 0) / Double(hit) : nil
            let avgBest: Double? = hit > 0 ? (weightedBest[key] ?? 0) / Double(hit) : nil
            result[key] = KeyMastery(key: key,
                                     hitCount: hit,
                                     missCount: misses[key] ?? 0,
                                     avgMs: avg,
                                     bestAvgMs: avgBest)
        }
        return result
    }

    /// 一步到位：练习记录 → 每键掌握度
    public static func keyMastery(records: [SessionRecord]) -> [Character: KeyMastery] {
        keyMastery(from: replay(records))
    }

    /// 掌握度分级表（键盘热力图直接消费）
    public static func masteryLevels(records: [SessionRecord],
                                     targetCPM: Double = defaultTargetCPM) -> [Character: MasteryLevel] {
        keyMastery(records: records).mapValues { key in
            MasteryLevel(confidence: key.confidence(targetCPM: targetCPM))
        }
    }
}
