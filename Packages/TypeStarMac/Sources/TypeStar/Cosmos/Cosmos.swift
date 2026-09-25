import SwiftUI

/// 「星海漫游」深空场景层设计令牌（docs/ui-ux-redesign-plan.md v2 §2-§3）。
/// 与 Duo 并列的第二套皮肤：品牌金/橙直接别名 Duo，保证连击、三星等既有引用零迁移。
///
/// 使用纪律（套件层红线，评审按此过检）：
/// 1. 深空只出现在「框内」（hero 横幅 / 结算模态 / 场景卡 / 分享卡），页面底色永远日间；
/// 2. 品牌金 = 小星与奖励，紫 = AI 特性专属，两者不可混用；
/// 3. 粒子只 burst 不常驻，常驻循环动画每屏 ≤1（白名单：小星 wobble）；
/// 4. GlassCard 只用于深底面板，面积 ≤ 屏 40%，正文容器永远是实色白卡。
enum Cosmos {
    // 深空底色（框内场景专用）
    static let night900 = Color(hex: "#101A3C")
    static let night700 = Color(hex: "#1B2A5E")
    static let nebula700 = Color(hex: "#3D2E7C")
    /// 深空底上的次级文字（白 92% 为主文字，这一档做注释行）
    static let moonlight = Color.white.opacity(0.72)

    // 品牌（别名 Duo：语义升级为「小星与奖励」，色值零迁移）
    static let starGold = Duo.yellow
    static let starGoldEdge = Duo.yellowEdge
    static let rocketOrange = Duo.orange

    // AI 特性专属紫（区别于 Duo.purple 的装饰紫，用户看到紫即知「AI 出的题」）
    static let aiViolet = Color(hex: "#7C4DFF")
    static let aiVioletEdge = Color(hex: "#5B36C7")

    /// 浅底上的宇宙蓝灰（分享卡日期行等）
    static let ink = Color(hex: "#33395E")

    /// 场景卡标准底：夜空对角渐变（hero 横幅 / 场景卡 / 结算模态共用）
    static let nightGradient = LinearGradient(
        colors: [night700, nebula700],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// 种子化伪随机（SplitMix64）：同一 seed 永远同一片星空/同一组粒子——
/// 分享卡与诊断截图回归的稳定性依赖这一点。
struct CosmosRandom {
    private var state: UInt64

    init(seed: Int) {
        state = UInt64(bitPattern: Int64(seed)) &+ 0x9E37_79B9_7F4A_7C15
    }

    /// 均匀 [0, 1)
    mutating func next() -> Double {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z >> 31)
        return Double(z >> 11) / Double(1 << 53)
    }
}
