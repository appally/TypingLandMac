import SwiftUI
import TypeStarCore

// MARK: - 多邻国风格设计系统
// 核心语法：白色底面 + 2px #E5E5E5 描边卡片、亮饱和平涂色、
// 硬阴影(y偏移、radius 0)做 3D 唇边按钮、圆润粗黑字体、大圆角。

// 层级规则（与多邻国一致，全 App 必须遵守）：
//   「面」——卡片、瓦片、列表行：白底 + 2px #E5E5E5 描边，绝不叠硬阴影；
//   「按钮 / 浮动件」——CTA、返回药丸、toast、气泡：彩色底 + 深色硬唇边（无描边），
//     或白底 + 描边 + 灰唇边（次级按钮）。到处都是"描边+阴影"双层轮廓会让界面变花。
/// 「深空糖果」品牌色板（v3 质感轮）：自己的颜色，不撞多邻国绿也不撞通用蓝。
/// 极光青 = 主交互（CTA/选中）；绿色退回纯语义位（正确✓/进度/达成）；
/// 金 = 奖励（星尘/LV），紫 = AI 专属，橙 = 速度连击，红 = 错误——语义不再混色。
enum Star {
    /// 极光青：主 CTA / 选中态
    static let aurora = Color(hex: "#10BFA4")
    /// 冷调浅底（页面画布）
    static let canvas = Color(hex: "#F3F6FB")
    /// 卡片侧壁（2.5D 浮岛的下沿），冷调浅灰紫
    static let cardWall = Color(hex: "#E2E7F2")
    /// 深空上下文的卡片侧壁（结算层白色瓦片用）
    static let cardWallDeep = Color(hex: "#2A3560")
}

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
        case "poem": return "scroll.fill"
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

// MARK: - 按钮样式（2.5D 挤出系统：几何做深度，不靠阴影糊）
// 顶面（亮色实体）浮在侧壁（deep 色）之上，抬起 5px；按下时顶面沉入侧壁，
// 只剩 1.5px 缝——像真的塑料按键。干净、利落、一眼记得住。

/// 主按钮（全 App 通用，2.5D）。edge 参数仅为旧调用签名兼容；侧壁 = auroraDeep 自动派生。
struct DuoButtonStyle: ButtonStyle {
    var color: Color = Star.aurora
    var edge: Color = Duo.greenEdge   // 兼容旧调用签名（侧壁自动派生时忽略）
    var textColor: Color = .white
    /// 侧壁覆盖（nil = 自动 color.darkened(0.30)）
    var side: Color? = nil
    /// 挤出厚度
    var wall: CGFloat = 5

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(textColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                // 顶面：按下时下沉贴住侧壁
                RoundedRectangle(cornerRadius: 13)
                    .fill(color)
                    .offset(y: pressed ? wall - 1.5 : 0)
            )
            .background(
                // 侧壁（全高，顶面抬起时露出下沿）
                RoundedRectangle(cornerRadius: 13)
                    .fill(side ?? color.darkened(0.30))
            )
            .animation(.spring(response: 0.16, dampingFraction: 0.75), value: pressed)
    }
}

/// 次级按钮：白瓷 2.5D——白顶面 + 浅灰侧壁 + 发丝描边
struct DuoSecondaryButtonStyle: ButtonStyle {
    var textColor: Color = Duo.blue
    var wall: CGFloat = 3.5

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(textColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(.white)
                    .offset(y: pressed ? wall - 1 : 0)
            )
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(hex: "#DFE4EF"))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color(hex: "#141A33").opacity(0.06), lineWidth: 1)
            )
            .animation(.spring(response: 0.16, dampingFraction: 0.75), value: pressed)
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

// MARK: - 课程界面组件（世界地图 / 关卡详情共用的克制语言）
// 设计意图：Soft Structuralism —— 银灰画布 + 无边框悬浮白卡 + 极柔和弥散阴影，
// 发丝线用低透明度黑而非硬灰描边；主题色只做小面积点缀；按钮用同色柔光投影 +
// 按压缩放。英雄卡用双层嵌套结构（外托盘 + 内白芯）营造机加工层次感。

/// 课程页视觉令牌：画布 / 发丝线 / 分隔线 / 锁定卡底色（与卡片修饰器配套）
enum CourseStyle {
    /// 画布：冷调浅底（Star.canvas），白卡 2.5D 浮岛沉浮其上
    static let canvas = Star.canvas
    /// 发丝线：低透明度黑，比 #E5E5E5 硬描边更柔
    static let hairline = Color.black.opacity(0.07)
    /// 行间分隔线（更淡一档）
    static let divider = Color.black.opacity(0.05)
    /// 锁定清单卡的哑光底（无阴影的"未激活层"）
    static let lockedFill = Color(hex: "#FAFAF9")
}

/// 悬浮白卡（2.5D 浮岛）：白瓷顶面 + 薄侧壁（4px 挤出）+ 发丝描边。
/// 侧壁做深度、阴影只留一层软环境影——和按钮同一套 2.5D 语言。
struct CourseCardBackground: ViewModifier {
    var strong = false
    /// 侧壁色覆盖（深空上下文用深色侧壁）
    var wall: Color = Star.cardWall

    func body(content: Content) -> some View {
        let radius: CGFloat = strong ? 16 : 14
        return content
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(LinearGradient(colors: [.white, Color(hex: "#FBFCFE")],
                                         startPoint: .top, endPoint: .bottom))
                    .offset(y: strong ? -3 : -2)
            )
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(wall)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(Color(hex: "#141A33").opacity(0.05), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.045),
                    radius: 12, x: 0, y: 4)
    }
}

