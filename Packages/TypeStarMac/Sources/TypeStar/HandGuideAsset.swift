import SwiftUI
import TypeStarCore

// MARK: - 手型引导素材（键盘手型 SVG 的运行时解析）
//
// ⚠️ 仅限本地开发 / 测试：Resources/HandGuide/ 整目录 gitignore，分发构建由
// Scripts/build-app.sh 组装 .app 时按目录剔除——运行时自动回退到内置自绘剪影，
// 功能不受影响。素材源档见 design/handguide/ 与 docs/handguide-assets.md。
//
// SVG 结构（三套文件，viewBox 716.3×380，Adobe Illustrator 导出）：
//   both-hands.svg  双手模式。顶层 <g id> 为按键分组（f / j / key-1 / shift-left /
//                   neutral-left / neutral-right …），键位分组只含「伸向该键的
//                   活动手」，对侧手由 neutral-* 静息组补齐；
//   left-hand.svg   左手单手模式。每个键位分组即左手的完整姿势（另一侧键位也由
//                   左手跨按，如 j / p），另有 space-left（拇指搭空格）静息组；
//   right-hand.svg  右手单手模式，同上（含 delete 小指上探组）。
//   分组默认 class="st0"（display:none），由脚本按当前目标键点亮；CSS 类
//   st1..st5 定义掌体填充/描边/高亮样式。渲染 = 活动键分组（双手模式再叠加
//   对侧 neutral 分组）。

struct HandGuideAsset {

    struct Shape {
        let path: CGPath
        let classes: Set<String>
        /// 嵌套组透明度累积（st3 = 0.5）
        let opacity: Double
    }

    let viewBox: CGSize
    /// 组 id → 形状列表（保持文档顺序）
    let groups: [String: [Shape]]

    // MARK: 样式映射（来自 SVG 内嵌 <style>，亮色主题）

    struct StrokeStyle_ { let color: Color; let width: CGFloat }
    struct Paint { let fill: Color?; let stroke: StrokeStyle_?; let hidden: Bool }

    /// 手型是铺在键帽上的引导层，不是实物：线条与实底全部半透明，
    /// 键帽字符在手型之下必须始终可读（走查反馈：全不透明的轮廓线压住了键盘）。
    static func paint(for classes: Set<String>) -> Paint {
        if classes.contains("st4") { return Paint(fill: Color(hex: "#AEB0B2").opacity(0.55), stroke: nil, hidden: false) }
        if classes.contains("st1") { return Paint(fill: Color(hex: "#E0E1E2").opacity(0.33), stroke: nil, hidden: false) }
        if classes.contains("st2") { return Paint(fill: nil, stroke: StrokeStyle_(color: Color(hex: "#8B877D").opacity(0.45), width: 2), hidden: false) }
        // st5 = 手指移动路径线：旧素材是宝蓝 #2969D0，统一进叶绿强调色；
        // 是主动引导信息，透明度收得比轮廓线轻
        if classes.contains("st5") { return Paint(fill: nil, stroke: StrokeStyle_(color: DS.accent.opacity(0.75), width: 3), hidden: false) }
        return Paint(fill: nil, stroke: nil, hidden: true)
    }

    // MARK: 键字符 → 分组 id

    static func groupID(for character: Character) -> String? {
        if character.isLetter { return character.lowercased() }
        if character.isNumber { return "key-\(character)" }
        switch character {
        case "-": return "minus"
        case "=": return "equal"
        case "[": return "open-bracket"
        case "]": return "close-bracket"
        case "\\": return "backslash"
        case ";": return "semicolon"
        case "'": return "quote"
        case ",": return "comma"
        case ".": return "dot"
        case "/": return "slash"
        case "`": return "tilda"
        case " ": return "space"
        default: return nil
        }
    }

    // MARK: 仿射标定锚点（SVG 空间实测）
    //
    // 手型素材画布（716.3 宽）与本项目的键位布局不等比，直接按宽度缩放会让
    // 手指越靠右偏得越多。这里用「上排 10 键的指尖顶点 x」作标定锚点——
    // 每个上排键分组的手指都伸到该键位置，顶点 x 即键位的横向特征点
    // （浏览器 getPointAtLength 采样实测）。运行时对这些锚点与本项目键位
    // 中心做最小二乘，得到 x/y 仿射，任意窗口尺寸都精确对齐。

