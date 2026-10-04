import SwiftUI
import TypeStarCore

// MARK: - 设计系统 v6「Zen 纸墨 · 实体键帽」
// 全 App 只有一套视觉语法：
//   一张纸：整窗同用暖纸白 #F7F5F1；卡片 = 纸上的一笔界格，只有 1px 发丝线，零阴影；
//   层次靠留白与字号。色彩只出现在语义位（叶绿 = 行动/成功，金 = 星星/等级奖励，
//   陶土 = 错误警示）与指法教学位。
//   按钮 = 实体键帽（v6）：打字 App 的主角是键盘，按钮与 KeyboardView 的键帽共用
//   同一套物理语言——光从上方来（面 = 自上而下微渐变受光）、下沉的唇边侧壁、
//   一层极近接触影；按下 = 敲键（面下沉贴底、唇边回缩、影子收拢）。
//   质感来自光与影，不靠色彩浓度，色彩纪律不变；按钮是全 App 唯一被允许
//   带接触影的控件层（键帽 = 桌上的实物）。
//   Duo / Star / CourseStyle / Cosmos 枚举名保留（旧调用零迁移），值统一指向下方 DS 令牌。

/// 外观模式（v1.2 星空模式）：纸面 = 现行暖纸白；星空 = 暖炭黑夜空（Cosmos 品牌
/// 令牌的全 App 化）；跟随系统 = 启动/切换时解析系统外观二选一。
/// 「物件色」不随外观翻转：书封、宣纸诗笺、吉祥物、SpriteKit 场景是纸上的实物，
/// 星空模式只是换了房间的灯——物件在深底上反而更出挑（东方美学：夜空里的纸墨）。
enum AppAppearance: String, CaseIterable, Identifiable {
    case system = "system"
    case paper = "paper"
    case starry = "starry"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .paper: return "纸面"
        case .starry: return "星空"
        }
    }

    /// 偏好值解析（旧存档无此键 = 跟随系统）
    static var stored: AppAppearance {
        AppAppearance(rawValue: AppPreferences.string(forKey: AppPreferences.appearance) ?? "")
            ?? .system
    }

    /// 解析后的实际模式（system 档读当前系统外观）
    var resolved: AppAppearance {
        guard self == .system else { return self }
        let match = NSApp?.effectiveAppearance
            .bestMatch(from: [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua])
        return match == .darkAqua ? .starry : .paper
    }
}

extension Notification.Name {
    /// 外观切换后 AppRoot 重建整棵视图树（static 令牌无观察能力，重建即换肤）
    static let appearanceDidChange = Notification.Name("TypeStar.appearanceDidChange")
    /// 一局练习结束（PracticeView.onDisappear）：AppRoot 据此补做被推迟的换肤
    static let practiceDidEnd = Notification.Name("TypeStar.practiceDidEnd")
}

/// 练习进行中的全局存在信号：换肤重建会整树销毁 @State（导航栈与进行中的
/// 一局静默丢失），AppRoot 据此把换肤推迟到本局结束再应用。
/// 同一时刻只有一个练习场实例存活（练习中模块药丸隐藏、栈顶被替换推入），
/// 布尔量足够
@MainActor
final class PracticePresence {
    static let shared = PracticePresence()
    private(set) var isActive = false
    func enter() { isActive = true }
    func exit() { isActive = false }
}

/// 主题表：DS 令牌的运行时来源。纸面 = v5 现值；星空 = 暖炭黑体系
/// （night 令牌的延伸，不用蓝紫夜空）。新增令牌必须两张表同步补值。
struct DSTheme: Equatable {
    let canvas: Color
    let surface: Color
    let line: Color
    let divider: Color
    let hover: Color
    let ink: Color
    let muted: Color
    let faint: Color
    let accent: Color
    let accentDeep: Color
    let accentSoft: Color
    let danger: Color
    let dangerSoft: Color
    let warning: Color
    let warningSoft: Color
    let gold: Color
    let goldSoft: Color
    let steel: Color
    let locked: Color
    let lockedEdge: Color
    let lockedBanner: Color
    let lockedBannerEdge: Color
    let lockedFill: Color
    /// 实色填充（ink / accent / gold 胶囊与按钮）上的标签色：
    /// 纸面模式的填充都是深色 → 白字；星空模式同一批填充提亮为浅色 → 换墨黑字。
    /// 凡 .foregroundStyle(.white) 压在令牌填充上，一律改用本令牌（否则星空下白字沉进浅底）
    let onFill: Color
    /// 键帽唇边（按钮侧壁）：纸面 = 与键盘唇边同色 #DCD8CB；星空 = 比画布再沉半档的墙
    let keycapLip: Color

