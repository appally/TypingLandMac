import SwiftUI
import TypeStarCore
import UniformTypeIdentifiers

// MARK: - 结业证书（N1 成果证明系统的收口）
// 主线全部通关后可领取：孩子的名字、日期与三项核心成绩印在星幕证书上，
// 可导出 PNG 留念。证书是本地文件保存（不外发），与成绩分享卡的家长门
// 口径不同——分享才需要家长确认，留存在自己电脑上不需要。

struct CertificateView: View {
    let profile: PlayerProfile
    let worldCount: Int
    let stageCount: Int
    /// 已获星数（调用方按可见世界口径汇总；词书章节星不混入，避免超分母）
    let totalStars: Int
    var onClose: () -> Void

    @State private var appeared = false
    @State private var saveError: String?
    /// 吉祥物位图（导出前物化）：WKWebView 视图进不了 ImageRenderer 出图路径，
    /// 直接渲染会在导出的 PNG 里留空洞（ShareCard 同款方案）
    @State private var mascotImage: NSImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var dateText: String {
        let fmt = DateFormatter()
        fmt.dateStyle = .long
        fmt.timeStyle = .none
        fmt.locale = Locale(identifier: "zh_CN")
        return fmt.string(from: Date())
    }

    /// 证书卡本体（渲染导出与屏显共用同一布局，所见即所得）
    private var certificateCard: some View {
        VStack(spacing: 18) {
            // 抬头：星徽 + 证书名
            VStack(spacing: 8) {
                PlanetNodeView(theme: PlanetNodeView.Theme(base: "#1A2B50",
                                                           land: "#8FA8C4",
                                                           landEdge: "#EAF2FF",
                                                           style: .craters),
                               ring: true, face: true)
                    .frame(width: 64, height: 64)
                Text("键盘星球")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .tracking(4)
                    .foregroundStyle(Cosmos.moonlight)
                Text("打字课程 · 结业证书")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(Cosmos.starlight)
            }

            // 授予段：名字 + 完成语
            VStack(spacing: 10) {
                Text("兹证明")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Cosmos.moonlight)
                Text(profile.name)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Cosmos.gold)
                Text("独立完成全部 \(worldCount) 个世界 · \(stageCount) 关的打字课程，")
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(Cosmos.moonlight)
                Text("从主键行到标点与拼音，学会了十指盲打。")
                    .font(.system(size: 13))
                    .foregroundStyle(Cosmos.moonlight)
            }

            // 成绩三项（与结算层同一套深空数字语法）
            HStack(spacing: 0) {
                certMetric("\(profile.totalCorrect)", "累计正确键")
                metricDivider
                certMetric("\(Int((profile.accuracy * 100).rounded()))%", "总准确率")
                metricDivider
                certMetric(totalStarsText, "获得星数")
            }

            // 落款：等级徽记 + 日期
            HStack(spacing: 14) {
                Image(systemName: "seal.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Cosmos.gold.opacity(0.85))
                VStack(alignment: .leading, spacing: 3) {
                    Text("键盘星球学院")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Cosmos.moonlight)
                    Text(dateText)
                        .font(.system(size: 11))
                        .foregroundStyle(Cosmos.moonlight.opacity(0.8))
                }
                Spacer()
                if let mascotImage {
                    Image(nsImage: mascotImage)
                        .resizable()
                        .frame(width: 56, height: 56)
                } else {
                    DotsMascotView(pose: .success, paused: reduceMotion)
                        .frame(width: 56, height: 56)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 2)
        }
        .padding(34)
        .frame(width: 560)
        .background(
            // 星幕底 + 双线描金边框：证书是仪式物，允许这一处「重」装饰
            ZStack {
                RoundedRectangle(cornerRadius: 20).fill(Cosmos.night900)
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(Cosmos.gold.opacity(0.55), lineWidth: 2)
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(Cosmos.gold.opacity(0.22), lineWidth: 1)
                    .padding(6)
            }
        )
        .shadow(color: .black.opacity(0.30), radius: 28, y: 12)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 22) {
                certificateCard
                    .scaleEffect(appeared ? 1 : 0.92)
                    .opacity(appeared ? 1 : 0)
                    .animation(reduceMotion ? Motion.flash : Motion.pop, value: appeared)
                HStack(spacing: 12) {
                    Button {
                        savePNG()
                    } label: {
                        Label("保存证书图片", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(DuoButtonStyle(color: DS.accent))
                    Button("完成", action: onClose)
                        .buttonStyle(DuoSecondaryButtonStyle())
                }
                if let saveError {
                    Text(saveError)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DS.danger)
                }
            }
            .padding(24)
        }
        .onAppear { appeared = true }
    }

    private var totalStarsText: String { "\(totalStars)/\(stageCount * 5)" }

    private func certMetric(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Cosmos.starlight)
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Cosmos.moonlight.opacity(0.85))
        }
        .frame(maxWidth: .infinity)
    }

    private var metricDivider: some View {
        Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1, height: 34)
    }

    /// 导出 PNG：先物化吉祥物位图，再 ImageRenderer 渲染同一张证书卡 → NSSavePanel 落盘
    private func savePNG() {
        Task { @MainActor in
            mascotImage = await MascotRenderer.image(pose: .success, side: 112)
            let renderer = ImageRenderer(content: certificateCard.padding(20))
            renderer.scale = 2
            guard let cgImage = renderer.cgImage else {
                saveError = "证书渲染失败，请重试"
                return
            }
            let rep = NSBitmapImageRep(cgImage: cgImage)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                saveError = "图片编码失败，请重试"
                return
            }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "键盘星球结业证书-\(profile.name).png"
            panel.begin { response in
                guard response == .OK, let url = panel.url else { return }
                do {
                    try png.write(to: url)
                    saveError = nil
                } catch {
                    saveError = "保存失败：\(error.localizedDescription)"
                }
            }
        }
    }
}
