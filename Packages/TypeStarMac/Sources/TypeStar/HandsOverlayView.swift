import SwiftUI
import TypeStarCore

// MARK: - 手型引导模式

/// 练习页键盘手型引导的档位。
/// `auto` 是脚手架语义：双手常显，当局涉及的键位在跨局掌握度里全部"达标"后
/// 自动收起（脚手架渐撤）；固定档（both/left/right/off）由用户锁定，不参与自动淡出。
enum HandGuideMode: String, CaseIterable, Codable {
    case auto
    case both
    case left
    case right
    case off

    var displayName: String {
        switch self {
        case .auto: return "智能（熟练后收起）"
        case .both: return "双手"
        case .left: return "左手"
        case .right: return "右手"
        case .off: return "关闭"
        }
    }

    var icon: String {
        switch self {
        case .auto: return "hand.raised"
        case .both: return "hand.raised.fill"
        case .left: return "hand.point.up.left"
        case .right: return "hand.point.up.right"
        case .off: return "hand.raised.slash"
        }
    }

    /// 实际渲染哪些手（auto 档在上游已解析，这里兜底为双手）
    var sides: [HandSide] {
        switch self {
        case .auto, .both: return [.left, .right]
        case .left: return [.left]
        case .right: return [.right]
        case .off: return []
        }
    }
}

/// 左/右手
enum HandSide {
    case left, right
}

extension Finger {
    /// 手指所属手（功能键 .none 归左手，只用于 Shift 分支判断，不参与渲染）
    var handSide: HandSide {
        switch self {
        case .rightIndex, .rightMiddle, .rightRing, .rightPinky: return .right
        default: return .left
        }
    }

    var isPinky: Bool {
        self == .leftPinky || self == .rightPinky
    }
}

// MARK: - 双手覆盖层

/// 键盘上的双手剪影覆盖层（TypingClub 式 Hand Guide 效果）。
///
/// 首选手型 SVG 素材（Resources/HandGuide，本地开发常驻，分发构建剔除）：
/// 按当前目标键点亮素材里对应的按键分组，仿射标定把素材坐标系贴合到键位布局。
/// 素材缺失/被剔除时回退到内置自绘贝塞尔剪影：四根手指从掌顶的指蹼里长出来、
/// 指尖圆头收尾、拇指从虎口自然斜出。当前目标手指以指法色点亮，指尖落点进
/// Shape 的 animatableData，SwiftUI 在落点间插值 → 整块剪影连续形变。
///
/// 几何完全由布局数据推导：键位坐标与 KeyboardView 用同一套「行宽居中 + 累进 x」
/// 公式。自绘统一在"左手系"里完成（右手骨架先镜像存储，路径整体再翻回屏幕）。
/// 覆盖层不拦截事件，半透明手型不遮键帽字符。
struct HandsOverlayView: View {
    let rows: [[KeyDef]]
    let containerWidth: CGFloat
    let unit: CGFloat
    let gap: CGFloat
    /// 当前期望键（nil = 无提示态，双手保持基准位）
    let target: (key: KeyDef, needsShift: Bool)?
    /// 渲染哪些手
    let sides: [HandSide]