    static let paper = DSTheme(
        canvas: Color(hex: "#F7F5F1"), surface: .white,
        line: Color(hex: "#E8E5DD"), divider: Color(hex: "#F0EEE7"),
        hover: Color(hex: "#F2F0E9"),
        // muted/faint 的纸面值对比度实测:ink 13.2 / muted 4.67(canvas)·5.08(白卡) /
        // faint 3.09·3.36。muted 是 10–12pt 中文小字的主力色,必须保住 AA 4.5;
        // faint 只到图形级 3.0——所以 faint 禁止承载文字(见 DS.faint 注释)
        ink: Color(hex: "#2B2A26"), muted: Color(hex: "#726E64"), faint: Color(hex: "#918C7D"),
        accent: Color(hex: "#33774A"), accentDeep: Color(hex: "#2A603D"),
        accentSoft: Color(hex: "#EAF1EA"),
        danger: Color(hex: "#AE4A40"), dangerSoft: Color(hex: "#F7E9E6"),
        warning: Color(hex: "#8F6400"), warningSoft: Color(hex: "#F6EFDC"),
        gold: Color(hex: "#B08A2E"), goldSoft: Color(hex: "#F5EDD8"),
        steel: Color(hex: "#5E7E9E"),
        locked: Color(hex: "#EDEBE3"), lockedEdge: Color(hex: "#DBD8CE"),
        lockedBanner: Color(hex: "#8A877D"), lockedBannerEdge: Color(hex: "#6E6B62"),
        lockedFill: Color(hex: "#FAF9F5"),
        onFill: .white,
        keycapLip: Color(hex: "#DCD8CB"))

    static let starry = DSTheme(
        canvas: Color(hex: "#201F1B"), surface: Color(hex: "#2B2A25"),
        line: Color(hex: "#3B3931"), divider: Color(hex: "#34332C"),
        hover: Color(hex: "#37352E"),
        // muted/faint 比纸面表整体提两档：深底下 11–12px 中文小字笔画细，
        // 抗锯齿会把 6:1 的灰吃成"糊字"——次要文字也要保住 8:1 / 4.4:1
        ink: Color(hex: "#EDEAE0"), muted: Color(hex: "#C9C4B6"), faint: Color(hex: "#948F80"),
        accent: Color(hex: "#7FB894"), accentDeep: Color(hex: "#6AA381"),
        accentSoft: Color(hex: "#2E3A30"),
        danger: Color(hex: "#D07A6F"), dangerSoft: Color(hex: "#43302B"),
        warning: Color(hex: "#D9A94E"), warningSoft: Color(hex: "#403623"),
        gold: Color(hex: "#D8B45C"), goldSoft: Color(hex: "#3E3524"),
        steel: Color(hex: "#8FA9C2"),
        locked: Color(hex: "#34332C"), lockedEdge: Color(hex: "#44423A"),
        lockedBanner: Color(hex: "#56534A"), lockedBannerEdge: Color(hex: "#3F3D36"),
        lockedFill: Color(hex: "#2A2924"),
        onFill: Color(hex: "#201F1B"),
        keycapLip: Color(hex: "#1B1A16"))

    /// 当前生效表（applyAppearance() 启动/切换时写入；默认纸面保证任何路径可读）
    static var active: DSTheme = .paper
}

// MARK: - 版式网格（字号 / 圆角 / 间距的唯一档位来源）
// 颜色归 DS，几何归这里。新代码先从下表选档；孤儿档位（10.5/11.5/12.5/19…）
// 一律就近归格，不允许新增半点号。

extension DS {
    /// 字号档位：10/11/12/13/14/15/17/20/22/30。
    /// 9 仅限纯图形微标（图表日期、chevron）；证书 / 分享卡 / 结算 hero 数字是
    /// 印刷品式工件层，允许 25/27/31/78 的例外（自成一套，不与界面并排出现）
    enum FontSize {
        static let micro: CGFloat = 10       // 徽章 / 图表日期（中文正文下限是 caption）
        static let caption: CGFloat = 11     // 次要说明
        static let footnote: CGFloat = 12    // 区块标签 / 辅助行
        static let body: CGFloat = 13        // 正文 / 列表行
        static let callout: CGFloat = 14     // 强调正文 / 按钮大档
        static let title3: CGFloat = 15      // 页头标题
        static let title: CGFloat = 17       // 卡片标题
        static let headline: CGFloat = 20    // 页面大标题 / 空态标题
        static let metric: CGFloat = 22      // 数值格大数字（ZenMetric 与 DuoStatTile 同档）
        static let hero: CGFloat = 30        // 统计英雄数字
    }

