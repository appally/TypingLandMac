import SwiftUI

/// 参数化行星（CosmosKit 原语②）：`BrandPlanetView` 工艺的泛化版——白描边圆面 +
/// 大陆（键帽/斑点/陨石坑三种风格）+ 可选轨道环/表情/伴星，40×40 视口等比缩放，
/// 换色即用。世界章节头、书封角标、场景卡、分享卡共用，禁止绕过套件手绘新行星。
struct PlanetNodeView: View {
    struct Theme {
        enum LandStyle { case keycaps, spots, craters }

        var base: String       // 行星底色 #RRGGBB
        var land: String       // 大陆色
        var landEdge: String   // 大陆描边
        var style: LandStyle = .keycaps
    }

    /// 主线世界预设：草原/山丘/海岸/词城/数字群岛/标点海湾/拼音大陆（v2 §4.1 章节头用，按主线世界 id 取用）
    static let worldPresets: [Theme] = [
        Theme(base: "#58CC02", land: "#8EE000", landEdge: "#46A302", style: .keycaps),
        Theme(base: "#1CB0F6", land: "#9BDCFF", landEdge: "#1899D6", style: .spots),
        Theme(base: "#FF6B6B", land: "#FFC9C9", landEdge: "#E04848", style: .craters),
        Theme(base: "#CE82FF", land: "#EBD0FF", landEdge: "#A560D8", style: .keycaps),
        Theme(base: "#2EC4B6", land: "#A8EFE7", landEdge: "#1F9E92", style: .spots),
        Theme(base: "#FF7043", land: "#FFD3C2", landEdge: "#E25822", style: .craters),
        Theme(base: "#EC407A", land: "#FFD3E2", landEdge: "#C2185B", style: .keycaps),
    ]

    var theme: Theme
    var ring = true
    var face = false
    var companion = false

    var body: some View {
        Canvas { ctx, size in
            var ctx = ctx
            ctx.scaleBy(x: size.width / 40, y: size.height / 40)
            draw(&ctx)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func draw(_ ctx: inout GraphicsContext) {
        let base = Color(hex: theme.base)
        let land = Color(hex: theme.land)
        let landEdge = Color(hex: theme.landEdge)
        let ink = Color(hex: "#14203B")

        // ① 底部柔光：从深空底上把行星托起来
        ctx.fill(circle(CGPoint(x: 20, y: 21), 15), with: .color(base.opacity(0.20)))

        // ② 轨道环后半（先画整环，中段由行星覆盖；GraphicsContext 值拷贝隔离变换）
        if ring {
            withRing(&ctx) { c in
                c.stroke(ringPath(), with: .color(Color.black.opacity(0.28)), lineWidth: 2.2)
            }
        }

        // ③ 行星：白描边 + 底色圆面
        ctx.fill(circle(CGPoint(x: 20, y: 19), 11.6), with: .color(.white))
        ctx.fill(circle(CGPoint(x: 20, y: 19), 10.3), with: .color(base))

        // ④ 大陆（三种风格）
        switch theme.style {
        case .keycaps:
            for rect in [CGRect(x: 16, y: 10.8, width: 6.8, height: 4.2),
                         CGRect(x: 11.6, y: 15.8, width: 4.2, height: 3.6),
                         CGRect(x: 23.6, y: 14.6, width: 4.2, height: 3.8),
                         CGRect(x: 16.8, y: 23.8, width: 6.4, height: 3.4)] {
                let cap = Path(roundedRect: rect, cornerRadius: 1.2)
                ctx.fill(cap, with: .color(land))
                ctx.stroke(cap, with: .color(landEdge), lineWidth: 0.9)
            }
        case .spots:
            for c in [CGPoint(x: 15.5, y: 14.5), CGPoint(x: 24, y: 16.5),
                      CGPoint(x: 18.5, y: 24), CGPoint(x: 25.5, y: 22.5)] {
                ctx.fill(circle(c, 2.3), with: .color(land))
                ctx.stroke(circle(c, 2.3), with: .color(landEdge), lineWidth: 0.8)
            }
        case .craters:
            for c in [CGPoint(x: 15.5, y: 15), CGPoint(x: 23.5, y: 17),
                      CGPoint(x: 19, y: 23.5)] {
                ctx.fill(circle(c, 2.6), with: .color(landEdge.opacity(0.55)))
                ctx.fill(circle(CGPoint(x: c.x - 0.6, y: c.y - 0.6), 1.9), with: .color(land))
            }
        }

        // ⑤ 表情（可选：场景卡/书封上的「活」行星）
        if face {
            ctx.fill(circle(CGPoint(x: 17.1, y: 18.6), 1.2), with: .color(ink))
            ctx.fill(circle(CGPoint(x: 22.9, y: 18.6), 1.2), with: .color(ink))
            var mouth = Path()
            mouth.addArc(center: CGPoint(x: 20, y: 21.2), radius: 2.3,
                         startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
            mouth.closeSubpath()
            ctx.fill(mouth, with: .color(ink))
        }

        // ⑥ 轨道环前半（压在行星下缘之上）
        if ring {
            withRing(&ctx) { c in
                c.clip(to: Path(CGRect(x: -20, y: 0.4, width: 40, height: 9)))
                c.stroke(ringPath(), with: .color(.white.opacity(0.92)), lineWidth: 2.2)
            }
        }

        // ⑦ 金星伴星（可选，沿用 BrandPlanet 的十点硬边五角星）
        if companion {
            ctx.fill(sparkle(CGPoint(x: 32.5, y: 30.5), radius: 3.6),
                     with: .color(Cosmos.starGold))
            ctx.stroke(sparkle(CGPoint(x: 32.5, y: 30.5), radius: 3.6),
                       with: .color(.white), lineWidth: 1.2)
        }
    }

    // MARK: 几何工具

    private func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    private func ringPath() -> Path {
        Path(ellipseIn: CGRect(x: -17, y: -5.2, width: 34, height: 10.4))
    }

    private func withRing(_ ctx: inout GraphicsContext, _ body: (inout GraphicsContext) -> Void) {
        var transformed = ctx
        transformed.translateBy(x: 20, y: 22)
        transformed.rotate(by: .degrees(13))
        body(&transformed)
    }

    private func sparkle(_ c: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        for i in 0..<10 {
            let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
            let r = i.isMultiple(of: 2) ? radius : radius * 0.5
            let pt = CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}