    var body: some View {
        ZStack {
            Group {
                if let asset = HandGuideAsset.asset(for: sides) {
                    // 首选：手型 SVG 素材（本地开发启用；分发构建由 build-app.sh
                    // 剔除 Resources/HandGuide → 落到下方自绘回退）
                    let affine = svgToLayoutAffine
                    HandAssetCanvas(asset: asset,
                                    containerWidth: containerWidth,
                                    groupIDs: assetRenderGroups(asset),
                                    affine: affine)
                        .frame(width: containerWidth,
                               height: max(0, affine.sy * asset.viewBox.height + affine.ty),
                               alignment: .top)
                } else {
                    // 回退：自绘贝塞尔剪影（素材缺失/被剔除时功能不受影响）
                    ZStack {
                        ForEach(Array(sides.enumerated()), id: \.offset) { _, side in
                            handView(side)
                        }
                    }
                }
            }
            // 期望键在剪影之上重描一遍：伸展键（g/h/t/y…）恰在手指路径下方，
            // 半透明手掌会把叶绿高亮压得发暗——孩子最需要看清的那颗键必须
            // 从手型里"透"出来（色板与 KeyboardView 键帽同源，两层说得一致）
            if let target, let ch = target.key.character.first,
               !target.key.character.isEmpty,
               let frame = keyFrame(for: ch) {
                expectedCap(ch: ch, frame: frame)
            }
        }
        .allowsHitTesting(false)
        // 目标键变化 → 整块剪影形变 + 活动指颜色过渡，共用同一弹簧
        .animation(.spring(response: 0.3, dampingFraction: 0.8),
                   value: target.map { "\($0.key.id)#\($0.needsShift)" } ?? "-")
    }

    /// 剪影之上的期望键帽重描：与 KeyCapView 同一层渐变面 + 同字号印刷
    private func expectedCap(ch: Character, frame: CGRect) -> some View {
        let corner = min(10, max(7, unit * 0.18))
        return ZStack {
            RoundedRectangle(cornerRadius: corner)
                .fill(LinearGradient(colors: [KeycapInk.accent.lightened(0.10), KeycapInk.accent],
                                     startPoint: .top, endPoint: .bottom))
            Text(String(ch))
                .font(.system(size: unit * 0.42, weight: .semibold))
                .foregroundStyle(Color.white)
        }
        .frame(width: frame.width, height: frame.height)
        .overlay(RoundedRectangle(cornerRadius: corner)
            .strokeBorder(KeycapInk.accentDeep, lineWidth: 1))
        .position(x: frame.midX, y: frame.midY)
    }

    // MARK: 素材坐标系 → 本项目键位坐标系的仿射

    /// 最小二乘拟合：上排 10 键的素材指尖锚点 ↔ 我的键位中心。
    /// x/y 各自独立求解，键帽被 unitRange 钳制（大窗口行居中留边）时依然精确。
    private var svgToLayoutAffine: (sx: CGFloat, tx: CGFloat, sy: CGFloat, ty: CGFloat) {
        var a = (sx: CGFloat(1), tx: CGFloat(0), sy: CGFloat(1), ty: CGFloat(0))

        var pairs: [(svg: CGFloat, mine: CGFloat)] = []
        for (ch, svgX) in HandGuideAsset.topRowTipX {
            if let f = keyFrame(for: ch) { pairs.append((svgX, f.midX)) }
        }
        if pairs.count >= 3 {
            let n = CGFloat(pairs.count)
            let meanSvg = pairs.map(\.svg).reduce(0, +) / n
            let meanMine = pairs.map(\.mine).reduce(0, +) / n
            var num: CGFloat = 0, den: CGFloat = 0
            for p in pairs {
                num += (p.svg - meanSvg) * (p.mine - meanMine)
                den += (p.svg - meanSvg) * (p.svg - meanSvg)
            }
            if den > 0 {
                a.sx = num / den
                a.tx = meanMine - a.sx * meanSvg
            }
        }

        // y：行距比 + 基准排指尖对齐（锚点 y 用基准/上排指尖的实测均值）
        if let home = keyFrame(for: "d"), let top = keyFrame(for: "t") {
            let myHome = home.midY
            let myTop = top.midY
            let svgHome = HandGuideAsset.homeRowTipY
            let svgTop = HandGuideAsset.topRowTipY
            if svgHome != svgTop {
                a.sy = (myTop - myHome) / (svgTop - svgHome)
                a.ty = myHome - a.sy * svgHome
            }
        }
        return a
    }

    /// 键字符 → 键位框（布局数据里找）
    private func keyFrame(for ch: Character) -> CGRect? {
        keyFrames.first { $0.key.character == String(ch) }?.rect
    }

