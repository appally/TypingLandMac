// 程序化生成应用图标（AppKit 绘制 → PNG）：
// 打字星球品牌主视觉——深空底 + 键帽大陆行星 + 轨道环 + 金星伴星。
// 设计基准：design/concepts/appicon-concept.png（概念稿的程序化重绘）；
// 与应用内 Duo 设计系统同一口音：亮饱和平涂、白描边、硬偏移阴影（radius 0，无模糊）。
// 用法：swift Scripts/make-icon.swift build/AppIcon-1024.png
import AppKit

let arguments = CommandLine.arguments
let output = arguments.count > 1 ? arguments[1] : "AppIcon-1024.png"

let size: CGFloat = 1024
let radius: CGFloat = 232          // macOS 图标的超椭圆近似圆角
let canvas = size

// ---------- 色板（与 Theme.swift 的 Duo 色板同源） ----------
func duo(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
let space      = duo(0x1E2A4A)   // 深空底
let hardShadow = duo(0x0F1930)   // 硬阴影（背景加深，不用黑色）
let planetBlue = duo(0x1CB0F6)   // Duo blue
let capTop     = duo(0x8EE000)   // 键帽面（官网 brand-mark 同款浅绿）
let capEdge    = duo(0x58CC02)   // 键帽唇边（Duo green）
let capStroke  = duo(0x46A302)   // 键帽描边（Duo greenEdge）
let starGold   = duo(0xFFC800)   // Duo yellow
let starEdge   = duo(0xE0AC00)
let ink        = duo(0x14203B)   // 五官墨色
let white      = NSColor.white
let purple     = duo(0xCE82FF)
let mint       = duo(0x8EE000)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size), pixelsHigh: Int(size),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else {
    FileHandle.standardError.write("无法创建位图\n".data(using: .utf8)!)
    exit(1)
}
rep.size = NSSize(width: size, height: size)

NSGraphicsContext.saveGraphicsState()
guard let nsContext = NSGraphicsContext(bitmapImageRep: rep) else {
    FileHandle.standardError.write("无法创建绘图上下文\n".data(using: .utf8)!)
    exit(1)
}
NSGraphicsContext.current = nsContext
let ctx = nsContext.cgContext

// NSGraphicsContext(bitmapImageRep:) 实为标准坐标系（左下原点，y 向上）。
// 这里统一翻转为"左上原点、y 向下"的屏幕直觉坐标，本脚本所有坐标/注释均按视觉方向书写。
ctx.translateBy(x: 0, y: canvas)
ctx.scaleBy(x: 1, y: -1)

// ---------- 工具 ----------
func fillCircle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(ovalIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)).fill()
}
func strokeCircle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: NSColor, _ w: CGFloat) {
    color.setStroke()
    NSBezierPath(ovalIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)).stroke()
    NSBezierPath.defaultLineWidth = 10 // 重置，防止外部依赖
}

/// 在"绕指定中心旋转 degrees"的上下文里作画
func withTransform(center c: CGPoint, degrees: CGFloat, _ body: () -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y)
    ctx.rotate(by: degrees * .pi / 180)
    body()
    ctx.restoreGState()
}

/// 五角星路径（尖角朝上）
func starPath(center: CGPoint, radius: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    for i in 0..<10 {
        let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
        let r = i.isMultiple(of: 2) ? radius : radius * 0.5
        let pt = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
        i == 0 ? path.move(to: pt) : path.line(to: pt)
    }
    path.close()
    return path
}

func drawStar(at c: CGPoint, radius: CGFloat, rot: CGFloat, color: NSColor) {
    withTransform(center: c, degrees: rot) {
        color.setFill()
        starPath(center: .zero, radius: radius).fill()
    }
}

/// 四角星光（凹边菱形星）
func sparklePath(center: CGPoint, radius: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    let inner = radius * 0.30
    for i in 0..<8 {
        let angle = CGFloat(i) * .pi / 4 - CGFloat.pi / 2
        let r = i.isMultiple(of: 2) ? radius : inner
        let pt = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
        i == 0 ? path.move(to: pt) : path.line(to: pt)
    }
    path.close()
    return path
}

