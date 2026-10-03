import AppKit

// MARK: - 窗口红绿灯守护
//
// 主窗口走 hiddenTitleBar 自绘 chrome（Chrome.swift），红绿灯由系统悬浮在内容
// 上层。macOS 26 真机出现偶发故障：某次 Xcode 起跑的会话里红绿灯从主窗口上
// 整个消失（截图像素里不存在，激活/失焦都不出现），常规 open 启动无法复现——
// 疑似系统在窗口恢复/贴片时序下丢了 titlebar 容器或被内容视图盖住。
// 这里做防御性守护：主窗口成为 key/main、应用激活时断言——
//   ① styleMask 含 closable/miniaturizable/resizable；
//   ② 三个标准按钮存在且未隐藏；
//   ③ titlebar 容器在内容视图之上（内容盖住红绿灯时提升回去）。
// 全部幂等且只在 fullSizeContentView 无系统标题栏的窗口上生效
// （设置窗口保留系统标题栏，不在此列）。

enum WindowChromeKeeper {
    static func install() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didBecomeMainNotification,
            NSWindow.didBecomeKeyNotification,
            NSApplication.didBecomeActiveNotification,
        ]
        for name in names {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in keep() }
        }
    }

    @MainActor
    static func keep() {
        for window in NSApp.windows where window.isVisible {
            let mask = window.styleMask
            guard mask.contains(.fullSizeContentView), !mask.contains(.titled) else { continue }
            if !mask.contains(.closable) { window.styleMask.insert(.closable) }
            if !mask.contains(.miniaturizable) { window.styleMask.insert(.miniaturizable) }
            if !mask.contains(.resizable) { window.styleMask.insert(.resizable) }

            let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
                .compactMap { window.standardWindowButton($0) }
            for button in buttons where button.isHidden {
                button.isHidden = false
            }

            // 内容盖住红绿灯的兜底：按钮 → 按钮盒 → titlebar 容器（与 contentView
            // 同属主题帧的兄弟节点）。只有容器真的落到内容之下时才提升，避免与
            // 全屏转场中的 AppKit 自身布局打架
            guard let titlebarContainer = buttons.first?.superview?.superview,
                  let contentHost = window.contentView?.superview,
                  titlebarContainer !== contentHost,
                  titlebarContainer.window === window,
                  let titlebarIndex = contentHost.subviews.firstIndex(where: { $0 === titlebarContainer }),
                  let contentIndex = contentHost.subviews.firstIndex(where: { $0 === window.contentView }),
                  titlebarIndex < contentIndex else { continue }
            contentHost.addSubview(titlebarContainer, positioned: .above, relativeTo: nil)
        }
    }
}
