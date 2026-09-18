// 生成宣传页 OG 分享图（1200×630）：品牌绿底 + 键帽 + 标语。
// 用法：swift Scripts/make-og.swift website/assets/og.png
// 与 make-icon.swift 同一思路：AppKit 程序化绘制，不依赖设计稿。
import AppKit

let size = NSSize(width: 1200, height: 630)
let image = NSImage(size: size)
image.lockFocus()

// 背景：品牌绿平涂 + 底部深绿唇边
NSColor(hex: 0x58CC02).setFill()
NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
NSColor(hex: 0x46A302).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1200, height: 14)).fill()

// 装饰键帽（左下、右上两组）
func keycap(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ letter: String?, _ tint: NSColor?) {
    let cap = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: w * 0.22, yRadius: w * 0.22)
    NSColor.white.withAlphaComponent(0.16).setFill()
    cap.fill()
    if let tint {
        tint.setFill()
        NSBezierPath(roundedRect: NSRect(x: x + w * 0.12, y: y + h * 0.62, width: w * 0.76, height: h * 0.14), xRadius: 4, yRadius: 4).fill()
    }
    if let letter {
        let p = NSMutableParagraphStyle(); p.alignment = .center
        NSAttributedString(string: letter, attributes: [
            .font: NSFont.systemFont(ofSize: h * 0.42, weight: .heavy),
            .foregroundColor: NSColor.white.withAlphaComponent(0.85),
            .paragraphStyle: p,
        ]).draw(in: NSRect(x: x, y: y + h * 0.08, width: w, height: h * 0.5))
    }
}
for (i, l) in ["A", "S", "D", "F"].enumerated() { keycap(70 + CGFloat(i) * 96, 96, 80, 80, l, nil) }
for (i, l) in ["J", "K", "L"].enumerated() { keycap(860 + CGFloat(i) * 96, 440, 80, 80, l, nil) }
keycap(70, 470, 80, 80, nil, NSColor(hex: 0xFFC800))
keycap(170, 470, 80, 80, nil, NSColor(hex: 0xCE82FF))

// 主文案
let title = "把键盘，变成孩子的游乐场"
let para = NSMutableParagraphStyle(); para.lineSpacing = 6
NSAttributedString(string: title, attributes: [
    .font: NSFont.systemFont(ofSize: 78, weight: .black),
    .foregroundColor: NSColor.white,
    .paragraphStyle: para,
]).draw(at: NSPoint(x: 70, y: 330))

NSAttributedString(string: "Typing Land · Mac 原生儿童打字游戏", attributes: [
    .font: NSFont.systemFont(ofSize: 34, weight: .bold),
    .foregroundColor: NSColor.white.withAlphaComponent(0.92),
]).draw(at: NSPoint(x: 72, y: 262))

// 星星点缀
func star(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
    let p = NSBezierPath()
    for i in 0..<10 {
        let angle = CGFloat.pi / 2 + CGFloat(i) * .pi / 5
        let radius = i.isMultiple(of: 2) ? r : r * 0.42
        let pt = NSPoint(x: cx + radius * cos(angle), y: cy + radius * sin(angle))
        i == 0 ? p.move(to: pt) : p.line(to: pt)
    }
    p.close()
    NSColor(hex: 0xFFC800).setFill()
    p.fill()
}
star(1050, 120, 46)
star(1130, 210, 28)

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("OG 图渲染失败")
}
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "og.png"
try! png.write(to: URL(fileURLWithPath: out))
print("OG 图已生成: \(out)")

extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