    /// 素材渲染的分组清单（顺序 = 图层顺序，目标指组放最上层）。
    /// 双手素材：本侧手换成目标键的伸展姿势组，对侧保持基准姿势组；
    /// 空格 = 双侧基准 + space 拇指组。
    /// 单手素材：每个键位分组即该手的完整姿势（另一侧键位也由这只手跨按），
    /// 直接渲染目标分组；静息态用「拇指搭空格」组。
    private func assetRenderGroups(_ asset: HandGuideAsset) -> [String] {
        let renderLeft = sides.contains(.left)
        let renderRight = sides.contains(.right)
        let singleHand = !(renderLeft && renderRight)

        func neutral(_ side: HandSide) -> String? {
            let id = side == .left ? "neutral-left" : "neutral-right"
            return asset.groups[id] != nil ? id : nil
        }
        /// 单手素材无 neutral 组：静息姿势退而求其次用拇指搭空格的分组
        func singleRest() -> String? {
            let candidates = renderLeft ? ["space-left", "space"] : ["space"]
            return candidates.first { asset.groups[$0] != nil }
        }

        var ids: [String] = []
        if let target,
           let ch = target.key.character.first,
           let activeID = HandGuideAsset.groupID(for: ch),
           asset.groups[activeID] != nil {
            if !singleHand {
                let finger = target.key.fingerKind
                if finger == .thumb {
                    // 空格：双侧基准 + 拇指组
                    if renderLeft, let n = neutral(.left) { ids.append(n) }
                    if renderRight, let n = neutral(.right) { ids.append(n) }
                } else {
                    // 本侧换成目标键的伸展姿势组，对侧保持基准
                    let targetSide = finger.handSide
                    if targetSide == .left, renderRight, let n = neutral(.right) { ids.append(n) }
                    if targetSide == .right, renderLeft, let n = neutral(.left) { ids.append(n) }
                }
            }
            ids.append(activeID)
        } else {
            // 无提示态：渲染模式内的基准姿势
            if singleHand {
                if let r = singleRest() { ids.append(r) }
            } else {
                if renderLeft, let n = neutral(.left) { ids.append(n) }
                if renderRight, let n = neutral(.right) { ids.append(n) }
            }
        }
        return ids
    }

    // MARK: 键位几何

    private var keyFrames: [(key: KeyDef, rect: CGRect)] {
        var result: [(KeyDef, CGRect)] = []
        var y: CGFloat = 0
        for row in rows {
            let rowWidth = row.reduce(0) { $0 + $1.width } * unit + CGFloat(row.count - 1) * gap
            var x = (containerWidth - rowWidth) / 2
            for key in row {
                result.append((key, CGRect(x: x, y: y, width: key.width * unit, height: unit)))
                x += key.width * unit + gap
            }
            y += unit + gap
        }
        return result
    }

    private var homeRowFrames: [(key: KeyDef, rect: CGRect)] {
        guard rows.count >= 3 else { return [] }
        let homeKeys = rows[2]
        return keyFrames.filter { homeKeys.contains($0.key) }
    }

    /// 某手指的基准键框：优先标准基准位（a s d f / j k l ;），缺失时回退同手指首个键
    private func homeFrame(for finger: Finger) -> CGRect? {
        let standards: Set<String> = ["a", "s", "d", "f", "j", "k", "l", ";"]
        let candidates = homeRowFrames.filter { $0.key.fingerKind == finger }
        return candidates.first { standards.contains($0.key.character) }?.rect
            ?? candidates.first?.rect
    }

    private var spaceFrame: CGRect? {
        keyFrames.first { $0.key.character == " " }?.rect
    }

    private var targetRect: CGRect? {
        target.flatMap { t in keyFrames.first { $0.key == t.key }?.rect }
    }

    /// 右手坐标沿容器中线镜像（骨架与姿势统一存"左手系"，绘制后翻回屏幕）
    private func mirrored(_ p: CGPoint, _ side: HandSide) -> CGPoint {
        side == .left ? p : CGPoint(x: containerWidth - p.x, y: p.y)
    }

