import SwiftUI
import TypeStarCore

/// 掌握度分级 → 界面色/文案（热力图小圆点 + 图例共用）
extension MasteryLevel {
    var duoColor: Color {
        switch self {
        case .mastered: return Duo.green
        case .warming: return DS.warning   // 「练习中」是警示档：陶土色，金只属于奖励语义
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
///   1. 期望键叶绿实底白字 + 轻呼吸脉动（与主 CTA「下一步就做这个」同一语言）；
///      需要 Shift 时按"异侧手势"只亮一个 Shift（右手键 → 左 Shift）；
///   2. 指法色域：键帽以极低洗色（≤10%）区分左右手分区，安静但不失教学信息；
///   3. 基准键锚点：期望键不在主键行时，同手指的基准键以手指色描边点亮，提示"手指回家"；
///   4. f / j 显示实体键盘的凸点横条（触觉锚位标记）；
///   5. 刚按下的键键帽下沉（期望键打对提亮一档、打错翻红，其余键洗色闪绿/红）；
///      传入 mastery 时弱项键帽右上角显示掌握度热力点（只亮待加强/练习中，
///      达标键不点灯——信号只出现在值得注意的地方）。
/// 视觉层：键帽 = 白瓷面（自上而下的微渐变受光）+ 1px 发丝线 + 浅唇边侧壁 + 一层
/// 极近的接触影——物理感来自"光从上方来"，不靠色彩浓淡；键宽随卡片宽度响应式缩放。
struct KeyboardView: View {
    let layout: KeyboardLayout
    let expected: Character?
    /// 最近一次物理按键反馈（version 变化驱动闪烁）
    var press: (key: KeyDef, correct: Bool, version: Int)?
    /// 键位掌握度热力（跨局双字计时 → 分级）；空 = 不显示热力层
    var mastery: [Character: MasteryLevel] = [:]
    /// 手型引导覆盖层档位（off = 不渲染；both/left/right = 渲染对应的手）
    var handGuide: HandGuideMode = .off
    /// 键盘整卡的纵向高度预算：矮窗口下键帽按它收缩，换键盘整卡始终完整可见
    /// （键盘是打字时必须始终可见的教学层，比 ScrollView 滚出视野的兜底更对）；
    /// nil = 不约束。大窗口常态下宽度先顶死键帽，此预算不参与
    var availableHeight: CGFloat? = nil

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

    /// 期望键的"基准键锚点"：主键行里该手指的落座键位（拇指 → 空格）。
    /// 统一走 KeyboardLayout.homeAnchor：食指取物理 F/J 凸点位（Colemak 右食指
    /// 的锚是 N 不是 H），其余手指标准基准位优先。
    private var anchorKey: KeyDef? {
        guard let target else { return nil }
        let finger = target.key.fingerKind
        if finger == .thumb {
            return layout.rows.flatMap { $0 }.first { $0.character == " " }
        }
        guard finger != .none else { return nil }
        return layout.homeAnchor(for: finger)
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

    /// 卡片内容宽（与可选的纵向预算）→ 键帽基准尺寸。最宽行的键数决定间隙数，
    /// 总单位数（US 布局恒为 15）决定每单位宽；给了纵向预算时取两向约束的较小者，
    /// 预算再小也压到下限为止——更矮的窗口交给滚动兜底
    static func keyUnit(contentWidth: CGFloat, rows: [[KeyDef]], gap: CGFloat,
                        availableHeight: CGFloat? = nil) -> CGFloat {
        guard let widestKeyCount = rows.map(\.count).max(),
              let widestUnits = rows.map({ $0.map(\.width).reduce(0, +) }).max(), widestUnits > 0
        else { return 44 }
        let natural = (contentWidth - CGFloat(widestKeyCount - 1) * gap) / CGFloat(widestUnits)
        var unit = min(max(natural, unitRange.lowerBound), unitRange.upperBound)
        if let availableHeight {
            let rowCount = CGFloat(rows.count)
            // 纵向预算里扣掉行间距与卡片上下内边距（.padding(.vertical, 14) × 2）
            let heightBound = (availableHeight - gap * (rowCount - 1) - 28) / rowCount
            unit = min(unit, max(heightBound, unitRange.lowerBound))
        }
        return unit
    }

    var body: some View {
        // 宽度直接读布局提案：背景测量方案（旧 WidthReader）量的是"已按上一轮 unit
        // 排好的固定键帽行"，窗口先宽后窄时 unit 回不去（单向棘轮），整页会溢出裁切
        GeometryReader { geo in
            let unit = Self.keyUnit(contentWidth: geo.size.width, rows: renderableRows, gap: gap,
                                    availableHeight: availableHeight)
            // 手型层盖在键帽上方（半透明轮廓不遮字符），坐标系与键位公式一致；
            // clipped 让手型剪影在键盘卡下缘截断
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
                // 末行键帽的唇边底座（+2.5pt）与接触影画在行堆叠底界之外，
                // 直接 .clipped() 会整条裁平——空格行恰好是最后一行，空格键
                // 的立体唇边消失、像贴在卡面上的贴纸（走查反馈）。留 5pt 让
                // 唇边与影子画完；手型剪影仍在卡内截断（截断线低 5pt，
                // 还在键盘卡 14pt 的下内边距里）
                .padding(.bottom, 5)
                .clipped()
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
        .padding(.vertical, 14)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity)   // 卡片撑满列宽，与上方练习区边缘对齐（键位居中）
        .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DS.line, lineWidth: 1))
        // task(id:) 订阅按键版本号：快速连打时一帧内可能落下多键，onChange
        // 同帧重复写状态会触发 SwiftUI 运行时警告；task 按帧合并只响应一次
        .task(id: press?.version) {
            guard let p = press else { return }
            flashKey = p.key
            flashCorrect = p.correct
            do {
                try await Task.sleep(for: .milliseconds(190))
                if flashKey == p.key { flashKey = nil }
            } catch {
                // 下一键重启了本任务：清除动作让位给新任务刚写入的 flashKey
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
                        let flashing = flashKey == key
                        KeyCapView(
                            key: key,
                            unit: unit,
                            isExpected: target?.key == key,
                            shiftActive: activeShiftKey == key,
                            flashColor: flashing ? (flashCorrect ? KeycapInk.accent : KeycapInk.danger) : nil,
                            flashCorrect: flashing && flashCorrect,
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
}

// MARK: - 键盘手指配色

/// 键帽印刷墨色（不随外观翻转）。键帽是桌上的白瓷实物：星空模式换的是"房间的灯"
/// （画布/卡片/键盘托盘随主题翻转），瓷面与其上印刷的字母、功能键标签、亮键叶绿、
/// 错误砖红都是物件色。此前印刷用随外观翻转的 DS 令牌，星空下墨色翻成米白——
/// 浅字压白瓷面几乎不可读（可读性事故根因）。这里统一取纸面表数值恒定印刷，
/// 键帽在两种外观下是同一批实物。
enum KeycapInk {
    static let text = Color(hex: "#2B2A26")        // 字母主字
    static let muted = Color(hex: "#767268")       // 功能键标签（shift/delete…）
    static let faint = Color(hex: "#A9A498")       // Shift 小字符 / f·j 凸点
    static let accent = Color(hex: "#33774A")      // 期望键叶绿底（白字对比 ≥4.5:1）
    static let accentDeep = Color(hex: "#2A603D")  // 期望键描边/唇边
    static let danger = Color(hex: "#AE4A40")      // 打错砖红
    static let dangerEdge = Color(hex: "#8F3B33")

    /// 掌握度热力点：与成长页同语义，取纸面档配色（瓷面上的实物点）
    static func mastery(_ level: MasteryLevel) -> Color {
        switch level {
        case .mastered: return accent
        case .warming: return Color(hex: "#8F6400")
        case .weak: return danger
        }
    }
}

/// 键盘专用的手指配色：一套低饱和「陶土系」——左手冷调（紫→蓝→青→绿），
/// 右手暖调（赭→陶→砖→藕），拇指石灰。键帽只做 ≤10% 洗色，手型引导描边用本色；
/// 高饱和的旧彩虹盘会让整个练习场变成玩具，已弃用。
enum FingerPalette {
    static func color(_ finger: Finger) -> Color {
        switch finger {
        case .leftPinky:   return Color(hex: "#8B7FB6")   // 紫
        case .leftRing:    return Color(hex: "#6E96C4")   // 蓝
        case .leftMiddle:  return Color(hex: "#5FA89A")   // 青
        case .leftIndex:   return Color(hex: "#82A869")   // 绿
        case .rightIndex:  return Color(hex: "#C7A056")   // 赭黄
        case .rightMiddle: return Color(hex: "#C2855A")   // 陶橙
        case .rightRing:   return Color(hex: "#B96F62")   // 砖红
        case .rightPinky:  return Color(hex: "#A87FA2")   // 藕紫
        case .thumb:       return Color(hex: "#9C988C")   // 石灰
        case .none:        return Color(hex: "#CCC8BD")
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
/// 期望键的呼吸脉动：只对当前目标键启动 repeatForever 动画，其余键零开销。
/// 全 App 唯一的无限循环动画：减弱动效时静止——期望键的绿色实底仍是主信号
private struct ExpectedPulse: ViewModifier {
    let active: Bool
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(active && !reduceMotion ? (up ? 1.03 : 1.0) : 1.0)
            .onAppear {
                if active, !reduceMotion { start() }
            }
            .onChange(of: active) { _, isOn in
                if isOn, !reduceMotion { start() } else { up = false }
            }
            .onChange(of: reduceMotion) { _, reduced in
                if reduced { up = false }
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
    /// 本次闪烁是否打对：期望键是叶绿实底，绿闪不可见——打对改走白 glint，打错走红
    var flashCorrect: Bool = false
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

    private var cornerRadius: CGFloat { min(10, max(7, unit * 0.18)) }

    // 中性键帽配色：与全 App 发丝线同一张暖纸
    private static let strokeNeutral = Color(hex: "#E2DFD5")
    private static let lipNeutral = Color(hex: "#DCD8CB")
    private static let specialTop = Color(hex: "#F4F2EB")
    private static let specialBottom = Color(hex: "#ECE9DF")

    var body: some View {
        keyContent
            .frame(width: unit * key.width, height: unit)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius).fill(faceGradient)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(borderColor, lineWidth: 1)
            )
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(lipColor)
                    .offset(y: isPressed ? 1 : 2.5)   // 底座侧壁
            )
            // 接触影：大半径低浓度的软环境影——键帽「浮」在卡面上而不是「蹭」出
            // 一圈灰边（走查反馈：小半径深影贴着唇边留垢，键盘显脏）；按下随下沉收拢
            .shadow(color: .black.opacity(isPressed ? 0.03 : 0.06),
                    radius: isPressed ? 1 : 2, x: 0, y: isPressed ? 0.5 : 1.5)
            .overlay(alignment: .bottom) {
                // f/j 触觉锚位凸点
                Capsule()
                    .fill(isExpected ? Color.white.opacity(0.85) : KeycapInk.faint.opacity(0.55))
                    .frame(width: unit * 0.26, height: 3)
                    .offset(y: -unit * 0.15)
                    .opacity(isHomeBump ? 1 : 0)
            }
            .overlay(alignment: .topTrailing) {
                // 掌握度点只亮弱项（待加强/练习中）：达标键不点灯——26 个键
                // 常驻彩色小点是跨局数据对当局注意力的持续征税，信号应该
                // 只在值得注意的地方出现
                if let masteryLevel, masteryLevel != .mastered, !isExpected, !isSpecialKey {
                    Circle()
                        .fill(KeycapInk.mastery(masteryLevel))
                        .frame(width: unit * 0.14, height: unit * 0.14)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                        .offset(x: -4, y: 4)
                }
            }
            .offset(y: isPressed ? 2 : 0)   // 敲击下沉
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
                .font(.system(size: unit * 0.25, weight: .medium))
                .foregroundStyle(KeycapInk.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 4)
        } else if hasShiftGlyph {
            // 实体键帽排布：Shift 符号小字在上，主字符在下
            VStack(spacing: unit * 0.03) {
                Text(key.shift)
                    .font(.system(size: unit * 0.22, weight: .medium))
                    .foregroundStyle(KeycapInk.faint)
                Text(key.character)
                    .font(.system(size: unit * 0.4, weight: .semibold))
                    .foregroundStyle(isExpected ? .white : KeycapInk.text)
            }
        } else {
            Text(key.character)
                .font(.system(size: unit * 0.42, weight: .semibold))
                .foregroundStyle(isExpected ? .white : KeycapInk.text)
        }
    }

    // MARK: 配色（键面 = 自上而下的微渐变受光，物理感来自光而非色浓度）

    private var faceGradient: LinearGradient {
        LinearGradient(colors: [faceTop, faceBottom], startPoint: .top, endPoint: .bottom)
    }

    private var faceTop: Color {
        if let flashColor {
            if isExpected { return flashCorrect ? KeycapInk.accent.lightened(0.30) : KeycapInk.danger }
            return flashColor.flattenedOnWhite(opacity: 0.2)
        }
        if isExpected { return KeycapInk.accent.lightened(0.06) }
        if shiftActive { return KeycapInk.text.flattenedOnWhite(opacity: 0.14) }
        if isAnchor { return fingerColor.flattenedOnWhite(opacity: 0.12) }
        if isSpecialKey {
            // 空格有拇指分工，给一点拇指灰；其余功能键用中性浅灰
            return key.fingerKind == .thumb
                ? fingerColor.flattenedOnWhite(opacity: 0.10)
                : Self.specialTop
        }
        if key.fingerKind != .none { return fingerColor.flattenedOnWhite(opacity: 0.05) }   // 指法色域
        return .white
    }

    private var faceBottom: Color {
        if let flashColor {
            if isExpected { return flashCorrect ? KeycapInk.accent.lightened(0.16) : KeycapInk.danger }
            return flashColor.flattenedOnWhite(opacity: 0.2)
        }
        if isExpected { return KeycapInk.accent }
        if shiftActive { return KeycapInk.text.flattenedOnWhite(opacity: 0.18) }
        if isAnchor { return fingerColor.flattenedOnWhite(opacity: 0.22) }
        if isSpecialKey {
            return key.fingerKind == .thumb
                ? fingerColor.flattenedOnWhite(opacity: 0.18)
                : Self.specialBottom
        }
        if key.fingerKind != .none { return fingerColor.flattenedOnWhite(opacity: 0.13) }
        return Color(hex: "#F6F4EE")
    }

    private var borderColor: Color {
        if let flashColor {
            if isExpected { return flashCorrect ? KeycapInk.accentDeep : KeycapInk.dangerEdge }
            return flashColor
        }
        if isExpected { return KeycapInk.accentDeep }
        if shiftActive { return KeycapInk.text.opacity(0.45) }
        if isAnchor { return fingerColor }
        return Self.strokeNeutral
    }

    private var lipColor: Color {
        if let flashColor {
            if isExpected { return flashCorrect ? KeycapInk.accentDeep : KeycapInk.dangerEdge }
            return flashColor.opacity(0.45)
        }
        if isExpected { return KeycapInk.accentDeep }
        if shiftActive { return KeycapInk.text.opacity(0.28) }
        if isAnchor { return fingerColor.opacity(0.45) }
        if isSpecialKey { return Color(hex: "#D6D2C5") }
        return Self.lipNeutral
    }
}

/// 指法图例已随键盘下图例行一并移除（Zen 走查：常驻图例是噪音，
/// 指法分区靠键帽洗色 + 手型引导传达；FingerPalette 仍服务手型层与成长页）。
