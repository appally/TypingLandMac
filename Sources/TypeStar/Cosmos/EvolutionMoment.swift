import SwiftUI

/// 进化时刻（CosmosKit 原语⑥）：2 秒仪式——小星弹簧弹出 + 双金环扩散，
/// 点击任意处可跳过，结束回调 `onComplete`。庆祝音效由调用方叠加
/// （SoundEngine 既有号角），本视图只管视觉。
/// v2 §5 动效纪律：一次性、≤2s、可跳过。
struct EvolutionMomentView<Content: View>: View {
    @ViewBuilder let content: Content
    var onComplete: () -> Void

    init(onComplete: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.onComplete = onComplete
        self.content = content()
    }

    @State private var appeared = false
    @State private var ringGo = false
    @State private var finished = false

    var body: some View {
        ZStack {
            EvolutionRing(delay: 0, go: $ringGo)
            EvolutionRing(delay: 0.18, go: $ringGo)
            content
                .scaleEffect(appeared ? 1 : 0.25)
                .opacity(appeared ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .onAppear {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.55)) {
                appeared = true
            }
            ringGo = true
        }
        .task {
            try? await Task.sleep(for: .seconds(2))
            finish()
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onComplete()
    }
}

/// 扩散金环：trim 0→1 + 放大 + 淡出，第二环延迟 0.18s 错拍
private struct EvolutionRing: View {
    let delay: Double
    @Binding var go: Bool

    var body: some View {
        Circle()
            .trim(from: 0, to: go ? 1 : 0.001)
            .stroke(Cosmos.starGold, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .scaleEffect(go ? 1.45 : 0.55)
            .opacity(go ? 0 : 0.85)
            .frame(width: 108, height: 108)
            .animation(.easeOut(duration: 0.85).delay(delay), value: go)
    }
}

/// 进化进度环（小星之家场景卡用）：静态展示当前阶段的 0-1 进度，满段画完整环
struct EvolutionProgressRing: View {
    var progress: Double
    var size: CGFloat = 118
    var lineWidth: CGFloat = 5
    /// 轨道色（晨空浅底用黑 8%，深底用白 22%）
    var track: Color = Color.white.opacity(0.22)

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            Circle()
                .trim(from: 0, to: max(0.02, min(progress, 1)))
                .stroke(Cosmos.starGold,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: progress)
    }
}
