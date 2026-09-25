import SwiftUI
import TypeStarCore

/// 掌握度分级 → 界面色/文案（热力图小圆点 + 图例共用）
extension MasteryLevel {
    var duoColor: Color {
        switch self {
        case .mastered: return Duo.green
        case .warming: return Duo.yellow
        case .weak: return Duo.red
        }
    }
    var label: String {
        switch self {
        case .mastered: return "达标"
        case .warming: return "练习中"
        case .weak: return "待加强"
        }
    }
}

// MARK: - 虚拟键盘

/// 数据驱动的键盘渲染。教学层：
///   1. 期望键蓝色高亮 + 呼吸脉动；需要 Shift 时按"异侧手势"只亮一个 Shift（右手键 → 左 Shift）；
///   2. 指法色域：键帽 13% 手指色打底，左右手分区一眼可读，降低对图例的依赖；
///   3. 基准键锚点：期望键不在主键行时，同手指的基准键以手指色描边点亮，提示"手指回家"；
///   4. f / j 显示实体键盘的凸点横条（触觉锚位标记）；
///   5. 刚按下的键键帽下沉闪绿（对）/红（错）；传入 mastery 时键帽右上角显示掌握度热力点。
/// 视觉层：键帽为双层硬唇边结构（面 + 下沉底座，多邻国 3D 按钮），键宽随卡片宽度
/// 响应式缩放（数据每行恒为 15 单位，正好铺满），数字/符号键采用"上符号下主字"的实体键帽排布。
struct KeyboardView: View {
    let layout: KeyboardLayout
    let expected: Character?
    /// 最近一次物理按键反馈（version 变化驱动闪烁）
    var press: (key: KeyDef, correct: Bool, version: Int)?
    /// 键位掌握度热力（跨局双字计时 → 分级）；空 = 不显示热力层
    var mastery: [Character: MasteryLevel] = [:]
    /// 手型引导覆盖层档位（off = 不渲染；both/left/right = 渲染对应的手）
    var handGuide: HandGuideMode = .off

    /// 键间距；键帽基准尺寸由卡片宽度反推（1u = 一个字母键宽）
    private let gap: CGFloat = 6
    /// 键帽尺寸上下限：窄窗口不挤成一团，宽窗口不无限膨胀；
    /// 上限给大些——键帽是这个应用的核心教具，桌面大窗口下越大越好认
    private static let unitRange: ClosedRange<CGFloat> = 34...60

    @State private var flashKey: KeyDef?
    @State private var flashCorrect = true
    /// 键帽行内容实测高（宽度 → unit → 行高是单向纯函数，不会形成布局反馈回路）
    @State private var contentHeight: CGFloat = 0

    private var target: (key: KeyDef, needsShift: Bool)? {
        expected.flatMap { layout.physicalKey(for: $0) }
    }

    /// 过滤布局数据里的纯占位行（如 US 布局曾有的 13u 空键行）
    private var renderableRows: [[KeyDef]] {
        layout.rows.filter { row in
            row.contains { !$0.character.isEmpty || $0.label != nil }
        }
    }

    /// 主键行（数据驱动：任何布局的第 3 物理行都是触打基准行）
    private var homeRowKeys: [KeyDef] {
        layout.rows.count >= 3 ? layout.rows[2] : []
    }

    /// 期望键的"基准键锚点"：主键行里该手指的落座键位（拇指 → 空格）。
    /// 优先按规范基准键位（a s d f / j k l ;）匹配——同一手指在主键行可能有多个键
    /// （如右食指同时覆盖 h 与 j），落座键才是手指的"家"；其它布局回退到"同手指且非期望键"。
    private var anchorKey: KeyDef? {
        guard let target else { return nil }
        let finger = target.key.fingerKind
        if finger == .thumb {
            return layout.rows.flatMap { $0 }.first { $0.character == " " }
        }
        guard finger != .none else { return nil }
        let homeChars: Set<String> = ["a", "s", "d", "f", "j", "k", "l", ";"]
        return homeRowKeys.first { homeChars.contains($0.character) && $0.fingerKind == finger }
            ?? homeRowKeys.first { $0.fingerKind == finger && $0 != target.key }
    }