    /// 圆角层级：内嵌卡·横幅 12 / 小卡·输入框 10 / 标准卡 14（英雄卡 16）/
    /// 按钮 8（小 7）。书脊装帧、钤印、键帽高光等物件细节不在表内
    enum Radius {
        static let inner: CGFloat = 12
        static let chip: CGFloat = 10
        static let card: CGFloat = 14
        static let cardStrong: CGFloat = 16
        static let button: CGFloat = 8
        static let buttonSmall: CGFloat = 7
    }

    /// 间距网格：4/6/8/10/12/14/16/20/24/32。页面级左右界格 = Chrome.contentGutter(32)
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 6
        static let m: CGFloat = 8
        static let l: CGFloat = 10
        static let xl: CGFloat = 12
        static let xxl: CGFloat = 16
        static let block: CGFloat = 20
        static let section: CGFloat = 24
        static let page: CGFloat = 32
    }
}

/// 设计令牌（唯一权威来源，其余枚举全是别名）。
/// v1.2 起令牌是主题表的计算属性——星空模式切换 = 换 active 表 + AppRoot 重建。
enum DS {
    // 画布与表面
    static var canvas: Color { DSTheme.active.canvas }
    static var surface: Color { DSTheme.active.surface }
    static var line: Color { DSTheme.active.line }
    static var divider: Color { DSTheme.active.divider }
    static var hover: Color { DSTheme.active.hover }

    // 墨色（正文 / 标题 / 选中态 / 深色时刻的底）
    static var ink: Color { DSTheme.active.ink }
    static var muted: Color { DSTheme.active.muted }
    /// 装饰专用极淡层：未得星、锁定图标、分隔点等**图形**。
    /// 纸面档对比度仅 3.1:1（图形级），不达 AA 正文——任何文字一律用 muted 起步
    static var faint: Color { DSTheme.active.faint }
    /// 实色填充上的标签色（星空模式填充提亮 → 标签换墨黑，见 DSTheme.onFill）
    static var onFill: Color { DSTheme.active.onFill }
    /// 键帽唇边（按钮侧壁）
    static var keycapLip: Color { DSTheme.active.keycapLip }

    // 强调色：叶绿 = 品牌 + 主 CTA + 成功语义（一色三义，不再有第二个交互色）
    static var accent: Color { DSTheme.active.accent }
    static var accentDeep: Color { DSTheme.active.accentDeep }
    static var accentSoft: Color { DSTheme.active.accentSoft }

    // 语义色（低饱和陶土系，配淡底使用）
    static var danger: Color { DSTheme.active.danger }
    static var dangerSoft: Color { DSTheme.active.dangerSoft }
    static var warning: Color { DSTheme.active.warning }
    static var warningSoft: Color { DSTheme.active.warningSoft }
    /// 奖励专属金：星星 / 星尘 / 等级，不出现在其他语义
    static var gold: Color { DSTheme.active.gold }
    static var goldSoft: Color { DSTheme.active.goldSoft }
    /// 信息冷灰蓝（旧蓝的降饱和替身，仅存于历史调用点）
    static var steel: Color { DSTheme.active.steel }

    // 深色时刻（打字卡 / 结算模态）：暖炭黑，不用蓝紫夜空
    static let night = Color(hex: "#26251F")
    static let nightHigh = Color(hex: "#2E2D27")

    /// 锁定系（Duo 历史别名的深位，一并进主题表）
    static var locked: Color { DSTheme.active.locked }
    static var lockedEdge: Color { DSTheme.active.lockedEdge }
    static var lockedBanner: Color { DSTheme.active.lockedBanner }
    static var lockedBannerEdge: Color { DSTheme.active.lockedBannerEdge }
    static var lockedFill: Color { DSTheme.active.lockedFill }
}

/// 应用外观（全局，启动与设置页调用）：写偏好 → 换主题表 → 同步系统控件外观
/// （深色下 popover/TextField 跟随 darkAqua，避免"浅色控件浮在深底"）→ 广播重建。
/// system 档在启动与切换时解析一次（运行中改系统外观需重启 app 生效，v1.2 已知边界）。
func applyAppearance(_ appearance: AppAppearance? = nil) {
    #if DEBUG
    // 诊断钩子：TYPESTAR_DIAG_APPEARANCE=paper|starry|system 无头指定外观
    // （星空模式截图回归机位——UserDefaults 在隔离存档下不可注入）。
    // 只写偏好不直接换表：与真实用户路径完全同构（AppRoot 挂载后统一应用）
    if let raw = ProcessInfo.processInfo.environment[AppDiagnostics.diagAppearance],
       let forced = AppAppearance(rawValue: raw) {
        AppPreferences.set(forced.rawValue, forKey: AppPreferences.appearance)
    }
    #endif
    let value = appearance ?? AppAppearance.stored
    AppPreferences.set(value.rawValue, forKey: AppPreferences.appearance)
    let resolved = value.resolved
    let target: DSTheme = resolved == .starry ? .starry : .paper
    let changed = DSTheme.active != target
    DSTheme.active = target
    // 系统控件外观：纸面/星空锁定对应外观；跟随系统不锁（交给系统）
    if value == .system {
        NSApp.appearance = nil
    } else {
        NSApp.appearance = NSAppearance(named: resolved == .starry ? .darkAqua : .aqua)
    }
    // 令牌无观察能力：变化时广播，AppRoot 以 .id 重建整树换肤。
    // SwiftUI 视图树的初次求值可能早于本函数（didFinishLaunching）——
    // 所以 AppRoot.onAppear 还会再调一次本函数兜底首帧
    if changed {
        NotificationCenter.default.post(name: .appearanceDidChange, object: nil)
    }
}