    // MARK: 骨架与姿势

    /// 单只手的固定骨架，统一存"左手系"坐标（右手先沿容器中线镜像，绘制后翻回）。
    struct Skeleton {
        var knuckles: [CGPoint]      // 四指根节（小指→食指），都在掌顶线上
        var widths: [CGFloat]        // 各指宽（小指→食指）
        var restTips: [CGPoint]      // 各指基准落点（基准键中心）
        var thumbBase: CGPoint
        var thumbRest: CGPoint
        var palmTop: CGFloat
        var isLeft: Bool
        /// 右手路径翻回屏幕所绕的中线（左手为 0 = 不翻）
        var flipWidth: CGFloat
    }

    private func skeleton(_ side: HandSide) -> Skeleton? {
        let fingers: [Finger] = side == .left
            ? [.leftPinky, .leftRing, .leftMiddle, .leftIndex]
            : [.rightPinky, .rightRing, .rightMiddle, .rightIndex]
        let homes = fingers.map { homeFrame(for: $0) }
        guard let space = spaceFrame, !homes.contains(where: { $0 == nil }) else { return nil }
        let rects = homes.map { $0! }

        func mirror(_ p: CGPoint) -> CGPoint {
            side == .left ? p : CGPoint(x: containerWidth - p.x, y: p.y)
        }
        let palmTop = (rects.map(\.maxY).max() ?? 0) + unit * 0.98
        let knuckles = rects.map { mirror(CGPoint(x: $0.midX, y: palmTop)) }
        let thumbActual = CGPoint(x: space.midX + (side == .left ? -unit * 0.8 : unit * 0.8),
                                  y: space.midY)
        return Skeleton(
            knuckles: knuckles,
            widths: [0.42, 0.46, 0.50, 0.48].map { $0 * unit },
            restTips: rects.map { mirror(CGPoint(x: $0.midX, y: $0.midY)) },
            thumbBase: CGPoint(x: knuckles[3].x + unit * 0.26, y: palmTop + unit * 0.64),
            thumbRest: mirror(thumbActual),
            palmTop: palmTop,
            isLeft: side == .left,
            flipWidth: side == .left ? 0 : containerWidth
        )
    }

    /// 手指在骨架数组中的下标（0=小指 … 3=食指；拇指恒为 4）
    private func fingerIndex(_ finger: Finger) -> Int {
        switch finger {
        case .leftPinky, .rightPinky: return 0
        case .leftRing, .rightRing: return 1
        case .leftMiddle, .rightMiddle: return 2
        case .leftIndex, .rightIndex: return 3
        default: return 4
        }
    }

    // MARK: 姿势

    private struct HandPose {
        var skeleton: Skeleton
        var tips: [CGPoint]     // 4 指尖 + 拇指尖
        var active: Int         // 活动指下标（-1 = 无）
    }

    private func pose(_ side: HandSide) -> HandPose? {
        guard let sk = skeleton(side) else { return nil }
        var tips = sk.restTips + [sk.thumbRest]
        var active = -1
        if let target, let rect = targetRect {
            let idx = fingerIndex(target.key.fingerKind)
            if idx < 4, target.key.fingerKind.handSide == side {
                // 目标键属于这只手 → 指尖伸到目标键（坐标先转左手系，绘制时统一翻回）
                tips[idx] = mirrored(CGPoint(x: rect.midX, y: rect.midY), side)
                active = idx
            } else if idx == 4 {
                // 空格：拇指落到空格键（左右手各按自己的一侧）
                tips[4] = mirrored(CGPoint(x: rect.midX + (side == .left ? -unit * 0.95 : unit * 0.95),
                                           y: rect.midY), side)
                active = 4
            }
        }
        return HandPose(skeleton: sk, tips: tips, active: active)
    }

    // MARK: 视图