    /// 需要 Shift 时应按下的那个 Shift：异侧小指负责 Shift（左手键 → 右 Shift，反之左 Shift）
    private var activeShiftKey: KeyDef? {
        guard let target, target.needsShift else { return nil }
        let shifts = layout.rows.flatMap { $0 }.filter { $0.label == "shift" }
        guard !shifts.isEmpty else { return nil }
        let isLeftHandKey: Bool
        switch target.key.fingerKind {
        case .leftPinky, .leftRing, .leftMiddle, .leftIndex: isLeftHandKey = true
        default: isLeftHandKey = false
        }
        return shifts.count >= 2 ? (isLeftHandKey ? shifts.last : shifts.first) : shifts.first
    }

    /// 卡片内容宽 → 键帽基准尺寸。最宽行的键数决定间隙数，总单位数（US 布局恒为 15）决定每单位宽。
    static func keyUnit(contentWidth: CGFloat, rows: [[KeyDef]], gap: CGFloat) -> CGFloat {
        guard let widestKeyCount = rows.map(\.count).max(),
              let widestUnits = rows.map({ $0.map(\.width).reduce(0, +) }).max(), widestUnits > 0
        else { return 44 }
        let natural = (contentWidth - CGFloat(widestKeyCount - 1) * gap) / CGFloat(widestUnits)
        return min(max(natural, unitRange.lowerBound), unitRange.upperBound)
    }

    var body: some View {
        // 宽度直接读布局提案：背景测量方案（旧 WidthReader）量的是"已按上一轮 unit
        // 排好的固定键帽行"，窗口先宽后窄时 unit 回不去（单向棘轮），整页会溢出裁切
        GeometryReader { geo in
            let unit = Self.keyUnit(contentWidth: geo.size.width, rows: renderableRows, gap: gap)
            VStack(spacing: gap) {
                // 手型层盖在键帽上方（半透明轮廓不遮字符），坐标系与键位公式一致；
                // clipped 让手型剪影在键盘卡下缘截断，不会漫到图例行
                rowStack(unit: unit)
                    .overlay(alignment: .top) {
                        if !handGuide.sides.isEmpty {
                            HandsOverlayView(rows: renderableRows,
                                             containerWidth: geo.size.width,
                                             unit: unit,
                                             gap: gap,
                                             target: target,
                                             sides: handGuide.sides)
                        }
                    }
                    .clipped()
                legendRow
                    .padding(.top, 6)
            }
            .frame(width: geo.size.width, alignment: .top)   // 行内键帽固定宽，整体随提案居中
            .background(
                GeometryReader { inner in
                    Color.clear
                        .onAppear { contentHeight = inner.size.height }
                        .onChange(of: inner.size.height) { _, h in contentHeight = h }
                }
            )
        }
        .frame(height: max(contentHeight, 1))   // 高度跟内容：GeometryReader 本身纵向贪婪，必须钉住
        .padding(.vertical, 12)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity)   // 卡片撑满列宽，与上方练习区边缘对齐（键位居中）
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

    /// 键帽行堆叠（手型覆盖层的挂载点）
    private func rowStack(unit: CGFloat) -> some View {
        VStack(spacing: gap) {
            ForEach(Array(renderableRows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: gap) {
                    // 左右 Shift 的 label 相同（KeyDef.id 冲突），改用行内下标做身份
                    ForEach(Array(row.enumerated()).filter { !$0.element.character.isEmpty || $0.element.label != nil }, id: \.offset) { _, key in
                        KeyCapView(
                            key: key,
                            unit: unit,
                            isExpected: target?.key == key,
                            shiftActive: activeShiftKey == key,
                            flashColor: flashKey == key ? (flashCorrect ? Duo.green : Duo.red) : nil,
                            isAnchor: anchorKey == key,
                            isHomeBump: key.character == "f" || key.character == "j",
                            masteryLevel: key.character.first.flatMap { mastery[$0] }
                        )
                    }
                }
                .frame(maxWidth: .infinity)   // 短行（如空格行）居中
            }
        }
    }