extension View {
    /// 课程页标准卡片（strong 用于页面级英雄卡；wall 换深空上下文的侧壁色）
    func courseCard(strong: Bool = false, wall: Color = Star.cardWall) -> some View {
        modifier(CourseCardBackground(strong: strong, wall: wall))
    }
}

/// 双层嵌套（英雄卡）：低透明度灰托盘 + 发丝线外框，内芯是白卡 —— 玻璃板嵌进
/// 铝托盘的机加工观感；内外圆角同心（外 19 − 边距 5 = 内 14）
struct CourseHeroShell: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 19).fill(Color.black.opacity(0.035)))
            .overlay(
                RoundedRectangle(cornerRadius: 19)
                    .strokeBorder(Color.black.opacity(0.05), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.05), radius: 16, x: 0, y: 6)
    }
}

/// 课程页主按钮（2.5D，与 Duo 主按钮同一套挤出语法）。
/// glow = 同色柔光（页面级 CTA）；false = 中性阴影（行内小按钮，不喊话）
struct CourseButtonStyle: ButtonStyle {
    var color: Color = Star.aurora
    var textColor: Color = .white
    /// 行内小按钮（关卡行的「开始」）与页面级主按钮（「继续学习」）两档
    var compact = false
    var glow = true

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let wall: CGFloat = compact ? 3.5 : 5
        configuration.label
            .font(.system(size: compact ? 13 : 14, weight: .semibold))
            .foregroundStyle(textColor)
            .padding(.horizontal, compact ? 16 : 8)
            .padding(.vertical, compact ? 7 : 8)
            .background(
                RoundedRectangle(cornerRadius: compact ? 9 : 13)
                    .fill(color)
                    .offset(y: pressed ? wall - 1.5 : 0)
            )
            .background(
                RoundedRectangle(cornerRadius: compact ? 9 : 13)
                    .fill(color.darkened(0.30))
            )
            .shadow(color: glow ? color.opacity(0.28) : .black.opacity(0.08),
                    radius: 6, x: 0, y: 2)
            .animation(.spring(response: 0.16, dampingFraction: 0.75), value: pressed)
    }
}

/// 主 CTA 标签：按钮中按钮 —— 尾部箭头不裸放，嵌进自己的小圆底座里；
/// 悬停时内圆微移 + 微放大，形成内部动势（磁力按钮物理）
struct CourseCTALabel: View {
    let title: String
    var icon: String = "arrow.right"
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.95))
                .frame(width: 21, height: 21)
                .background(Circle().fill(.white.opacity(0.22)))
                .offset(x: hovered ? 1.5 : 0, y: hovered ? -0.5 : 0)
                .scaleEffect(hovered ? 1.07 : 1)
        }
        .onHover { hovered = $0 }
        .animation(.spring(response: 0.28, dampingFraction: 0.6), value: hovered)
    }
}

/// 紧凑星级：10pt 小星星，已得金色 / 未得浅灰——保留奖励语义但不再喧哗
struct CourseStarsView: View {
    let stars: Int
    var count = 3
    var size: CGFloat = 10

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { i in
                Image(systemName: i < stars ? "star.fill" : "star")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(i < stars ? Duo.yellow : Duo.border)
            }
        }
        .accessibilityLabel("\(stars) 颗星（满分 \(count)）")
    }
}

// MARK: - 进度条 / 统计瓦片 / 分段选择器

/// 分段进度条（圆角胶囊，低透明度黑轨道，变化时弹一下）
struct DuoProgress: View {
    let value: Double
    var color: Color = Duo.green
    /// 条高（章节进度行用细条 8，练习顶栏用默认粗条 14）
    var height: CGFloat = 14
    /// 轨道色覆盖（深空页用白 18%，默认日间黑 7%）
    var track: Color? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track ?? Color.black.opacity(0.07))
                if value > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(height, geo.size.width * CGFloat(min(max(value, 0), 1))))
                }
            }
        }
        .frame(height: height)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: value)
    }
}

/// 统计瓦片：悬浮白卡（2.5D）+ 彩色图标 + 大数字
struct DuoStatTile: View {
    let icon: String
    let value: String
    let label: String
    let color: Color
    /// 侧壁色（深空上下文传 Star.cardWallDeep）
    var wall: Color = Star.cardWall

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7).fill(color.opacity(0.12)))
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Duo.dim)
            }
            Text(value)
                .font(.system(size: 22, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Duo.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .courseCard(wall: wall)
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
                        .font(.system(size: 13, weight: .semibold))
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
        .background(Capsule().fill(Duo.snow))
        .overlay(Capsule().strokeBorder(CourseStyle.hairline, lineWidth: 1))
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

    /// 向白色混合（按钮顶部受光、卡片高光）
    func lightened(_ amount: CGFloat = 0.14) -> Color {
        mixed(with: .white, amount)
    }

    /// 向黑色混合（按钮底唇、描边）
    func darkened(_ amount: CGFloat = 0.16) -> Color {
        mixed(with: .black, amount)
    }

    /// sRGB 线性插值（质感系统的基元：受光渐变与唇边都从这里来）
    func mixed(with other: Color, _ t: CGFloat) -> Color {
        let from = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.black
        let to = NSColor(other).usingColorSpace(.sRGB) ?? NSColor.white
        let k = min(max(t, 0), 1)
        return Color(red: Double(from.redComponent + (to.redComponent - from.redComponent) * k),
                     green: Double(from.greenComponent + (to.greenComponent - from.greenComponent) * k),
                     blue: Double(from.blueComponent + (to.blueComponent - from.blueComponent) * k),
                     opacity: Double(from.alphaComponent))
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
