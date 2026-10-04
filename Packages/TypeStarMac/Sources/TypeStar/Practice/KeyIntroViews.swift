import SwiftUI
import TypeStarCore

// MARK: - 新键介绍屏（TypingClub 式 Key Introduction，无计分）

/// 介绍屏主卡：大键帽 + 指法说明 + 进度；完成态换成庆祝卡
struct KeyIntroArea: View {
    let vm: ArenaViewModel
    let plan: SessionPlan
    let flashWrong: Bool
    let introCompleted: Bool

    @State private var celebrated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // 引擎非 Observable：显式读版本号注册依赖，保证每键必刷——
        // 否则介绍卡冻结在第一个键（键盘亮到 H，卡片还停在 G）
        let _ = vm.version
        let ch = vm.engine.expected
        VStack(spacing: 16) {
            if introCompleted {
                completedIntroCard
                    // 完成卡此前是静态硬切——庆祝时刻补上入场仪式
                    .transition(reduceMotion ? .opacity
                                : .scale(scale: 0.92).combined(with: .opacity))
            } else if let ch, let info = Self.instruction(for: ch, layout: vm.layout) {
                HStack(alignment: .center, spacing: 30) {
                    bigKeycap(ch, info: info)
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(FingerPalette.color(info.finger))
                                .frame(width: 12, height: 12)
                            Text("\(info.hand) · \(info.finger.displayName)")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Duo.text)
                        }
                        Text(info.direction)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Duo.dim)
                        if let anchor = info.anchor {
                            Text("与基准位 \(String(anchor).uppercased()) 同侧——打完手指回家")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Duo.dim)
                        }
                        Text("跟着键盘上的手型敲，不用管速度；完成后自动进入下一课")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Duo.dim.opacity(0.85))
                    }
                }
                VStack(spacing: 6) {
                    Text("第 \(min(vm.engine.unitIndex + 1, vm.engine.units.count)) / \(vm.engine.units.count) 次")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Duo.dim)
                    DuoProgress(value: vm.engine.progressFraction)
                }
            } else {
                Text("热身准备中…")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Duo.dim)
                    .padding(.vertical, 40)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 26)
        .animation(reduceMotion ? Motion.flash : Motion.celebrate, value: introCompleted)
        .onChange(of: introCompleted) { _, done in
            if !done { celebrated = false }   // 下一单元的庆祝重新起跳
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(DS.surface)
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(flashWrong ? DS.danger : DS.line, lineWidth: 1))
                .animation(Motion.flash, value: flashWrong)
        )
    }

    /// 大键帽：当前要认识/敲击的键，指法色描边提示归属。
    /// 空格是看不见内容的键，用「空格」二字代替空白
    private func bigKeycap(_ ch: Character, info: (finger: Finger, hand: String, direction: String, anchor: Character?)) -> some View {
        let fingerColor = FingerPalette.color(info.finger)
        let label = Self.keycapLabel(ch)
        return VStack(spacing: 6) {
            Text(label)
                .font(.system(size: label.count > 1 ? 38 : 56, weight: .semibold))
                .foregroundStyle(Duo.text)
            Text(info.hand)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(fingerColor)
        }
        .frame(width: 118, height: 118)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(fingerColor.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(fingerColor, lineWidth: 3)
        )
    }

    /// 键帽显示文案：空格显示「空格」，其余显示字符本身
    static func keycapLabel(_ ch: Character) -> String {
        ch == " " ? "空格" : String(ch)
    }

    /// 完成庆祝卡（1.5s 后自动续课，见 PracticeView 的 task(id: introCompleted)）
    private var completedIntroCard: some View {
        // 单元是轮流单键（f j f j …），去重后得到本课认识的键
        let chars = plan.units.joined().reduce(into: "") { seed, c in
            if !seed.contains(c) { seed.append(c) }
        }
        let names = chars.map { Self.keycapLabel($0).uppercased() }.joined(separator: "、")
        return VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(Duo.green)
                .scaleEffect(celebrated ? 1 : 0.4)
                .onAppear {
                    guard !celebrated else { return }
                    withAnimation(reduceMotion ? nil : Motion.celebrate.delay(0.08)) {
                        celebrated = true
                    }
                }
            Text("认识了 \(names)！")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Duo.text)
            Text("马上进入正式练习")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Duo.dim)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }

    /// 当前键的指法说明：手指归属 + 相对基准行的方向 + 基准位锚键。
    /// 空格（拇指）与大写/符号（需 Shift）同样是"要认识的键"：空格讲拇指轻敲，
    /// Shift 键提示异侧小指按住再敲——本应用不做同侧 Shift
    static func instruction(for ch: Character, layout: KeyboardLayout)
        -> (finger: Finger, hand: String, direction: String, anchor: Character?)? {
        guard let physical = layout.physicalKey(for: ch) else { return nil }
        let finger = physical.key.fingerKind
        guard finger != .none else { return nil }
        if finger == .thumb {
            return (finger, "双手", "拇指轻轻敲一下最长的键，词与词之间就有了一个空格", nil)
        }
        let rowIdx = layout.rows.firstIndex { $0.contains(physical.key) } ?? 2
        let hand = finger.handSide == .left ? "左手" : "右手"
        // 同手指的基准位锚键（统一走 KeyboardLayout.homeAnchor：食指取物理
        // F/J 凸点位，其余手指标准基准位优先——右食指的锚是 J 不是行内首个 H）
        let anchor = layout.homeAnchor(for: finger)?.character.first
        let direction: String
        switch rowIdx - 2 {
        case 0:
            // 基准排上的伸展键（US 的 G/H、Colemak 的 D/H、Dvorak 的 I/D）：
            // 键在基准排但不是锚位，食指从凸点锚键侧向跨一格。
            // 方向按物理列位推导——字符序在 Colemak/Dvorak 上与物理位不符
            //（Colemak 的 D 在锚键 T 右边一格，但字母序 T > D）
            if anchor == nil || anchor == ch {
                direction = "它就在基准位上，落指即打"
            } else if finger == .leftIndex || finger == .rightIndex, let anchor {
                let row = layout.rows[rowIdx]
                let targetCol = row.firstIndex(of: physical.key)
                let anchorCol = row.firstIndex { $0.character == String(anchor) }
                if let targetCol, let anchorCol, targetCol != anchorCol {
                    direction = targetCol > anchorCol
                        ? "食指从 \(String(anchor).uppercased()) 向右伸展一格，打完回家"
                        : "食指从 \(String(anchor).uppercased()) 向左伸展一格，打完回家"
                } else {
                    direction = "它就在基准位上，落指即打"
                }
            } else {
                direction = "它就在基准位上，落指即打"
            }
        case -1: direction = "从基准位向上伸展一排，打完手指回家"
        case -2: direction = "从基准位向上够到数字行，打完立刻回家"
        case 1: direction = "从基准位向下伸展一排，打完手指回家"
        case 2: direction = "从基准位向下够两排，打完立刻回家"
        default: direction = rowIdx < 2 ? "从基准位向上伸展，打完回家" : "从基准位向下伸展，打完回家"
        }
        // 需要组合 Shift 的字符（大写字母 / ? ! " 等）：异侧小指按住 Shift 再敲
        var full = direction
        if physical.needsShift {
            let shiftSide = finger.handSide == .left ? "右手" : "左手"
            full = "\(shiftSide)小指按住 Shift 不放，同时\(direction)"
        }
        return (finger, hand, full, anchor == ch ? nil : anchor)
    }
}