    /// 单行图例：左手 | 拇指 | 右手（触打分组）＋ 有热力数据时的掌握度分级
    private var legendRow: some View {
        HStack(spacing: 16) {
            FingerLegend()
            if !mastery.isEmpty {
                Rectangle()
                    .fill(Duo.border)
                    .frame(width: 1.5, height: 16)
                masteryLegend
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// 热力图例：● 达标 ● 练习中 ● 待加强（基于双字计时 vs 目标速度）
    private var masteryLegend: some View {
        HStack(spacing: 14) {
            ForEach([MasteryLevel.mastered, .warming, .weak], id: \.self) { level in
                HStack(spacing: 5) {
                    Circle().fill(level.duoColor).frame(width: 9, height: 9)
                    Text(level.label)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Duo.dim)
                }
            }
        }
    }
}

// MARK: - 键盘手指配色

/// 键盘专用的手指配色：比 Theme.fingerColor（成长页指法条在用）更鲜亮的多邻国色系。
/// 键帽要靠 15% 左右的洗色读出色相，原版低饱和色洗完会发灰显脏。
enum FingerPalette {
    static func color(_ finger: Finger) -> Color {
        switch finger {
        case .leftPinky:   return Color(hex: "#B26CEB")   // 紫
        case .leftRing:    return Color(hex: "#3AA9E8")   // 蓝
        case .leftMiddle:  return Color(hex: "#22C3AB")   // 青
        case .leftIndex:   return Color(hex: "#58CC02")   // 绿
        case .rightIndex:  return Color(hex: "#FFA800")   // 橙黄
        case .rightMiddle: return Color(hex: "#FF7A2E")   // 橙
        case .rightRing:   return Color(hex: "#FF4B4B")   // 红
        case .rightPinky:  return Color(hex: "#EF5FD1")   // 品红
        case .thumb:       return Color(hex: "#A8ADB4")   // 灰
        case .none:        return Color(hex: "#CBD3DC")
        }
    }
}

extension Color {
    /// 以不透明色返回「self 以 opacity 叠在白底上」的合成结果。
    /// 键帽面色必须不透明：唇边底座是与键面同尺寸的整块灰矩形，
    /// 半透明洗色会透出唇边灰，整块键盘发灰发脏。
    func flattenedOnWhite(opacity: Double) -> Color {
        guard let ns = NSColor(self).usingColorSpace(.sRGB) else { return self }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getRed(&r, green: &g, blue: &b, alpha: &a)
        let o = a * opacity
        func mix(_ c: CGFloat) -> Double { Double(c * o + (1 - o)) }
        return Color(red: mix(r), green: mix(g), blue: mix(b))
    }
}

/// 读取父视图给出的宽度（键盘卡片内宽），驱动键帽响应式缩放。
/// GeometryReader 本体会贪婪抢占高度，这里藏在 background 里只测量不参与布局。
/// 期望键的呼吸脉动：只对当前目标键启动 repeatForever 动画，其余键零开销
private struct ExpectedPulse: ViewModifier {
    let active: Bool
    @State private var up = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(active ? (up ? 1.045 : 1.0) : 1.0)
            .onAppear {
                if active { start() }
            }
            .onChange(of: active) { _, isOn in
                if isOn { start() } else { up = false }
            }
    }

    private func start() {
        up = false
        withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) {
            up = true
        }
    }
}

/// 单个键帽：双层硬唇边结构——白色/指法色"面"叠在下沉 3.5pt 的"底座"上，
/// 是实体键的侧壁隐喻；按下时面下沉、底座回缩，像真的敲了一下。
struct KeyCapView: View {
    let key: KeyDef
    /// 键帽基准尺寸（宽 = unit × 键宽单位，高 = unit），字体/圆角全部随其缩放
    let unit: CGFloat
    let isExpected: Bool
    let shiftActive: Bool
    var flashColor: Color? = nil
    /// 基准键锚点高亮（同手指的主键行键位，手指色描边 + 浅色域）
    var isAnchor: Bool = false
    /// 实体键盘凸点标记（f / j 的触觉锚位）
    var isHomeBump: Bool = false
    /// 键位掌握度热力点（右上角小圆点，仅字母键显示）
    var masteryLevel: MasteryLevel? = nil

    private var fingerColor: Color { FingerPalette.color(key.fingerKind) }

    /// 功能键：无字符的键（shift/delete…），以及空格（character 为空格但有 label）
    private var isSpecialKey: Bool {
        key.isSpecial || (key.label?.isEmpty == false)
    }

    /// 数字/符号键的 Shift 变体（1→!）。字母键的大小写变体是噪音，不显示。
    private var hasShiftGlyph: Bool {
        !isSpecialKey && key.shift != key.character && key.shift.lowercased() != key.character
    }

    private var isPressed: Bool { flashColor != nil }

    private var cornerRadius: CGFloat { min(12, max(8, unit * 0.2)) }

    // 中性配色（白卡上的键需要比 #E5E5E5 更深一档才有轮廓）
    private static let strokeNeutral = Color(hex: "#DCE1E8")
    private static let lipNeutral = Color(hex: "#CBD3DC")
    private static let specialFace = Color(hex: "#F1F3F6")

