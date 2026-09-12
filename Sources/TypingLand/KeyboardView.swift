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
        VStack(spacing: 5) {
            // 过滤布局数据里的纯占位行（如 US 布局曾有的 13u 空键行）
            let renderableRows = layout.rows.filter { row in
                row.contains { !$0.character.isEmpty || $0.label != nil }
            }
            ForEach(Array(renderableRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 5) {
                    ForEach(row.filter { !$0.character.isEmpty || $0.label != nil }) { key in
                        KeyCapView(
                            key: key,
                            isExpected: target?.key == key,
                            shiftActive: target?.needsShift == true && key.label == "shift",
                            flashColor: flashKey == key ? (flashCorrect ? Duo.green : Duo.red) : nil
                        )
                    }
                }
            }
            FingerLegend()
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)   // 卡片撑满列宽，与上方练习区边缘对齐（键位居中）
        .padding(.vertical, 14)
        .padding(.horizontal, 20)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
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

/// 单个键帽（多邻国浅色键：白面 + 灰描边 + 硬阴影唇边；期望键蓝色）
struct KeyCapView: View {
    let key: KeyDef
    let isExpected: Bool
    let shiftActive: Bool
    var flashColor: Color? = nil

    private let baseSize: CGFloat = 40

    /// 功能键：无字符的键（shift/delete…），以及空格（character 为空格但有 label）
    private var isSpecialKey: Bool {
        key.isSpecial || (key.label?.isEmpty == false)
    }

    var body: some View {
        VStack(spacing: 2) {
            if isSpecialKey {
                Text(key.label ?? "")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Duo.dim)
                    .frame(maxWidth: .infinity)
            } else {
                // Shift 变体小字（左上角）
                HStack {
                    Text(key.shift != key.character ? key.shift : "")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Duo.lockedIcon)
                    Spacer()
                }
                .frame(height: 12)
                Text(key.character)
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(isExpected ? .white : Duo.text)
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
            RoundedRectangle(cornerRadius: 8)
                .fill(fillColor)
                .shadow(color: shadowColor, radius: 0, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(borderColor, lineWidth: 2)
        )
        .scaleEffect(isExpected || shiftActive || flashColor != nil ? 1.06 : 1)
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: isExpected)
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: shiftActive)
        .animation(.spring(response: 0.15, dampingFraction: 0.5), value: flashColor != nil)
    }

    private var fillColor: Color {
        if let flashColor { return flashColor.opacity(0.18) }
        if isExpected { return Duo.blue }
        if shiftActive { return Duo.blue.opacity(0.35) }
        if isSpecialKey { return Color(hex: "#F1F1F5") }
        return Duo.snow
    }

    private var borderColor: Color {
        if let flashColor { return flashColor }
        if isExpected { return Duo.blue }
        if shiftActive { return Duo.blue.opacity(0.7) }
        return Duo.border
    }

    private var shadowColor: Color {
        if let flashColor { return flashColor.opacity(0.5) }
        if isExpected { return Duo.blueEdge }
        return Duo.border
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
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Duo.dim)
                }
            }
        }
    }
}
