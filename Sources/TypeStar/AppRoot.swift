import SwiftUI
import TypeStarCore

/// 根视图：无活跃档案 → 档案选择；否则主界面
struct AppRoot: View {
    @Environment(AppModel.self) private var appModel
    /// 诊断钩子：TYPINGLAND_DIAG_PROFILE=1 强制落在档案选择页（吉祥物等视觉回归截图用）
    @State private var showingProfileSelect = AppRoot.startsOnProfileSelect

    private static var startsOnProfileSelect: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_PROFILE"] == "1"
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
        #if DEBUG
        // 诊断钩子：TYPINGLAND_DIAG=1 启动时 2 秒后自截窗口到 /tmp/typingland_self.png，
        // 4 秒后再截一张到 /tmp/typingland_self2.png（世界地图此时已滚到底部，
        // 用于验证外部词汇包世界）；10 秒第三拍配合 TYPINGLAND_DIAG_AUTOPLAY
        // 截到结算层，14 秒第四拍截到「下一关」直达换关后的新练习场。
        // 应用截自己的窗口不需要屏幕录制权限。
        // release 不参与编译：纯诊断用，也避免审核误会。
        .task {
            guard ProcessInfo.processInfo.environment["TYPINGLAND_DIAG"] == "1" else { return }
            Self.diagLog("课程世界: \(appModel.curriculum.worlds.map { "\($0.id).\($0.name)" }.joined(separator: " "))")
            try? await Task.sleep(for: .seconds(2))
            Self.captureSelf()
            try? await Task.sleep(for: .seconds(2))
            Self.captureSelf(to: "/tmp/typingland_self2.png")
            try? await Task.sleep(for: .seconds(6))
            Self.captureSelf(to: "/tmp/typingland_self3.png")
            try? await Task.sleep(for: .seconds(4))
            Self.captureSelf(to: "/tmp/typingland_self4.png")
        }
        #endif
    }

#if DEBUG
    static func captureSelf(to path: String = "/tmp/typingland_self.png") {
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
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Duo.snow)
                .shadow(color: Duo.border, radius: 0, x: 0, y: 3)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tint, lineWidth: 2))
        )
    }
}

/// 课程资源损坏/缺失的兜底界面：明确告知 + 指引，绝不闪退
struct CurriculumErrorView: View {
    let error: Error

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundStyle(Duo.yellow)
            Text("课程数据加载失败")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.text)
            Text(error.localizedDescription)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Duo.dim)
                .multilineTextAlignment(.center)
            Text("请重新安装应用；若反复出现，请通过 统计 → 导出 CSV 反馈问题")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Duo.dim)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Duo.bg)
    }
}