    var body: some View {
        keyContent
            .frame(width: unit * key.width, height: unit)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius).fill(faceColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(borderColor, lineWidth: 1.5)
            )
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(lipColor)
                    .offset(y: isPressed ? 1.5 : 3.5)   // 底座侧壁
            )
            .overlay(alignment: .bottom) {
                // f/j 触觉锚位凸点
                Capsule()
                    .fill(isExpected ? Color.white.opacity(0.85) : Duo.lockedIcon.opacity(0.55))
                    .frame(width: unit * 0.26, height: 3)
                    .offset(y: -unit * 0.15)
                    .opacity(isHomeBump ? 1 : 0)
            }
            .overlay(alignment: .topTrailing) {
                if let masteryLevel, !isExpected, !isSpecialKey {
                    Circle()
                        .fill(masteryLevel.duoColor)
                        .frame(width: unit * 0.16, height: unit * 0.16)
                        .overlay(Circle().strokeBorder(Duo.snow, lineWidth: 1.5))
                        .offset(x: -4, y: 4)
                }
            }
            .offset(y: isPressed ? 2.5 : 0)   // 敲击下沉
            .modifier(ExpectedPulse(active: isExpected))
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: isExpected)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: shiftActive)
            .animation(.spring(response: 0.12, dampingFraction: 0.5), value: isPressed)
    }

    // MARK: 键面内容

    @ViewBuilder
    private var keyContent: some View {
        if isSpecialKey {
            Text(key.label ?? "")
                .font(.system(size: unit * 0.27, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 4)
        } else if hasShiftGlyph {
            // 实体键帽排布：Shift 符号小字在上，主字符在下
            VStack(spacing: unit * 0.03) {
                Text(key.shift)
                    .font(.system(size: unit * 0.24, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.lockedIcon)
                Text(key.character)
                    .font(.system(size: unit * 0.4, weight: .heavy, design: .rounded))
                    .foregroundStyle(isExpected ? .white : Duo.text)
            }
        } else {
            Text(key.character)
                .font(.system(size: unit * 0.42, weight: .heavy, design: .rounded))
                .foregroundStyle(isExpected ? .white : Duo.text)
        }
    }

    // MARK: 配色

    private var faceColor: Color {
        if let flashColor { return flashColor.flattenedOnWhite(opacity: 0.2) }
        if isExpected { return Duo.blue }
        if shiftActive { return Duo.blue.flattenedOnWhite(opacity: 0.25) }
        if isAnchor { return fingerColor.flattenedOnWhite(opacity: 0.26) }
        if isSpecialKey {
            // 空格有拇指分工，给一点拇指灰；其余功能键用中性浅灰
            return key.fingerKind == .thumb
                ? fingerColor.flattenedOnWhite(opacity: 0.15)
                : Self.specialFace
        }
        if key.fingerKind != .none { return fingerColor.flattenedOnWhite(opacity: 0.18) }   // 指法色域
        return Duo.snow
    }

    private var borderColor: Color {
        if let flashColor { return flashColor }
        if isExpected { return Duo.blue }
        if shiftActive { return Duo.blue.opacity(0.7) }
        if isAnchor { return fingerColor }
        return Self.strokeNeutral
    }

    private var lipColor: Color {
        if let flashColor { return flashColor.opacity(0.45) }
        if isExpected { return Duo.blueEdge }
        if shiftActive { return Duo.blue.opacity(0.4) }
        if isAnchor { return fingerColor.opacity(0.45) }
        return Self.lipNeutral
    }
}

/// 指法图例：按左右手分组（组标签 + 各指色点），拇指居中
struct FingerLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            handGroup("左手", [.leftPinky, .leftRing, .leftMiddle, .leftIndex])
            fingerDot(.thumb)
            handGroup("右手", [.rightIndex, .rightMiddle, .rightRing, .rightPinky])
        }
    }

    private func handGroup(_ name: String, _ fingers: [Finger]) -> some View {
        HStack(spacing: 10) {
            Text(name)
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.lockedIcon)
            HStack(spacing: 9) {
                ForEach(fingers, id: \.self) { fingerDot($0) }
            }
        }
    }

    private func fingerDot(_ finger: Finger) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(FingerPalette.color(finger))
                .frame(width: 9, height: 9)
            Text(finger.displayName)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Duo.dim)
        }
    }
}
