import SwiftUI
import WebKit

// MARK: - 动态吉祥物「小星」——8 状态 SMIL 动画 SVG（Dots Lab 出品）
//
// 整体替换原 Canvas 程序化小星（旧 StarMascot.swift：三星表情 + 庆祝星光 + 摇摆）。
// 新吉祥物 8 个状态源档 stars/*.svg（自产素材，无版权剔除问题，分发不剔除），
// 入包 Resources/Mascot/，三条构建路径（swift run / Xcode / build-app.sh）同源。
//
// 渲染选型：SMIL 动画 SwiftUI/SpriteKit 都播不了，macOS 上现成的播放器就是
// WebKit——WKWebView 直接加载 SVG 文件，无需 Lottie/帧动画转换。三个关键处理：
//   ① 透明背景：macOS 的 WKWebView 没有公开的透明开关，走 KVC drawsBackground
//      （沙盒/MAS 均可用）；
//   ② 事件穿透：吉祥物是纯装饰层，hitTest 恒 nil——点击/滚轮/焦点全部穿透到
//      下层，绝不抢练习场键盘焦点、不挡按钮；
//   ③ reduceMotion / 静态出图：载入完成即 setCurrentTime(0)+pauseAnimations()，
//      定格在起始帧（与 qlmanage 基准帧一致，各状态表情完整可读）。
//
// 分享卡等 ImageRenderer 出图路径渲染不了 NSViewRepresentable，用 MascotRenderer
// 先把姿态物化为透明位图再进卡片。

/// 吉祥物状态（与 Resources/Mascot/mascot-<rawValue>.svg 一一对应）
struct DotsMascotView: View {
    enum Pose: String, CaseIterable {
        /// 待机：眨眼张望（未开打 / 低星鼓励）
        case idle
        /// 听写朗读瞬间：瞪大眼睛听
        case listen
        /// 思考（预留：AI 个人句按零阻塞预热设计，无加载态挂点，暂未上屏）
        case think
        /// 练习进行中：打字气泡
        case write
        /// 满星 / 通关：弯眼笑
        case success
        /// 警示确认（退出练习等）
        case alert
        /// 受挫瞬间（断连击等）：撇嘴难过，短暂即回
        case error
        /// 长时间闲置彩蛋：睡着 zzZ
        case sleep
    }

    var pose: Pose
    /// 定格起始帧（reduceMotion 下由调用方传 true）
    var paused = false

    var body: some View {
        MascotWebContainer(pose: pose, paused: paused)
            .accessibilityHidden(true)
    }
}

// MARK: - 资源定位（三种打包形态回落）

enum MascotArtwork {
    /// 子目录回落：SwiftPM .copy 保留目录结构（Resources/Mascot/…）；
    /// Xcode 资源阶段拍平到主包根（nil）。与 HandGuideAsset 的回落策略一致。
    static func url(for pose: DotsMascotView.Pose) -> URL? {
        for sub in ["Resources/Mascot", "Mascot", nil] {
            if let url = Bundle.module.url(forResource: "mascot-\(pose.rawValue)",
                                           withExtension: "svg",
                                           subdirectory: sub) {
                return url
            }
        }
        return nil
    }
}

// MARK: - WKWebView 宿主

private struct MascotWebContainer: NSViewRepresentable {
    let pose: DotsMascotView.Pose
    let paused: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(paused: paused)
    }

    func makeNSView(context: Context) -> MascotWebView {
        let wv = MascotWebView()
        wv.setValue(false, forKey: "drawsBackground")
        context.coordinator.attach(wv)
        load(into: wv, coordinator: context.coordinator)
        return wv
    }

    func updateNSView(_ wv: MascotWebView, context: Context) {
        load(into: wv, coordinator: context.coordinator)
    }

    /// 同状态不重载（StatsPanel 的 TimelineView 每秒重建 body，必须挡住）；
    /// 换姿态时同一 webview 复用，loadFileURL 提交前旧画面保持显示
    private func load(into wv: MascotWebView, coordinator: Coordinator) {
        guard coordinator.loadedPose != pose || coordinator.loadedPaused != paused else { return }
        coordinator.loadedPose = pose
        coordinator.loadedPaused = paused
        guard let url = MascotArtwork.url(for: pose) else { return }
        wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedPose: DotsMascotView.Pose?
        var loadedPaused: Bool
        private weak var webView: MascotWebView?

        init(paused: Bool) {
            loadedPaused = paused
        }

        func attach(_ wv: MascotWebView) {
            webView = wv
            wv.navigationDelegate = self
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard loadedPaused else { return }
            // SMIL 时钟自文档载入起走；定格回零，起始帧即基准构图
            webView.evaluateJavaScript(
                "var s=document.querySelector('svg');if(s){s.setCurrentTime(0);s.pauseAnimations();}",
                completionHandler: nil)
        }
    }
}

/// 纯装饰 webview：hitTest 恒 nil，鼠标事件全穿透
private final class MascotWebView: WKWebView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - 静态物化（ImageRenderer 出图路径专用）

@MainActor
enum MascotRenderer {
    /// 把某状态定格起始帧渲染为透明 NSImage：离屏 webview + takeSnapshot，
    /// 与屏上显示同一条 WebKit 渲染管线。分享卡 108pt 槽位 @2x 出 216pt。
    static func image(pose: DotsMascotView.Pose, side: CGFloat) async -> NSImage? {
        guard let url = MascotArtwork.url(for: pose) else { return nil }
        let wv = MascotWebView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        wv.setValue(false, forKey: "drawsBackground")

        let pump = LoadPump()
        wv.navigationDelegate = pump
        return await withCheckedContinuation { continuation in
            pump.onSettle = {
                wv.takeSnapshot(with: nil) { image, _ in
                    continuation.resume(returning: image)
                }
            }
            wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    /// 载入完成/失败都算 settle（失败时截当前空白帧，调用方有空图回退语义）
    private final class LoadPump: NSObject, WKNavigationDelegate {
        var onSettle: (() -> Void)?
        private var settled = false

        private func settle() {
            guard !settled else { return }
            settled = true
            onSettle?()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // 与屏上 paused 路径一致：先定格回零再截图，时序才对得起「起始帧」
            webView.evaluateJavaScript(
                "var s=document.querySelector('svg');if(s){s.setCurrentTime(0);s.pauseAnimations();}") { _, _ in
                self.settle()
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            settle()
        }
    }
}