/// 品牌别名（旧名即语义：极光青已并入叶绿）
/// 主题相关的别名必须是计算 var：static let 会在进程内首次访问时把值冻结，
/// 外观切换后永远停留在旧主题（星空模式练习场纸底的根因）
enum Star {
    static var aurora: Color { DS.accent }
    static var canvas: Color { DS.canvas }
    static var cardWall: Color { DS.line }
    /// 深色上下文（结算白瓦片）的侧壁，扁平体系下仅作占位（nightHigh 是常量，let 无碍）
    static let cardWallDeep = DS.nightHigh
}

/// 色板（历史名：Duo）。全部指向 DS 令牌，历史调用点零迁移即获新皮肤。
/// 指向 DS 令牌的别名必须是计算 var（理由同 Star——static let 会冻结在
/// 首访时的主题上，切星空后按钮绿仍是纸面深绿）；写死 hex 的档位是
/// 真常量，保留 let。
enum Duo {
    // 语义对（主色 + 深一档，扁平体系下 edge 仅用于按沉/描边）
    static var green: Color { DS.accent }
    static var greenEdge: Color { DS.accentDeep }
    static var blue: Color { DS.steel }
    static let blueEdge = Color(hex: "#4D6B87")
    static var red: Color { DS.danger }
    static let redEdge = Color(hex: "#8F3B33")
    static var yellow: Color { DS.gold }
    static let yellowEdge = Color(hex: "#967426")
    static let purple = Color(hex: "#8A67A3")
    static let purpleEdge = Color(hex: "#74568B")
    static let orange = Color(hex: "#BC7A38")
    static let orangeEdge = Color(hex: "#A0662B")

    // 中性色
    static var snow: Color { DS.surface }
    static var bg: Color { DS.canvas }
    static var border: Color { DS.line }
    static var locked: Color { DS.locked }
    static var lockedEdge: Color { DS.lockedEdge }
    static var lockedIcon: Color { DS.faint }
    /// 锁定章节横幅专用：横幅文字是白色，底色必须足够深才可读
    static var lockedBanner: Color { DS.lockedBanner }
    static var lockedBannerEdge: Color { DS.lockedBannerEdge }
    static var text: Color { DS.ink }
    static var dim: Color { DS.muted }

    static func edge(for color: Color) -> Color { color }

    /// 世界主题色 → (主色, 深档)。内置世界用人工调好的莫兰迪配对；
    /// 词包色先钳进同一饱和度区间（书架整面同处一个"响度"）
    static func worldPalette(_ hex: String) -> (color: Color, edge: Color) {
        switch hex {
        case "#F6A821": return (orange, orangeEdge)
        case "#42A5F5": return (blue, blueEdge)
        case "#AB47BC": return (purple, purpleEdge)
        default: return vocabPalette(hex)
        }
    }

