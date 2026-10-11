import SwiftUI
import TypeStarCore

// MARK: - 家长专区（IA 诊断 P1-6）
// 家长操作此前散落四处：周报在成长页右上角、恢复购买在设置→关于深层、
// 数据导出在成长页底部与设置→数据、隐私政策在关于页家长门之后。
// 本页把这些收拢为一个入口（头像菜单 →「家长专区…」），只做路由与聚合，
// 不复制任何业务逻辑：周报走统一导航栈，设置复用 SettingsView（指定分组），
// 恢复购买直连 BookStore（状态由其 observable 属性回显）。

struct ParentZoneSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    /// 打开家长周报（MainView 负责关 sheet → 落到成长 Tab → 推入周报页）
    let onOpenReport: () -> Void
    /// 打开设置并落定到指定分组
    let onOpenSettings: (SettingsTab) -> Void

    /// 隐私政策外链的家长门（儿童可达的出站链接须过家长验证，与关于页同口径）
    @State private var showingPrivacyGate = false
    /// 恢复购买中（防重复点击）
    @State private var restoring = false

    var body: some View {
        VStack(spacing: 0) {
            // 页头：与设置 sheet 同款规格（标题 + 关闭）
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("家长专区")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Duo.text)
                    Text("周报 · 设置 · 购买 · 数据——家长常用的操作都收在这里")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Duo.dim)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Duo.dim)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("关闭家长专区")
                .help("关闭 (Esc)")
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 20)

            VStack(spacing: 10) {
                row(icon: "chart.line.uptrend.xyaxis", color: Duo.green,
                    title: "家长周报", subtitle: "本周 vs 上周 · 年级达标线",
                    action: onOpenReport)
                row(icon: "gearshape", color: Duo.blue,
                    title: "学习设置", subtitle: "学习目标 · 档案受众 · 年级 · 兴趣档案",
                    action: { onOpenSettings(.learning) })
                row(icon: "externaldrive", color: Duo.orange,
                    title: "数据与词库", subtitle: "存档导出/导入 · 词书管理",
                    action: { onOpenSettings(.data) })
                // 商业化开关关闭（v1.0 全免费）时不展示恢复购买入口
                if BookCatalog.monetizationEnabled {
                    restoreRow
                }
                privacyRow

                if let error = appModel.bookStore.lastError {
                    Text(error)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)

            Spacer(minLength: 0)
        }
        .frame(width: 440)
        .background(CourseStyle.canvas)
        .sheet(isPresented: $showingPrivacyGate) {
            if let url = SettingsView.privacyPolicyURL {
                ParentGateSheet(purpose: "打开浏览器查看隐私政策（将离开应用）") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    // MARK: 行组件

    private func row(icon: String, color: Color, title: String, subtitle: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9).fill(color.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Duo.text)
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Duo.dim)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Duo.dim)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Duo.snow)
                    .shadow(color: .black.opacity(0.05), radius: 6, x: 0, y: 2)
            )
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(CourseStyle.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .cursor(.pointingHand)
    }

    /// 恢复购买行：重装/换机后的排查路径（设置→关于里也有，这是家长第一入口）
    private var restoreRow: some View {
        row(icon: "arrow.clockwise.circle", color: DS.ink,
            title: restoring ? "正在恢复…" : "恢复购买",
            subtitle: appModel.bookStore.entitlements.isEmpty
                ? "重装或换机后找回已购内容"
                : "已有 \(appModel.bookStore.entitlements.count) 项已购内容",
            action: {
                guard !restoring else { return }
                restoring = true
                Task {
                    await appModel.bookStore.restore()
                    restoring = false
                }
            })
    }

    /// 隐私政策行：出站链接过家长门；InfoPlist 未注入时整行隐藏（无外链可去）
    @ViewBuilder
    private var privacyRow: some View {
        if SettingsView.privacyPolicyURL != nil {
            row(icon: "hand.raised", color: Duo.blue,
                title: "隐私政策", subtitle: "数据不出设备 · 周报本地生成",
                action: { showingPrivacyGate = true })
        }
    }
}
