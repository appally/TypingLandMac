import SwiftUI

/// 星尘计数 chip（CosmosKit 原语⑤a）：全 App 星尘的唯一视觉形态。
/// Duo 按钮语法的金色版——starGold 面 + starGoldEdge 下沉唇边，墨色数字（金底白字
/// 对比不足）。点击行为由调用方包 Button 提供，chip 本身纯展示。
struct StardustChip: View {
    let count: Int

    private let ink = Color(hex: "#14203B")

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "star.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(ink)
            Text("\(count)")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background {
            Capsule().fill(Cosmos.starGoldEdge).offset(y: 2)
            Capsule().fill(Cosmos.starGold)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("星尘 \(count)")
    }
}

/// 星尘收集飞行（CosmosKit 原语⑤b）：`trigger` 变化时 5 颗星点从视图下方中央
/// 沿弧线飞向右上目标点（调用时把这个 frame 摆在结算面板与 StardustChip 之间），
/// 0.9s 播完即净；「减弱动态效果」下不播放。TimelineView 只在播放期插入（同 StarBurst）。
struct StardustFlyView: View {
    var trigger: Int
    var count = 5
    var seed = 23

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started: Date?

    private static let duration = 0.9

    var body: some View {
        Group {
            if let started {
                TimelineView(.animation) { timeline in
                    Canvas { ctx, size in
                        let t0 = timeline.date.timeIntervalSince(started)
                        guard t0 >= 0, t0 < Self.duration + Double(count) * 0.12 else { return }

                        let from = CGPoint(x: size.width * 0.5, y: size.height * 0.96)
                        let to = CGPoint(x: size.width * 0.88, y: size.height * 0.06)
                        let ctrl = CGPoint(x: size.width * 0.78, y: size.height * 0.72)

                        for i in 0..<max(1, count) {
                            var rng = CosmosRandom(seed: seed &+ i)
                            let jitter = (rng.next() - 0.5) * size.width * 0.12
                            let delay = Double(i) * 0.12
                            let t = min(max((t0 - delay) / Self.duration, 0), 1)
                            guard t > 0 else { continue }

                            let tt = easeInOut(t)
                            var p = quadBezier(from, ctrl, to, tt)
                            p.x += jitter * (1 - tt)   // 起飞段散开，落点收拢到 chip

                            let alpha = t > 0.82 ? (1 - t) / 0.18 : 1
                            let radius = 5.2 * (1 - 0.35 * t)
                            let sparkle = fivePoint(p, radius: radius)
                            ctx.fill(sparkle, with: .color(Cosmos.starGold.opacity(alpha)))
                            ctx.stroke(sparkle, with: .color(.white.opacity(alpha * 0.9)), lineWidth: 1)
                        }
                    }
                }
            }
        }
        .task(id: trigger) {
            guard trigger > 0, !reduceMotion else { return }
            started = .now
            try? await Task.sleep(for: .seconds(Self.duration + Double(count) * 0.12))
            started = nil
        }
        .allowsHitTesting(false)
    }

    private func easeInOut(_ t: Double) -> Double {
        t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
    }

    private func quadBezier(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ t: Double) -> CGPoint {
        let u = 1 - t
        let x = u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x
        let y = u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y
        return CGPoint(x: x, y: y)
    }

    private func fivePoint(_ c: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        for i in 0..<10 {
            let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
            let r = i.isMultiple(of: 2) ? radius : radius * 0.45
            let pt = CGPoint(x: c.x + r * cos(angle), y: c.y + r * sin(angle))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}
