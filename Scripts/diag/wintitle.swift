import CoreGraphics
import Foundation

// 打印指定 PID 的可见窗口 "id 标题"（诊断截图脚本用；每行一条）
let pid = Int32(CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "0")!
let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                      kCGNullWindowID) as? [[String: Any]] ?? []
for w in info where (w[kCGWindowOwnerPID as String] as? Int32) == pid {
    let id = w[kCGWindowNumber as String] as? Int ?? -1
    let name = w[kCGWindowName as String] as? String ?? ""
    print("\(id) \(name)")
}
