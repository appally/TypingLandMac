import SwiftUI
import TypeStarCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 锁定浅色外观：整套 UI 是按 Duo 浅色设计系统画的（白卡硬边、深灰文字），
        // 跟随系统深色会导致 popover/面板等系统容器里出现"深灰字压深底"不可读。
        NSApp.appearance = NSAppearance(named: .aqua)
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
        #endif
    }

    var body: some Scene {
        WindowGroup("打字星球") {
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
/// 分享卡布局回归夹具：满星 + 关卡语境 + 档案名的典型形态
@MainActor
private struct ShareCardDiag: View {
    var body: some View {
        ShareCardView(wpm: 13, cpm: 64, accuracy: 1.0, stars: 3, level: 2,
                      contextTitle: "第 7 关 · 短词巩固",
                      playerName: "小宇", date: Date())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(CourseStyle.canvas)
            .task {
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
                    onRetry: {}, onExit: {})
            .task {
                // 结算层布局回归基线：2.4s 时星星全部落定、迸发已结束（迸发本身
                // 的视觉验收走 CosmosKit 机位与 t0 实测，见 docs/ui-ux-redesign-plan.md §4.3）
                try? await Task.sleep(for: .seconds(2.4))
                AppRoot.captureSelf(to: "/tmp/typestar_result.png")
                exit(0)
            }
    }
}

/// 吉祥物三表情回归夹具：happy / proud(庆祝星光) / gentle
@MainActor
private struct MascotSheetDiag: View {
    var body: some View {
        HStack(spacing: 56) {
            StarMascotView(expression: .happy, wobble: true)
                .frame(width: 240, height: 240)
            StarMascotView(expression: .proud, sparkle: true)
                .frame(width: 240, height: 240)
            StarMascotView(expression: .gentle)
                .frame(width: 240, height: 240)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Duo.bg)
        .task {
            try? await Task.sleep(for: .seconds(0.8))
            AppRoot.captureSelf(to: "/tmp/typestar_mascot.png")
            exit(0)
        }
    }
}
#endif