    @ViewBuilder
    private func handView(_ side: HandSide) -> some View {
        if let p = pose(side) {
            let sk = p.skeleton
            let handStroke = Color(hex: "#6B7280")

            ZStack {
                HandShape(skeleton: sk, tips: p.tips)
                    .fill(Color.white.opacity(0.55))
                HandShape(skeleton: sk, tips: p.tips)
                    .stroke(handStroke.opacity(0.7),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if p.active >= 0 {
                    let color = p.active < 4
                        ? FingerPalette.color(sk.finger(at: p.active))
                        : FingerPalette.color(.thumb)
                    if p.active < 4 {
                        FingerShape(knuckle: sk.knuckles[p.active],
                                    width: sk.widths[p.active] * 1.06,
                                    tip: p.tips[p.active],
                                    flipWidth: sk.flipWidth)
                            .fill(color.opacity(0.42))
                        FingerShape(knuckle: sk.knuckles[p.active],
                                    width: sk.widths[p.active] * 1.06,
                                    tip: p.tips[p.active],
                                    flipWidth: sk.flipWidth,
                                    open: true)
                            .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    } else {
                        ThumbShape(base: sk.thumbBase, width: unit * 0.5,
                                   tip: p.tips[4], flipWidth: sk.flipWidth)
                            .fill(color.opacity(0.42))
                        ThumbShape(base: sk.thumbBase, width: unit * 0.5,
                                   tip: p.tips[4], flipWidth: sk.flipWidth,
                                   open: true)
                            .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    }
                    // 指尖圆垫压在目标键上（屏幕坐标）
                    let padTip = p.tips[p.active]
                    Circle()
                        .fill(color)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5))
                        .frame(width: unit * 0.24, height: unit * 0.24)
                        .position(x: sk.flipWidth == 0 ? padTip.x : sk.flipWidth - padTip.x,
                                  y: padTip.y)
                }
            }
        }
    }
}

// MARK: - 骨架辅助

extension HandsOverlayView.Skeleton {
    /// 数组下标 → Finger（活动指取指法色用）
    func finger(at index: Int) -> Finger {
        if isLeft {
            return [.leftPinky, .leftRing, .leftMiddle, .leftIndex][index]
        }
        return [.rightPinky, .rightRing, .rightMiddle, .rightIndex][index]
    }
}

// MARK: - 可插值的姿势向量

/// 5 个指尖（四指 + 拇指）的扁平 Double 向量，实现 VectorArithmetic
/// 供 SwiftUI 在姿势之间插值（整块剪影连续形变的关键）。
struct HandPoseVector: VectorArithmetic {
    var values: [Double]

    init(tips: [CGPoint]) {
        values = []
        for t in tips {
            values.append(Double(t.x))
            values.append(Double(t.y))
        }
    }

    private init(values: [Double]) {
        self.values = values
    }

    /// 5 个指尖 × 2 维
    static var zero: HandPoseVector {
        HandPoseVector(values: Array(repeating: 0, count: 10))
    }

    var points: [CGPoint] {
        stride(from: 0, to: values.count - 1, by: 2).map {
            CGPoint(x: values[$0], y: values[$0 + 1])
        }
    }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double {
        values.reduce(0) { $0 + $1 * $1 }
    }

    static func + (lhs: HandPoseVector, rhs: HandPoseVector) -> HandPoseVector {
        HandPoseVector(values: zip(lhs.values, rhs.values).map(+))
    }

    static func - (lhs: HandPoseVector, rhs: HandPoseVector) -> HandPoseVector {
        HandPoseVector(values: zip(lhs.values, rhs.values).map(-))
    }

    static func += (lhs: inout HandPoseVector, rhs: HandPoseVector) { lhs = lhs + rhs }
    static func -= (lhs: inout HandPoseVector, rhs: HandPoseVector) { lhs = lhs - rhs }
}

// MARK: - 整手剪影 Shape

