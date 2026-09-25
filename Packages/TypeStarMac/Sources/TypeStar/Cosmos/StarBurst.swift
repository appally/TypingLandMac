import SwiftUI

/// 一次性星光迸发（CosmosKit 原语③）：事件触发、0.7 秒播完即净，不常驻。
/// `trigger` 变化即重放；「减弱动态效果」下不播放。
/// 实现注意：TimelineView 只在播放期插入层级（paused 时间线恢复走帧不可靠，
/// 实测会冻结在首帧），播完由 task 置空移除——空闲时零渲染成本。
/// 用法：叠在连击 chip / 三星结算行的 overlay 层，`allowsHitTesting(false)` 已内置。
struct StarBurstView: View {
    var trigger: Int
    var count = 18
    var radius: CGFloat = 56
    var colors: [Color] = [Cosmos.starGold, .white, Cosmos.rocketOrange, Color(hex: "#CE82FF")]
    var seed = 11

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started: Date?

    private static let duration = 0.7

    var body: some View {
        Group {
            if let started {
                TimelineView(.animation) { timeline in
                    Canvas { ctx, size in
                        let t = timeline.date.timeIntervalSince(started) / Self.duration
                        guard t >= 0, t < 1 else { return }
                        let center = CGPoint(x: size.width / 2, y: size.height / 2)

                        // 扩散光环（弱，只给「发生过」的余韵）
                        let ringR = radius * Self.easeOut(t) * 0.9
                        ctx.stroke(
                            Path(ellipseIn: CGRect(x: center.x - ringR, y: center.y - ringR,
                                                   width: ringR * 2, height: ringR * 2)),
                            with: .color(.white.opacity(0.5 * (1 - t))), lineWidth: 1.5)

                        // 星点：同 trigger 永远同一组（回归稳定），easeOut 抛射 + 收尾淡出
                        for i in 0..<max(1, count) {
                            var rng = CosmosRandom(seed: seed &+ trigger &* 97 &+ i)
                            let angle = rng.next() * 2 * .pi
                            let dist = radius * (0.55 + 0.45 * rng.next())
                            let dotR = 1.6 + 2.4 * rng.next()
                            let delay = 0.08 * rng.next()
                            let color = colors[i % colors.count]

                            let tt = min(max((t - delay) / (1 - delay), 0), 1)
                            guard tt > 0 else { continue }
                            let d = dist * Self.easeOut(tt)
                            let p = CGPoint(x: center.x + cos(angle) * d,
                                            y: center.y + sin(angle) * d)
                            ctx.fill(Path(ellipseIn: CGRect(x: p.x - dotR, y: p.y - dotR,
                                                            width: dotR * 2, height: dotR * 2)),
                                     with: .color(color.opacity(1 - tt)))
                        }
                    }
                }
            }
        }
        .task(id: trigger) {
            guard trigger > 0, !reduceMotion else { return }
            started = .now
            try? await Task.sleep(for: .seconds(Self.duration + 0.05))
            started = nil
        }
        .allowsHitTesting(false)
    }

    private static func easeOut(_ t: Double) -> CGFloat {
        CGFloat(1 - pow(1 - t, 2))
    }
}