    /// 词包色归一（莫兰迪书架）：S 钳到 0.20–0.34、B 钳到 0.58–0.74——
    /// 泥色提纯、荧光压稳；唇边 = 同色相深一档（信息带承白字）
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
        sat = min(max(sat, 0.20), 0.34)
        bri = min(max(bri, 0.58), 0.74)
        let color = Color(hue: Double(hue), saturation: Double(sat),
                          brightness: Double(bri), opacity: Double(a))
        let edge = Color(hue: Double(hue), saturation: Double(min(sat * 1.15, 0.46)),
                         brightness: Double(bri * 0.62), opacity: Double(a))
        return (color, edge)
    }

    /// #RRGGBB → 按系数加深的深档色
    static func darkenedHex(_ hex: String, factor: Double = 0.82) -> String {
        var value: UInt64 = 0
        let cleaned = hex.replacingOccurrences(of: "#", with: "")
        Scanner(string: cleaned).scanHexInt64(&value)
        guard cleaned.count == 6 else { return "#DBD8CE" }
        func dim(_ v: UInt64) -> Int { Int((Double(v) * factor).rounded()) }
        return String(format: "#%02X%02X%02X",
                      dim(value >> 16 & 0xFF), dim(value >> 8 & 0xFF), dim(value & 0xFF))
    }

    /// 头像底色板：按名字散列稳定取色（同一玩家永远同色）。
    /// 一套雾蜡笔——比语义色再降一档饱和，只在头像这个最小面积上出现
    static let avatarPalette: [(color: Color, edge: Color)] = [
        (Color(hex: "#9B8BAE"), purpleEdge),
        (Color(hex: "#8FA6BC"), blueEdge),
        (Color(hex: "#93AE97"), greenEdge),
        (Color(hex: "#BCA683"), orangeEdge),
        (Color(hex: "#B59090"), redEdge),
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

// MARK: - 纸墨色板（诗词馆专属，书房重设计 P2）
// 诗词馆的视觉人格：宣纸暖白 + 墨色 + 朱砂印章红。与 Duo 彩色书封并排出现时，
// 一眼是两种东西——这是分馆「各自气质」的核心 token。

enum PoemInk {
    /// 宣纸（封面/诗笺底色）
    static let paper = Color(red: 0.961, green: 0.933, blue: 0.878)
    /// 馆景纸底（比封面纸更浅，作诗词馆容器底色）
    static let paperHall = Color(red: 0.973, green: 0.957, blue: 0.922)
    /// 墨色（标题/正文）
    static let ink = Color(red: 0.29, green: 0.26, blue: 0.22)
    /// 朱砂红（印章/强调）
    static let sealRed = Color(red: 0.72, green: 0.23, blue: 0.17)
}

// MARK: - 动效令牌（全 App 动画参数唯一来源）
// 五档语言：press=按压/状态切换；pop=轻量出现/数字跳变；celebrate=庆祝/星级；
// flash=错误闪烁等硬切；smooth=布局尺寸/面板过渡。新动效先从这里选档。

enum Motion {
    static let press = Animation.spring(response: 0.18, dampingFraction: 0.8)
    static let pop = Animation.spring(response: 0.25, dampingFraction: 0.6)
    static let celebrate = Animation.spring(response: 0.3, dampingFraction: 0.5)
    static let flash = Animation.easeOut(duration: 0.15)
    static let smooth = Animation.spring(response: 0.3, dampingFraction: 0.85)
    /// 悬停态专用（hover 高亮/描边/提亮）：五个文件各自写过 easeOut(0.12)，
    /// 事实上的第 6 档——收编命名，禁止再手写
    static let hover = Animation.easeOut(duration: 0.12)
}

// MARK: - 按钮（实体键帽语言：渐变受光面 + 唇边侧壁 + 接触影，按下 = 敲键）
// 全 App 三档：主按钮（实色键帽）/ 次按钮（白瓷键帽）/ 图标按钮（白瓷小键帽）。

/// 键帽渲染（KeyboardView.KeyCapView 的按钮版，同一套物理语法）：
/// 面 = 自上而下微渐变受光；唇边 = 下沉 lipDepth 的侧壁；1px 唇色描边；
/// 一层极近接触影。按下 = 敲键：整体下沉、唇边回缩、影子收拢。
/// 深色底（Cosmos 结算层）用 shadowOpacity 加浓，纸面上保持极淡。
struct KeycapChrome: ViewModifier {
    var pressed: Bool
    var hovered = false
    /// 面色（渐变 bottom 基准 = 实色；top 自动向光提亮）
    var face: Color
    /// 静止态向光提亮幅度（悬停再 +0.05，白瓷面传 0）
    var topLight: CGFloat = 0.10
    /// 描边色
    var edge: Color
    /// 唇边侧壁色（缺省 = 与描边同源；白瓷键帽用 keycapLip 比发丝线再深半档）
    var lip: Color? = nil
    var cornerRadius: CGFloat = 8
    /// 静止侧壁厚度（主按钮 3 / 次按钮 2.5 / 小按钮 2）
    var lipDepth: CGFloat = 3
    /// 接触影浓度：-1 = 按主题自适应（纸面 0.10 / 星空 0.18，暗底上要加浓才可辨）；
    /// 深空结算底显式传 0.30
    var shadowOpacity: Double = -1

    func body(content: Content) -> some View {
        let top = face.lightened(pressed ? 0.02 : (hovered ? topLight + 0.05 : topLight))
        let bottom = pressed ? face.darkened(0.06) : face
        let shadowOpacity = shadowOpacity >= 0
            ? shadowOpacity
            : (DSTheme.active == .starry ? 0.18 : 0.10)
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(edge, lineWidth: 1)
            )
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(lip ?? edge)
                    .offset(y: pressed ? lipDepth * 0.33 : lipDepth)   // 唇边侧壁
            )
            // 接触影 = 底缘下方的模糊横条：几何上完全位于面层底缘之下，模糊尾迹
            // 最多上翻进面层背后（被不透明面盖住）——结构上不可能越过顶缘。
            // .shadow 的对称高斯做不到这一点（纸面白卡上会留越顶灰晕），已弃用
            .background(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(Color.black.opacity(pressed ? shadowOpacity * 0.45 : shadowOpacity))
                    .frame(height: 5)
                    .padding(.horizontal, 5)
                    .blur(radius: 2.5)
                    .offset(y: (pressed ? lipDepth * 0.33 : lipDepth) + 2)
            }
            .offset(y: pressed ? lipDepth * 0.67 : 0)   // 敲击下沉
            .animation(Motion.press, value: pressed)
            .animation(Motion.press, value: hovered)
    }
}