/// 手掌剪影：四指（带指蹼、圆头指尖）+ 掌体 + 虎口拇指，一条闭合轮廓。
/// 绘制在左手系里完成；右手（flipWidth > 0）路径整体沿容器中线翻回屏幕。
struct HandShape: Shape {
    let skeleton: HandsOverlayView.Skeleton
    var tips: [CGPoint]

    var animatableData: HandPoseVector {
        get { HandPoseVector(tips: tips) }
        set { tips = newValue.points }
    }

    func path(in rect: CGRect) -> Path {
        guard skeleton.knuckles.count == 4, tips.count == 5 else { return Path() }
        let k = skeleton.knuckles
        let unitW = max(24, abs(k[1].x - k[0].x))   // 掌部比例尺（键距 ≈ unit）
        let palmTop = skeleton.palmTop

        let edges = (0..<4).map { fingerEdges(knuckle: k[$0], tip: tips[$0], width: skeleton.widths[$0]) }

        var path = Path()
        // 左掌缘自腕部上行，鼓弧收到小指外缘
        path.move(to: CGPoint(x: k[0].x - unitW * 0.34, y: palmTop + unitW * 2.3))
        path.addQuadCurve(to: edges[0].l,
                          control: CGPoint(x: k[0].x - unitW * 0.40, y: palmTop + unitW * 0.9))

        // 四根手指：左缘上行 → 圆头 → 右缘下行 → 指蹼
        for i in 0..<4 {
            if i > 0 {
                let v = CGPoint(x: (k[i - 1].x + k[i].x) / 2, y: palmTop + unitW * 0.14)
                path.addQuadCurve(to: edges[i].l, control: v)
            }
            path.addLine(to: edges[i].capL)
            path.addQuadCurve(to: edges[i].capR, control: edges[i].capTop)
            path.addLine(to: edges[i].r)
        }

        // 虎口与拇指：掌右缘下行 → 鼓弧包出拇指上缘 → 圆头 → 下缘并回掌体
        let thumbTip = tips[4]
        let tb = skeleton.thumbBase
        var axis = CGPoint(x: thumbTip.x - tb.x, y: thumbTip.y - tb.y)
        let tlen = sqrt(axis.x * axis.x + axis.y * axis.y)
        if tlen < 1 { axis = CGPoint(x: 0.7, y: 0.7) }
        axis.x /= tlen; axis.y /= tlen
        let wt = unitW * 0.54
        var n = CGPoint(x: axis.y, y: -axis.x)      // 上缘法线（取 y 较小侧）
        if n.y > 0 { n = CGPoint(x: -n.x, y: -n.y) }
        let capUp = CGPoint(x: thumbTip.x + n.x * wt / 2, y: thumbTip.y + n.y * wt / 2)
        let capDown = CGPoint(x: thumbTip.x - n.x * wt / 2, y: thumbTip.y - n.y * wt / 2)
        let capTip = CGPoint(x: thumbTip.x + axis.x * wt * 0.44, y: thumbTip.y + axis.y * wt * 0.44)

        path.addLine(to: CGPoint(x: tb.x - unitW * 0.02, y: palmTop + unitW * 0.46))
        path.addQuadCurve(to: capUp,
                          control: CGPoint(x: tb.x + unitW * 0.10, y: palmTop + unitW * 0.34))
        path.addQuadCurve(to: capDown, control: capTip)
        path.addQuadCurve(to: CGPoint(x: tb.x + unitW * 0.14, y: palmTop + unitW * 1.10),
                          control: CGPoint(x: tb.x + unitW * 0.30, y: palmTop + unitW * 0.92))

        // 右掌缘下行走腕，收口
        path.addQuadCurve(to: CGPoint(x: k[3].x + unitW * 0.46, y: palmTop + unitW * 2.3),
                          control: CGPoint(x: k[3].x + unitW * 0.46, y: palmTop + unitW * 1.7))
        path.closeSubpath()

        // 右手：整体沿容器中线翻回屏幕坐标
        if skeleton.flipWidth > 0 {
            path = path.applying(
                CGAffineTransform(translationX: skeleton.flipWidth, y: 0).scaledBy(x: -1, y: 1))
        }
        return path
    }

