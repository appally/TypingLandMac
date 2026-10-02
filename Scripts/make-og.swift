// 生成宣传页 OG 分享图（1200×630）：深空底 + 行星主视觉 + 标语 + 3D 下载按钮。
// 与 make-icon.swift 同一品牌几何与口音：亮饱和平涂、白描边、硬偏移阴影（无模糊）。
// 用法：swift Scripts/make-og.swift website/assets/og.png
import AppKit

let size = NSSize(width: 1200, height: 630)
let image = NSImage(size: size)
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

func duo(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
let space = duo(0x1E2A4A)
let shadowNavy = duo(0x0F1930)
let planetBlue = duo(0x1CB0F6)
let capTop = duo(0x8EE000)
let capEdge = duo(0x58CC02)
let capStroke = duo(0x46A302)
let ink = duo(0x14203B)
let starGold = duo(0xFFC800)
let starEdge = duo(0xE0AC00)

func fillCircle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(ovalIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)).fill()
}
func starPath(center: CGPoint, radius: CGFloat) -> NSBezierPath {
    let p = NSBezierPath()
    for i in 0..<10 {
        let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
        let r = i.isMultiple(of: 2) ? radius : radius * 0.5
        let pt = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
        i == 0 ? p.move(to: pt) : p.line(to: pt)
    }
    p.close()
    return p
}
func withTransform(center c: CGPoint, degrees: CGFloat, _ body: () -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y)
    ctx.rotate(by: degrees * .pi / 180)
    body()
    ctx.restoreGState()
}
func drawStar(at c: CGPoint, radius: CGFloat, rot: CGFloat, color: NSColor) {
    withTransform(center: c, degrees: rot) {
        color.setFill()
        starPath(center: .zero, radius: radius).fill()
    }
}

// ---------- 图形层：统一翻转为屏幕直觉坐标（y 向下） ----------
ctx.saveGState()
ctx.translateBy(x: 0, y: size.height)
ctx.scaleBy(x: 1, y: -1)

// 深空底 + 品牌绿唇边
space.setFill()
NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
duo(0x46A302).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 616, width: 1200, height: 14)).fill()

// 星光（避开左侧文案区）
for (x, y, r, sparkle, col) in [
    (60, 60, 12, true, NSColor.white), (320, 70, 10, true, NSColor.white),
    (860, 60, 10, true, duo(0xCE82FF)), (1130, 70, 11, true, NSColor.white),
    (600, 560, 10, true, NSColor.white), (180, 40, 4, false, capTop),
    (560, 44, 4, false, NSColor.white), (660, 130, 3.5, false, NSColor.white),
    (40, 150, 4, false, duo(0xCE82FF)), (300, 582, 4, false, capTop),
    (740, 600, 3.5, false, NSColor.white), (1160, 180, 4, false, capTop),
    (760, 190, 4, false, NSColor.white), (1160, 430, 4, false, NSColor.white),
] as [(CGFloat, CGFloat, CGFloat, Bool, NSColor)] {
    if sparkle {
        let p = NSBezierPath()
        for i in 0..<8 {
            let angle = CGFloat(i) * .pi / 4 - CGFloat.pi / 2
            let rr = i.isMultiple(of: 2) ? r : r * 0.3
            let pt = CGPoint(x: x + rr * cos(angle), y: y + rr * sin(angle))
            i == 0 ? p.move(to: pt) : p.line(to: pt)
        }
        p.close()
        col.setFill()
        p.fill()
    } else {
        fillCircle(x, y, r, col)
    }
}

// ---------- 行星主视觉（与 make-icon.swift 同一套几何） ----------
let pc = CGPoint(x: 930, y: 320)
let pr: CGFloat = 195
let ringRx: CGFloat = 300
let ringRy: CGFloat = 96
let ringAngle: CGFloat = 13
let ringCenter = CGPoint(x: pc.x, y: pc.y + 52)

fillCircle(pc.x, pc.y + 18, pr, shadowNavy)

func withRing(_ body: () -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: ringCenter.x, y: ringCenter.y)
    ctx.rotate(by: ringAngle * .pi / 180)
    body()
    ctx.restoreGState()
}
func strokeRing(_ outline: CGFloat, _ inner: CGFloat) {
    withRing {
        let ring = NSBezierPath(ovalIn: CGRect(x: -ringRx, y: -ringRy, width: ringRx * 2, height: ringRy * 2))
        shadowNavy.setStroke(); ring.lineWidth = outline; ring.stroke()
        NSColor.white.setStroke(); ring.lineWidth = inner; ring.stroke()
    }
}
strokeRing(26, 17)

fillCircle(pc.x, pc.y, pr, NSColor.white)
fillCircle(pc.x, pc.y, pr - 8, planetBlue)

