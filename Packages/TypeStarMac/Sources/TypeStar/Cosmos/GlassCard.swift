import SwiftUI

/// 玻璃卡（CosmosKit 原语④）：深空底上的面板材质。
/// 实现为确定性深色玻璃（夜色半透 + 白描边 + 顶部内高光）而非 .ultraThinMaterial：
/// 全 App 锁浅色外观（TypeStarApp），material 会渲染成白玻璃吞掉白字；自绘深玻璃
/// 不依赖外观、不付 Intel 的 blur 成本。
/// 红线：只用于深底面板，正文容器（日间层）永远是实色白卡。
extension View {
    func cosmosGlassCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(GlassCardBackground(cornerRadius: cornerRadius))
    }
}

struct GlassCardBackground: ViewModifier {
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color(hex: "#0E1834").opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            )
            // 顶部内高光：淡白渐变收进上缘（玻璃受光的暗示）
            .overlay(
                LinearGradient(colors: [.white.opacity(0.10), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                    .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(0.25), radius: 12, x: 0, y: 5)
    }
}

/// 深空页的关卡清单底：比玻璃卡更轻的一层（行内容为主角）
extension View {
    func cosmosListCard(cornerRadius: CGFloat = 14, dimmed: Bool = false) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(Color(hex: "#0E1834").opacity(dimmed ? 0.3 : 0.48))
        )
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(Color.white.opacity(dimmed ? 0.07 : 0.14), lineWidth: 1)
        )
    }
}