/// 旋转后的圆角矩形键帽：唇边层（下移 12）+ 顶层 + 描边
func drawKeycap(_ rect: CGRect, _ rot: CGFloat) {
    withTransform(center: CGPoint(x: rect.midX, y: rect.midY), degrees: rot) {
        let local = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)
        let corner = rect.width * 0.30
        let edge = NSBezierPath(roundedRect: local.offsetBy(dx: 0, dy: 12), xRadius: corner, yRadius: corner)
        let top  = NSBezierPath(roundedRect: local, xRadius: corner, yRadius: corner)
        capEdge.setFill(); edge.fill()
        capTop.setFill();  top.fill()
        capStroke.setStroke(); top.lineWidth = 5; top.stroke()
    }
}

// ---------- ① 深空底（裁进 squircle） ----------
let bgPath = NSBezierPath(roundedRect: CGRect(x: 0, y: 0, width: canvas, height: canvas),
                          xRadius: radius, yRadius: radius)
ctx.saveGState()
bgPath.addClip()
space.setFill()
bgPath.fill()

// 固定坐标的星光（可复现，不引入随机数）：w=白 p=紫 g=绿 y=金
for (x, y, r, kind, col) in [
    (150, 150, 26, 1, white), (310, 92, 17, 1, white), (620, 58, 13, 1, white),
    (760, 96, 15, 1, white), (872, 142, 24, 1, purple), (934, 322, 20, 1, starGold),
    (96, 384, 20, 1, mint), (76, 662, 17, 1, white), (202, 902, 24, 1, purple),
    (424, 934, 17, 1, white), (702, 950, 20, 1, mint), (950, 602, 17, 1, white),
    (220, 262, 6, 0, white), (112, 542, 5, 0, white), (182, 762, 7, 0, mint),
    (352, 882, 5, 0, white), (562, 902, 6, 0, white), (862, 902, 7, 0, purple),
    (932, 762, 5, 0, white), (892, 482, 6, 0, white), (62, 222, 5, 0, white),
    (500, 70, 6, 0, white), (392, 60, 5, 0, purple), (978, 182, 5, 0, white),
] as [(CGFloat, CGFloat, CGFloat, Int, NSColor)] {
    col.setFill()
    switch kind {
    case 1: sparklePath(center: CGPoint(x: x, y: y), radius: r).fill()
    default: fillCircle(x, y, r, col)
    }
}

// ---------- ② 行星参数 ----------
let pc = CGPoint(x: 495, y: 465)      // 行星中心
let pr: CGFloat = 300                  // 行星半径

// 行星硬阴影（整体下移，无模糊）
fillCircle(pc.x, pc.y + 26, pr, hardShadow)

// ---------- ③ 轨道环（中心相对行星下移，让前半环压在行星下三分之一） ----------
let ringRx: CGFloat = 445
let ringRy: CGFloat = 140
let ringAngle: CGFloat = 13
let ringCenter = CGPoint(x: pc.x, y: pc.y + 78)
func withRingTransform(_ body: () -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: ringCenter.x, y: ringCenter.y)
    ctx.rotate(by: ringAngle * .pi / 180)
    body()
    ctx.restoreGState()
}
func strokeRing(_ outline: CGFloat, _ inner: CGFloat) {
    withRingTransform {
        let ring = NSBezierPath(ovalIn: CGRect(x: -ringRx, y: -ringRy, width: ringRx * 2, height: ringRy * 2))
        hardShadow.setStroke(); ring.lineWidth = outline; ring.stroke()
        white.setStroke();      ring.lineWidth = inner;  ring.stroke()
    }
}
strokeRing(40, 26)

// ---------- ④ 行星本体（白描边 → 蓝底 → 键帽大陆 → 脸） ----------
fillCircle(pc.x, pc.y, pr, white)
fillCircle(pc.x, pc.y, pr - 12, planetBlue)