    /// 手指轮廓关键点：根左、根右、指尖两侧（略细）、圆头控制点
    private func fingerEdges(knuckle: CGPoint, tip: CGPoint, width: CGFloat)
        -> (l: CGPoint, r: CGPoint, capL: CGPoint, capR: CGPoint, capTop: CGPoint) {
        let (axis, n) = Self.axisAndNormal(from: knuckle, to: tip)
        let half = width / 2
        let tipHalf = half * 0.84
        return (
            CGPoint(x: knuckle.x + n.x * half, y: knuckle.y + n.y * half),
            CGPoint(x: knuckle.x - n.x * half, y: knuckle.y - n.y * half),
            CGPoint(x: tip.x + n.x * tipHalf, y: tip.y + n.y * tipHalf),
            CGPoint(x: tip.x - n.x * tipHalf, y: tip.y - n.y * tipHalf),
            CGPoint(x: tip.x + axis.x * tipHalf * 1.1, y: tip.y + axis.y * tipHalf * 1.1)
        )
    }

    /// 归一化轴向与左法线（退化时视为竖直向上）
    static func axisAndNormal(from: CGPoint, to: CGPoint)
        -> (axis: CGPoint, normal: CGPoint) {
        var axis = CGPoint(x: to.x - from.x, y: to.y - from.y)
        let len = sqrt(axis.x * axis.x + axis.y * axis.y)
        if len < 1 {
            return (CGPoint(x: 0, y: -1), CGPoint(x: -1, y: 0))
        }
        axis = CGPoint(x: axis.x / len, y: axis.y / len)
        return (axis, CGPoint(x: axis.y, y: -axis.x))
    }
}

// MARK: - 单指 / 拇指着色层

/// 活动指着色层：指根到指尖的锥形圆头指形。fill 用闭合路径，stroke 用
/// 不含底边的开放路径（strokePath）——底边封线不会画出来，与掌体衔接无接缝。
struct FingerShape: Shape {
    let knuckle: CGPoint
    let width: CGFloat
    var tip: CGPoint
    /// 右手翻转（0 = 左手不翻）
    var flipWidth: CGFloat = 0
    /// true = 不画底边（stroke 用），与掌体衔接处无接缝
    var open: Bool = false

    var animatableData: CGPointVector {
        get { CGPointVector(point: tip) }
        set { tip = newValue.point }
    }

    func path(in rect: CGRect) -> Path {
        let (axis, n) = HandShape.axisAndNormal(from: knuckle, to: tip)
        let half = width / 2
        let tipHalf = half * 0.84
        let l = CGPoint(x: knuckle.x + n.x * half, y: knuckle.y + n.y * half)
        let r = CGPoint(x: knuckle.x - n.x * half, y: knuckle.y - n.y * half)
        let capL = CGPoint(x: tip.x + n.x * tipHalf, y: tip.y + n.y * tipHalf)
        let capR = CGPoint(x: tip.x - n.x * tipHalf, y: tip.y - n.y * tipHalf)
        let capTop = CGPoint(x: tip.x + axis.x * tipHalf * 0.9, y: tip.y + axis.y * tipHalf * 0.9)

        var p = Path()
        p.move(to: l)
        p.addLine(to: capL)
        p.addQuadCurve(to: capR, control: capTop)
        p.addLine(to: r)
        if !open { p.closeSubpath() }
        if flipWidth > 0 {
            p = p.applying(CGAffineTransform(translationX: flipWidth, y: 0).scaledBy(x: -1, y: 1))
        }
        return p
    }
}

/// 拇指着色层：根 → 尖的圆头锥形（open 语义同 FingerShape）
struct ThumbShape: Shape {
    let base: CGPoint
    let width: CGFloat
    var tip: CGPoint
    var flipWidth: CGFloat = 0
    var open: Bool = false

