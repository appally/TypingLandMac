import SwiftUI
import TypingLandCore

// MARK: - 虚拟键盘

/// 数据驱动的键盘渲染：期望键琥珀色高亮 + 指法底条，需要 Shift 时左侧 Shift 同步高亮，
/// 刚按下的键闪绿（对）/红（错）。
struct KeyboardView: View {
    let layout: KeyboardLayout
    let expected: Character?
    /// 最近一次物理按键反馈（version 变化驱动闪烁）
    var press: (key: KeyDef, correct: Bool, version: Int)?

    @State private var flashKey: KeyDef?
    @State private var flashCorrect = true

    private var target: (key: KeyDef, needsShift: Bool)? {
        expected.flatMap { layout.physicalKey(for: $0) }
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(layout.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    ForEach(row) { key in
                        KeyCapView(
                            key: key,
                            isExpected: target?.key == key,
                            shiftActive: target?.needsShift == true && key.label == "shift",
                            flashColor: flashKey == key ? (flashCorrect ? .green : .red) : nil
                        )
                    }
                }
            }
            FingerLegend()
                .padding(.top, 10)
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        .onChange(of: press?.version) { _, _ in
            guard let p = press else { return }
            flashKey = p.key
            flashCorrect = p.correct
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(190))
                if flashKey == p.key { flashKey = nil }
            }
        }
    }
}

/// 单个键帽
struct KeyCapView: View {
    let key: KeyDef
    let isExpected: Bool
    let shiftActive: Bool
    var flashColor: Color? = nil

    private let baseSize: CGFloat = 44

    var body: some View {
        VStack(spacing: 2) {
            if key.isSpecial {
                Text(key.label ?? "")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                    .frame(maxWidth: .infinity)
            } else {
                // Shift 变体小字（左上角）
                HStack {
                    Text(key.shift != key.character ? key.shift : "")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textDim)
                    Spacer()
                }
                .frame(height: 12)
                Text(key.character)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(isExpected ? Color.black : Theme.textPrimary)
            }
            Spacer(minLength: 0)
            // 指法色条
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Theme.fingerColor(key.fingerKind))
                .frame(height: 3)
                .padding(.horizontal, 6)
                .opacity(key.fingerKind == .none ? 0 : 1)
        }
        .padding(.vertical, 4)
        .frame(width: baseSize * key.width, height: baseSize)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(fillColor)
                .shadow(color: flashColor ?? .clear, radius: flashColor == nil ? 0 : 7)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(borderColor, lineWidth: borderWidth)
        )
        .scaleEffect(isExpected || shiftActive || flashColor != nil ? 1.06 : 1)
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: isExpected)
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: shiftActive)
        .animation(.spring(response: 0.15, dampingFraction: 0.5), value: flashColor != nil)
    }

    private var borderWidth: CGFloat {
        if flashColor != nil { return 3 }
        return isExpected ? 2.5 : (shiftActive ? 2 : 0.5)
    }

    private var fillColor: Color {
        if isExpected { return Theme.accent }
        if shiftActive { return Theme.accent.opacity(0.55) }
        if key.isSpecial { return Theme.card.opacity(0.7) }
        return Theme.keycap
    }

    private var borderColor: Color {
        if let flashColor { return flashColor }
        if isExpected { return Theme.accent }
        if shiftActive { return Theme.accent.opacity(0.8) }
        return Color.white.opacity(0.08)
    }
}

/// 指法图例
struct FingerLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            ForEach([Finger.leftPinky, .leftRing, .leftMiddle, .leftIndex, .thumb,
                     .rightIndex, .rightMiddle, .rightRing, .rightPinky], id: \.self) { finger in
                HStack(spacing: 5) {
                    Circle()
                        .fill(Theme.fingerColor(finger))
                        .frame(width: 9, height: 9)
                    Text(finger.displayName)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textDim)
                }
            }
        }
    }
}
