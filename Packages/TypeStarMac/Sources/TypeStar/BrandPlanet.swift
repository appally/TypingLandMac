import SwiftUI

/// 品牌行星角标——「键盘星球」主视觉的 SwiftUI 程序化实现。
/// 与 Scripts/make-icon.swift（应用图标）、website/assets/favicon.svg（官网）同一套几何：
/// 深空圆角底 + 键帽大陆行星 + 轨道环 + 金星伴星，40×40 视口坐标等比缩放绘制。
/// 不依赖 Asset Catalog：swift run / Xcode / build-app.sh 三条构建路径渲染一致。
struct BrandPlanetView: View {
    var body: some View {
        Canvas { ctx, size in
            var ctx = ctx
            ctx.scaleBy(x: size.width / 40, y: size.height / 40)

            let space = Color(hex: "#1E2A4A")
            let shadowNavy = Color(hex: "#0F1930")
            let planetBlue = Color(hex: "#1CB0F6")
            let capTop = Color(hex: "#8EE000")
            let capStroke = Color(hex: "#46A302")
            let ink = Color(hex: "#14203B")
            let gold = Color(hex: "#FFC800")

            // ① 深空圆角底 + 星光
            ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 40, height: 40), cornerRadius: 9),
                     with: .color(space))
            for pt in [CGPoint(x: 7, y: 7.5), CGPoint(x: 14, y: 35.5),
                       CGPoint(x: 36.5, y: 21), CGPoint(x: 25, y: 3.8)] {
                ctx.fill(circle(pt, 0.8), with: .color(.white.opacity(0.85)))
            }
            ctx.fill(circle(CGPoint(x: 34, y: 6.5), 0.8), with: .color(capTop.opacity(0.9)))
            ctx.fill(circle(CGPoint(x: 5.5, y: 28), 0.8), with: .color(Color(hex: "#CE82FF").opacity(0.9)))

            // ② 轨道环（后半：先画整环，中段由行星覆盖）
            // GraphicsContext 是值类型：拷贝即"存档"，子作用域里的平移/旋转/裁剪不外泄
            func withRing(_ body: (inout GraphicsContext) -> Void) {
                var transformed = ctx
                transformed.translateBy(x: 20, y: 22)
                transformed.rotate(by: .degrees(13))
                body(&transformed)
            }
            withRing { c in
                c.stroke(Path(ellipseIn: CGRect(x: -17, y: -5.2, width: 34, height: 10.4)),
                         with: .color(shadowNavy), lineWidth: 2.2)
            }

            // ③ 行星（白描边 + 蓝底）与键帽大陆
            ctx.fill(circle(CGPoint(x: 20, y: 19), 11.6), with: .color(.white))
            ctx.fill(circle(CGPoint(x: 20, y: 19), 10.3), with: .color(planetBlue))
            for rect in [CGRect(x: 16, y: 10.8, width: 6.8, height: 4.2),
                         CGRect(x: 11.6, y: 15.8, width: 4.2, height: 3.6),
                         CGRect(x: 23.6, y: 14.6, width: 4.2, height: 3.8),
                         CGRect(x: 16.8, y: 23.8, width: 6.4, height: 3.4)] {
                let cap = Path(roundedRect: rect, cornerRadius: 1.2)
                ctx.fill(cap, with: .color(capTop))
                ctx.stroke(cap, with: .color(capStroke), lineWidth: 0.9)
            }

            // ④ 脸（双眼 + 张嘴笑）
            ctx.fill(circle(CGPoint(x: 17.1, y: 18.6), 1.2), with: .color(ink))
            ctx.fill(circle(CGPoint(x: 22.9, y: 18.6), 1.2), with: .color(ink))
            var mouth = Path()
            mouth.addArc(center: CGPoint(x: 20, y: 21.2), radius: 2.3,
                         startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
            mouth.closeSubpath()
            ctx.fill(mouth, with: .color(ink))

            // ⑤ 轨道环（前半：压在行星下缘之上）
            withRing { c in
                c.clip(to: Path(CGRect(x: -20, y: 0.4, width: 40, height: 9)))
                let ring = Path(ellipseIn: CGRect(x: -17, y: -5.2, width: 34, height: 10.4))
                c.stroke(ring, with: .color(shadowNavy), lineWidth: 2.2)
                c.stroke(ring, with: .color(.white), lineWidth: 1.2)
            }

            // ⑥ 金星伴星（十点折线硬边五角星 + 白描边）
            var star = Path()
            let pts = [CGPoint(x: 32.5, y: 27.2), CGPoint(x: 33.85, y: 29.94),
                       CGPoint(x: 36.87, y: 30.38), CGPoint(x: 34.69, y: 32.51),
                       CGPoint(x: 35.2, y: 35.52), CGPoint(x: 32.5, y: 34.1),
                       CGPoint(x: 29.8, y: 35.52), CGPoint(x: 30.31, y: 32.51),
                       CGPoint(x: 28.13, y: 30.38), CGPoint(x: 31.15, y: 29.94)]
            star.move(to: pts[0])
            pts.dropFirst().forEach { star.addLine(to: $0) }
            star.closeSubpath()
            ctx.fill(star, with: .color(gold))
            ctx.stroke(star, with: .color(.white), lineWidth: 1.4)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }
}
