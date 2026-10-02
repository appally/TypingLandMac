import SwiftUI

// MARK: - 晨空（「晨星」轻量方向，2026-09-25 三次修订）
// 用户验证两轮后的结论：深色壁纸 = 脏和闷，纯白无点缀 = 没变化。
// 最终方向：干净浅色底 + 每页一个轻量「晨空」时刻——极淡的天空渐变、
// 稀疏小星、小面积点缀。克制即品牌：星星永远不与内容争抢。

/// 稀疏小星（晨空专用）：18 颗以内、低透明度、白/金两色，静态
struct SkyStars: View {
    var seed: Int = 3
    var count: Int = 16
    /// 星星整体浓度（0-1，默认克制）
    var intensity: Double = 1

    var body: some View {
        Canvas { ctx, size in
            var rng = CosmosRandom(seed: seed)
            for _ in 0..<count {
                let x = rng.next() * size.width
                let y = rng.next() * size.height
                let tier = rng.next()
                let radius: CGFloat = tier < 0.8 ? 1.0 : 1.6
                let gold = rng.next() < 0.25
                let alpha = (0.2 + 0.3 * rng.next()) * intensity
                ctx.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                                width: radius * 2, height: radius * 2)),
                         with: .color((gold ? Cosmos.starGold : .white).opacity(alpha)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// 晨空渐变底（档案选择页整页底）：与全 App 画布同一张暖纸白
struct SkyGradientBackground: View {
    var body: some View {
        DS.canvas
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

/// 页首品牌横幅：静白卡 + 左上一角极淡叶绿光晕，无渐变、无侧壁、无星点。
/// 品牌感交给卡内的小星吉祥物与星尘，底子保持全 App 同一套安静的白。
struct SkyHeroBand<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var height: CGFloat = 96
    var seed: Int = 3

    init(height: CGFloat = 96, seed: Int = 3,
         @ViewBuilder content: @escaping () -> Content) {
        self.content = content
        self.height = height
        self.seed = seed
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [DS.accentSoft.opacity(0.55), DS.surface.opacity(0)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack {
                content()
            }
            .padding(.horizontal, 18)
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(DS.surface))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DS.line, lineWidth: 1))
    }
}
