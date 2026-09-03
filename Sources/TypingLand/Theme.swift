import SwiftUI
import TypingLandCore

// MARK: - 多邻国风格设计系统
// 核心语法：白色底面 + 2px #E5E5E5 描边卡片、亮饱和平涂色、
// 硬阴影(y偏移、radius 0)做 3D 唇边按钮、圆润粗黑字体、大圆角。

enum Duo {
    // 主色板（与深色唇边成对出现）
    static let green = Color(hex: "#58CC02")
    static let greenEdge = Color(hex: "#46A302")
    static let blue = Color(hex: "#1CB0F6")
    static let blueEdge = Color(hex: "#1899D6")
    static let red = Color(hex: "#FF4B4B")
    static let redEdge = Color(hex: "#D33131")
    static let yellow = Color(hex: "#FFC800")
    static let yellowEdge = Color(hex: "#E0AC00")
    static let purple = Color(hex: "#CE82FF")
    static let purpleEdge = Color(hex: "#A560D8")
    static let orange = Color(hex: "#FF9600")
    static let orangeEdge = Color(hex: "#E08500")

    // 中性色
    static let snow = Color.white
    static let bg = Color.white
    static let border = Color(hex: "#E5E5E5")
    static let locked = Color(hex: "#E5E5E5")
    static let lockedEdge = Color(hex: "#D0D0D0")
    static let lockedIcon = Color(hex: "#AFB3B8")
    static let text = Color(hex: "#4B4B4B")
    static let dim = Color(hex: "#909090")

    static func edge(for color: Color) -> Color { color }

    /// 世界主题色 → (主色, 深唇边)
    static func worldPalette(_ hex: String) -> (color: Color, edge: Color) {
        switch hex {
        case "#F6A821": return (orange, orangeEdge)
        case "#42A5F5": return (blue, blueEdge)
        case "#AB47BC": return (purple, purpleEdge)
        default: return (green, greenEdge)
        }
    }
}

// MARK: - 3D 按钮（多邻国标志元素：硬阴影唇边 + 按下下沉）

struct DuoButtonStyle: ButtonStyle {
    var color: Color = Duo.green
    var edge: Color = Duo.greenEdge
    var textColor: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 14, weight: .heavy, design: .rounded))
            .textCase(.uppercase)
            .foregroundStyle(textColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(color)
                    .shadow(color: edge, radius: 0, x: 0, y: pressed ? 2 : 4)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .offset(y: pressed ? 2 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: pressed)
    }
}

/// 次级按钮：白底 + 灰描边 + 蓝字（多邻国的 SECONDARY）
struct DuoSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 14, weight: .heavy, design: .rounded))
            .textCase(.uppercase)
            .foregroundStyle(Duo.blue)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Duo.snow)
                    .shadow(color: Duo.border, radius: 0, x: 0, y: pressed ? 1 : 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Duo.border, lineWidth: 2)
            )
            .offset(y: pressed ? 1 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: pressed)
    }
}

// MARK: - 卡片 / 横幅 / 进度条 / 统计瓦片

/// 白底 2px 描边大圆角卡片
struct DuoCard: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
    }
}

/// 章节横幅：彩色药丸 + 大写粗标题（学习路径的分节头）
struct DuoSectionBanner: View {
    let title: String
    let subtitle: String
    let color: Color
    let edge: Color

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title.uppercased())
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(color)
                .shadow(color: edge, radius: 0, x: 0, y: 4)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// 粗壮分段进度条（顶部圆角胶囊，变化时弹一下）
struct DuoProgress: View {
    let value: Double
    var color: Color = Duo.green

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Duo.border)
                Capsule()
                    .fill(color)
                    .frame(width: max(10, geo.size.width * CGFloat(min(max(value, 0), 1))))
                    .overlay(alignment: .trailing) {
                        // 顶端高光小点，多邻国进度条的"光泽"
                        Circle().fill(.white.opacity(0.45)).frame(width: 8, height: 8)
                            .padding(.trailing, 4)
                    }
            }
        }
        .frame(height: 14)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: value)
    }
}

/// 统计瓦片：白卡 + 顶部彩色条 + 彩色图标 + 大数字（多邻国个人页样式）
struct DuoStatTile: View {
    let icon: String
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(color)
                Text(label)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                    .textCase(.uppercase)
            }
            Text(value)
                .font(.system(size: 26, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Duo.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Duo.snow)
                .shadow(color: Duo.border, radius: 0, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Duo.border, lineWidth: 2)
        )
    }
}

// MARK: - 旧主题兼容层（逐步迁移中）

enum Theme {
    static let background = Duo.bg
    static let card = Duo.snow
    static let keycap = Duo.snow
    static let accent = Duo.green
    static let textPrimary = Duo.text
    static let textDim = Duo.dim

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
        case .thumb:       return Color(white: 0.55)
        case .none:        return Color(white: 0.75)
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