    /// 上排键 → 该组指尖顶点的 x
    static let topRowTipX: [Character: CGFloat] = [
        "q": 156.1, "w": 191.1, "e": 220.5, "r": 254.0, "t": 277.0,
        "y": 311.5, "u": 342.3, "i": 374.7, "o": 402.0, "p": 431.3,
    ]
    /// 上排指尖顶点 y 均值
    static let topRowTipY: CGFloat = 120.5
    /// 基准排指尖顶点 y 均值（neutral 双手的最高点）
    static let homeRowTipY: CGFloat = 146.75

    // MARK: 加载（按素材文件缓存；缺失的档位为 nil，调用方走自绘回退）

    /// 三套素材文件（both-hands / left-hand / right-hand），缺哪个就少哪个档
    static let assets: [String: HandGuideAsset] = {
        var result: [String: HandGuideAsset] = [:]
        for name in ["both-hands", "left-hand", "right-hand"] {
            for sub in ["Resources/HandGuide", "HandGuide", nil] {
                if let url = Bundle.module.url(forResource: name, withExtension: "svg",
                                               subdirectory: sub),
                   let asset = try? parse(url) {
                    result[name] = asset
                    break
                }
            }
        }
        return result
    }()

    /// 渲染侧 → 对应素材（双手档用 both-hands，单手档用对应手的文件）
    static func asset(for sides: [HandSide]) -> HandGuideAsset? {
        guard !sides.isEmpty else { return nil }
        let name = sides.count > 1 ? "both-hands" : (sides[0] == .right ? "right-hand" : "left-hand")
        return assets[name]
    }

    static func parse(_ url: URL) throws -> HandGuideAsset {
        let delegate = SVGDelegate()
        let parser = XMLParser(contentsOf: url)
        parser?.delegate = delegate
        parser?.parse()
        return HandGuideAsset(viewBox: delegate.viewBox, groups: delegate.groups)
    }
}

// MARK: - XML 解析（收集顶层按键分组）

private final class SVGDelegate: NSObject, XMLParserDelegate {
    var viewBox = CGSize(width: 716.3, height: 380)
    private(set) var groups: [String: [HandGuideAsset.Shape]] = [:]

    /// 组 id 栈（嵌套 g 时沿用外层命名组；无命名的嵌套 g 不开新组）
    private var idStack: [String?] = [nil]
    /// 透明度栈（嵌套 st3 组 ×0.5）
    private var opacityStack: [Double] = [1]

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes attrs: [String: String] = [:]) {
        if name == "svg", let box = attrs["viewBox"] {
            let nums = box.split(whereSeparator: { " ,".contains($0) }).compactMap { Double($0) }
            if nums.count == 4 { viewBox = CGSize(width: nums[2], height: nums[3]) }
        }
        guard name == "g" || name == "path" else { return }

        if name == "g" {
            let classes = Self.classes(attrs)
            if let id = attrs["id"], !id.isEmpty {
                idStack.append(id)
            } else {
                idStack.append(idStack.last ?? nil)
            }
            opacityStack.append(opacityStack.last! * (classes.contains("st3") ? 0.5 : 1))
            return
        }

        // path 元素
        guard name == "path", let d = attrs["d"], let cg = SVGPathParser.makePath(d) else { return }
        let classes = Self.classes(attrs)
        let shape = HandGuideAsset.Shape(path: cg, classes: classes,
                                         opacity: opacityStack.last ?? 1)
        if let id = idStack.last ?? nil {
            groups[id, default: []].append(shape)
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                qualifiedName: String?) {
        if name == "g" {
            idStack.removeLast()
            opacityStack.removeLast()
        }
    }

    private static func classes(_ attrs: [String: String]) -> Set<String> {
        Set((attrs["class"] ?? "").split(separator: " ").map(String.init))
    }
}

// MARK: - SVG path d 解析器

/// 覆盖 M/L/H/V/C/S/Q/T/A/Z 及小写相对命令的最小实现，
/// 足够解析 Illustrator 导出的手型素材（以 M/c/s/H/z 为主）。
enum SVGPathParser {

