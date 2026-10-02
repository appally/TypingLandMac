import Foundation

// MARK: - 星尘账本（纯挣取激励货币）
// 产品红线（docs/product-upgrade-plan.md §1.2 / monetization-plan.md §1.2）：
// 星尘只能挣不能买、无支出方向、无过期、离线不惩罚。整个类型不提供任何扣减 API——
// 不是"暂不实现"，是类型层面杜绝将来被用来卖道具。

/// 星尘账本：余额只增不减。小星进化看 `lifetime`（累计获得），界面展示用 `balance`；
/// 当前两者恒等，保留双轨是为将来「星尘兑换装饰外观」留语义位——兑换只作用于装饰，
/// 永不作用于学习能力。
public struct StardustLedger: Equatable, Hashable, Codable {
    public private(set) var balance: Int = 0
    public private(set) var lifetime: Int = 0
    /// 最近入账（上限 maxEntries，报告页展示用）
    public private(set) var entries: [Entry] = []

    public struct Entry: Equatable, Hashable, Codable {
        public let date: Date
        public let amount: Int
        public let dailyWish: Bool   // 是否来自每日星愿加成

        public init(date: Date, amount: Int, dailyWish: Bool = false) {
            self.date = date
            self.amount = amount
            self.dailyWish = dailyWish
        }
    }

    public static let maxEntries = 30

    public init() {}

    /// 跨设备合并（数据导入 merge 模式）：余额与累计取 max（重复导入同一份
    /// 导出保持幂等，不虚增），入账流水按时间并集（各取最新，封顶 maxEntries）
    public func merging(_ other: StardustLedger) -> StardustLedger {
        var merged = self
        merged.balance = max(balance, other.balance)
        merged.lifetime = max(lifetime, other.lifetime)
        let union = (entries + other.entries)
            .sorted { $0.date > $1.date }
        if union.count > Self.maxEntries {
            merged.entries = Array(union.prefix(Self.maxEntries))
        } else {
            merged.entries = union
        }
        return merged
    }

    /// 入账。amount ≤ 0 直接忽略——账本没有支出方向。
    public mutating func earn(_ amount: Int, dailyWish: Bool = false, date: Date = Date()) {
        guard amount > 0 else { return }
        balance += amount
        lifetime += amount
        entries.insert(Entry(date: date, amount: amount, dailyWish: dailyWish), at: 0)
        if entries.count > Self.maxEntries {
            entries = Array(entries.prefix(Self.maxEntries))
        }
    }

    /// 一局练习的星尘产出：正确键数 × 准确率（correct/keystrokes）。
    /// 「打得多且准」线性变富，错误多显著缩水；0 键或全错为 0，不值得记一笔。
    /// multiplier 供每日星愿翻倍（2）等加成使用，下限钳到 1。
    public static func award(correct: Int, keystrokes: Int, multiplier: Int = 1) -> Int {
        guard keystrokes > 0, correct > 0 else { return 0 }
        let accuracy = Double(correct) / Double(keystrokes)
        let base = Double(correct) * accuracy
        return Int((base * Double(max(1, multiplier))).rounded())
    }
}

// MARK: - 小星进化阶段
// 按 `StardustLedger.lifetime` 判定，5 段不可逆、不倒退、离线不惩罚。
// 数值节奏：一局 20-40 正确键 ≈ 15-35 星尘 → 阶段 2 约 20 局（1-2 周），
// 满阶段约 500+ 局（数月弧长），进化永远是「下个小目标」。阈值可调，只动这里。

public enum MascotStage: Int, CaseIterable, Codable {
    case meteor = 0     // 陨石：初来乍到
    case core = 1       // 星核：攒够了第一桶星尘
    case star = 2       // 小星：正式点亮
    case astronaut = 3  // 宇航员：出发探索
    case guardian = 4   // 星球守护者：课程宇宙的守卫者

    /// 累计星尘门槛（闭区间下限），与 case rawValue 一一对应
    public static let thresholds = [0, 500, 2_000, 6_000, 15_000]

    public static func stage(lifetime: Int) -> MascotStage {
        let index = thresholds.lastIndex { lifetime >= $0 } ?? 0
        return MascotStage(rawValue: index) ?? .meteor
    }

    /// 距下一阶段的进度 0-1（满阶段恒 1，界面画进度环用）
    public func progress(lifetime: Int) -> Double {
        guard rawValue < Self.thresholds.count - 1 else { return 1 }
        let low = Self.thresholds[rawValue]
        let high = Self.thresholds[rawValue + 1]
        return min(max(Double(lifetime - low) / Double(high - low), 0), 1)
    }

    public var displayName: String {
        switch self {
        case .meteor: return "陨石"
        case .core: return "星核"
        case .star: return "小星"
        case .astronaut: return "宇航员"
        case .guardian: return "星球守护者"
        }
    }
}
