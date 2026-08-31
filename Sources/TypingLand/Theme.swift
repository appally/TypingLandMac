import SwiftUI
import TypingLandCore

// MARK: - 主题

enum Theme {
    // 注意：必须用 SwiftUI 的 Color(red:...) 而不是 Color(nsColor: NSColor(red:...))。
    // NSColor 的 generic/calibrated 组件色在 release 构建（-O）下经 SwiftUI 解析会失效
    // （窗口回落到系统默认底色——深色模式下表现为“一片黑”）。
    static let background = Color(red: 0.08, green: 0.09, blue: 0.11)
    static let card = Color(red: 0.13, green: 0.14, blue: 0.17)
    static let keycap = Color(red: 0.18, green: 0.19, blue: 0.23)
    static let accent = Color.orange
    static let textPrimary = Color.primary
    static let textDim = Color.secondary

    /// 手指配色：左手冷色系（紫→绿），右手暖色系（黄→品红），拇指灰
    static func fingerColor(_ finger: Finger) -> Color {
        switch finger {
        case .leftPinky:   return Color(hue: 0.75, saturation: 0.55, brightness: 0.85)
        case .leftRing:    return Color(hue: 0.60, saturation: 0.55, brightness: 0.80)
        case .leftMiddle:  return Color(hue: 0.50, saturation: 0.50, brightness: 0.75)
        case .leftIndex:   return Color(hue: 0.38, saturation: 0.55, brightness: 0.75)
        case .rightIndex:  return Color(hue: 0.14, saturation: 0.65, brightness: 0.85)
        case .rightMiddle: return Color(hue: 0.07, saturation: 0.65, brightness: 0.85)
        case .rightRing:   return Color(hue: 0.01, saturation: 0.65, brightness: 0.85)
        case .rightPinky:  return Color(hue: 0.90, saturation: 0.45, brightness: 0.85)
        case .thumb:       return Color(white: 0.45)
        case .none:        return Color(white: 0.30)
        }
    }
}

extension Color {
    /// 十六进制颜色（#RRGGBB），解析失败回退灰色
    init(hex: String) {
        var value: UInt64 = 0
        let cleaned = hex.replacingOccurrences(of: "#", with: "")
        Scanner(string: cleaned).scanHexInt64(&value)
        if cleaned.count == 6 {
            let r = Double((value >> 16) & 0xFF) / 255
            let g = Double((value >> 8) & 0xFF) / 255
            let b = Double(value & 0xFF) / 255
            self.init(red: r, green: g, blue: b)
        } else {
            self.init(white: 0.5)
        }
    }
}