    static func makePath(_ d: String) -> CGPath? {
        var text = Substring(d)
        let cg = CGMutablePath()
        var current = CGPoint.zero
        var start = CGPoint.zero
        var lastCubicControl: CGPoint? = nil
        var lastQuadControl: CGPoint? = nil
        /// 当前命令（M 之后的隐式重复按 L 处理）
        var cmd: Character = " "
        var anyCommand = false

        func skip() {
            while let c = text.first, c == " " || c == "," || c == "\n" || c == "\r" || c == "\t" {
                text = text.dropFirst()
            }
        }
        func number() -> CGFloat? {
            skip()
            var end = text.startIndex
            var seenDot = false
            var valid = false
            while end < text.endIndex {
                let c = text[end]
                if c.isNumber { valid = true; end = text.index(after: end); continue }
                if c == "-" || c == "+" {
                    // 符号：仅允许出现在开头或指数符号之后
                    let afterExp = end > text.startIndex
                        && (text[text.index(before: end)] == "e" || text[text.index(before: end)] == "E")
                    if afterExp || !valid { end = text.index(after: end); continue }
                    break
                }
                if c == ".", !seenDot { seenDot = true; end = text.index(after: end); continue }
                if (c == "e" || c == "E"), valid { end = text.index(after: end); continue }
                break
            }
            guard valid else { return nil }
            let token = String(text[text.startIndex..<end])
            text = text[end...]
            return CGFloat(Double(token) ?? 0)
        }
        func pair() -> (CGFloat, CGFloat)? {
            guard let x = number(), let y = number() else { return nil }
            return (x, y)
        }

        while true {
            skip()
            if let c = text.first, c.isLetter {
                cmd = c
                text = text.dropFirst()
                anyCommand = true
            } else if !anyCommand {
                break
            }
            let upper = cmd.uppercased().first ?? cmd
            let relative = cmd.isLowercase && cmd != "z" && cmd != "Z"

            switch upper {
            case "M":
                guard let (x, y) = pair() else { return cg.isEmpty ? nil : cg }
                let p = relative ? CGPoint(x: current.x + x, y: current.y + y)
                                 : CGPoint(x: x, y: y)
                cg.move(to: p)
                current = p
                start = p
                cmd = relative ? "l" : "L"   // 隐式后续对为直线
            case "L":
                guard let (x, y) = pair() else { return cg }
                current = relative ? CGPoint(x: current.x + x, y: current.y + y)
                                   : CGPoint(x: x, y: y)
                cg.addLine(to: current)
            case "H":
                guard let x = number() else { return cg }
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                cg.addLine(to: current)
            case "V":
                guard let y = number() else { return cg }
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                cg.addLine(to: current)
            case "C":
                guard let (x1, y1) = pair(), let (x2, y2) = pair(), let (x, y) = pair() else { return cg }
                let p1 = relative ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let p2 = relative ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let p = relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                cg.addCurve(to: p, control1: p1, control2: p2)
                lastCubicControl = p2
                lastQuadControl = nil
                current = p
            case "S":
                guard let (x2, y2) = pair(), let (x, y) = pair() else { return cg }
                let p1: CGPoint
                if let last = lastCubicControl {
                    p1 = CGPoint(x: 2 * current.x - last.x, y: 2 * current.y - last.y)
                } else {
                    p1 = current
                }
                let p2 = relative ? CGPoint(x: current.x + x2, y: current.y + y2) : CGPoint(x: x2, y: y2)
                let p = relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                cg.addCurve(to: p, control1: p1, control2: p2)
                lastCubicControl = p2
                lastQuadControl = nil
                current = p
            case "Q":
                guard let (x1, y1) = pair(), let (x, y) = pair() else { return cg }
                let q = relative ? CGPoint(x: current.x + x1, y: current.y + y1) : CGPoint(x: x1, y: y1)
                let p = relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                cg.addQuadCurve(to: p, control: q)
                lastQuadControl = q
                lastCubicControl = nil
                current = p
            case "T":
                guard let (x, y) = pair() else { return cg }
                let q: CGPoint
                if let last = lastQuadControl {
                    q = CGPoint(x: 2 * current.x - last.x, y: 2 * current.y - last.y)
                } else {
                    q = current
                }
                let p = relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                cg.addQuadCurve(to: p, control: q)
                lastQuadControl = q
                lastCubicControl = nil
                current = p
            case "A":
                guard let rx = number(), let ry = number(),
                      let rot = number(), let large = number(), let sweep = number(),
                      let (x, y) = pair() else { return cg }
                let p = relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                SVGPathParser.appendArc(to: cg, from: current, to: p,
                                        rx: abs(rx), ry: abs(ry),
                                        rotation: rot * .pi / 180,
                                        largeArc: large != 0, sweep: sweep != 0)
                current = p
                lastCubicControl = nil
                lastQuadControl = nil
            case "Z":
                cg.closeSubpath()
                current = start
                anyCommand = false
            default:
                return cg.isEmpty ? nil : cg
            }
            // M 之后命令保持（隐式 L 已处理）
        }
        return cg.isEmpty ? nil : cg
    }

