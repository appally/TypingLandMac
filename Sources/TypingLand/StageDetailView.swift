import SwiftUI
import TypingLandCore

/// 关卡详情：目标门槛 + 课时列表 + 开始练习
struct StageDetailView: View {
    @Environment(AppModel.self) private var appModel
    let stage: StageData
    let onStart: (SessionPlan) -> Void

    @State private var game: GameKind = .plain

    var body: some View {
        let world = appModel.curriculum.world(of: stage.id)
        let goals = appModel.curriculum.resolvedGoals(for: stage)
        let tint = Color(hex: world?.colorHex ?? "#FF7042")
        let best = appModel.stars(for: stage)

        ScrollView {
            VStack(spacing: 20) {
                // 练习形式选择
                HStack {
                    Text("练习形式")
                        .font(.system(size: 13, weight: .medium))
                    Picker("练习形式", selection: $game) {
                        ForEach(GameKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 280)
                    .labelsHidden()
                    Spacer()
                }
                .padding(.horizontal, 4)
                // 目标卡片
                HStack(spacing: 28) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Text(stage.title)
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                            if stage.isBoss {
                                Image(systemName: "crown.fill").foregroundStyle(.yellow)
                            }
                        }
                        Text("\(world?.name ?? "") · 第 \(stage.index) 关")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textDim)
                        HStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { i in
                                Image(systemName: i < best ? "star.fill" : "star")
                                    .font(.system(size: 15))
                                    .foregroundStyle(i < best ? .yellow : Theme.textDim.opacity(0.4))
                            }
                            if best > 0 { Text("历史最佳").font(.system(size: 11)).foregroundStyle(Theme.textDim) }
                        }
                    }
                    Spacer()
                    goalBadge("准确率", "\(Int(goals.accuracy * 100))%", tint)
                    goalBadge("★", "≥\(goals.cpm1) CPM", tint)
                    goalBadge("★★", "≥\(goals.cpm2) CPM", tint)
                    goalBadge("★★★", "≥\(goals.cpmMax) CPM", tint)
                }
                .padding(22)
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))

                // 课时列表
                VStack(spacing: 12) {
                    ForEach(stage.lessons) { lesson in
                        lessonRow(lesson, tint: tint)
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle(stage.title)
    }

    private func goalBadge(_ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.textDim)
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card.opacity(0.7)))
    }

    private func lessonRow(_ lesson: LessonData, tint: Color) -> some View {
        let units = appModel.curriculum.makeUnits(for: lesson)
        let plan = SessionPlan(
            title: stage.title,
            subtitle: lesson.title,
            units: units,
            goals: appModel.curriculum.resolvedGoals(for: stage),
            stageId: stage.id,
            game: game
        )
        return HStack(spacing: 16) {
            Image(systemName: "text.book.closed.fill")
                .font(.system(size: 22))
                .foregroundStyle(tint)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(lesson.title)
                    .font(.system(size: 16, weight: .semibold))
                Text(contentSummary(lesson))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textDim)
            }
            Spacer()
            Text("\(units.count) 单元")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textDim)
            Button("开始练习") { onStart(plan) }
                .buttonStyle(.borderedProminent)
                .tint(tint)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
    }

    private func contentSummary(_ lesson: LessonData) -> String {
        switch lesson.content {
        case .wordSet(let id, let count):
            let label: String
            switch id {
            case "homeShort": label = "主键行短词"
            case "topShort": label = "上排词"
            case "topMix": label = "跨排词"
            case "bottomShort": label = "下排词"
            case "bottomMix": label = "下排进阶词"
            case "commonBasic": label = "三字母常用词"
            case "commonMid": label = "进阶常用词"
            case "shiftWords": label = "大写词"
            case "sentences": label = "句子"
            default: label = "词表 \(id)"
            }
            return "词表 · \(label) ×\(count)"
        case .characters(let chars, let count):
            return "字符练习 · \(chars) ×\(count)"
        case .pairs(let count):
            return "基准键随机对 ×\(count)"
        }
    }
}
