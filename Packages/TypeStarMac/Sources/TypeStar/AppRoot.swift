import SwiftUI
import TypeStarCore

/// 根视图：无活跃档案 → 档案选择；否则主界面
struct AppRoot: View {
    @Environment(AppModel.self) private var appModel
    /// 诊断钩子：TYPESTAR_DIAG_PROFILE=1 强制落在档案选择页（吉祥物等视觉回归截图用）
    @State private var showingProfileSelect = AppRoot.startsOnProfileSelect
    /// 外观代际（v1.2 星空模式）：切换外观时 +1，整树用 .id 重建换肤——
    /// DS 令牌是 static 计算属性，无观察能力，重建是唯一可靠的刷新路径
    @State private var appearanceGeneration = 0
    /// 练习进行中收到换肤请求：推迟到本局结束再重建（练习中换外观会整树
    /// 销毁 @State——导航栈与未结算的一局静默丢失），横幅告知
    @State private var pendingAppearance = false

    private static var startsOnProfileSelect: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment[AppDiagnostics.diagProfile] == "1"
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if let error = appModel.curriculumLoadError {
                CurriculumErrorView(error: error)
            } else if appModel.current == nil || showingProfileSelect {
                ProfileSelectView {
                    showingProfileSelect = false
                }
            } else {
                MainView(onSwitchProfile: { showingProfileSelect = true })
            }
        }
        .overlay(alignment: .top) { noticeBanners }
        .frame(minWidth: 1180, minHeight: 780)
        .id(appearanceGeneration)
        .onReceive(NotificationCenter.default.publisher(for: .appearanceDidChange)) { _ in
            // 练习局保护：换肤重建会丢掉进行中的一局，推迟到本局结束
            if PracticePresence.shared.isActive {
                pendingAppearance = true
            } else {
                appearanceGeneration += 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .practiceDidEnd)) { _ in
            // 本局结束：补做被推迟的换肤（期间可能被切换多次，重建一次即可）
            if pendingAppearance {
                pendingAppearance = false
                appearanceGeneration += 1
            }
        }
        // 挂载后兜底应用一次外观：SwiftUI 视图树的初次求值可能早于
        // AppDelegate.didFinishLaunching 的 applyAppearance()，首帧需要这次
        // 补调用触发换肤重建（无变化时幂等，不发通知）
        .onAppear { applyAppearance() }
        #if DEBUG
        // 诊断钩子：TYPESTAR_DIAG=1 启动时 2 秒后自截窗口到 /tmp/typestar_self.png，
        // 4 秒后再截一张到 /tmp/typestar_self2.png（世界地图此时已滚到底部，
        // 用于验证外部词汇包世界）；10 秒第三拍配合 TYPESTAR_DIAG_AUTOPLAY
        // 截到结算层，14 秒第四拍截到「下一关」直达换关后的新练习场。
        // 应用截自己的窗口不需要屏幕录制权限。
        // release 不参与编译：纯诊断用，也避免审核误会。
        .task {
            guard ProcessInfo.processInfo.environment[AppDiagnostics.diag] == "1" else { return }
            Self.diagLog("课程世界: \(appModel.curriculum.worlds.map { "\($0.id).\($0.name)" }.joined(separator: " "))")
            // TYPESTAR_DIAG_WINDOW=WxH：任意页面的无头截图统一定窗口尺寸。
            // 必须在 App 内 setFrame——System Events 拉窗会被可视区域钳制，
            // 长页面（成长/报告）截不到底部；NSWindow.setFrame 不受此限。
            if let size = ProcessInfo.processInfo.environment[AppDiagnostics.diagWindow],
               size.split(separator: "x").count == 2,
               let w = Double(size.split(separator: "x")[0]),
               let h = Double(size.split(separator: "x")[1]),
               let win = NSApp.windows.first(where: { $0.isVisible }) {
                win.setFrame(NSRect(x: win.frame.origin.x, y: win.frame.origin.y,
                                    width: w, height: h), display: true)
            }
            try? await Task.sleep(for: .seconds(4))
            Self.captureSelf()
            try? await Task.sleep(for: .seconds(4))
            Self.captureSelf(to: "/tmp/typestar_self2.png")
            try? await Task.sleep(for: .seconds(6))
            Self.captureSelf(to: "/tmp/typestar_self3.png")
            try? await Task.sleep(for: .seconds(4))
            Self.captureSelf(to: "/tmp/typestar_self4.png")
            try? await Task.sleep(for: .seconds(4))
            Self.captureSelf(to: "/tmp/typestar_self5.png")
            // TYPESTAR_DIAG_LATE=1：再等 50s 补一拍（基准测试最短 1 分钟限时，
            // 结算面只在局末出现，常规五拍全落在开局 22s 内截不到）
            if ProcessInfo.processInfo.environment[AppDiagnostics.diagLate] == "1" {
                try? await Task.sleep(for: .seconds(50))
                Self.captureSelf(to: "/tmp/typestar_self6.png")
            }
        }
        #endif
    }

