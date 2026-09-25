import Foundation

// MARK: - FSRS-6 间隔重复调度器（纯 Swift 移植）
// 算法逐式移植自 open-spaced-repetition/py-fsrs v6（MIT）：
//   github.com/open-spaced-repetition/py-fsrs（算法 Wiki: awesome-fsrs wiki "The Algorithm"）
// 默认权重是官方预训练值（srs-benchmark：约 1 万用户、3.5 亿+ 真实复习记录拟合），
// 单用户零数据开箱即用，优于任何 SM-2 系方案（benchmark 结论）。
// 取"长期调度"变体：不做分钟级学习步骤（本应用复习粒度是一局练习），
// 同日重练走短期稳定性公式；调度确定性（无 fuzz），全离线可单测。

/// FSRS 四档复习评分：again=忘了 / hard=费力想起 / good=正常想起 / easy=秒答
public enum FSRSRating: Int, Codable, Sendable, CaseIterable {
    case again = 1
    case hard = 2
    case good = 3
    case easy = 4
}

/// 词条的记忆状态（随档案持久化；旧存档缺字段时按新词处理）
public struct FSRSState: Codable, Hashable, Sendable {
    /// 记忆稳定性：可提取性衰减到 90% 所需天数
    public var stability: Double
    /// 记忆难度 1-10（越大越难）
    public var difficulty: Double
    /// 下次复习到期时间
    public var due: Date
    /// 最近一次复习时间（nil = 尚未复习的新词）
    public var lastReview: Date?

    public init(stability: Double, difficulty: Double, due: Date, lastReview: Date?) {
        self.stability = stability
        self.difficulty = difficulty
        self.due = due
        self.lastReview = lastReview
    }

    /// 是否到期（到期或逾期才进复习队列；从未复习的词恒到期）
    public func isDue(now: Date) -> Bool {
        guard lastReview != nil else { return true }
        return now >= due
    }
}

public struct FSRSScheduler: Sendable {
    /// FSRS-6 全部 21 个预训练权重（py-fsrs DEFAULT_PARAMETERS）
    public static let defaultParameters: [Double] = [
        0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001,
        1.8722, 0.1666, 0.796, 1.4835, 0.0614, 0.2629, 1.6483, 0.6014,
        1.8729, 0.5425, 0.0912, 0.0658, 0.1542,
    ]

    public static let stabilityMin = 0.001
    public static let difficultyRange: ClosedRange<Double> = 1.0...10.0

    public let parameters: [Double]
    /// 目标保留率（默认 0.9：忘记到 90% 概率时安排复习）
    public let desiredRetention: Double
    /// 单次间隔上限（天）
    public let maximumInterval: Int

    private var decay: Double { -parameters[20] }
    private var factor: Double { pow(0.9, 1.0 / decay) - 1.0 }

    public init(parameters: [Double] = FSRSScheduler.defaultParameters,
                desiredRetention: Double = 0.9,
                maximumInterval: Int = 36_500) {
        precondition(parameters.count == 21, "FSRS-6 需要 21 个权重")
        self.parameters = parameters
        self.desiredRetention = desiredRetention
        self.maximumInterval = maximumInterval
    }

    // MARK: 查询

    /// 当前可提取性：此刻能正确回忆的概率（新词/未复习返回 nil）
    public func retrievability(of state: FSRSState, at now: Date) -> Double? {
        guard let last = state.lastReview else { return nil }
        let elapsed = max(0, floor(now.timeIntervalSince(last) / 86_400))
        return pow(1.0 + factor * elapsed / state.stability, decay)
    }