/// 圆形迷你键帽（行尾播放圆钮等多邻国式圆按钮）：面 = 顶亮渐变，唇边 = 下移的
/// 深色圆——圆的唇边在两侧露出量 ≤ d²/2r（不足半磅），读作连续月牙厚唇而非细条；
/// 接触影 = 底缘下方模糊椭圆。锁定/未激活态不使用（未激活层保持扁平）。
struct KeycapDot: View {
    var diameter: CGFloat
    var icon: String
    var iconSize: CGFloat = 12

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: iconSize, weight: .semibold))
            // 星空模式 accent 提亮为浅绿，白字沉底——实色填充上的标签走 onFill
            .foregroundStyle(DS.onFill)
            .frame(width: diameter, height: diameter)
            .background(
                Circle().fill(LinearGradient(colors: [DS.accent.lightened(0.10), DS.accent],
                                             startPoint: .top, endPoint: .bottom))
            )
            .overlay(Circle().strokeBorder(DS.accentDeep.opacity(0.9), lineWidth: 1))
            .background(
                Circle()
                    .fill(DS.accentDeep)
                    .offset(y: diameter >= 36 ? 3 : 2.5)   // 唇边侧壁
            )
            .background(alignment: .bottom) {
                Ellipse()
                    .fill(Color.black.opacity(0.10))
                    .frame(width: diameter * 0.7, height: 4)
                    .blur(radius: 2)
                    .offset(y: diameter >= 36 ? 3.5 : 3)
            }
    }
}

/// 主按钮：实色键帽。edge/side/wall 参数为旧调用签名兼容（edge 缺省 = 面色自动加深一档）。
struct DuoButtonStyle: ButtonStyle {
    var color: Color = Star.aurora
    var edge: Color? = nil
    var textColor: Color = DS.onFill
    var side: Color? = nil
    var wall: CGFloat = 5

    // @State 在 ButtonStyle 里随每次 makeBody 所属视图身份持久，可承载 hover
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(textColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .modifier(KeycapChrome(pressed: pressed, hovered: hovered,
                                   face: color,
                                   edge: edge ?? color.darkened(0.24)))
            .cursor(.pointingHand)
            .onHover { hovered = $0 }
    }
}

/// 次级按钮：白瓷键帽——与键盘键帽同材质（白面微渐变 + 暖灰唇边 + 发丝描边），
/// 星空模式下换深瓷面
struct DuoSecondaryButtonStyle: ButtonStyle {
    var textColor: Color = DS.ink
    var wall: CGFloat = 3.5

    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(textColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .modifier(KeycapChrome(pressed: pressed,
                                   hovered: hovered,
                                   face: hovered ? DS.hover : DS.surface,
                                   topLight: 0,
                                   edge: DS.line,
                                   lip: DS.keycapLip,
                                   lipDepth: 2.5))
            .cursor(.pointingHand)
            .onHover { hovered = $0 }
    }
}

/// 方形图标小按钮（练习顶栏的重开/退出/设置）：白瓷小键帽，悬停浅底
struct DuoIconButtonStyle: ButtonStyle {
    var size: CGFloat = 30

    // @State 在 ButtonStyle 里随每次 makeBody 所属视图身份持久，可承载 hover
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(DS.muted)
            .frame(width: size, height: size)
            .modifier(KeycapChrome(pressed: pressed,
                                   hovered: hovered,
                                   face: hovered ? DS.hover : DS.surface,
                                   topLight: 0,
                                   edge: DS.line,
                                   lip: DS.keycapLip,
                                   cornerRadius: 7,
                                   lipDepth: 2))
            .onHover { hovered = $0 }
            .cursor(.pointingHand)
    }
}

