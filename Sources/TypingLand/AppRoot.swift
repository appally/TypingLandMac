import SwiftUI
import TypingLandCore

/// 根视图：无活跃档案 → 档案选择；否则主界面
struct AppRoot: View {
    @Environment(AppModel.self) private var appModel
    @State private var showingProfileSelect = false

    var body: some View {
        Group {
            if appModel.current == nil || showingProfileSelect {
                ProfileSelectView {
                    showingProfileSelect = false
                }
            } else {
                MainView(onSwitchProfile: { showingProfileSelect = true })
            }
        }
        .frame(minWidth: 1180, minHeight: 780)
        // 诊断钩子：TYPINGLAND_DIAG=1 启动时 2 秒后自截窗口到 /tmp/typingland_self.png，
        // 4 秒后再截一张到 /tmp/typingland_self2.png（世界地图此时已滚到底部，
        // 用于验证外部词汇包世界；应用截自己的窗口不需要屏幕录制权限）
        .task {
            guard ProcessInfo.processInfo.environment["TYPINGLAND_DIAG"] == "1" else { return }
            Self.diagLog("课程世界: \(appModel.curriculum.worlds.map { "\($0.id).\($0.name)" }.joined(separator: " "))")
            try? await Task.sleep(for: .seconds(2))
            Self.captureSelf()
            try? await Task.sleep(for: .seconds(2))
            Self.captureSelf(to: "/tmp/typingland_self2.png")
        }
    }

    static func captureSelf(to path: String = "/tmp/typingland_self.png") {
        guard let window = NSApplication.shared.windows.first,
              let image = CGWindowListCreateImage(
                  .null, .optionOnScreenOnly, CGWindowID(window.windowNumber),
                  [.bestResolution])
        else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
        Self.diagLog("自截完成: \(path) \(rep.pixelsWide)x\(rep.pixelsHigh)")
    }

    /// 诊断输出走 stderr（无缓冲，nohup 重定向下 print 会丢日志）
    static func diagLog(_ message: String) {
        FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    }
}