// MARK: - 介绍课侧栏：指法卡替代统计面板（无计分环境不谈速度）

struct KeyIntroSideCard: View {
    let vm: ArenaViewModel

    var body: some View {
        // 同 KeyIntroArea：读版本号注册依赖，指法卡跟着目标键刷新
        let _ = vm.version
        let ch = vm.engine.expected ?? vm.engine.units.first?.first
        let info = ch.flatMap { KeyIntroArea.instruction(for: $0, layout: vm.layout) }
        return VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                Text("这节课")
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(Duo.dim)
                HStack(spacing: 8) {
                    if let info {
                        Circle()
                            .fill(FingerPalette.color(info.finger))
                            .frame(width: 11, height: 11)
                        Text("\(info.hand) · \(info.finger.displayName)")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Duo.text)
                    }
                }
                if let anchor = info?.anchor {
                    Text("基准位 \(String(anchor).uppercased())")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Duo.dim)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .courseCard()

            VStack(alignment: .leading, spacing: 6) {
                Label("无计分 · 不评星", systemImage: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DS.accent)
                Label("眼睛看屏幕，跟着手型敲", systemImage: "eye")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Duo.dim)
                Label("打错了不用管，跟着亮键重打", systemImage: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Duo.dim)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .courseCard()
        }
        .frame(width: 250)
    }
}
