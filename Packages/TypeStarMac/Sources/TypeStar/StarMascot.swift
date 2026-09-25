import SwiftUI

/// 吉祥物「小星」——金色五角星 + 宇航盔的程序化实现。
/// 设计基准：design/concepts/mascot-star.png（三 pose 概念稿的正面简化版：
/// 星角即四肢，盔下有脸）。表情三档、庆祝星光、待机摇摆，全部 Canvas 矢量绘制，
/// 不依赖图片资产，三条构建路径渲染一致。
///
/// 用法：StarMascotView(expression: .happy).frame(width: 84, height: 84)
struct StarMascotView: View {
    enum Expression {
        /// 张嘴笑+舌头：欢迎 / 通关
        case happy
        /// 抿嘴微笑：日常陪伴 / 低星鼓励
        case gentle
        /// 弯弯眼+张嘴：满星庆祝
        case proud
    }

    var expression: Expression = .happy
    /// 周身庆祝星光（满星结算等场合）
    var sparkle = false
    /// 轻微左右摇摆的待机动画
    var wobble = false

    @State private var tilted = false

    var body: some View {
        let canvas = Canvas { ctx, size in
            var ctx = ctx
            ctx.scaleBy(x: size.width / 100, y: size.height / 100)
            draw(in: &ctx)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("小星")
        .accessibilityHidden(true)

        if wobble {
            canvas
                .rotationEffect(.degrees(tilted ? 2.5 : -2.5))
                .animation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true), value: tilted)
                .onAppear { tilted = true }
        } else {
            canvas
        }
    }

    private func draw(in ctx: inout GraphicsContext) {
        let gold = Color(hex: "#FFC800")
        let edge = Color(hex: "#E0AC00")
        let ink = Color(hex: "#14203B")
        let stripe = Color(hex: "#58CC02")
        let blush = Color(hex: "#FF9FBA")

        // 庆祝星光（最底层，绕星一圈）
        if sparkle {
            for (x, y, r, col) in [(14, 30, 7, gold), (86, 26, 6, Color.white),
                                   (83, 70, 6, Color(hex: "#8EE000")), (17, 74, 5.5, Color(hex: "#CE82FF")),
                                   (50, 8, 4.5, Color.white), (90, 50, 3.5, gold)] as [(CGFloat, CGFloat, CGFloat, Color)] {
                ctx.fill(sparklePath(CGPoint(x: x, y: y), radius: r), with: .color(col))
            }
        }

        // 星体：底层唇边（下移 3）→ 金色本体 → 墨色描边（概念稿的卡通勾线，
        // 在白色页面上也能立住；与深空图标的白描边是两种语境）
        ctx.fill(starPath(center: CGPoint(x: 50, y: 61), radius: 36), with: .color(edge))
        let star = starPath(center: CGPoint(x: 50, y: 58), radius: 36)
        ctx.fill(star, with: .color(gold))
        ctx.stroke(star, with: .color(ink), style: StrokeStyle(lineWidth: 3, lineJoin: .round))

        // 宇航盔：小半球完整罩住顶角 + 绿条纹（脸留在星身正中，盔不抢戏）
        // 注意：SwiftUI Canvas 的 addArc 角度沿数学约定（90°=屏幕上方），
        // 180→360 需 clockwise:false 才经过顶部（经验证，clockwise:true 会画成碗）
        var helmet = Path()
        helmet.addArc(center: CGPoint(x: 50, y: 27), radius: 11,
                      startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        helmet.closeSubpath()
        ctx.fill(helmet, with: .color(Color(hex: "#CFE8FF")))
        var masked = ctx
        masked.clip(to: helmet)
        masked.fill(Path(CGRect(x: 40.5, y: 22.5, width: 19, height: 5)), with: .color(stripe))
        ctx.stroke(helmet, with: .color(ink), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))

        // 脸：眼睛（proud 为弯弯眼）+ 腮红 + 嘴
        switch expression {
        case .happy, .gentle:
            for ex in [CGFloat(42), 58] {
                ctx.fill(circle(CGPoint(x: ex, y: 46.5), 3.6), with: .color(ink))
                ctx.fill(circle(CGPoint(x: ex + 1.3, y: 45.1), 1.3), with: .color(.white))
            }
        case .proud:
            for ex in [CGFloat(42), 58] {
                var eye = Path()
                eye.addArc(center: CGPoint(x: ex, y: 48), radius: 3.8,
                           startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                ctx.stroke(eye, with: .color(ink),
                           style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            }
        }
        for bx in [CGFloat(29), 71] {
            ctx.fill(circle(CGPoint(x: bx, y: 55), 4.5), with: .color(blush.opacity(0.55)))
        }
        switch expression {
        case .happy, .proud:
            let r: CGFloat = expression == .proud ? 7.5 : 7
            var mouth = Path()
            mouth.addArc(center: CGPoint(x: 50, y: expression == .proud ? 58 : 57), radius: r,
                         startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            mouth.closeSubpath()
            ctx.fill(mouth, with: .color(ink))
            var masked2 = ctx
            masked2.clip(to: mouth)
            masked2.fill(circle(CGPoint(x: 50, y: 61.5), r * 0.6), with: .color(Color(hex: "#FF8FAB")))
        case .gentle:
            var smile = Path()
            smile.addArc(center: CGPoint(x: 50, y: 54), radius: 6.5,
                         startAngle: .degrees(25), endAngle: .degrees(155), clockwise: false)
            ctx.stroke(smile, with: .color(ink),
                       style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        }
    }

    // MARK: 几何工具

    private func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    /// 五角星（顶角朝上，胖内径 0.58 显圆润）
    private func starPath(center: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        for i in 0..<10 {
            let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
            let r = i.isMultiple(of: 2) ? radius : radius * 0.58
            let pt = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }

    private func sparklePath(_ c: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        for i in 0..<8 {
            let angle = CGFloat(i) * .pi / 4 - CGFloat.pi / 2
            let r = i.isMultiple(of: 2) ? radius : radius * 0.3
            let pt = CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}
