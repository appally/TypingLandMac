import SwiftUI
import TypeStarCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 外观（v1.2 星空模式）：纸面/星空锁定对应系统外观（整套 UI 是自绘的，
        // 系统容器 popover/TextField 需同步亮暗，避免"浅色控件浮在深底"不可读）；
        // 跟随系统不锁，交给系统解析。
        applyAppearance()
        // 红绿灯守护：hiddenTitleBar 自绘 chrome 下，系统偶发把窗口控制按钮
        // 弄丢/埋进内容层（macOS 26 真机踩中一次）。成为 key/main/激活时断言修复
        WindowChromeKeeper.install()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { WindowChromeKeeper.keep() }
        #if DEBUG
        // 诊断实例（TYPESTAR_DIAG* 环境变量驱动，从 shell 直启裸二进制）不会自动
        // 激活到前台，截图链路会被浏览器等前置窗口盖住：自激活 + 临时浮层级双保险
        if ProcessInfo.processInfo.environment[AppDiagnostics.diag] != nil
            || ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] != nil {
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
struct TypeStarApp: App {
    @State private var appModel = AppModel()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        #if DEBUG
        // 无头视觉回归快照：TYPESTAR_SNAP=<gameId,...> 离屏渲染游戏场景并退出，
        // 不依赖屏幕状态（截屏 API 在睡眠/锁屏下只能拿到黑图/锁屏）
        if DiagSnapshot.runIfNeeded() {
            exit(0)
        }
        // 星乐场瓦片封面生成：TYPESTAR_COVERSNAP=<目录> 离屏渲 14 张封面定格照并退出
        if GameCoverSnapshot.runIfNeeded() {
            exit(0)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup("键盘星球") {
            #if DEBUG
            // 结算层无头截图：TYPESTAR_SNAP_RESULT=1 直渲一张满星结算层
            // （伪造成绩，不落库不依赖真实对局），1.6 秒后自截窗口退出
            if ProcessInfo.processInfo.environment[AppDiagnostics.snapResult] == "1" {
                ResultSheetDiag()
            } else if ProcessInfo.processInfo.environment[AppDiagnostics.snapMascot] == "1" {
                // 吉祥物无头截图：三表情并排大图（视觉回归用）
                MascotSheetDiag()
            } else if ProcessInfo.processInfo.environment[AppDiagnostics.snapCosmos] == "1" {
                // CosmosKit 六原语套件机位（v2 设计第 1 周验收，见 Cosmos/CosmosKitDiag）
                CosmosKitDiag()
            } else if ProcessInfo.processInfo.environment[AppDiagnostics.snapShare] == "1" {
                // 成绩分享卡布局回归机位（v2 §4.5）
                ShareCardDiag()
            } else {
                AppRoot()
                    .environment(appModel)
            }
            #else
            AppRoot()
                .environment(appModel)
            #endif
        }
        // 原生标题栏隐藏（Chrome.swift 统一页头体系）：窗口 chrome 全部自绘，
        // 每一屏顶行是同一个 56pt 页头（根页=品牌导航 / 推入页=返回+标题 /
        // 练习局=会话页头），推入弹出不再出现系统返回按钮导致的标题区高度跳动。
        // 红绿灯悬停在页头上（Chrome.leadingInset 留位），页头背景即拖拽区。
        // 设置 scene 不受影响：独立窗口保留系统标题栏（macOS 规范）。
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)

        // macOS 规范：设置必须出现在应用菜单 "Settings… ⌘,"（审核关注项）。
        // Settings 是独立 scene，不继承 WindowGroup 的 environment，词库管理
        // 需要 AppModel（导入/移除后重建课程库），必须显式注入。
        Settings {
            // 原生窗口自带系统标题栏：不显示自绘头部（标题+关闭按钮），只保留 tab 选择器
            SettingsView(showsCustomHeader: false)
                .environment(appModel)
                .frame(width: 560, height: 620)
        }
    }
}