/// 陶土软底按钮（破坏性动作）：dangerSoft 面 + danger 字，按沉同 Duo 语言。
/// 练习场退出弹窗与通用确认弹窗（ZenConfirmDialog）共用
struct SoftDangerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DS.danger)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.button)
                    .fill(configuration.isPressed ? DS.dangerSoft.darkened(0.06) : DS.dangerSoft)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

// MARK: - 卡片（单一材质：纸面 + 1px 发丝线，零阴影——层次靠留白不靠投影）

/// 课程页视觉令牌（历史名保留：值全部指向 DS）
enum CourseStyle {
    static var canvas: Color { DS.canvas }
    static var hairline: Color { DS.line }
    static var divider: Color { DS.divider }
    /// 锁定清单卡的哑光底（"未激活层"：比纸更浅半度）
    static var lockedFill: Color { DS.lockedFill }
}

/// 标准卡片（历史名 courseCard）：暖纸画布上的一格白纸，只以发丝线勾界
struct CourseCardBackground: ViewModifier {
    var strong = false
    var wall: Color = Star.cardWall

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: strong ? DS.Radius.cardStrong : DS.Radius.card)
                    .fill(DS.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: strong ? DS.Radius.cardStrong : DS.Radius.card)
                    .strokeBorder(DS.line, lineWidth: 1)
            )
    }
}

extension View {
    /// 标准卡片（strong 用于页面级英雄卡；wall 参数仅为旧签名兼容）
    func courseCard(strong: Bool = false, wall: Color = Star.cardWall) -> some View {
        modifier(CourseCardBackground(strong: strong, wall: wall))
    }
}

// MARK: - Zen 版式（v5）：区块标签 / 数值格，替代"卡片套卡片"的重排版

/// 区块小标签：小号加字距的墨灰文字——分节的最高语法（不再垫色块）。
/// 全 App 唯一的区块标签配方（此前五套并存，已归一）
struct ZenSectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: DS.FontSize.footnote, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(DS.muted)
    }
}

/// Zen 数值格：一个大数字 + 一行小标签，无卡无底（概览条用，格间发丝线分隔）
struct ZenMetric: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 5) {
            Text(value)
                .font(.system(size: DS.FontSize.metric, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DS.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: DS.FontSize.caption, weight: .medium))
                .foregroundStyle(DS.muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 历史英雄卡双层托盘：扁平体系并入单层卡片，改为纯透传（旧调用点零迁移）
struct CourseHeroShell: ViewModifier {
    func body(content: Content) -> some View { content }
}

/// 课程页主按钮：与 Duo 主按钮同一套键帽语言（保留 compact/glow 旧签名）
struct CourseButtonStyle: ButtonStyle {
    var color: Color = Star.aurora
    var textColor: Color = DS.onFill
    var compact = false
    var glow = true

    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: compact ? 13 : 14, weight: .semibold))
            .foregroundStyle(textColor)
            .padding(.horizontal, compact ? 16 : 8)
            .padding(.vertical, compact ? 7 : 8)
            .modifier(KeycapChrome(pressed: pressed, hovered: hovered,
                                   face: color,
                                   edge: color.darkened(0.24),
                                   cornerRadius: compact ? 7 : 8,
                                   lipDepth: compact ? 2.5 : 3))
            .cursor(.pointingHand)
            .onHover { hovered = $0 }
    }
}

/// 主 CTA 标签：尾部箭头嵌进小圆底座，悬停时微移 + 微放大
struct CourseCTALabel: View {
    let title: String
    var icon: String = "arrow.right"
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(DS.onFill.opacity(0.95))
                .frame(width: 21, height: 21)
                .background(Circle().fill(DS.onFill.opacity(0.15)))
                .offset(x: hovered ? 1.5 : 0, y: hovered ? -0.5 : 0)
                .scaleEffect(hovered ? 1.07 : 1)
        }
        .onHover { hovered = $0 }
        .animation(Motion.pop, value: hovered)
    }
}

/// 紧凑星级：已得金色 / 未得浅灰——奖励语义只用金一处
/// （未得星用 faint 而非 line：发丝线色在纸/夜两种底上都接近隐形）
struct CourseStarsView: View {
    let stars: Int
    var count = 3
    var size: CGFloat = 10

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { i in
                Image(systemName: i < stars ? "star.fill" : "star")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(i < stars ? DS.gold : DS.faint)
            }
        }
        .accessibilityLabel("\(stars) 颗星（满分 \(count)）")
    }
}

// MARK: - 进度条 / 统计瓦片 / 分段选择器