    /// 复习一词后的新状态。state 为 nil 表示首次学习（新词）。
    public func review(_ state: FSRSState?, rating: FSRSRating,
                       now: Date = Date()) -> FSRSState {
        guard var next = state else {
            // 新词：初始稳定性 S₀(G)=w(G−1)，初始难度 D₀(G)=w4−e^(w5(G−1))+1
            let stability = max(parameters[Int(rating.rawValue) - 1], Self.stabilityMin)
            let difficulty = Self.clampDifficulty(initialDifficulty(rating))
            return FSRSState(stability: stability, difficulty: difficulty,
                             due: now.addingTimeInterval(Double(nextInterval(stability)) * 86_400),
                             lastReview: now)
        }
        let elapsedDays = state?.lastReview.map { last in
            max(0, floor(now.timeIntervalSince(last) / 86_400))
        }

        // 稳定性：间隔 ≥1 天走长期公式（幂遗忘曲线 × 间隔效应），同日重练走短期公式
        if let elapsedDays, elapsedDays < 1 {
            next.stability = shortTermStability(next.stability, rating)
        } else {
            let r = retrievability(of: next, at: now) ?? 1.0
            next.stability = nextStability(next.difficulty, next.stability, r, rating)
        }
        // 难度：线性阻尼 + 均值回归
        next.difficulty = Self.clampDifficulty(nextDifficulty(next.difficulty, rating))
        next.stability = max(next.stability, Self.stabilityMin)
        next.lastReview = now
        next.due = now.addingTimeInterval(Double(nextInterval(next.stability)) * 86_400)
        return next
    }

    // MARK: 公式（与 py-fsrs scheduler.py 一一对应）

    /// 下次间隔（天）：保留率降到 desiredRetention 的天数
    func nextInterval(_ stability: Double) -> Int {
        let interval = (stability / factor)
            * (pow(desiredRetention, 1.0 / decay) - 1.0)
        return min(max(Int(interval.rounded()), 1), maximumInterval)
    }

    /// 初始难度（未 clamp）
    private func initialDifficulty(_ rating: FSRSRating) -> Double {
        parameters[4] - exp(parameters[5] * Double(rating.rawValue - 1)) + 1.0
    }

    /// 同日重练的短期稳定性：S′ = S·e^(w17(G−3+w18))·S^(−w19)；非 Again 时增益下限 1
    func shortTermStability(_ stability: Double, _ rating: FSRSRating) -> Double {
        let gradeShift = Double(rating.rawValue - 3) + parameters[18]
        var increase = exp(parameters[17] * gradeShift) * pow(stability, -parameters[19])
        if rating != .again {
            increase = max(increase, 1.0)
        }
        return max(stability * increase, Self.stabilityMin)
    }

    /// 难度更新：ΔD=−w6(G−3)，线性阻尼 (10−D)/9，向 D₀(Easy) 均值回归 w7
    func nextDifficulty(_ difficulty: Double, _ rating: FSRSRating) -> Double {
        let gradeShift = Double(rating.rawValue - 3)
        let delta = -(parameters[6] * gradeShift)
        let damped = (10.0 - difficulty) * delta / 9.0
        let arg2 = difficulty + damped
        let meanReversionTarget = initialDifficulty(.easy)
        return parameters[7] * meanReversionTarget + (1.0 - parameters[7]) * arg2
    }

    /// 长期稳定性：Again 走遗忘公式（取长期/短期较小值），其余走回忆公式
    func nextStability(_ difficulty: Double, _ stability: Double,
                       _ retrievability: Double, _ rating: FSRSRating) -> Double {
        if rating == .again {
            let longTerm = parameters[11]
                * pow(difficulty, -parameters[12])
                * (pow(stability + 1.0, parameters[13]) - 1.0)
                * exp((1.0 - retrievability) * parameters[14])
            let shortTerm = stability / exp(parameters[17] * parameters[18])
            return min(longTerm, shortTerm)
        }
        let hardPenalty = rating == .hard ? parameters[15] : 1.0
        let easyBonus = rating == .easy ? parameters[16] : 1.0
        let intervalEffect = exp((1.0 - retrievability) * parameters[10]) - 1.0
        let growth = exp(parameters[8]) * (11.0 - difficulty)
            * pow(stability, -parameters[9])
            * intervalEffect * hardPenalty * easyBonus
        return stability * (1.0 + growth)
    }

    static func clampDifficulty(_ difficulty: Double) -> Double {
        min(max(difficulty, difficultyRange.lowerBound), difficultyRange.upperBound)
    }
}
