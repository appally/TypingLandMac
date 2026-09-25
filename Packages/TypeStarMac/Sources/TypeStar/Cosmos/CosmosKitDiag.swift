#if DEBUG
import SwiftUI

/// CosmosKit 套件机位（TYPESTAR_SNAP_COSMOS=1）：六原语按真实用法拼装一屏，
/// 动效中段自截 /tmp/typestar_cosmos.png 与 /tmp/typestar_cosmos2.png 后退出。
/// 用途：第 1 周验收 + 套件改动后的视觉回归基准（docs/ui-ux-redesign-plan.md v2 §7）。
@MainActor
struct CosmosKitDiag: View {
    @State private var burst = 0
    @State private var fly = 0

    var body: some View {
        VStack(spacing: 20) {
            heroCard

            // 原语②：参数化行星（五世界预设 + 环/表情/伴星开关）
            HStack(spacing: 22) {
                ForEach(Array(PlanetNodeView.worldPresets.enumerated()), id: \.offset) { _, theme in
                    PlanetNodeView(theme: theme, ring: true, face: theme.style == .keycaps)
                        .frame(width: 56, height: 56)
                }
                PlanetNodeView(theme: PlanetNodeView.worldPresets[0], ring: false, companion: true)
                    .frame(width: 56, height: 56)
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
            .shadow(color: .black.opacity(0.045), radius: 11, y: 3)

            HStack(alignment: .top, spacing: 20) {
                // 原语④：玻璃卡（深底面板）
                ZStack {
                    CosmosBackground(seed: 3)
                    VStack(spacing: 6) {
                        Text("玻璃卡")
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                        Text("深底面板专用，正文容器禁用")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Cosmos.moonlight)
                    }
                    .padding(18)
                }
                .cosmosGlassCard()
                .frame(width: 220, height: 110)

                // 原语③+⑤：星光迸发（事件触发）+ 星尘 chip 与收集飞行
                VStack(spacing: 12) {
                    ZStack(alignment: .topTrailing) {
                        StardustChip(count: 128)
                        StardustFlyView(trigger: fly)
                            .frame(width: 150, height: 86)
                    }
                    .frame(width: 220)
                    ZStack {
                        Text("25 连击！")
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .foregroundStyle(Cosmos.rocketOrange)
                        StarBurstView(trigger: burst)
                            .frame(width: 220, height: 80)
                    }
                    .frame(width: 220, height: 80)
                }
                .padding(.vertical, 8)
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
                .shadow(color: .black.opacity(0.045), radius: 11, y: 3)

                // 原语⑥：进化时刻（2s 仪式，机位截在金环扩散中段）
                // 金环扩散按「面板内」设计，宿主容器负责裁切（结算面板天然有界）
                EvolutionMomentView(onComplete: {}) {
                    StarMascotView(expression: .proud, sparkle: true)
                        .frame(width: 92, height: 92)
                }
                .frame(width: 220, height: 110)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
                .shadow(color: .black.opacity(0.045), radius: 11, y: 3)
            }
            .frame(maxHeight: 150)
        }
        .padding(26)
        .frame(width: 1180, height: 640, alignment: .top)
        .background(CourseStyle.canvas)
        .onAppear {
            burst = 1
            fly = 1
        }
        .task {
            // 0.4s：星光迸发与星尘飞行都在中段；1.4s：金环接近扩散完成
            try? await Task.sleep(for: .seconds(0.4))
            AppRoot.captureSelf(to: "/tmp/typestar_cosmos.png")
            try? await Task.sleep(for: .seconds(1.0))
            AppRoot.captureSelf(to: "/tmp/typestar_cosmos2.png")
            exit(0)
        }
    }

    /// 原语①：hero 横幅卡（星空框内 + 小星 + 星尘 chip + 今日星愿行），
    /// 即 §4.1 课程页 hero 的套件级预演
    private var heroCard: some View {
        ZStack {
            CosmosBackground(seed: 7)
            HStack(spacing: 16) {
                StarMascotView(expression: .happy, wobble: true)
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 7) {
                    Text("小星与你同行")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    HStack(spacing: 12) {
                        StardustChip(count: 128)
                        Text("今日星愿 · 打 1 关领双倍星尘")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Cosmos.moonlight)
                    }
                }
                Spacer()
                Button {} label: {
                    Text("开始")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 11).fill(Duo.green))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
        }
        .frame(height: 108)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
#endif