ctx.saveGState()
NSBezierPath(ovalIn: CGRect(x: pc.x - (pr - 8), y: pc.y - (pr - 8),
                            width: (pr - 8) * 2, height: (pr - 8) * 2)).addClip()
for (rect, rot) in [(CGRect(x: 860, y: 130, width: 140, height: 92), CGFloat(4)),
                    (CGRect(x: 790, y: 220, width: 96, height: 82), CGFloat(-7)),
                    (CGRect(x: 996, y: 210, width: 96, height: 86), CGFloat(6)),
                    (CGRect(x: 876, y: 400, width: 150, height: 82), CGFloat(-3))] {
    let c = CGPoint(x: rect.midX, y: rect.midY)
    withTransform(center: c, degrees: rot) {
        let local = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)
        let edge = NSBezierPath(roundedRect: local.offsetBy(dx: 0, dy: 8), xRadius: rect.width * 0.3, yRadius: rect.width * 0.3)
        let top = NSBezierPath(roundedRect: local, xRadius: rect.width * 0.3, yRadius: rect.width * 0.3)
        capEdge.setFill(); edge.fill()
        capTop.setFill(); top.fill()
        capStroke.setStroke(); top.lineWidth = 3.4; top.stroke()
    }
}
ctx.restoreGState()

fillCircle(pc.x - 60, pc.y - 20, 22, ink)
fillCircle(pc.x + 60, pc.y - 20, 22, ink)
fillCircle(pc.x - 52, pc.y - 28, 7.5, NSColor.white)
fillCircle(pc.x + 68, pc.y - 28, 7.5, NSColor.white)
let mouth = NSBezierPath()
mouth.appendArc(withCenter: CGPoint(x: pc.x, y: pc.y + 18), radius: 40,
                startAngle: 0, endAngle: 180, clockwise: false)
mouth.close()
ink.setFill(); mouth.fill()
ctx.saveGState()
mouth.addClip()
fillCircle(pc.x, pc.y + 52, 23, duo(0xFF8FAB))
ctx.restoreGState()

withRing {
    NSBezierPath(rect: CGRect(x: -ringRx - 40, y: 0.4, width: (ringRx + 40) * 2, height: ringRy + 60)).addClip()
    let ring = NSBezierPath(ovalIn: CGRect(x: -ringRx, y: -ringRy, width: ringRx * 2, height: ringRy * 2))
    shadowNavy.setStroke(); ring.lineWidth = 26; ring.stroke()
    NSColor.white.setStroke(); ring.lineWidth = 17; ring.stroke()
}

// 金星伴星 + 轨迹
for t in stride(from: CGFloat(0.18), to: 0.31, by: 0.04) {
    let ang = t * .pi
    fillCircle(pc.x + (pr + 58) * cos(ang), pc.y + (pr + 58) * sin(ang), 6.5, starGold)
}
let sc = CGPoint(x: 1082, y: 522)
let sr: CGFloat = 54
drawStar(at: CGPoint(x: sc.x, y: sc.y + 10), radius: sr, rot: -10, color: shadowNavy)
drawStar(at: CGPoint(x: sc.x, y: sc.y + 7), radius: sr, rot: -10, color: starEdge)
drawStar(at: sc, radius: sr + 7, rot: -10, color: NSColor.white)
drawStar(at: sc, radius: sr, rot: -10, color: starGold)

ctx.restoreGState()   // 结束翻转图形层

// ---------- 文本与按钮（原生坐标系绘制，y 自底向上） ----------
let para = NSMutableParagraphStyle(); para.lineSpacing = 10
NSAttributedString(string: "把键盘，\n变成孩子的宇宙", attributes: [
    .font: NSFont.systemFont(ofSize: 62, weight: .black),
    .foregroundColor: NSColor.white,
    .paragraphStyle: para,
]).draw(at: NSPoint(x: 70, y: 367))

NSAttributedString(string: "键盘星球 KeyboardPlanet · 边打字边背单词", attributes: [
    .font: NSFont.systemFont(ofSize: 28, weight: .bold),
    .foregroundColor: capTop,
]).draw(at: NSPoint(x: 72, y: 300))

// 3D 下载按钮（硬阴影唇边）
duo(0x46A302).setFill()
NSBezierPath(roundedRect: NSRect(x: 70, y: 205, width: 340, height: 64), xRadius: 18, yRadius: 18).fill()
duo(0x58CC02).setFill()
NSBezierPath(roundedRect: NSRect(x: 70, y: 211, width: 340, height: 64), xRadius: 18, yRadius: 18).fill()
NSAttributedString(string: "免费下载 · 完全离线", attributes: [
    .font: NSFont.systemFont(ofSize: 26, weight: .heavy),
    .foregroundColor: NSColor.white,
]).draw(at: NSPoint(x: 106, y: 231))

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("OG 图渲染失败")
}
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "og.png"
try! png.write(to: URL(fileURLWithPath: out))
print("OG 图已生成: \(out)")
