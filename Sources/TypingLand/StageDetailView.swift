import SwiftUI
import TypingLandCore

/// 关卡详情：多邻国样式 —— 目标横幅 + 课时卡片（游戏图标 + 3D 开始按钮）
struct StageDetailView: View {
    @Environment(AppModel.self) private var appModel
    let stage: StageData
    let onStart: (SessionPlan) -> Void

    var body: some View {
        let world = appModel.curriculum.world(of: stage.id)
        let goals = appModel.curriculum.resolvedGoals(for: stage)
        let palette = Duo.worldPalette(world?.colorHex ?? "#7CB342")
        let best = appModel.stars(for: stage)

        ScrollView {
            VStack(spacing: 18) {
                // 目标卡片
                HStack(spacing: 26) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Text(stage.title)
                                .font(.system(size: 26, weight: .heavy, design: .rounded))
                                .foregroundStyle(Duo.text)
                            if stage.isBoss {
                                Image(systemName: "crown.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(Duo.yellow)
                            }
                        }
                        Text("\(world?.name ?? "") · 第 \(stage.index) 关")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Duo.dim)
                        HStack(spacing: 4) {
                            ForEach(0..<3, id: \.self) { i in
                                Image(systemName: i < best ? "star.fill" : "star")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(i < best ? Duo.yellow : Duo.border)
                            }
                            if best > 0 {
                                Text("历史最佳".uppercased())
                                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Duo.dim)
                            }
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        HStack(spacing: 10) {
                            goalChip("准确率", "\(Int(goals.accuracy * 100))%", palette.color)
                            goalChip("一星", "≥\(goals.cpm1)", palette.color)
                            goalChip("两星", "≥\(goals.cpm2)", palette.color)
                            goalChip("三星", "≥\(goals.cpmMax)", palette.color)
                        }
                        Text("准确率达标才有星；星列数值为速度门槛（字/分）")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.dim)
                    }
                }
                .padding(22)
                .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))

                // 课时列表
                VStack(spacing: 14) {
                    ForEach(stage.lessons) { lesson in
                        lessonRow(lesson, palette: palette)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Duo.bg)
        .navigationTitle(stage.title)
    }

    private func goalChip(_ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.dim)
            Text(value)
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Duo.border, lineWidth: 2))
    }

    private func lessonRow(_ lesson: LessonData, palette: (color: Color, edge: Color)) -> some View {
        let units = appModel.curriculum.makeUnits(for: lesson)
        let game = GameKind(id: lesson.game)
        // 句子课时用宽松模式：长文本打错标红继续，贴近真实打字
        var lessonMode: ValidationMode = .blockOnError
        if case .wordSet(let id, _) = lesson.content, id == "sentences" {
            lessonMode = .freeTyping
        }
        let plan = SessionPlan(
            title: stage.title,
            subtitle: lesson.title,
            units: units,
            goals: appModel.curriculum.resolvedGoals(for: stage),
            stageId: stage.id,
            game: game,
            mode: lessonMode,
            profileId: appModel.current?.id
        )
        return HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(palette.color)
                    .frame(width: 52, height: 52)
                    .shadow(color: palette.edge, radius: 0, x: 0, y: 3)
                Image(systemName: game.icon)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(lesson.title)
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                HStack(spacing: 6) {
                    Text(contentSummary(lesson))
                    Text("·")
                    Text(game.displayName)
                }
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Duo.dim)
            }
            Spacer()
            // 空课时（词表缺失/词包被整包跳过）不许开始：进去既无法打字也无法结算，只能卡死
            Button("开始") { onStart(plan) }
                .buttonStyle(DuoButtonStyle(color: palette.color, edge: palette.edge))
                .frame(width: 110)
                .disabled(units.isEmpty)
                .opacity(units.isEmpty ? 0.4 : 1)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Duo.snow)
                .shadow(color: Duo.border, radius: 0, x: 0, y: 3)
        )
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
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
