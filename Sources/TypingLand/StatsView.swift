import SwiftUI
import TypingLandCore

/// 成长记录：等级进度 / 累计统计 / 徽章图鉴 / 世界星数
struct StatsView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        ScrollView {
            if let profile = appModel.current {
                VStack(spacing: 22) {
                    levelCard(profile)
                    totalsCard(profile)
                    worldsCard(profile)
                    badgesCard(profile)
                }
                .padding(24)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }

    // MARK: 等级

    private func levelCard(_ profile: PlayerProfile) -> some View {
        let progress = LevelCurve.progress(forCorrect: profile.totalCorrect)
        return HStack(spacing: 24) {
            ZStack {
                Circle().stroke(Theme.card, lineWidth: 10)
                Circle()
                    .trim(from: 0, to: fraction(progress))
                    .stroke(Theme.accent.gradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("\(progress.level)")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                    Text("等级").font(.system(size: 10)).foregroundStyle(Theme.textDim)
                }
            }
            .frame(width: 110, height: 110)

            VStack(alignment: .leading, spacing: 8) {
                Text(profile.name)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                if progress.needed > 0 {
                    Text("再正确 \(progress.needed - progress.current) 键升到 Lv.\(progress.level + 1)")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textDim)
                } else {
                    Text("已达最高等级 🎉")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textDim)
                }
                ProgressView(value: fraction(progress))
                    .tint(Theme.accent)
            }
            Spacer()
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    private func fraction(_ p: (level: Int, current: Int, needed: Int)) -> Double {
        p.needed > 0 ? Double(p.current) / Double(p.needed) : 1
    }

    // MARK: 累计

    private func totalsCard(_ profile: PlayerProfile) -> some View {
        let minutes = Int(profile.totalSeconds / 60)
        return HStack(spacing: 0) {
            total("\(profile.totalCorrect)", "累计正确", "checkmark.circle")
            total("\(profile.totalKeystrokes)", "总键数", "keyboard")
            total("\(Int((profile.accuracy * 100).rounded()))%", "总准确率", "target")
            total("\(minutes)m", "练习时长", "clock")
            total("\(profile.stageStars.values.filter { $0 >= 1 }.count)", "通关关卡", "flag.checkered")
        }
        .padding(.vertical, 18)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    private func total(_ value: String, _ title: String, _ icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(Theme.accent)
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.textDim)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: 世界星数

    private func worldsCard(_ profile: PlayerProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("世界进度").font(.system(size: 14, weight: .semibold))
            ForEach(appModel.curriculum.worlds) { world in
                let stars = profile.stageStars
                let earned = world.stages.reduce(0) { $0 + (stars[$1.id] ?? 0) }
                let total = world.stages.count * 3
                let cleared = world.stages.filter { (stars[$0.id] ?? 0) >= 1 }.count
                let tint = Color(hex: world.colorHex)
                HStack(spacing: 14) {
                    Circle().fill(tint).frame(width: 10, height: 10)
                    Text(world.name).frame(width: 90, alignment: .leading)
                    ProgressView(value: total > 0 ? Double(earned) / Double(total) : 0)
                        .tint(tint)
                    Text("\(cleared)/\(world.stages.count) 关")
                        .font(.system(size: 11)).monospacedDigit()
                        .foregroundStyle(Theme.textDim)
                        .frame(width: 60, alignment: .trailing)
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    // MARK: 徽章图鉴

    private func badgesCard(_ profile: PlayerProfile) -> some View {
        let owned = Set(profile.badges)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("徽章图鉴").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("\(owned.count) / \(BadgeEngine.catalog.count)")
                    .font(.system(size: 12)).foregroundStyle(Theme.textDim)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(BadgeEngine.catalog) { badge in
                    let has = owned.contains(badge.id)
                    VStack(spacing: 6) {
                        Image(systemName: badge.icon)
                            .font(.system(size: 24))
                            .foregroundStyle(has ? Theme.accent : Theme.textDim.opacity(0.4))
                        Text(badge.name)
                            .font(.system(size: 12, weight: has ? .semibold : .regular))
                            .foregroundStyle(has ? Theme.textPrimary : Theme.textDim.opacity(0.6))
                        Text(badge.detail)
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.textDim.opacity(0.7))
                            .multilineTextAlignment(.center)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(has ? Theme.accent.opacity(0.12) : Theme.card.opacity(0.5))
                    )
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }
}
