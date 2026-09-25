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

/// 晨空渐变底（全页用）：接近白的淡蓝→淡紫，若有似无的清冷感
struct SkyGradientBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: "#F6F9FF"), Color(hex: "#F1F0FB")],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

/// 晨空横幅条：情感页顶部的轻量品牌时刻（小星 + 问候 + 星尘 等）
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
        // 2.5D：顶面（晨空渐变 + 星）浮在 3px 侧壁上，与按钮同一套偏移挤出语法
        ZStack {
            LinearGradient(colors: [Color(hex: "#E2F5F0"), Color(hex: "#EFEDFF")],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            SkyStars(seed: seed)
            HStack {
                content()
            }
            .padding(.horizontal, 18)
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(Color(hex: "#DDE7F2"))
                .offset(y: 3)
        )
        .overlay(RoundedRectangle(cornerRadius: 18)
            .strokeBorder(Color(hex: "#141A33").opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 10, x: 0, y: 4)
    }
}