/// 分段进度条：分隔线色轨道，变化时弹簧过渡
struct DuoProgress: View {
    let value: Double
    var color: Color = Duo.green
    var height: CGFloat = 14
    var track: Color? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track ?? DS.divider)
                if value > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(height, geo.size.width * CGFloat(min(max(value, 0), 1))))
                }
            }
        }
        .frame(height: height)
        .animation(Motion.smooth, value: value)
    }
}

/// 统计瓦片：标准卡片 + 淡染图标 + 大数字（数字永远是墨色，色相只留给图标语义）
struct DuoStatTile: View {
    let icon: String
    let value: String
    let label: String
    let color: Color
    var wall: Color = Star.cardWall
    /// 数字字号：练习中的实时数字给大档，其余默认
    var valueSize: CGFloat = DS.FontSize.metric
    /// 数值变化时 numericText 滚动过渡（只给实时刷新的瓦片开）
    var animatesValue = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7).fill(color.opacity(0.10)))
                Text(label)
                    .font(.system(size: DS.FontSize.caption, weight: .medium))
                    .foregroundStyle(DS.muted)
            }
            Text(value)
                .font(.system(size: valueSize, weight: .semibold))
                .monospacedDigit()
                .contentTransition(animatesValue ? .numericText() : .identity)
                .foregroundStyle(DS.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .courseCard()
        .animation(animatesValue ? Motion.smooth : nil, value: value)
    }
}

/// 分段选择器：暖纸托盘 + 选中墨色药丸（替代原生 .segmented 的 Aqua 银灰）。
/// tint 缺省 = 墨色药丸（标签随主题换 onFill：星空下墨丸是浅色，白字会沉底）；
/// 传物件色（书架词包色等不随外观翻转的中饱和色）时标签保持白字
struct DuoSegmentedPicker<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    selection = option
                } label: {
                    Text(label(option))
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? (tint == nil ? DS.onFill : .white) : DS.muted)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background {
                            // 选中段 = 迷你键帽（与按钮同一物理语言；壁 = 渐变内描边，
                            // 随面层曲率走，不会像 offset 唇边那样在胶囊两端露出"耳朵"；
                            // 接触影 = 底缘下方模糊条，同 KeycapChrome，越不了顶）
                            if selected {
                                let base = tint ?? DS.ink
                                let wall = base.darkened(0.3)
                                Capsule()
                                    .fill(LinearGradient(colors: [base.lightened(0.08), base],
                                                         startPoint: .top, endPoint: .bottom))
                                    .overlay(
                                        Capsule().strokeBorder(
                                            LinearGradient(colors: [wall.opacity(0), wall],
                                                           startPoint: .top, endPoint: .bottom),
                                            lineWidth: 2.5)
                                    )
                                    .background(alignment: .bottom) {
                                        Capsule()
                                            .fill(Color.black.opacity(0.06))
                                            .frame(height: 4)
                                            .padding(.horizontal, 5)
                                            .blur(radius: 2)
                                            .offset(y: 3)
                                    }
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .cursor(.pointingHand)
            }
        }
        .padding(3)
        .background(Capsule().fill(DS.canvas))
        .overlay(Capsule().strokeBorder(DS.line, lineWidth: 1))
        .animation(Motion.press, value: selection)
    }
}

// MARK: - 旧主题兼容层

enum Theme {
    /// 全部走计算 var 实时解析（static let 会把首访时的主题值冻结，
    /// 外观切换后不再跟随——星空模式练习场纸底事故的根因）
    static var background: Color { DS.canvas }
    static var card: Color { DS.surface }
    static var keycap: Color { DS.surface }
    static var accent: Color { DS.accent }
    static var textPrimary: Color { DS.ink }
    static var textDim: Color { DS.muted }

    /// 手指配色（成长页指法条）：与 FingerPalette 同一套陶土低饱和系
    static func fingerColor(_ finger: Finger) -> Color {
        FingerPalette.color(finger)
    }
}

// MARK: - 颜色工具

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

    /// 向黑色混合（按沉态、描边）
    func darkened(_ amount: CGFloat = 0.16) -> Color {
        mixed(with: .black, amount)
    }

    /// sRGB 线性插值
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

/// 可点行悬停反馈：悬停垫浅底 + 手型光标 + 0.12s 过渡。
/// 设置页/家长区等 `.plain` 按钮行的统一悬停语言（此前整页无可点反馈）
extension View {
    func rowHover(cornerRadius: CGFloat = DS.Radius.chip) -> some View {
        modifier(RowHover(cornerRadius: cornerRadius))
    }
}

private struct RowHover: ViewModifier {
    let cornerRadius: CGFloat
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(hovered ? DS.hover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
            .onHover { hovered = $0 }
            .cursor(.pointingHand)
            .animation(Motion.hover, value: hovered)
    }
}
