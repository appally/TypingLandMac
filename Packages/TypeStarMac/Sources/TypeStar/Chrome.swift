import SwiftUI

// MARK: - 窗口 Chrome（统一页头体系）
//
// 交互架构规则（全 App 只有一套，评审按此过检）：
//   1. 原生标题栏隐藏（TypeStarApp 里 windowStyle(.hiddenTitleBar)），
//      窗口 chrome 全部自绘。每一屏的顶行永远是同一个 56pt 页头：
//        根页面  = 品牌 + 模块导航 + 音效 + 档案（MainView.topBar）
//        推入页  = 返回 + 页面标题 + 尾部动作（PageHeader）
//        练习局  = 退出练习 + 会话标题 + 进度 + 动作（PageHeader，由练习场自绘）
//      页头高度因此全 App 恒定，推入/弹出不再出现"标题区忽高忽低"。
//   2. 返回入口全 App 只有一个：页头左侧「‹ 去向」按钮（Esc 等效）。
//      页内不再出现第二套返回链接，系统标题栏也不再出现系统返回按钮。
//   3. 页头背景即窗口拖拽区（红绿灯悬浮其上，左侧留 Chrome.leadingInset 安全区）。

enum Chrome {
    /// 红绿灯安全区：交通灯组宽约 54pt + 呼吸空隙
    static let leadingInset: CGFloat = 78
    /// 页头行高：根页 / 推入页 / 练习局三态同高
    static let headerHeight: CGFloat = 56
    /// 模块根页（练习/星乐场/书房/成长）的内容列宽度与左右界格：
    /// 四页共用同一列宽，切 Tab 时内容左右边缘不跳。取 900 是书房的
    /// 词书网格（adaptive 168）保持 4 列的下限；窗口最小宽 1180 下仍居中留白
    static let contentWidth: CGFloat = 900
    static let contentGutter: CGFloat = 32
}

/// 窗口拖拽热区：贴在页头背景上的透明 NSView。
/// 命中它即拖动窗口（mouseDownCanMoveWindow），前景的 SwiftUI 控件照常点击——
/// NSHostingView 对非交互内容（色块/文字）不截留事件，事件落到这层即可拖窗。
struct ChromeDragRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DragView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        // 命中此视图的鼠标按下即发起窗口拖动（NSView 的拖窗判定属性）
        override var mouseDownCanMoveWindow: Bool { true }
    }
}

/// 页头返回按钮：chevron + 去向标签，悬停出浅底。全 App 唯一的返回入口。
/// escHint = 是否挂 Esc 快捷键并提示；练习场自己接管 Esc（开打后先弹确认），
/// 那里传 false 避免同一按键两条通路。
struct ChromeBackButton: View {
    /// 去向名（如「书架」「小星之家」）或动作名（如「退出练习」）
    let label: String
    let action: () -> Void
    var escHint: Bool = true
    /// 悬停提示覆盖（nil = 按 label 生成）
    var helpText: String? = nil

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                Text(label)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(hovered ? DS.ink : DS.muted)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Capsule().fill(hovered ? DS.hover : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .cursor(.pointingHand)
        .onHover { hovered = $0 }
        .animation(Motion.hover, value: hovered)
        .help(helpText ?? "返回\(label)\(escHint ? " (Esc)" : "")")
        .modifier(BackEscapeShortcut(active: escHint, action: action))
    }

    /// Esc 快捷键条件挂载（不满足时不能 .keyboardShortcut 挂空键帽，会吃掉按键）
    private struct BackEscapeShortcut: ViewModifier {
        let active: Bool
        let action: () -> Void

        func body(content: Content) -> some View {
            if active {
                content.keyboardShortcut(.escape, modifiers: [])
            } else {
                content
            }
        }
    }
}

/// 文本编辑进行中的全局信号：文本框聚焦时 Esc 的系统语义是清空/退出编辑，
/// 页头返回键的 Esc 快捷键必须让位（否则搜篇名按 Esc 直接弹回上一页）。
/// 挂载文本框的页面负责 set(true/false)，页头据此生成 escHint
@MainActor
@Observable
final class TextInputPresence {
    static let shared = TextInputPresence()
    private(set) var isActive = false
    func set(_ active: Bool) { isActive = active }
}

/// 推入页统一页头：返回 + 标题/副标题 + 尾部动作槽。
/// 与 MainView 根页头同高（Chrome.headerHeight）、同一道底部发丝线，
/// 且背景即窗口拖拽区（红绿灯安全区留白由 leadingInset 承担）。
struct PageHeader<Trailing: View>: View {
    let backLabel: String
    var escHint: Bool = true
    var helpText: String? = nil
    let onBack: () -> Void
    let title: String
    var subtitle: String? = nil
    /// true = 标题与副标题排成一行（「标题 · 副标题」）；默认上下两排
    var inlineSubtitle: Bool = false
    var titleColor: Color = DS.ink
    let trailing: Trailing

    init(backLabel: String,
         escHint: Bool = true,
         helpText: String? = nil,
         onBack: @escaping () -> Void,
         title: String,
         subtitle: String? = nil,
         inlineSubtitle: Bool = false,
         titleColor: Color = DS.ink,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.backLabel = backLabel
        self.escHint = escHint
        self.helpText = helpText
        self.onBack = onBack
        self.title = title
        self.subtitle = subtitle
        self.inlineSubtitle = inlineSubtitle
        self.titleColor = titleColor
        self.trailing = trailing()
    }

    @ViewBuilder
    private var titleBlock: some View {
        if inlineSubtitle, let subtitle, !subtitle.isEmpty {
            // 单行：副标题以中点挂在标题后，基线对齐，整块仍是页头唯一的文字重心
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(titleColor)
                Text("·")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.faint)
                Text(subtitle)
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DS.muted)
            }
            .lineLimit(1)
            .truncationMode(.tail)
        } else {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            ChromeBackButton(label: backLabel, action: onBack,
                             escHint: escHint, helpText: helpText)
            titleBlock
            Spacer(minLength: 16)
            trailing
        }
        .padding(.leading, Chrome.leadingInset)
        .padding(.trailing, 20)
        .frame(height: Chrome.headerHeight)
        .frame(maxWidth: .infinity)
        .background {
            // Zen 纸面：页头与内容同用一张暖纸（不再垫白条），只以一道发丝线轻隔；
            // 再垫一层拖拽热区（红绿灯悬于其上）
            DS.canvas
                .overlay(alignment: .bottom) { Rectangle().fill(DS.line).frame(height: 1) }
                .background(ChromeDragRegion())
        }
    }
}
