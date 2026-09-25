import SwiftUI

/// 深空星空底（CosmosKit 原语①）：固定种子星点 + 双星云斑，全部 Canvas 程序化，
/// 零图片资产。默认完全静态（性能红线）；`twinkle` 开启后 10fps 轻闪烁，
/// 并自动尊重「减弱动态效果」。
///
/// 总是作为「卡内」底使用（hero 横幅 / 场景卡 / 结算模态 / 分享卡），
/// 配合 clipShape 出圆角；绝不铺满页面。
struct CosmosBackground: View {
    /// 星空种子：同一种子永远同一片星空（分享卡与截图回归依赖稳定性）
    var seed: Int = 7
    /// 星点密度系数（1 ≈ 110 颗）
    var density: Double = 1
    /// 轻闪烁（reduce motion 时自动退静态）
    var twinkle = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if twinkle && !reduceMotion {
            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                canvas(phase: context.date.timeIntervalSinceReferenceDate)
            }
        } else {
            canvas(phase: 0)
        }
    }

    private func canvas(phase: TimeInterval) -> some View {
        Canvas { ctx, size in
            let bounds = CGRect(origin: .zero, size: size)

            // ① 夜空对角渐变
            ctx.fill(Path(bounds), with: .linearGradient(
                Gradient(colors: [Cosmos.night700, Cosmos.nebula700]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: size.width, y: size.height)))

            // ② 双星云斑（紫晕在左上、蓝晕在右下，低透明度只做氛围）
            let nebulaRadius = max(size.width, size.height) * 0.55
            ctx.fill(Path(ellipseIn: CGRect(x: size.width * 0.18 - nebulaRadius,
                                            y: size.height * 0.10 - nebulaRadius,
                                            width: nebulaRadius * 2, height: nebulaRadius * 2)),
                     with: .radialGradient(
                        Gradient(colors: [Cosmos.aiViolet.opacity(0.26), .clear]),
                        center: CGPoint(x: size.width * 0.18, y: size.height * 0.10),
                        startRadius: 0, endRadius: nebulaRadius))
            ctx.fill(Path(ellipseIn: CGRect(x: size.width * 0.86 - nebulaRadius,
                                            y: size.height * 0.88 - nebulaRadius,
                                            width: nebulaRadius * 2, height: nebulaRadius * 2)),
                     with: .radialGradient(
                        Gradient(colors: [Duo.blue.opacity(0.18), .clear]),
                        center: CGPoint(x: size.width * 0.86, y: size.height * 0.88),
                        startRadius: 0, endRadius: nebulaRadius))

            // ③ 星点：三层亮度 + 少量金/紫点缀；最大几颗画四芒闪光
            var rng = CosmosRandom(seed: seed)
            let count = Int(110 * density)
            var bigStars: [(CGPoint, CGFloat, Color)] = []
            for _ in 0..<count {
                let x = rng.next() * size.width
                let y = rng.next() * size.height
                let tier = rng.next()
                let radius: CGFloat = tier < 0.72 ? 0.8 : (tier < 0.94 ? 1.2 : 1.8)
                var alpha = 0.3 + 0.7 * rng.next()
                let pick = rng.next()
                let color: Color
                if pick < 0.07 {
                    color = Cosmos.starGold
                } else if pick < 0.13 {
                    color = Color(hex: "#CE82FF")
                } else {
                    color = .white
                }
                if phase > 0 {
                    // 轻闪烁：相位随位置错开，幅度克制
                    alpha *= 0.68 + 0.32 * sin(phase * 2 + x * 0.05 + y * 0.03)
                }
                if radius > 1.5 {
                    bigStars.append((CGPoint(x: x, y: y), radius * 3, color))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                                width: radius * 2, height: radius * 2)),
                         with: .color(color.opacity(min(alpha, 1))))
            }
            for (center, radius, color) in bigStars {
                ctx.fill(sparkle(center, radius: radius), with: .color(color.opacity(0.85)))
            }
        }
    }

    /// 四芒闪光（横竖两笔菱形交叉）
    private func sparkle(_ c: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        for i in 0..<8 {
            let angle = CGFloat(i) * .pi / 4 - .pi / 2
            let r = i.isMultiple(of: 2) ? radius : radius * 0.22
            let pt = CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}
