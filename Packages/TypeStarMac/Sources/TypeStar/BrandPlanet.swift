import SwiftUI

/// 品牌角标——「一键成星」主视觉的 SwiftUI 程序化实现。
/// 与 website/assets/favicon.svg（官网）、Scripts/mask-icon.swift 所遮罩的应用图标母图
/// （design/concepts/icon-v2/final/AppIcon-1024.png，AI 原画 b1-locked）同一套几何：
/// 深空圆角底 + 笑脸键帽行星 + 轨道环 + 金星伴星，40×40 视口坐标等比缩放绘制。
/// 不依赖 Asset Catalog：swift run / Xcode / build-app.sh 三条构建路径渲染一致。
struct BrandPlanetView: View {
    var body: some View {
        Canvas { ctx, size in
            var ctx = ctx
            ctx.scaleBy(x: size.width / 40, y: size.height / 40)

            let space = Color(hex: "#1E2A4A")
            let shadowNavy = Color(hex: "#0F1930")
            let capTop = Color(hex: "#8EE000")
            let capEdge = Color(hex: "#58CC02")
            let capStroke = Color(hex: "#46A302")
            let ink = Color(hex: "#14203B")
            let gold = Color(hex: "#FFC800")
            let purple = Color(hex: "#CE82FF")
            let tongue = Color(hex: "#FF8FAB")

            // ① 深空圆角底 + 星光（四角凹边菱形 + 圆点）
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 40, height: 40), cornerRadius: 9),
                     with: .color(space))
            for (x, y, r, col) in [(6.2, 6.6, 1.6, Color.white), (33.8, 16.2, 1.3, purple),
                                   (5.4, 26.5, 1.2, capTop), (24.6, 3.4, 1.1, Color.white),
                                   (36.6, 25.8, 1.2, Color.white), (12.8, 34.6, 1.1, gold)] {
                ctx.fill(sparkle(CGPoint(x: x, y: y), r), with: .color(col.opacity(0.92)))
            }
            ctx.fill(circle(CGPoint(x: 28.4, y: 35.2), 0.7), with: .color(.white.opacity(0.85)))
            ctx.fill(circle(CGPoint(x: 2.8, y: 15.6), 0.6), with: .color(purple.opacity(0.9)))

            // ② 轨道环·整环（先画，中段由键帽覆盖）
            // GraphicsContext 是值类型：拷贝即"存档"，子作用域里的平移/旋转/裁剪不外泄
            func withRing(_ body: (inout GraphicsContext) -> Void) {
                var transformed = ctx
                transformed.translateBy(x: 19.6, y: 22.4)
                transformed.rotate(by: .degrees(12))
                body(&transformed)
            }
            withRing { c in
                let ring = Path(ellipseIn: CGRect(x: -16.6, y: -5.3, width: 33.2, height: 10.6))
                c.stroke(ring, with: .color(shadowNavy), lineWidth: 3.8)
                c.stroke(ring, with: .color(.white), lineWidth: 2.4)
            }

            // ③ 键帽行星（rotate -10°：硬阴影 + 侧裙 + 顶面 + 白描边 + 脸）
            func withKeycap(_ body: (inout GraphicsContext) -> Void) {
                var transformed = ctx
                transformed.translateBy(x: 19.6, y: 19.6)
                transformed.rotate(by: .degrees(-10))
                body(&transformed)
            }
            withKeycap { c in
                let silhouette = Path(roundedRect: CGRect(x: -10.5, y: -10.5, width: 21, height: 21),
                                      cornerRadius: 5.2)
                let shadow = Path(roundedRect: CGRect(x: -10.15, y: -9.35, width: 21, height: 21),
                                  cornerRadius: 5.2)
                c.fill(shadow, with: .color(shadowNavy))
                c.fill(silhouette, with: .color(capEdge))
                let faceRect = Path(roundedRect: CGRect(x: -8.8, y: -8.8, width: 17.6, height: 13.02),
                                    cornerRadius: 3.4)
                c.fill(faceRect, with: .color(capTop))
                c.stroke(faceRect, with: .color(capStroke), lineWidth: 0.55)
                c.stroke(silhouette, with: .color(.white), lineWidth: 2.0)

                // 脸：双眼 + 高光 + 张嘴笑 + 小舌头
                c.fill(circle(CGPoint(x: -3.2, y: -4.1), 1.55), with: .color(ink))
                c.fill(circle(CGPoint(x: 3.2, y: -4.1), 1.55), with: .color(ink))
                c.fill(circle(CGPoint(x: -3.6, y: -4.6), 0.5), with: .color(.white))
                c.fill(circle(CGPoint(x: 3.6, y: -4.6), 0.5), with: .color(.white))
                var mouth = Path()
                mouth.addArc(center: CGPoint(x: 0, y: -1.2), radius: 2.3,
                             startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
                mouth.closeSubpath()
                c.fill(mouth, with: .color(ink))
                // GraphicsContext 值类型：拷贝即"存档"，剪裁状态不外泄
                var clipped = c
                clipped.clip(to: mouth)
                clipped.fill(circle(CGPoint(x: 0, y: -0.1), 1.15), with: .color(tongue))
            }

            // ④ 轨道环·前半（压在键帽下缘之上）
            withRing { c in
                c.clip(to: Path(CGRect(x: -20, y: 0.4, width: 40, height: 9)))
                let ring = Path(ellipseIn: CGRect(x: -16.6, y: -5.3, width: 33.2, height: 10.6))
                c.stroke(ring, with: .color(shadowNavy), lineWidth: 3.8)
                c.stroke(ring, with: .color(.white), lineWidth: 2.4)
            }

            // ⑤ 金星伴星（十点折线硬边五角星 + 白描边，硬阴影垫底）
            let starShadowPts = [CGPoint(x: 32.81, y: 5.86),
                                 CGPoint(x: 33.88, y: 7.21),
                                 CGPoint(x: 35.6, y: 7.1),
                                 CGPoint(x: 34.64, y: 8.54),
                                 CGPoint(x: 35.28, y: 10.14),
                                 CGPoint(x: 33.62, y: 9.67),
                                 CGPoint(x: 32.29, y: 10.78),
                                 CGPoint(x: 32.22, y: 9.05),
                                 CGPoint(x: 30.76, y: 8.13),
                                 CGPoint(x: 32.38, y: 7.53)]
            let starPts = [CGPoint(x: 32.46, y: 5.06),
                                 CGPoint(x: 33.53, y: 6.41),
                                 CGPoint(x: 35.25, y: 6.3),
                                 CGPoint(x: 34.29, y: 7.74),
                                 CGPoint(x: 34.93, y: 9.34),
                                 CGPoint(x: 33.27, y: 8.87),
                                 CGPoint(x: 31.94, y: 9.98),
                                 CGPoint(x: 31.87, y: 8.25),
                                 CGPoint(x: 30.41, y: 7.33),
                                 CGPoint(x: 32.03, y: 6.73)]
            func polygon(_ pts: [CGPoint]) -> Path {
                var p = Path()
                p.move(to: pts[0])
                pts.dropFirst().forEach { p.addLine(to: $0) }
                p.closeSubpath()
                return p
            }
            ctx.fill(polygon(starShadowPts), with: .color(shadowNavy))
            var star = polygon(starPts)
            ctx.fill(star, with: .color(gold))
            ctx.stroke(star, with: .color(.white), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    /// 四角凹边菱形星（过中心的二次曲线，星光造型）
    private func sparkle(_ c: CGPoint, _ r: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: c)
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: c)
        p.closeSubpath()
        return p
    }

    private func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }
}
