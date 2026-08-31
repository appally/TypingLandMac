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
        // 诊断钩子：TYPINGLAND_DIAG=1 启动时 2 秒后自截窗口到 /tmp/typingland_self.png
        // （应用截自己的窗口不需要屏幕录制权限）
        .task {
            guard ProcessInfo.processInfo.environment["TYPINGLAND_DIAG"] == "1" else { return }
            try? await Task.sleep(for: .seconds(2))
            Self.captureSelf()
        }
    }

    static func captureSelf() {
        guard let window = NSApplication.shared.windows.first,
              let image = CGWindowListCreateImage(
                  .null, .optionOnScreenOnly, CGWindowID(window.windowNumber),
                  [.bestResolution])
        else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: "/tmp/typingland_self.png"))
        print("自截完成: /tmp/typingland_self.png \(rep.pixelsWide)x\(rep.pixelsHigh)")
    }
}
