import SwiftUI
import TypeStarCore

// MARK: - 家长周报（v1.2 成果证明系统 N1）
// 「家长要看见效果」是转化的证据页：本周 vs 上周的真实变化 + 年级达标线锚点。
// 数据全部来自 sessionHistory 既有记录——本地照出来的周报，不是云端发来的。
// 版式走 Zen 纸面语言（与成长页同族），归因叙事由 WeeklyReport 模板生成
//（v1.3 AI 之章的 L0 基线：无模型时叙事即完整）。

struct WeeklyReportView: View {
    @Environment(AppModel.self) private var appModel

    private var profile: PlayerProfile? { appModel.current }

    /// 两周汇总（本周必有；上周可能为 nil）
    private var weeks: (thisWeek: WeeklySummary, lastWeek: WeeklySummary?) {
        WeeklyReport.summarize(history: profile?.sessionHistory ?? [])
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let profile {
                    narrativeCard(profile)
                    metricsRow
                    comparisonRow
                    fingerAdviceCard(profile)
                    benchmarkCard(profile)
                    privacyNote
                } else {
                    Text("选择一位玩家后可查看周报")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Duo.dim)
                        .padding(40)
                }
            }
            .padding(28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(CourseStyle.canvas)
    }

    // MARK: 归因叙事卡：周报的脸面——一句话说清「这周练得怎么样」

    private func narrativeCard(_ profile: PlayerProfile) -> some View {
        let w = weeks
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                ZenSectionLabel(text: "\(profile.name) 的本周")
                Spacer()
                Text("\(w.thisWeek.activeDays) 天 · \(w.thisWeek.sessions) 局 · \(w.thisWeek.minutes) 分钟")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Duo.dim)
            }
            Text(WeeklyReport.headline(this: w.thisWeek, last: w.lastWeek))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DS.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseCard(strong: true)
    }

    // MARK: 大数三格（速度用 WPM 主口径——家长看懂的那个数）

    private var metricsRow: some View {
        let w = weeks.thisWeek
        // 零练习周显示 "—"：0.0 WPM / 0% 是"没练"，不是"成绩"，别让数字说谎
        let hasData = w.sessions > 0
        return HStack(spacing: 0) {
            ZenMetric(value: hasData ? String(format: "%.1f", w.avgCPM / 5) : "—", label: "平均速度 WPM")
            dividerLine
            ZenMetric(value: hasData ? "\(Int((w.avgAccuracy * 100).rounded()))%" : "—", label: "准确率")
            dividerLine
            ZenMetric(value: w.correctKeys.formatted(), label: "本周击键")
        }
        .padding(.vertical, 14)
        .courseCard()
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(DS.divider)
            .frame(width: 1, height: 36)
    }

    // MARK: 对比行：与上周的真实变化（升绿/降陶土/持平墨灰）

    private var comparisonRow: some View {
        // 本周零练习时不做对比：0 WPM 对上周会产生「回落 N WPM」的失真箭头
        guard weeks.thisWeek.sessions > 0 else {
            return AnyView(Text("本周还没有练习记录——练一局，下周这里就会出现变化")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Duo.dim)
                .padding(.vertical, 2))
        }
        guard let last = weeks.lastWeek, last.sessions > 0 else {
            return AnyView(Text("下周这里会出现与本周的对比")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Duo.dim)
                .padding(.vertical, 2))
        }
        let this = weeks.thisWeek
        return AnyView(HStack(spacing: 16) {
            compareItem(label: "平均速度", now: this.avgCPM / 5, was: last.avgCPM / 5,
                        unit: "WPM", flatThreshold: 0.4, goodWhenUp: true)
            compareItem(label: "准确率", now: this.avgAccuracy, was: last.avgAccuracy,
                        unit: "", percent: true, goodWhenUp: true)
            Spacer()
        }
        .padding(16)
        .courseCard())
    }

    private func compareItem(label: String, now: Double, was: Double, unit: String,
                             percent: Bool = false, flatThreshold: Double = 2,
                             goodWhenUp: Bool) -> some View {
        let delta = now - was
        let flat = abs(delta) < (percent ? 0.01 : flatThreshold)
        let arrow = flat ? "" : (delta > 0 ? "↑" : "↓")
        let color = flat ? Duo.dim : (delta > 0 ? Duo.green : DS.warning)
        let magnitude: String
        if percent {
            magnitude = flat ? "持平" : "\(Int((abs(delta) * 100).rounded())) 个百分点\(arrow)"
        } else {
            magnitude = flat ? "持平" : "\(Int(abs(delta).rounded())) \(unit)\(arrow)"
        }
        return VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Duo.dim)
            Text(magnitude)
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    // MARK: 指法提示：诊断引擎的人话转译（把九指画像/混淆键讲成家长能懂的一句话）

    private func fingerAdviceCard(_ profile: PlayerProfile) -> some View {
        Group {
            if let advice = WeeklyReport.fingerAdvice(history: profile.sessionHistory) {
                VStack(alignment: .leading, spacing: 8) {
                    ZenSectionLabel(text: "指法提示")
                    Text(advice)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(DS.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .courseCard()
            }
        }
    }

    // MARK: 年级达标线：看得见的进步锚点（不做压力测验）

    private func benchmarkCard(_ profile: PlayerProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ZenSectionLabel(text: "年级达标线")
                Spacer()
                gradePicker(profile)
            }
            if let grade = profile.grade {
                // 零练习周不给"还差 25.0 WPM"的压力叙事：这周没练是事实，
                // 达标线等有练习了再亮出来
                if weeks.thisWeek.sessions == 0 {
                    Text("本周还没练——上次的成绩与达标线的对照，练一局就能看到。")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Duo.dim)
                } else if let assess = GradeBenchmark.assess(wpm: weeks.thisWeek.avgCPM / 5,
                                                             grade: grade) {
                    // 进度条以本周平均 WPM 对目标（超目标封顶 1.4 倍显示「超出」）
                    let ratio = min(weeks.thisWeek.avgCPM / 5 / Double(assess.target), 1.4)
                    VStack(alignment: .leading, spacing: 6) {
                        DuoProgress(value: ratio,
                                    color: assess.met ? Duo.green : DS.gold, height: 10)
                        HStack {
                            Text(assess.met
                                 ? "已达到 \(grade) 年级线（\(assess.target) WPM）✓"
                                 : "距 \(grade) 年级线（\(assess.target) WPM）还差 \(String(format: "%.1f", Double(assess.target) - weeks.thisWeek.avgCPM / 5)) WPM")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(assess.met ? Duo.green : DS.ink)
                            Spacer()
                            Text("本周平均 \(String(format: "%.1f", weeks.thisWeek.avgCPM / 5)) WPM")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(Duo.dim)
                        }
                    }
                } else {
                    Text("\(grade) 年级暂不设速度线——先爱上打字，再谈速度")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Duo.dim)
                }
            } else {
                Text("选择孩子的年级后，这里会对照常见教学参考线（如 4 年级约 25 WPM）标出位置。")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Duo.dim)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseCard()
    }

    /// 年级选择：家长用的锚点设置（1-12；不设也可以，周报其余部分照常）
    private func gradePicker(_ profile: PlayerProfile) -> some View {
        Menu {
            Button("不显示达标线") { appModel.setGrade(nil) }
            ForEach(1...12, id: \.self) { grade in
                Button("\(grade) 年级") { appModel.setGrade(grade) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: 11, weight: .bold))
                Text(profile.grade.map { "\($0) 年级" } ?? "选择年级")
                    .font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Duo.blue)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("达标线口径：3 年级约 20 WPM、4-6 年级约 25、初高中 30-40（教学参考值）")
    }

    private var privacyNote: some View {
        Text("周报由本机练习记录生成，不出设备、不上传。")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(DS.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
