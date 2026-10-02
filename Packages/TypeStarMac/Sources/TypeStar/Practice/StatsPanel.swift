import SwiftUI
import TypeStarCore

// MARK: - 练习中统计面板
// Zen 走查后的瘦身：练习中真正需要盯的只有三件事——打多快（速度 + 离目标多远）、
// 打多准（准确率）、打了多久（用时）。已删：即时 CPM / 即时 WPM（同一速度的两种
// 单位互相重复，数字跳动没有指导意义）、误击计数（准确率已表达）、误击键 TOP 3
// （练习后的报告材料，练到一半看它只会分心）。误击明细在学习报告页。

struct StatsPanel: View {
    let engine: TypingEngine
    let goals: StageGoals
    /// 伴学小星（v1.3 动态吉祥物）：idle 待机 / write 进行中 / listen·error·success 瞬态。
    /// nil = 不显示。放 TimelineView 外面：吉祥物不随每秒刷新重建，
    /// 换状态才重载（DotsMascotView 内部有同态去重）。
    var companion: DotsMascotView.Pose?
    /// 戳一下小星（打字的间隙戳戳看会眯眼笑）；nil = 不可戳。
    /// webview hitTest 全穿透，点按由本层的 contentShape 接住
    var onCompanionPoke: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let companion {
                DotsMascotView(pose: companion)
                    .frame(width: 44, height: 44)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 10)
                    .contentShape(Rectangle())
                    .onTapGesture { onCompanionPoke?() }
            }
            // TimelineView 每秒刷新，实时重算引擎统计
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let s = engine.liveStats()
                // 未开始击键时显示“—”，避免一排 0 像坏了
                let started = s.keystrokes > 0
                let goal = Double(max(goals.cpmMax, 1))
                let metGoal = started && s.overallCPM >= goal
                return VStack(alignment: .leading, spacing: 14) {
                    // 速度是本局的主动态：大数字 + 一根朝目标走的细线
                    VStack(alignment: .leading, spacing: 7) {
                        Text("速度 字/分")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DS.muted)
                        Text(started ? "\(Int(s.overallCPM.rounded()))" : "—")
                            .font(.system(size: 30, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(metGoal ? DS.accent : DS.ink)
                            .animation(Motion.smooth, value: metGoal)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(DS.divider)
                                Capsule()
                                    .fill(metGoal ? DS.accent : DS.accent.opacity(0.45))
                                    .frame(width: geo.size.width * min(s.overallCPM / goal, 1))
                            }
                        }
                        .frame(height: 4)
                        .animation(Motion.smooth, value: s.overallCPM)
                        Text("目标 \(goals.cpmMax) 字/分")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DS.faint)
                    }
                    Rectangle().fill(CourseStyle.divider).frame(height: 1)
                    statRow("准确率", started ? accuracyText(s.accuracy) : "—")
                    statRow("用时", timeText(s.elapsed))
                }
            }
        }
        .padding(16)
        .frame(width: 250, alignment: .leading)
        .courseCard()
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DS.muted)
            Spacer()
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DS.ink)
        }
    }

    private func accuracyText(_ a: Double) -> String { "\(Int((a * 100).rounded()))%" }
    private func timeText(_ t: TimeInterval) -> String {
        String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
    }
}