// 键帽大陆（裁进行星圆，双层平涂做硬边唇口）
ctx.saveGState()
NSBezierPath(ovalIn: CGRect(x: pc.x - (pr - 12), y: pc.y - (pr - 12),
                            width: (pr - 12) * 2, height: (pr - 12) * 2)).addClip()
for (x, y, w, h, rot) in [
    (170, 140, 160, 115, CGFloat(-8)), (330, 105, 140, 125, 5),
    (540, 100, 200, 125, -3), (690, 240, 150, 150, 8),
    (640, 430, 130, 105, -7), (140, 410, 130, 105, 9),
    (400, 610, 240, 115, 2), (600, 590, 130, 100, -5),
] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] {
    drawKeycap(CGRect(x: x, y: y, width: w, height: h), rot)
}
ctx.restoreGState()

// 脸：双眼 + 高光 + 张嘴笑 + 小舌头
// 注意：本上下文已翻转，appendArc 的 clockwise:false 才是"经过 +y（视觉下方）"
fillCircle(pc.x - 72, pc.y - 30, 27, ink)
fillCircle(pc.x + 72, pc.y - 30, 27, ink)
fillCircle(pc.x - 63, pc.y - 40, 9, white)
fillCircle(pc.x + 81, pc.y - 40, 9, white)
let mouth = NSBezierPath()
mouth.appendArc(withCenter: CGPoint(x: pc.x, y: pc.y + 22), radius: 48,
                startAngle: 0, endAngle: 180, clockwise: false)
mouth.close()
ink.setFill(); mouth.fill()
ctx.saveGState()
mouth.addClip()
fillCircle(pc.x, pc.y + 62, 28, duo(0xFF8FAB))
ctx.restoreGState()

// ---------- ⑤ 轨道环（前半：重画下半段，压在行星之上） ----------
withRingTransform {
    let clip = NSBezierPath(rect: CGRect(x: -ringRx - 60, y: 0, width: (ringRx + 60) * 2, height: ringRy + 80))
    clip.addClip()
    let ring = NSBezierPath(ovalIn: CGRect(x: -ringRx, y: -ringRy, width: ringRx * 2, height: ringRy * 2))
    hardShadow.setStroke(); ring.lineWidth = 40; ring.stroke()
    white.setStroke();      ring.lineWidth = 26; ring.stroke()
}

// ---------- ⑥ 金星伴星 + 点点轨迹 ----------
// 轨迹：沿行星右下弧线的金点，引向伴星
for t in stride(from: CGFloat(0.18), to: 0.31, by: 0.04) {
    let ang = t * .pi
    fillCircle(pc.x + (pr + 72) * cos(ang), pc.y + (pr + 72) * sin(ang), 8, starGold)
}
let starC = CGPoint(x: 812, y: 780)
let starR: CGFloat = 98
drawStar(at: CGPoint(x: starC.x, y: starC.y + 14), radius: starR, rot: -10, color: hardShadow)
drawStar(at: CGPoint(x: starC.x, y: starC.y + 10), radius: starR, rot: -10, color: starEdge)
drawStar(at: starC, radius: starR + 10, rot: -10, color: white)
drawStar(at: starC, radius: starR, rot: -10, color: starGold)
// 伴星的脸
fillCircle(starC.x - 30, starC.y - 8, 9.5, ink)
fillCircle(starC.x + 30, starC.y - 8, 9.5, ink)
fillCircle(starC.x - 27, starC.y - 11, 3.5, white)
fillCircle(starC.x + 33, starC.y - 11, 3.5, white)
let starMouth = NSBezierPath()
starMouth.appendArc(withCenter: CGPoint(x: starC.x, y: starC.y + 10), radius: 16,
                    startAngle: 0, endAngle: 180, clockwise: false)
starMouth.close()
ink.setFill(); starMouth.fill()

ctx.restoreGState()   // squircle 裁剪
NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("PNG 编码失败\n".data(using: .utf8)!)
    exit(1)
}
try! png.write(to: URL(fileURLWithPath: output))
print("图标已生成: \(output)")
