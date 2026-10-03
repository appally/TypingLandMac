// 把满幅方形原画裁成 macOS squircle 图标母图（1024×1024，四角透明）。
// 圆角半径 232@1024，与 Scripts/make-icon.swift 现行管线一致。
// 用法：swift Scripts/mask-icon.swift <输入.png> <输出.png>
import AppKit

guard CommandLine.arguments.count > 2 else {
    FileHandle.standardError.write("用法: swift mask-icon.swift <输入.png> <输出.png>\n".data(using: .utf8)!)
    exit(1)
}
let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputPath = CommandLine.arguments[2]

guard let image = NSImage(contentsOf: inputURL),
      let tiff = image.tiffRepresentation,
      let src = NSBitmapImageRep(data: tiff) else {
    FileHandle.standardError.write("无法读取输入图片\n".data(using: .utf8)!)
    exit(1)
}

let size = 1024
let radius: CGFloat = 232

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { exit(1) }
rep.size = NSSize(width: size, height: size)

NSGraphicsContext.saveGraphicsState()
guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { exit(1) }
NSGraphicsContext.current = ctx

let path = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: size, height: size),
                        xRadius: radius, yRadius: radius)
path.addClip()
src.draw(in: NSRect(x: 0, y: 0, width: size, height: size))

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try! png.write(to: URL(fileURLWithPath: outputPath))
print("遮罩完成: \(outputPath)")
