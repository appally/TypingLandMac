import SwiftUI
import TypeStarCore

// MARK: - 多邻国风格设计系统
// 核心语法：白色底面 + 2px #E5E5E5 描边卡片、亮饱和平涂色、
// 硬阴影(y偏移、radius 0)做 3D 唇边按钮、圆润粗黑字体、大圆角。

// 层级规则（与多邻国一致，全 App 必须遵守）：
//   「面」——卡片、瓦片、列表行：白底 + 2px #E5E5E5 描边，绝不叠硬阴影；
//   「按钮 / 浮动件」——CTA、返回药丸、toast、气泡：彩色底 + 深色硬唇边（无描边），
//     或白底 + 描边 + 灰唇边（次级按钮）。到处都是"描边+阴影"双层轮廓会让界面变花。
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
    /// 锁定章节横幅专用：横幅文字是白色，底色必须足够深才可读
    /// （locked #E5E5E5 上垫白字等于隐形）
    static let lockedBanner = Color(hex: "#AFB3B8")
    static let lockedBannerEdge = Color(hex: "#8F9397")
    static let text = Color(hex: "#4B4B4B")
    static let dim = Color(hex: "#909090")

    static func edge(for color: Color) -> Color { color }

    /// 世界主题色 → (主色, 深唇边)。内置世界用人工调好的配对；
    /// 词包色（按分类天然同色）先钳制进多邻国色域再生成唇边
    static func worldPalette(_ hex: String) -> (color: Color, edge: Color) {
        switch hex {
        case "#F6A821": return (orange, orangeEdge)
        case "#42A5F5": return (blue, blueEdge)
        case "#AB47BC": return (purple, purpleEdge)
        default: return vocabPalette(hex)
        }
    }

    /// 词包色归一：S 钳到 0.55–0.78、B 钳到 0.72–0.92——泥色提纯、荧光压稳，
    /// 整面书架同处一套饱和度区间；唇边 = 同色相加深（信息带/描边用它承白字）。
    /// NSColorSpace 没有 HSB 空间，从 sRGB 分量手工换算色相/饱和度/亮度
    static func vocabPalette(_ hex: String) -> (color: Color, edge: Color) {
        let base = Color(hex: hex)
        guard let ns = NSColor(base).usingColorSpace(.sRGB) else {
            return (base, Color(hex: darkenedHex(hex, factor: 0.72)))
        }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getRed(&r, green: &g, blue: &b, alpha: &a)
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var hue: CGFloat = 0
        if d != 0 {
            switch mx {
            case r:  hue = (60 * ((g - b) / d) + 360).truncatingRemainder(dividingBy: 360)
            case g:  hue = 60 * ((b - r) / d) + 120
            default: hue = 60 * ((r - g) / d) + 240
            }
            hue /= 360
        }
        var sat = mx == 0 ? 0 : d / mx
        var bri = mx
        sat = min(max(sat, 0.55), 0.78)
        bri = min(max(bri, 0.72), 0.92)
        let color = Color(hue: Double(hue), saturation: Double(sat),
                          brightness: Double(bri), opacity: Double(a))
        let edge = Color(hue: Double(hue), saturation: Double(min(sat * 1.05, 0.85)),
                         brightness: Double(bri * 0.72), opacity: Double(a))
        return (color, edge)
    }

    /// #RRGGBB → 加深 18% 的唇边色
    static func darkenedHex(_ hex: String, factor: Double = 0.82) -> String {
        var value: UInt64 = 0
        let cleaned = hex.replacingOccurrences(of: "#", with: "")
        Scanner(string: cleaned).scanHexInt64(&value)
        guard cleaned.count == 6 else { return "#D0D0D0" }
        func dim(_ v: UInt64) -> Int { Int((Double(v) * factor).rounded()) }
        return String(format: "#%02X%02X%02X",
                      dim(value >> 16 & 0xFF), dim(value >> 8 & 0xFF), dim(value & 0xFF))
    }

    /// 头像底色板：按名字散列稳定取色（同一玩家永远同色），替代全员紫色
    static let avatarPalette: [(color: Color, edge: Color)] = [
        (purple, purpleEdge), (blue, blueEdge), (green, greenEdge),
        (orange, orangeEdge), (red, redEdge),
    ]

    static func avatarColor(_ name: String) -> (color: Color, edge: Color) {
        let hash = name.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }
        return avatarPalette[abs(hash) % avatarPalette.count]
    }

    /// 词书分类 → 图标（生成式书封/书架/报告页用）。
    /// 每个分类的图标必须语义可读：studentdesk 在大字号下读作"椅子"，已弃用
    static func categoryIcon(_ category: String?) -> String {
        switch category {
        case "junior": return "backpack.fill"
        case "senior": return "graduationcap.fill"
        case "cet4", "cet6", "tem": return "checkmark.seal.fill"
        case "kaoyan": return "book.fill"
        case "bec": return "briefcase.fill"
        case "ielts", "toefl", "gre", "sat", "gmat": return "airplane"
        default: return "text.book.closed.fill"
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

/// 方形图标小按钮（练习顶栏的重开/退出）：白底键帽面 + 2px 描边 + 硬唇边底座，
/// 与虚拟键盘的功能键帽同一套 3D 语言；替代裸 SF 图标（热区小、无按下手感）
struct DuoIconButtonStyle: ButtonStyle {
    var size: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Duo.dim)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: 9).fill(Duo.border)
                    .offset(y: pressed ? 1 : 2.5)   // 下沉底座侧壁
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9).strokeBorder(Duo.border, lineWidth: 1.5)
            )
            .offset(y: pressed ? 1.5 : 0)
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
    /// 条高（章节进度行用细条 10，练习顶栏用默认粗条 14）
    var height: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Duo.border)
                if value > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(height, geo.size.width * CGFloat(min(max(value, 0), 1))))
                        .overlay(alignment: .trailing) {
                            // 顶端高光小点，多邻国进度条的"光泽"
                            Circle().fill(.white.opacity(0.45))
                                .frame(width: min(8, height - 4), height: min(8, height - 4))
                                .padding(.trailing, 4)
                        }
                }
            }
        }
        .frame(height: height)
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
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Duo.border, lineWidth: 2))
    }
}

/// 分段选择器（多邻国语言）：白托盘 + 选中项实心药丸。
/// 替代原生 .segmented（Aqua 灰银质感与整套设计语言打架）。
struct DuoSegmentedPicker<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    /// 选项显示文案
    let label: (Option) -> String
    /// 选中药丸的底色（默认品牌绿）
    var tint: Color = Duo.green

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    selection = option
                } label: {
                    Text(label(option))
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(selected ? .white : Duo.dim)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(selected ? tint : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .cursor(.pointingHand)
            }
        }
        .padding(3)
        .background(Capsule().fill(Duo.bg))
        .overlay(Capsule().strokeBorder(Duo.border, lineWidth: 2))
        .animation(.spring(response: 0.22, dampingFraction: 0.8), value: selection)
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

// MARK: - macOS 悬停手型光标（保证退出悬停时恢复系统默认光标，不泄露光标栈）

extension View {
    @ViewBuilder
    func cursor(_ cursor: NSCursor) -> some View {
        if #available(macOS 12, *) {
            onHover { inside in
                if inside { cursor.set() } else { NSCursor.arrow.set() }
            }
        } else {
            self
        }
    }
}
