import SwiftUI

// MARK: - 通用确认弹窗（Zen 纸墨材质）
// 系统 confirmationDialog 的银灰样式与「Zen 纸墨」体系脱节（同 ExitConfirmDialog
// 的立项理由）——破坏性确认全 App 只此一种材质：纸面白卡 + 发丝线 + 悬浮投影，
// 行动配色遵循语义纪律（陶土软底给破坏动作，白瓷键帽给取消）。
// 练习场 ExitConfirmDialog 因带进度筹码与吉祥物挽留位仍是独立实现；本组件
// 承载"纯确认"形态（移除词书 / 删除档案等）。
// 用法：挂在窗口级容器上，文案在出现瞬间快照——父层确认后立刻清空 pending
// 状态时，出场动画不会闪现空文案。

struct ZenConfirmDialog: View {
    /// 弹窗文案（闭包供给：父层 pending 状态尚在时才可读）
    let copy: () -> Copy
    /// true = 确认按钮走陶土软底（破坏性）；false = 叶绿主键帽
    var destructive = true
    let onConfirm: () -> Void
    let onCancel: () -> Void
    @Binding var isPresented: Bool

    struct Copy {
        var title: String
        var message: String
        var confirmTitle: String
    }

    @State private var snapshot: Copy?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isPresented {
                backdrop
                card
            }
        }
        .animation(reduceMotion ? Motion.flash : Motion.pop, value: isPresented)
        .onChange(of: isPresented) { _, presented in
            if presented { snapshot = copy() }
        }
        .onAppear {
            if isPresented, snapshot == nil { snapshot = copy() }
        }
    }

    /// 幕布：压暗全场，点按 = 取消
    private var backdrop: some View {
        Rectangle()
            .fill(Color.black.opacity(0.45))
            .contentShape(Rectangle())
            .onTapGesture(perform: cancel)
            .accessibilityHidden(true)
            .transition(.opacity)
    }

    private var card: some View {
        let c = snapshot ?? copy()
        return VStack(spacing: 0) {
            Text(c.title)
                .font(.system(size: DS.FontSize.title, weight: .bold))
                .foregroundStyle(DS.ink)
                .multilineTextAlignment(.center)
            Text(c.message)
                .font(.system(size: DS.FontSize.body))
                .foregroundStyle(DS.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 6)

            VStack(spacing: 9) {
                if destructive {
                    // 键盘安全取向：破坏性弹窗回车落在「取消」（键盘手滑不致误删），
                    // 非破坏性弹窗回车 = 确认；Esc 恒为取消
                    Button(action: confirm) { Text(c.confirmTitle) }
                        .buttonStyle(AnyButtonStyleDestructive())
                    Button(action: cancel) { Text("取消") }
                        .buttonStyle(DuoSecondaryButtonStyle())
                        .keyboardShortcut(.escape, modifiers: [])
                        .keyboardShortcut(.return, modifiers: [])
                } else {
                    Button(action: confirm) { Text(c.confirmTitle) }
                        .buttonStyle(AnyButtonStylePrimary())
                        .keyboardShortcut(.return, modifiers: [])
                    Button(action: cancel) { Text("取消") }
                        .buttonStyle(DuoSecondaryButtonStyle())
                        .keyboardShortcut(.escape, modifiers: [])
                }
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
        .frame(width: 340)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(DS.surface)
                .shadow(color: .black.opacity(0.22), radius: 30, y: 12)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(DS.line, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(c.title)
        .transition(reduceMotion
                    ? AnyTransition.opacity
                    : .asymmetric(insertion: .scale(scale: 0.94).combined(with: .opacity),
                                  removal: .opacity))
    }

    private func confirm() {
        // 回调先于收起：onConfirm 要读父层的 pending 状态，
        // 收起（binding 置 false）会立刻把它清空
        onConfirm()
        isPresented = false
    }

    private func cancel() {
        onCancel()
        isPresented = false
    }
}

/// destructive 分支的按钮样式桥（ButtonStyle 不能三元直选）
private struct AnyButtonStyleDestructive: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SoftDangerButtonStyle().makeBody(configuration: configuration)
    }
}

private struct AnyButtonStylePrimary: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        DuoButtonStyle().makeBody(configuration: configuration)
    }
}
