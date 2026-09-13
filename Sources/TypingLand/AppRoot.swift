import SwiftUI
import TypingLandCore

/// 根视图：无活跃档案 → 档案选择；否则主界面
struct AppRoot: View {
    @Environment(AppModel.self) private var appModel
    @State private var showingProfileSelect = false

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
        .frame(minWidth: 1180, minHeight: 780)
        #if DEBUG
        // 诊断钩子：TYPINGLAND_DIAG=1 启动时 2 秒后自截窗口到 /tmp/typingland_self.png，
        // 4 秒后再截一张到 /tmp/typingland_self2.png（世界地图此时已滚到底部，
        // 用于验证外部词汇包世界；应用截自己的窗口不需要屏幕录制权限）。
        // release 不参与编译：CGWindowListCreateImage 已废弃，也避免审核误会。
        .task {
            guard ProcessInfo.processInfo.environment["TYPINGLAND_DIAG"] == "1" else { return }
            Self.diagLog("课程世界: \(appModel.curriculum.worlds.map { "\($0.id).\($0.name)" }.joined(separator: " "))")
            try? await Task.sleep(for: .seconds(2))
            Self.captureSelf()
            try? await Task.sleep(for: .seconds(2))
            Self.captureSelf(to: "/tmp/typingland_self2.png")
        }
        #endif
    }

#if DEBUG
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
    #endif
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
