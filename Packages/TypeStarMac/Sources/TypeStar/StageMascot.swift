import SwiftUI
import TypeStarCore

// MARK: - 进化配饰：把 MascotStage 五段成长画在小星本体上
//
// 旧版吉祥物的成长只靠进度环与文字表达，角色本身永远长一个样——进化是本产品
// 最重要的长线情感锚点（数月弧长），应当落在品牌角色身上。
//
// 叠加之所以安全：八个状态的 SMIL 动画全部是 attributeName="opacity" 的点阵
// 渐隐渐显（见 Resources/Mascot 源档），星体轮廓静止不动，静态配饰不会与
// 动画脱节。配饰统一画在左上/正上——write/think 的气泡在右上，不冲突。
//
// 语义映射（与其余四段可叠加的设计语言一致：小、扁、无描边）：
//   meteor    陨石    未点亮：左上两粒灰尘（拖尾）
//   core      星核    聚能中：左上一粒金星伴点
//   star      小星    基础形态即本体，无配饰
//   astronaut 宇航员  戴上宇航盔（旧版吉祥物的绿条纹盔几何，缩配到新星头顶）
//   guardian  守护者  金色光环悬于头顶
//
// 仅用于品牌位/成长位（档案页 hero、成长页英雄卡、诊断夹具）；练习场伴学位
// 保持素净不戴配饰，避免打字时喧宾夺主。

struct StageMascotView: View {
    var pose: DotsMascotView.Pose = .idle
    /// nil = 不叠配饰（无档案语境）
    var stage: MascotStage?
    var paused = false

    var body: some View {
        ZStack {
            DotsMascotView(pose: pose, paused: paused)
            if let stage {
                MascotStageAccessory(stage: stage)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 100 单位坐标画布（与 DotsMascotView 方形帧等比缩放），只画头顶区域
private struct MascotStageAccessory: View {
    let stage: MascotStage

    var body: some View {
        Canvas { ctx, size in
            var ctx = ctx
            ctx.scaleBy(x: size.width / 100, y: size.height / 100)
            switch stage {
            case .meteor:
                // 未点亮：左上灰尘拖尾（由远及近两粒）
                ctx.fill(circle(CGPoint(x: 31, y: 17.5), 1.7),
                         with: .color(Color(hex: "#B8BCC9").opacity(0.7)))
                ctx.fill(circle(CGPoint(x: 37, y: 23), 2.3),
                         with: .color(Color(hex: "#B8BCC9").opacity(0.85)))
            case .core:
                // 聚能：一粒金星伴点
                ctx.fill(circle(CGPoint(x: 33.5, y: 21), 2.4),
                         with: .color(Color(hex: "#FFC800")))
            case .star:
                break // 基础形态即「小星」本体
            case .astronaut:
                drawHelmet(&ctx)
            case .guardian:
                drawHalo(&ctx)
            }
        }
    }

    /// 宇航盔：半球罩住星顶 + 绿条纹 + 玻璃高光（旧版吉祥物同款几何，缩配。
    /// 穹顶用偏深的蓝：浅蓝在米色纸底上会隐形，只剩条纹悬空）
    private func drawHelmet(_ ctx: inout GraphicsContext) {
        var dome = Path()
        // SwiftUI Canvas 的 addArc 沿数学约定，180→360 需 clockwise:false 才经过顶部
        dome.addArc(center: CGPoint(x: 50, y: 33.5), radius: 9.2,
                    startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        dome.closeSubpath()
        ctx.fill(dome, with: .color(Color(hex: "#A9CDEF")))
        var masked = ctx
        masked.clip(to: dome)
        masked.fill(Path(CGRect(x: 41, y: 29.4, width: 18, height: 4.2)),
                    with: .color(Color(hex: "#58CC02")))
        ctx.fill(circle(CGPoint(x: 46.5, y: 26.6), 1.7),
                 with: .color(.white.opacity(0.9)))
    }

    /// 守护者光环：悬于头顶的金环，微倾避免呆板
    private func drawHalo(_ ctx: inout GraphicsContext) {
        var transformed = ctx
        transformed.translateBy(x: 50, y: 19.5)
        transformed.rotate(by: .degrees(-7))
        let halo = Path(ellipseIn: CGRect(x: -12.5, y: -3.6, width: 25, height: 7.2))
        transformed.stroke(halo, with: .color(Color(hex: "#FFC800")),
                           style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
    }

    private func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }
}
