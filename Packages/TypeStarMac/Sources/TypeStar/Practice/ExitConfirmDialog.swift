import SwiftUI

// MARK: - 退出练习确认弹窗（自绘）
// 系统 confirmationDialog 的银灰样式与「Zen 纸墨」体系脱节（评审点：粗糙）。
// 弹窗属浮起层——全 App 允许阴影的三类物件之一：纸面白卡 + 发丝线 + 悬浮投影。
// 小星压阵（gentle 表情 = 陪伴/鼓励语义位）把"要走吗"问得像挽留；行动配色
// 遵循语义纪律：叶绿实色给「继续练习」（弹窗的本意就是保护这局成绩），
// 陶土软底给「退出」作警示，不再是系统弹窗里红按钮最抢眼的反向诱导。
// 幕布点按与 Esc/回车都落在"继续"上（键盘手滑的挽留通道），退出只能点按。
// 弹窗期间引擎与场景由调用方冻结（PracticeView 对 confirmExit 的 onChange）。

/// 弹窗意图：退出（可附带「结算已完成部分」）或重开（丢本局进度重来）
enum PracticeDialogIntent {
    case exit
    case restart
}

struct ExitConfirmDialog: View {
    @Binding var isPresented: Bool
    /// 本局进度（0...1，打开瞬间的引擎快照）：给"走不走"一个看得见的筹码
    let progress: Double
    let onContinue: () -> Void
    let onExit: () -> Void
    /// 意图（默认退出）。重开只丢进度不离开练习场，文案随之变化
    var intent: PracticeDialogIntent = .exit
    /// 退出时可选中途结算：已完成的部分照常入账（星级按当前 CPM/准确率折算），
    /// 长句课/基准局打到一半不再全损。由调用方判定门槛（如进度 ≥ 40%）
    var canSettle: Bool = false
    var onSettle: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isPresented {
                backdrop
                card
            }
        }
        .animation(reduceMotion ? Motion.flash : Motion.pop, value: isPresented)
    }

    /// 幕布：压暗全场（与焦点遮罩同一深浅语言），点按 = 留下来
    private var backdrop: some View {
        Rectangle()
            .fill(Color.black.opacity(0.45))
            .contentShape(Rectangle())
            .onTapGesture(perform: stay)
            .accessibilityHidden(true)
            .transition(.opacity)
    }

    private var card: some View {
        VStack(spacing: 0) {
            Text(intent == .exit ? "退出练习？" : "重新开始？")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(DS.ink)
            Text(intent == .exit
                 ? "这一局还没有打完，退出后成绩不会记录。"
                 : "本局还没有打完，重新开始会清零这一局的进度。")
                .font(.system(size: 13))
                .foregroundStyle(DS.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 6)

            progressBlock
                .padding(.top, 14)

            VStack(spacing: 9) {
                Button(action: stay) {
                    HStack(spacing: 8) {
                        Text("继续练习")
                        KeyCap("esc")
                    }
                }
                .buttonStyle(DuoButtonStyle(color: DS.accent))

                if intent == .exit, canSettle, let onSettle {
                    Button(action: settleAndExit) {
                        Text("结算已完成部分（\(Int((progress * 100).rounded()))%）并退出")
                    }
                    // goldSoft 是"软色反相"令牌（纸面浅/星空深），DuoButtonStyle 默认的
                    // onFill 文字（纸面白/星空黑）两种外观下都会沉进底色；
                    // warning 同属暖金系且双向对比达标（纸面 ≈4.9:1 / 星空 ≈6.5:1）
                    .buttonStyle(DuoButtonStyle(color: DS.goldSoft,
                                                edge: DS.gold.opacity(0.35),
                                                textColor: DS.warning))
                }

                Button(action: quit) {
                    Text(intent == .exit ? "退出（本局不保存）" : "重新开始（本局不保存）")
                }
                .buttonStyle(SoftDangerButtonStyle())
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 22)
        // 顶部 48 = 小星下半身探入卡内的深度 + 呼吸位
        .padding(.top, 48)
        .padding(.bottom, 20)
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
        .overlay(alignment: .top) {
            // 小星坐在卡沿上（一半在卡外）：overlay 不占布局，标题让位即可。
            // alert 惊讶脸贴合「诶，要走了？」的挽留语境；reduceMotion 下
            // DotsMascotView 定格起始帧，动画自动停
            DotsMascotView(pose: .alert, paused: reduceMotion)
                .frame(width: 74, height: 74)
                .offset(y: -37)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("退出练习确认")
        .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
    }

    /// 本局进度小卡：Zen 数值语法（纸底内衬 + 小标签 + 数字），条形复用 DuoProgress
    private var progressBlock: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("本局进度")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(DS.muted)
                Spacer()
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DS.ink)
            }
            DuoProgress(value: progress, height: 7)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(DS.canvas))
    }

    private func stay() {
        isPresented = false
        onContinue()
    }

    private func quit() {
        isPresented = false
        onExit()
    }

    /// 中途结算：先收弹窗再交给调用方（触发引擎 finish → 正常结算链）
    private func settleAndExit() {
        isPresented = false
        onSettle?()
    }
}

/// 实色键位小帽（主按钮内的 esc 提示）：按钮填充色的同系白/墨，双外观自适配
private struct KeyCap: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(DS.onFill.opacity(0.85))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(DS.onFill.opacity(0.16)))
    }
}

/// 陶土软底按钮（破坏性次动作）：dangerSoft 面 + danger 字，按沉同 Duo 语言
private struct SoftDangerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DS.danger)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(configuration.isPressed ? DS.dangerSoft.darkened(0.06) : DS.dangerSoft)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
