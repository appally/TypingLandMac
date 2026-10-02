import SwiftUI

/// 「深色时刻」设计令牌（与 DS 并列的品牌层）：
/// 全 App 的深色只允许两处——打字卡（练习焦点）与结算模态（仪式感），
/// 底色是暖炭黑而非蓝紫夜空；品牌金只属于奖励语义。
/// 使用纪律：
/// 1. 星点只做氛围（低密度、白/金两色），紫色粒子已退场；
/// 2. 粒子只 burst 不常驻，常驻循环动画每屏 ≤1（白名单：小星 wobble）；
/// 3. 正文容器永远是实色白卡。
enum Cosmos {
    // 深色底（暖炭黑，与 DS.ink 同族）
    static let night900 = DS.night
    static let night700 = DS.nightHigh
    static let nebula700 = Color(hex: "#37352C")
    /// 深底上的次级文字
    static let moonlight = Color.white.opacity(0.68)
    /// 深底上的主文字（暖白，moonlight 的亮档）。结算层/打字卡是恒定的深空，
    /// 文字不能用随外观翻转的 DS 令牌——纸面表的墨色是为浅底校准的，深底上会发闷
    static let starlight = Color(hex: "#F4F1E8")
    /// 深空行动绿（取值 = 星空表 accent）：主按钮填充，配墨字保证对比。
    /// 固定值让结算层在纸面/星空两种外观下是同一张脸
    static let leaf = Color(hex: "#7FB894")
    /// 庆祝金（与小星吉祥物本体同源 #FFC800）：星星/星尘/纪录等奖励语义专用。
    /// DS.gold 随外观翻转（纸面 #B08A2E 在深底上偏闷），深空里只用这一枚
    static let gold = Color(hex: "#FFC800")
    /// 庆祝金的墨色搭配（金底 chip 上的文字，与 StardustChip 同规）
    static let goldInk = Color(hex: "#14203B")

    // 品牌（别名 Duo：语义升级为「小星与奖励」，色值零迁移）。
    // starGold 指向随外观翻转的 DS.gold，必须是 var（理由同 Theme.swift 的别名纪律）
    static var starGold: Color { Duo.yellow }
    static let starGoldEdge = Duo.yellowEdge
    static let rocketOrange = Duo.orange

    // 打字卡上的文字色（在炭黑底上校验过对比度）：
    // 对=浅叶绿，错=浅砖红；最近击键的高亮瞬间用暖白
    static let typedGood = Color(hex: "#8FBE97")
    static let typedWrong = Color(hex: "#E2917F")
    /// 待打字符的降档暖白
    static let typedAhead = Color.white.opacity(0.38)

    // AI 特性专属紫（莫兰迪化，用户看到紫即知「AI 出的题」）
    static let aiViolet = Color(hex: "#7B6CA8")
    static let aiVioletEdge = Color(hex: "#63547F")

    /// 浅底上的墨灰（分享卡日期行等）
    static let ink = Color(hex: "#4A463C")

    /// 深色底（打字卡 / 结算模态 / 分享卡共用）：暖炭黑直平铺，不用渐变
    static let nightGradient = LinearGradient(
        colors: [night700, night900],
        startPoint: .top, endPoint: .bottom)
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