    var animatableData: CGPointVector {
        get { CGPointVector(point: tip) }
        set { tip = newValue.point }
    }

    func path(in rect: CGRect) -> Path {
        let (axis, n) = HandShape.axisAndNormal(from: base, to: tip)
        let half = width / 2
        var p = Path()
        p.move(to: CGPoint(x: base.x + n.x * half, y: base.y + n.y * half))
        p.addLine(to: CGPoint(x: tip.x + n.x * half * 0.8, y: tip.y + n.y * half * 0.8))
        p.addQuadCurve(
            to: CGPoint(x: tip.x - n.x * half * 0.8, y: tip.y - n.y * half * 0.8),
            control: CGPoint(x: tip.x + axis.x * half * 0.9, y: tip.y + axis.y * half * 0.9))
        p.addLine(to: CGPoint(x: base.x - n.x * half, y: base.y - n.y * half))
        if !open { p.closeSubpath() }
        if flipWidth > 0 {
            p = p.applying(CGAffineTransform(translationX: flipWidth, y: 0).scaledBy(x: -1, y: 1))
        }
        return p
    }
}

/// 二维点向量（VectorArithmetic），FingerShape/ThumbShape 的 animatableData
struct CGPointVector: VectorArithmetic {
    var point: CGPoint

    init(point: CGPoint) { self.point = point }

    static var zero: CGPointVector { CGPointVector(point: .zero) }

    mutating func scale(by rhs: Double) {
        point = CGPoint(x: point.x * rhs, y: point.y * rhs)
    }

    var magnitudeSquared: Double {
        Double(point.x * point.x + point.y * point.y)
    }

    static func + (l: CGPointVector, r: CGPointVector) -> CGPointVector {
        CGPointVector(point: CGPoint(x: l.point.x + r.point.x, y: l.point.y + r.point.y))
    }

    static func - (l: CGPointVector, r: CGPointVector) -> CGPointVector {
        CGPointVector(point: CGPoint(x: l.point.x - r.point.x, y: l.point.y - r.point.y))
    }

    static func += (l: inout CGPointVector, r: CGPointVector) { l = l + r }
    static func -= (l: inout CGPointVector, r: CGPointVector) { l = l - r }
}

// MARK: - 素材画布

/// 手型 SVG 素材渲染：把选中分组的形状画进 Canvas。
/// 坐标系先缩放到键盘宽度（viewBox 宽 = 键盘全宽），线宽随缩放与原稿一致。
private struct HandAssetCanvas: View {
    let asset: HandGuideAsset
    let containerWidth: CGFloat
    /// 渲染的分组 id（顺序 = 图层顺序，目标指组在最上层）
    let groupIDs: [String]
    /// 素材坐标系 → 键位坐标系的仿射（最小二乘标定）
    var affine: (sx: CGFloat, tx: CGFloat, sy: CGFloat, ty: CGFloat) = (1, 0, 1, 0)

    var body: some View {
        Canvas { context, _ in
            context.translateBy(x: affine.tx, y: affine.ty)
            context.scaleBy(x: affine.sx, y: affine.sy)
            for id in groupIDs {
                guard let shapes = asset.groups[id] else { continue }
                for shape in shapes {
                    let paint = HandGuideAsset.paint(for: shape.classes)
                    if paint.hidden { continue }
                    let path = Path(shape.path)
                    if let fill = paint.fill {
                        context.fill(path, with: .color(fill.opacity(shape.opacity)))
                    }
                    if let stroke = paint.stroke {
                        context.stroke(
                            path,
                            with: .color(stroke.color.opacity(shape.opacity)),
                            style: StrokeStyle(lineWidth: stroke.width,
                                               lineCap: .round,
                                               lineJoin: .round,
                                               miterLimit: 10))
                    }
                }
            }
        }
    }
}