#if DEBUG
    static func captureSelf(to path: String = "/tmp/typestar_self.png") {
        // 离屏渲染内容视图（CGWindowListCreateImage 已在 macOS 14 废弃）；
        // 自窗口截屏同样不需要屏幕录制权限。
        // cacheDisplay 只渲染单个 contentView，sheet 挂在独立窗口上：
        // 主窗口保持原路径，其余可见窗口（结算层等）按 -w2/-w3 后缀一并截出
        var index = 0
        for window in NSApp.windows where window.isVisible {
            guard let contentView = window.contentView else { continue }
            let bounds = contentView.bounds
            guard let rep = contentView.bitmapImageRepForCachingDisplay(in: bounds) else { continue }
            contentView.cacheDisplay(in: bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else { continue }
            let url = index == 0
                ? URL(fileURLWithPath: path)
                : URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-w\(index + 1).png"))
            try? png.write(to: url)
            Self.diagLog("自截完成: \(url.path) \(rep.pixelsWide)x\(rep.pixelsHigh)")
            index += 1
        }
    }

    /// 诊断输出走 stderr（无缓冲，nohup 重定向下 print 会丢日志）
    static func diagLog(_ message: String) {
        FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    }
    #endif
}

// MARK: - 全局提示横幅

/// 存档相关故障横幅：保存失败（红）与损坏存档提示（黄）。
/// 数据丢失类故障必须显式可见，不能只写日志。
extension AppRoot {

    @ViewBuilder
    private var noticeBanners: some View {
        VStack(spacing: 8) {
            if let saveError = appModel.saveError {
                banner(text: saveError, icon: "externaldrive.badge.exclamationmark",
                       tint: Duo.red, dismissible: true)
            }
            if let notice = appModel.archiveCorruptNotice {
                banner(text: notice, icon: "clock.arrow.circlepath",
                       tint: Duo.yellow, dismissible: true)
            }
            if pendingAppearance {
                // 换肤推迟提示：无关闭钮—— dismiss 只能让人误以为切肤被取消；
                // 横幅随本局结束的换肤一并消失
                banner(text: "外观将在本局练习结束后生效",
                       icon: "paintbrush", tint: Duo.blue, dismissible: false)
            }
        }
        .padding(.top, 10)
        .padding(.horizontal, 24)
    }

    private func banner(text: String, icon: String, tint: Color, dismissible: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Duo.text)
                .multilineTextAlignment(.leading)
            Spacer()
            if dismissible {
                Button {
                    if tint == Duo.red {
                        // 保存失败横幅可临时关掉，但下次保存仍失败会再次出现
                        appModel.clearSaveError()
                    } else {
                        appModel.archiveCorruptNotice = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Duo.dim)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭提示")
                .help("关闭提示")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(DS.surface)
                .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 3)
        )
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DS.line, lineWidth: 1))
        // 色相只落在图标上：故障级别靠图标语义传达，卡面保持全 App 同一套白
        .environment(\.symbolRenderingMode, .hierarchical)
    }
}

/// 课程资源损坏/缺失的兜底界面：明确告知 + 指引，绝不闪退
struct CurriculumErrorView: View {
    let error: Error

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 44))
                .foregroundStyle(Duo.yellow)
            Text("课程数据加载失败")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Duo.text)
            Text(error.localizedDescription)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Duo.dim)
                .multilineTextAlignment(.center)
            Text("请重新安装应用；若反复出现，请通过 设置 → 数据 → 导出练习记录 反馈问题")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Duo.dim)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Duo.bg)
        // 无标题栏 chrome：错误页顶行也要能拖动窗口、给红绿灯留位
        .background(alignment: .top) {
            Color.clear
                .frame(height: Chrome.headerHeight)
                .background(ChromeDragRegion())
        }
    }
}