#if DEBUG
/// 分享卡布局回归夹具：满星 + 关卡语境 + 档案名的典型形态。
/// 走真实导出管线：先 MascotRenderer 物化吉祥物位图（ImageRenderer 出图路径），
/// 无位图则回退动态视图（动态分支由吉祥物八状态夹具覆盖）
@MainActor
private struct ShareCardDiag: View {
    @State private var mascot: NSImage?
    var body: some View {
        ShareCardView(wpm: 13, cpm: 64, accuracy: 1.0, stars: 3, level: 2,
                      contextTitle: "第 7 关 · 短词巩固",
                      playerName: "小宇", date: Date(),
                      mascotImage: mascot)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CourseStyle.canvas)
            .task {
                mascot = await MascotRenderer.image(pose: .success, side: 216)
                AppRoot.diagLog("[sharediag] 物化吉祥物=\(mascot != nil ? "\(Int(mascot!.size.width))x\(Int(mascot!.size.height))" : "nil(回退动态视图)")")
                try? await Task.sleep(for: .seconds(0.6))
                AppRoot.captureSelf(to: "/tmp/typestar_share.png")
                exit(0)
            }
    }
}

/// 结算层布局回归夹具：满星 + 有下一关的典型形态（低星/无下一站的分支
/// 结构相同，只差按钮文案与星星行，无截图价值）
@MainActor
private struct ResultSheetDiag: View {
    var body: some View {
        ResultSheet(result: SessionResult(duration: 26, keystrokes: 28, correct: 28, wrong: 0,
                                          accuracy: 1.0, cpm: 64, wpm: 13, stars: 3,
                                          consistency: 34),
                    outcome: SessionOutcome(stars: 3, previousBest: 2, improved: true,
                                            newBadges: [], oldLevel: 1, newLevel: 2,
                                            stardustEarned: 27),
                    stageMode: true,
                    goals: StageGoals(accuracy: 0.85, cpm1: 20, cpm2: 40, cpmMax: 35),
                    nextLabel: "下一关", onNext: {},
                    onShare: {}, onRetry: {}, onExit: {})
            .task {
                // 结算层布局回归基线：2.4s 时星星全部落定、迸发已结束（迸发本身
                // 的视觉验收走 CosmosKit 机位与 t0 实测，见 docs/ui-ux-redesign-plan.md §4.3）
                try? await Task.sleep(for: .seconds(2.4))
                AppRoot.captureSelf(to: "/tmp/typestar_result.png")
                exit(0)
            }
    }
}

/// 吉祥物回归夹具：八状态 2×4 大图 + 五段进化配饰一行（视觉回归用；
/// WKWebView 渲染需留足载入时间再自截，窗口需高于默认尺寸）
@MainActor
private struct MascotSheetDiag: View {
    var body: some View {
        let poses = DotsMascotView.Pose.allCases
        VStack(spacing: 26) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 46) {
                    ForEach(poses[row * 4..<(row + 1) * 4], id: \.self) { pose in
                        VStack(spacing: 10) {
                            DotsMascotView(pose: pose)
                                .frame(width: 140, height: 140)
                            Text(pose.rawValue)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DS.muted)
                        }
                    }
                }
            }
            // 进化配饰几何回归：五段并排（配饰画在头顶，星体轮廓静止不脱节）
            HStack(spacing: 40) {
                ForEach(MascotStage.allCases, id: \.self) { stage in
                    VStack(spacing: 8) {
                        StageMascotView(pose: .idle, stage: stage)
                            .frame(width: 96, height: 96)
                        Text(stage.displayName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.muted)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Duo.bg)
        .task {
            if let win = NSApp.windows.first(where: { $0.isVisible }) {
                win.setFrame(NSRect(x: win.frame.origin.x, y: win.frame.origin.y,
                                    width: 1280, height: 780), display: true)
            }
            try? await Task.sleep(for: .seconds(1.4))
            AppRoot.captureSelf(to: "/tmp/typestar_mascot.png")
            exit(0)
        }
    }
}
#endif
