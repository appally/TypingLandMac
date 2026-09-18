import SwiftUI
import TypingLandCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 锁定浅色外观：整套 UI 是按 Duo 浅色设计系统画的（白卡硬边、深灰文字），
        // 跟随系统深色会导致 popover/面板等系统容器里出现"深灰字压深底"不可读。
        NSApp.appearance = NSAppearance(named: .aqua)
        #if DEBUG
        // 诊断实例（TYPINGLAND_DIAG* 环境变量驱动，从 shell 直启裸二进制）不会自动
        // 激活到前台，截图链路会被浏览器等前置窗口盖住：自激活 + 临时浮层级双保险
        if ProcessInfo.processInfo.environment["TYPINGLAND_DIAG"] != nil
            || ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_PUSH"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NSApp.activate(ignoringOtherApps: true)
                for window in NSApp.windows where window.isVisible {
                    window.level = .floating
                }
            }
        }
        #endif
    }
}

@main
struct TypingLandApp: App {
    @State private var appModel = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        #if DEBUG
        // 无头视觉回归快照：TYPINGLAND_SNAP=<gameId,...> 离屏渲染游戏场景并退出，
        // 不依赖屏幕状态（截屏 API 在睡眠/锁屏下只能拿到黑图/锁屏）
        if DiagSnapshot.runIfNeeded() {
            exit(0)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup("Typing Land") {
            AppRoot()
                .environment(appModel)
        }
        .windowResizability(.contentMinSize)

        // macOS 规范：设置必须出现在应用菜单 "Settings… ⌘,"（审核关注项）。
        // Settings 是独立 scene，不继承 WindowGroup 的 environment，词库管理
        // 需要 AppModel（导入/移除后重建课程库），必须显式注入。
        Settings {
            SettingsView()
                .environment(appModel)
                .frame(width: 560, height: 620)
        }
    }
}
