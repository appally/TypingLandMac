// 程序化生成应用图标（AppKit 绘制 → PNG）：
// 深色渐变圆角底 + 三排键帽 + 琥珀色高亮键（呼应练习场的“下一键”提示）。
// 用法：swift Scripts/make-icon.swift build/AppIcon-1024.png
import AppKit

let arguments = CommandLine.arguments
let output = arguments.count > 1 ? arguments[1] : "AppIcon-1024.png"

let size: CGFloat = 1024
let radius: CGFloat = 232          // macOS 图标的超椭圆近似圆角
let canvas = size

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

// 背景对角渐变
let bg = CGRect(x: 0, y: 0, width: canvas, height: canvas)
let bgPath = CGPath(roundedRect: bg, cornerWidth: radius, cornerHeight: radius, transform: nil)
ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()
let colors = [
    NSColor(calibratedRed: 0.20, green: 0.23, blue: 0.29, alpha: 1).cgColor,   // #333B49
    NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.12, alpha: 1).cgColor,   // #14161F
] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: colors, locations: [0, 1])!
// 注意：bitmapImageRep 上下文为翻转坐标系（左上原点），y 向下增长
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0),
                       end: CGPoint(x: canvas, y: canvas), options: [])

// 键帽绘制函数
func drawKey(_ rect: CGRect, highlight: Bool) {
    let path = CGPath(roundedRect: rect, cornerWidth: 26, cornerHeight: 26, transform: nil)
    // 先裁剪到键帽路径，渐变才不会涂满整个背景
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    if highlight {
        ctx.setShadow(offset: .zero, blur: 46,
                      color: NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.20, alpha: 0.65).cgColor)
        let glow = [
            NSColor(calibratedRed: 1.00, green: 0.74, blue: 0.26, alpha: 1).cgColor,
            NSColor(calibratedRed: 0.95, green: 0.55, blue: 0.05, alpha: 1).cgColor,
        ] as CFArray
        // 翻转坐标系：minY 是视觉顶部（亮）→ maxY 底部（暗）
        ctx.drawLinearGradient(CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                          colors: glow, locations: [0, 1])!,
                               start: CGPoint(x: rect.minX, y: rect.minY),
                               end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
    } else {
        let fill = [
            NSColor(calibratedRed: 0.31, green: 0.34, blue: 0.42, alpha: 1).cgColor,   // 上亮
            NSColor(calibratedRed: 0.22, green: 0.24, blue: 0.30, alpha: 1).cgColor,   // 下暗
        ] as CFArray
        ctx.drawLinearGradient(CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                          colors: fill, locations: [0, 1])!,
                               start: CGPoint(x: rect.minX, y: rect.minY),
                               end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
    }
    ctx.restoreGState()
    // 描边
    ctx.addPath(path)
    ctx.setStrokeColor(NSColor(white: 1, alpha: highlight ? 0.45 : 0.18).cgColor)
    ctx.setLineWidth(3)
    ctx.strokePath()
}

// 三排键帽（4 + 4 + 空格），高亮键在“主键行”首位（F 键意象）
let keyW: CGFloat = 128
let keyH: CGFloat = 124
let gap: CGFloat = 28
let rowStartX = (canvas - (4 * keyW + 3 * gap)) / 2
// 键区整体高度 3*keyH + 2*gap，垂直居中
let blockH = 3 * keyH + 2 * gap
let topMargin = (canvas - blockH) / 2

// 翻转坐标系：y 直接从顶部起算
for row in 0..<2 {
    for col in 0..<4 {
        let highlight = row == 1 && col == 0
        let rect = CGRect(x: rowStartX + CGFloat(col) * (keyW + gap),
                          y: topMargin + CGFloat(row) * (keyH + gap),
                          width: keyW, height: keyH)
        drawKey(rect, highlight: highlight)
    }
}
// 空格键
let spaceW: CGFloat = 4 * keyW + 3 * gap - 2 * (keyW + gap)   // 居中的宽键
let spaceRect = CGRect(x: (canvas - spaceW) / 2,
                       y: topMargin + 2 * (keyH + gap),
                       width: spaceW, height: keyH)
drawKey(spaceRect, highlight: false)

ctx.restoreGState()
NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("PNG 编码失败\n".data(using: .utf8)!)
    exit(1)
}
try! png.write(to: URL(fileURLWithPath: output))
print("图标已生成: \(output)")
