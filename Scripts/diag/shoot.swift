import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// shoot.swift <pid|bounds> <输出.png> —— 诊断截图：
//   1) 全屏截图（screencapture -x 对整屏有权限；-l/-R 区域捕获在新系统上被拒）
//   2) 按 pid 找窗口 bounds（点坐标），按屏幕缩放系数换算成像素后裁剪
// 用法 A：shoot.swift <pid> out.png   自动找该进程的主窗口
// 用法 B：shoot.swift x,y,w,h out.png 直接给点坐标
func findBounds(pid: Int32) -> [String: CGFloat]? {
    let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                          kCGNullWindowID) as? [[String: Any]] ?? []
    var best: ([String: CGFloat], Int)?
    for w in info where (w[kCGWindowOwnerPID as String] as? Int32) == pid {
        guard let b = w[kCGWindowBounds as String] as? [String: CGFloat],
              let width = b["Width"], width > 200 else { continue }
        let area = Int(width * (b["Height"] ?? 0))
        if best == nil || area > best!.1 { best = (b, area) }
    }
    return best?.0
}

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: shoot <pid|b> out.png"); exit(2) }

var bounds: [String: CGFloat]?
if args[1].contains(",") {
    let v = args[1].split(separator: ",").compactMap { Double($0) }
    if v.count == 4 {
        bounds = ["X": v[0], "Y": v[1], "Width": v[2], "Height": v[3]]
    }
} else if let pid = Int32(args[1]) {
    bounds = findBounds(pid: pid)
}
guard let b = bounds else { print("no window"); exit(1) }

let fullURL = URL(fileURLWithPath: "/tmp/typingland-fullscreen.png")
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
proc.arguments = ["-x", fullURL.path]
try? proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0, let image = CGImageSourceCreateWithURL(fullURL as CFURL, nil),
      let cg = CGImageSourceCreateImageAtIndex(image, 0, nil) else { print("fullscreen shot failed"); exit(1) }

// 屏幕点坐标 → 截图像素：用截图宽 / 主屏点宽 推缩放
let screenPtWidth = CGDisplayBounds(CGMainDisplayID()).width
let scale = CGFloat(cg.width) / screenPtWidth
let x = Int((b["X"] ?? 0) * scale), y = Int((b["Y"] ?? 0) * scale)
let w = Int((b["Width"] ?? 0) * scale), h = Int((b["Height"] ?? 0) * scale)
let rect = CGRect(x: min(max(x, 0), cg.width - 1), y: min(max(y, 0), cg.height - 1),
                  width: min(w, cg.width - x), height: min(h, cg.height - y))
guard let cropped = cg.cropping(to: rect) else { print("crop failed"); exit(1) }

let out = URL(fileURLWithPath: args[2])
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, cropped, nil)
CGImageDestinationFinalize(dest)
print("ok \(out.path) \(cropped.width)x\(cropped.height)")