    /// 椭圆弧（SVG A 命令，端点参数化）→ 三次贝塞尔（W3C 规范算法）
    static func appendArc(to cg: CGMutablePath, from p0: CGPoint, to p1: CGPoint,
                          rx: CGFloat, ry: CGFloat, rotation: CGFloat,
                          largeArc: Bool, sweep: Bool) {
        guard rx > 0, ry > 0, p0 != p1 else {
            cg.addLine(to: p1)
            return
        }
        let cosRot = cos(rotation), sinRot = sin(rotation)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1 = cosRot * dx + sinRot * dy
        let y1 = -sinRot * dx + cosRot * dy
        var rxA = rx, ryA = ry
        // 半径过小时的扩正（规范 F6.2）
        let lambda = x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry)
        if lambda > 1 {
            let s = sqrt(lambda)
            rxA *= s; ryA *= s
        }
        let sign: CGFloat = (largeArc != sweep) ? 1 : -1
        let num = max(rxA * rxA * ryA * ryA - rxA * rxA * y1 * y1 - ryA * ryA * x1 * x1, 0)
        let den = rxA * rxA * y1 * y1 + ryA * ryA * x1 * x1
        let coef = sign * sqrt(den == 0 ? 0 : num / den)
        let cxp = coef * rxA * y1 / ryA
        let cyp = -coef * ryA * x1 / rxA
        let center = CGPoint(x: cosRot * cxp - sinRot * cyp + (p0.x + p1.x) / 2,
                             y: sinRot * cxp + cosRot * cyp + (p0.y + p1.y) / 2)

        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let dot = ux * vx + uy * vy
            let len = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
            var a = len == 0 ? 0 : acos(min(1, max(-1, dot / len)))
            if ux * vy - uy * vx < 0 { a = -a }
            return a
        }
        let theta1 = angle(1, 0, (x1 - cxp) / rxA, (y1 - cyp) / ryA)
        var delta = angle((x1 - cxp) / rxA, (y1 - cyp) / ryA,
                          (-x1 - cxp) / rxA, (-y1 - cyp) / ryA)
        if !sweep, delta < 0 { delta += 2 * .pi }
        if sweep, delta > 0 { delta -= 2 * .pi }

        // 分段（每 ≤90° 一段三次曲线）
        let segments = Int(ceil(abs(delta) / (.pi / 2)))
        let step = delta / CGFloat(segments)
        let t = 4 / 3 * tan(step / 4)
        var theta = theta1
        var pPrev = p0
        for _ in 0..<segments {
            let thetaNext = theta + step
            let cosT = cos(theta), sinT = sin(theta)
            let cosN = cos(thetaNext), sinN = sin(thetaNext)
            func sv(_ a: CGFloat, _ b: CGFloat) -> CGPoint {
                CGPoint(x: cosRot * a - sinRot * b + center.x,
                        y: sinRot * a + cosRot * b + center.y)
            }
            let endPoint = sv(rxA * cosN, ryA * sinN)
            let c1 = sv(rxA * (cosT - t * sinT), ryA * (sinT + t * cosT))
            let c2 = sv(rxA * (cosN + t * sinN), ryA * (sinN - t * cosN))
            cg.addCurve(to: endPoint, control1: c1, control2: c2)
            pPrev = endPoint
            theta = thetaNext
        }
        _ = pPrev
    }
}
