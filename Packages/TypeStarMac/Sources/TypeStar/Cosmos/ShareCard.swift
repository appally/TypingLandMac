import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CoreImage
import TypeStarCore

// MARK: - 成绩分享卡（v2 §4.5）
// 3:4 程序化出图：星空底 + 小星 + 大行星 + 大号 WPM + 三星 + 档案名与日期 +
// 字标与官网二维码。零服务器增长引擎——家长存图自发分享，卡角二维码回到官网。
// 含档案名：儿童档案的导出由调用方先过家长门（与家长报告同一隐私口径）。

struct ShareCardView: View {
    let wpm: Int
    let cpm: Int
    let accuracy: Double      // 0-1
    let stars: Int
    let level: Int?
    let contextTitle: String? // 关卡语境（如「第 7 关 · 短词巩固」），自由练习为 nil
    let playerName: String?
    let date: Date
    /// 吉祥物位图（MascotRenderer 物化的 success 起始帧）：分享卡走 ImageRenderer
    /// 出图，NSViewRepresentable 不参与其渲染，导出路径必须传入；nil 时回退
    /// 动态视图（布局夹具/预览语境，captureSelf 走真实窗口截屏能截到）
    var mascotImage: NSImage? = nil

    var body: some View {
        ZStack {
            CosmosBackground(seed: 15)
            VStack(spacing: 0) {
                // 顶行：双行星装饰 + 日期
                HStack(alignment: .top) {
                    PlanetNodeView(theme: PlanetNodeView.worldPresets[0], face: true)
                        .frame(width: 40, height: 40)
                    Spacer()
                    Text(dateText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Cosmos.moonlight)
                    Spacer()
                    PlanetNodeView(theme: PlanetNodeView.worldPresets[4], companion: true)
                        .frame(width: 40, height: 40)
                }
                // 小星压阵：导出走物化位图（success 弯眼笑起始帧），夹具/预览走动态视图
                Group {
                    if let mascotImage {
                        Image(nsImage: mascotImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        DotsMascotView(pose: .success)
                    }
                }
                .frame(width: 108, height: 108)
                .padding(.top, 6)

                Text("\(wpm)")
                    .font(.system(size: 78, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Cosmos.starGold)
                    .shadow(color: Cosmos.starGold.opacity(0.4), radius: 14, y: 0)
                Text("WPM")
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(4)
                    .foregroundStyle(.white.opacity(0.9))
                Text("\(cpm) 字/分 · 准确率 \(Int((accuracy * 100).rounded()))%")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Cosmos.moonlight)
                    .padding(.top, 6)

                // 三星
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < stars ? "star.fill" : "star")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(i < stars ? Cosmos.starGold : .white.opacity(0.25))
                    }
                }
                .padding(.top, 14)

                if let contextTitle {
                    Text(contextTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.top, 10)
                }
                if let level {
                    Text("Lv.\(level)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.16)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                        .padding(.top, 10)
                }

                Spacer()

                Text(playerName.map { "\($0) 的打字冒险" } ?? "我的打字冒险")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.bottom, 16)

                // 底行：字标 + 二维码（白底衬，官网回流）
                HStack(spacing: 10) {
                    BrandPlanetView()
                        .frame(width: 26, height: 26)
                    Text("键盘星球 · typing.toai.pro")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Cosmos.moonlight)
                    Spacer()
                    qr
                        .resizable()
                        .interpolation(.none)
                        .frame(width: 46, height: 46)
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(.white))
                }
            }
            .padding(26)
        }
        .frame(width: 480, height: 640)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    private var dateText: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy.M.d"
        return df.string(from: date)
    }

    /// 官网二维码（CIQRCodeGenerator，端上生成）
    private var qr: Image {
        let generator = CIFilter(name: "CIQRCodeGenerator")
        generator?.setValue(Data("https://typing.toai.pro".utf8), forKey: "inputMessage")
        generator?.setValue("M", forKey: "inputCorrectionLevel")
        if let output = generator?.outputImage {
            let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
            let context = CIContext()
            if let cg = context.createCGImage(scaled, from: scaled.extent) {
                return Image(decorative: cg, scale: 1, orientation: .up)
            }
        }
        return Image(systemName: "qrcode")
    }
}

/// 出图与保存：吉祥物物化 → ImageRenderer 2x 渲染 → NSSavePanel 用户自选位置
/// （MAS 沙盒走用户授权路径，零特权、零网络）。
@MainActor
enum ShareCardExporter {
    static func export(result: SessionResult?, contextTitle: String?,
                       outcome: SessionOutcome?, profile: PlayerProfile?) async {
        guard let result else { return }
        // ImageRenderer 渲染不了 WKWebView：先把满星小星物化为透明位图
        //（216 = 108pt 槽位 @2x，与 renderer.scale 对齐）
        let mascot = await MascotRenderer.image(pose: .success, side: 216)
        let card = ShareCardView(
            wpm: Int(result.wpm.rounded()),
            cpm: Int(result.cpm.rounded()),
            accuracy: result.accuracy,
            stars: result.stars,
            level: outcome.map { max($0.oldLevel, $0.newLevel) },
            contextTitle: contextTitle,
            playerName: profile?.name,
            date: Date(),
            mascotImage: mascot)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        guard let image = renderer.nsImage else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmm"
        panel.nameFieldStringValue = "键盘星球成绩卡-\(df.string(from: Date())).png"
        panel.begin { response in
            guard response == .OK, let url = panel.url,
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: url)
        }
    }
}
