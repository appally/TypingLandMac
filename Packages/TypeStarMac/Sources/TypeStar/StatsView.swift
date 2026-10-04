import SwiftUI
import TypeStarCore

/// 成长：学习者的自我主页（产品只有「用户」一个角色，无家长面）。
/// 按三个问题组织成一条数据叙事——我是谁 / 练得怎样（弱在哪）/ 得到了什么：
///   英雄卡（身份 + 等级与进化双进度 + 关键数字）→ 练习足迹（近 14 天柱状图）→
///   能力速览（速度 / 准确率 / 测速 WPM 三格走势）→ 指法诊断（九指画像 + 混淆键 + 最弱手指）→
///   词书进度（只留在练的）→ 生词本 → 徽章。
/// 内容纪律（防「什么都想展示」回潮）：
///   · 一张卡只在有数据时出现——没练过只见英雄卡 + 邀请卡 + 徽章，不摆空壳占位；
///   · 星乐场战绩归星乐场 Tab 页头，词书目录归书房，本页不重复陈列；
///   · 速度只讲一个口径（近期走势 + 测速 WPM），历史均速不上英雄卡；
///   · CSV 导出是低频家长操作，归「设置 → 数据」。
/// 家长周报保留推入页——按周生成的家长文档，与孩子的日常主页分语境。
struct StatsView: View {
    @Environment(AppModel.self) private var appModel
    /// 推入统一导航栈（AppRoute 由 MainView 组装目的地）
    let onPush: (AppRoute) -> Void

    @State private var selectedBadge: Badge?

    var body: some View {
        ScrollView {
            if let profile = appModel.current {
                VStack(spacing: 16) {
                    // 页头行：页名 + 周报入口（唯一保留的推入页：按周生成的家长文档）
                    HStack(spacing: 10) {
                        ZenSectionLabel(text: "成长")
                        Spacer()
                        weeklyReportEntry
                    }
                    heroCard(profile)
                    if profile.sessionHistory.isEmpty {
                        // 还没练过：一张邀请卡讲清这页会长成什么样，不摆空壳占位
                        inviteCard(profile)
                    } else {
                        footprintCard(profile)
                        abilityCard(profile)
                        diagnosticsCard(profile)
                        vocabBooksCard(profile)
                        vocabMistakesCard(profile)
                    }
                    badgeCard(profile)
                }
                .padding(.horizontal, Chrome.contentGutter)
                .padding(.top, 22)
                .padding(.bottom, 40)
                .frame(maxWidth: Chrome.contentWidth)
                .frame(maxWidth: .infinity)
            }
        }
        .background(CourseStyle.canvas)
        #if DEBUG
        .diagScrollAnchor()
        #endif
        #if DEBUG
        // 诊断钩子：TYPESTAR_DIAG_PUSH=report 直达报告页（配合 TYPESTAR_DIAG 自截
        // 验证布局；无沙盒点击环境下的无头验证用）。release 不参与编译。
        .task {
            // 诊断钩子：TYPESTAR_DIAG_PUSH=weeklyReport 直达周报页。
            // report 值已无推入页（报告面并入本页），MainView 会把它落到成长 Tab
            if ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "weeklyReport" {
                onPush(.weeklyReport)
            }
        }
        #endif
    }

    /// 家长周报入口（v1.2 成果证明）：主按钮位——它是家长最常回来看的一页
    private var weeklyReportEntry: some View {
        Button {
            onPush(.weeklyReport)
        } label: {
            Label("家长周报", systemImage: "calendar.badge.checkmark")
                .font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(DuoButtonStyle(color: DS.ink))
        .frame(width: 120)
    }

    // MARK: 英雄卡：身份 + 双进度（升级 / 进化）+ 关键数字
    // 原「小星卡 + 概览卡」合并：两张卡各画一条进度条太冗余，收成一块身份区。

    private func heroCard(_ profile: PlayerProfile) -> some View {
        let lifetime = profile.stardust.lifetime
        let stage = MascotStage.stage(lifetime: lifetime)
        let level = LevelCurve.progress(forCorrect: profile.totalCorrect)
        // 展示层现算：断练两天后存档的 dailyStreak 已陈旧（updateDailyStreak
        // 要等下一次练习才修正），照显示会把早已断掉的 streak 连同庆祝脸一起挂着
        let streak = Self.effectiveStreak(profile)
        // 还没练过时显示 "—" 而不是 0 / 100%（accuracy 空数据语义上是 1，直接显示会误导）
        let practiced = profile.totalKeystrokes > 0 && profile.totalSeconds > 0
        // 三格只放「账本」数字；速度与准确率的近期走势归能力速览，避免同一页两个口径打架
        return VStack(spacing: 16) {
            HStack(spacing: 18) {
                ZStack {
                    EvolutionProgressRing(progress: stage.progress(lifetime: lifetime),
                                          size: 92, lineWidth: 5,
                                          track: DS.divider)
                    // 连续 ≥3 天练习 success 弯眼笑庆祝，其余 idle 眨眼陪伴；
                    // 戴进化配饰——成长页是进化叙事的主场，配饰与进度环互补
                    StageMascotView(pose: streak >= 3 ? .success : .idle, stage: stage)
                        .frame(width: 58, height: 58)
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(profile.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DS.ink)
                        // 等级是奖励语义：唯一的金色药丸
                        Text("LV \(level.level)")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Duo.yellowEdge)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(DS.goldSoft))
                    }
                    heroProgress(title: "升级",
                                 caption: level.needed > 0
                                     ? "再对 \(level.needed - level.current) 键升到 LV \(level.level + 1)"
                                     : "已达最高等级",
                                 value: level.needed > 0
                                     ? Double(level.current) / Double(level.needed) : 1,
                                 color: DS.gold)
                    heroProgress(title: "进化",
                                 caption: evoCaption(stage, lifetime),
                                 value: stage.progress(lifetime: lifetime),
                                 color: Cosmos.starGold)
                }
                Spacer(minLength: 0)
            }
            Rectangle().fill(CourseStyle.divider).frame(height: 1)
            HStack(spacing: 0) {
                ZenMetric(value: "\(profile.totalCorrect)", label: "累计正确")
                metricDivider
                ZenMetric(value: practiced ? "\(Int((profile.accuracy * 100).rounded()))%" : "—",
                          label: "总准确率")
                metricDivider
                ZenMetric(value: "\(streak)", label: "连续天数")
            }
        }
        .padding(18)
        .courseCard()
    }

    /// 展示层现算的连续天数：上次练习在昨天或今天 → 存档值有效；
    /// 再往前 → 已断续，显示 0（存档值保持原样，续练时照常按规则续上）
    static func effectiveStreak(_ profile: PlayerProfile) -> Int {
        guard profile.dailyStreak > 0 else { return 0 }
        guard let last = profile.lastPracticeDate else { return profile.dailyStreak }
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: last),
            to: Calendar.current.startOfDay(for: Date())).day ?? 0
        return days <= 1 ? profile.dailyStreak : 0
    }

    /// 双进度行：左标签 + 右进度说明，下接发丝进度条（同一版式复用两次）
    private func heroProgress(title: String, caption: String,
                              value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                ZenSectionLabel(text: title)
                Spacer()
                Text(caption)
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DS.muted)
                    .lineLimit(1)
            }
            DuoProgress(value: value, color: color, height: 4)
        }
    }

    private func evoCaption(_ stage: MascotStage, _ lifetime: Int) -> String {
        if stage == .guardian { return "累计 \(lifetime) 星尘 · 已是星球守护者" }
        guard let next = MascotStage(rawValue: stage.rawValue + 1) else {
            return "累计 \(lifetime) 星尘"
        }
        let need = MascotStage.thresholds[stage.rawValue + 1] - lifetime
        return "累计 \(lifetime) 星尘 · 再攒 \(need) 颗，进化为「\(next.displayName)」"
    }

    private var metricDivider: some View {
        Rectangle()
            .fill(CourseStyle.divider)
            .frame(width: 1, height: 30)
    }

    // MARK: 练习足迹：近 14 天每日练习柱状图（坚持度的最直观证据）

    private func footprintCard(_ profile: PlayerProfile) -> some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        // index 0 = 13 天前 … 13 = 今天
        let days: [Date] = (0..<14).compactMap { calendar.date(byAdding: .day, value: $0 - 13, to: today) }
        var minutes = [Double](repeating: 0, count: days.count)
        var keys = [Int](repeating: 0, count: days.count)
        for record in profile.sessionHistory {
            if let i = days.firstIndex(of: calendar.startOfDay(for: record.date)) {
                minutes[i] += record.duration / 60
                keys[i] += record.keystrokes
            }
        }
        let peak = max((minutes.max() ?? 0), 1)
        let totalMinutes = minutes.reduce(0, +)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                ZenSectionLabel(text: "练习足迹")
                Spacer()
                Text(profile.sessionHistory.isEmpty
                     ? "近 14 天"
                     : "近 14 天 · 共 \(Int(totalMinutes.rounded())) 分钟")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DS.muted)
            }
            if profile.sessionHistory.isEmpty {
                emptyHint("完成第一次练习后，这里会长出你的练习足迹", icon: "chart.bar")
            } else {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(days.indices, id: \.self) { i in
                        let isToday = days[i] == today
                        VStack(spacing: 5) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(DS.divider)
                                if minutes[i] > 0 {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(isToday ? DS.accent : DS.accent.opacity(0.42))
                                        .frame(height: max(7, 62 * minutes[i] / peak))
                                }
                            }
                            .frame(height: 62)
                            .frame(maxWidth: 22)
                            Text(isToday ? "今天"
                                 : "\(calendar.component(.day, from: days[i]))")
                                .font(.system(size: 9, weight: isToday ? .semibold : .medium))
                                .monospacedDigit()
                                .foregroundStyle(isToday ? DS.accent : DS.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .help("\(Self.dayFormatter.string(from: days[i])) · "
                              + (minutes[i] > 0
                                 ? "\(Int(minutes[i].rounded())) 分钟 · \(keys[i]) 键"
                                 : "没有练习"))
                    }
                }
            }
        }
        .padding(18)
        .courseCard()
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    // MARK: 能力速览：速度 / 准确率 / 测速 三格走势（近 10 局 vs 历史基线）
    // 原「基准测试」卡并入为第三格：WPM 本来就是速度的另一个口径，分两张卡只会
    // 让同一页出现两个互相打架的速度数；详细历史沉入悬停提示

    private func abilityCard(_ profile: PlayerProfile) -> some View {
        let practiced = profile.totalKeystrokes > 0 && profile.totalSeconds > 0
        let lifetimeCPM = practiced ? Double(profile.totalCorrect) / (profile.totalSeconds / 60) : nil
        let lifetimeAcc = practiced ? profile.accuracy : nil
        // 近 10 局（时间正序）；cpm/accuracy 为 0 的残局不入样本；
        // 星乐场短局冲刺不代表稳定水平，不入趋势样本（游戏表现归星乐场 Tab）
        let recent = Array(profile.sessionHistory.filter { $0.mode != .arcade }.prefix(10)).reversed()
        let cpmSamples = recent.map(\.cpm).filter { $0 > 0 }
        let accSamples = recent.map(\.accuracy).filter { $0 > 0 }
        let recentCPM = cpmSamples.isEmpty
            ? nil : cpmSamples.reduce(0, +) / Double(cpmSamples.count)
        let recentAcc = accSamples.isEmpty
            ? nil : accSamples.reduce(0, +) / Double(accSamples.count)
        let sessionCount = min(profile.sessionHistory.filter { $0.mode != .arcade }.count, 10)
        // 测速格：取最近一次测速所在的时长桶，最新成绩 + 与上次同口径的差值
        let benchmarks = profile.sessionHistory.filter { $0.mode == .benchmark }
        let latestBench = benchmarks.max { $0.date < $1.date }
        let benchMinutes = latestBench.map { max(1, Int(($0.duration / 60).rounded())) }
        let bucketWpms = benchmarks
            .filter { max(1, Int(($0.duration / 60).rounded())) == benchMinutes }
            .sorted { $0.date < $1.date }
            .map(\.wpm)
        let gradeTarget = profile.grade.flatMap { GradeBenchmark.wpmTarget(grade: $0) }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                ZenSectionLabel(text: "能力速览")
                Spacer()
                if sessionCount > 0 {
                    Text("近 \(sessionCount) 局 vs 历史")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(DS.muted)
                }
            }
            if recentCPM == nil && recentAcc == nil {
                emptyHint("完成几次练习后，这里会出现你的速度与准确率走势", icon: "chart.line.uptrend.xyaxis")
            } else {
                HStack(spacing: 12) {
                    abilityPanel(title: "速度",
                                 value: recentCPM.map { "\(Int($0.rounded()))" } ?? "—",
                                 unit: "字/分",
                                 diff: delta(recentCPM, lifetimeCPM),
                                 deadzone: 2,
                                 format: { "\(Int($0.rounded()))" },
                                 spark: cpmSamples)
                    abilityPanel(title: "准确率",
                                 value: recentAcc.map { "\(Int(($0 * 100).rounded()))%" } ?? "—",
                                 unit: accSamples.isEmpty ? "" : "近 \(accSamples.count) 局均值",
                                 diff: delta(recentAcc, lifetimeAcc).map { $0 * 100 },
                                 deadzone: 1,
                                 format: { "\(Int($0.rounded()))%" },
                                 spark: accSamples)
                    if let benchMinutes, let latest = bucketWpms.last {
                        abilityPanel(title: "测速",
                                     value: String(format: "%.1f", latest),
                                     unit: "WPM · \(benchMinutes) 分钟",
                                     diff: bucketWpms.count > 1
                                         ? latest - bucketWpms[bucketWpms.count - 2] : nil,
                                     deadzone: 1,
                                     format: { String(format: "%.1f", $0) },
                                     spark: bucketWpms)
                            .help(bucketWpms.count > 1
                                  ? "\(benchMinutes) 分钟测速共 \(bucketWpms.count) 次 · 最佳 \(String(format: "%.1f", bucketWpms.max() ?? latest)) WPM"
                                  : "第一次 \(benchMinutes) 分钟测速")
                    }
                }
                if let gradeTarget, let grade = profile.grade {
                    Text("测速目标：达到 \(gradeTarget) WPM（\(grade) 年级达标线，可在设置里修改）")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(DS.muted)
                }
            }
        }
        .padding(18)
        .courseCard()
    }

    /// 近期均值 − 历史基线（任一侧无数据则为 nil）
    private func delta(_ recent: Double?, _ baseline: Double?) -> Double? {
        guard let recent, let baseline, baseline > 0 else { return nil }
        return recent - baseline
    }

    private func abilityPanel(title: String, value: String, unit: String,
                              diff: Double?, deadzone: Double,
                              format: @escaping (Double) -> String,
                              spark: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.muted)
                Spacer()
                trendBadge(diff: diff, deadzone: deadzone, format: format)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DS.ink)
                Text(unit)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.muted)
            }
            MiniSparkline(values: spark)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(DS.canvas))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(DS.divider, lineWidth: 1))
    }

    /// 近期 vs 历史的差值徽章：两项指标都是越高越好，升 = 叶绿 / 降 = 陶土，
    /// 死区内视为持平（不给噪声让座）
    @ViewBuilder
    private func trendBadge(diff: Double?, deadzone: Double,
                            format: (Double) -> String) -> some View {
        if let diff {
            if abs(diff) < deadzone {
                Text("与历史持平")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.muted)
            } else {
                let up = diff > 0
                HStack(spacing: 2) {
                    Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 9, weight: .bold))
                    Text("\(up ? "+" : "-")\(format(abs(diff)))")
                        .monospacedDigit()
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(up ? DS.accent : DS.danger)
            }
        }
    }

    // MARK: 指法诊断：九指画像 + 混淆键 Top3 + 最弱手指
    // 原「学习报告」的诊断面并入：原「弱点聚焦」是它的摘要版，两份聚合收成一份

    /// 各手指均速（CPM）：由跨局双字计时按手指加权平均换算（60000 ÷ 平均毫秒）
    private func fingerSpeeds(_ profile: PlayerProfile) -> [Int: Double] {
        let layout = appModel.keyboardLayout
        var weightedMs: [Int: Double] = [:]
        var hits: [Int: Int] = [:]
        for (_, mastery) in MasteryModel.keyMastery(records: profile.sessionHistory) {
            guard let ms = mastery.avgMs,
                  let finger = layout.physicalKey(for: mastery.key)?.key.fingerKind,
                  finger != .none else { continue }
            weightedMs[finger.rawValue, default: 0] += ms * Double(mastery.hitCount)
            hits[finger.rawValue, default: 0] += mastery.hitCount
        }
        var speeds: [Int: Double] = [:]
        for (finger, sum) in weightedMs {
            guard let hit = hits[finger], hit > 0 else { continue }
            speeds[finger] = 60_000 / (sum / Double(hit))
        }
        return speeds
    }

    private func diagnosticsCard(_ profile: PlayerProfile) -> some View {
        // 聚合全部练习记录（九指画像与最弱手指同源）
        var fingerHits: [Int: Int] = [:]
        var fingerErrors: [Int: Int] = [:]
        var pairs: [String: Int] = [:]
        for record in profile.sessionHistory {
            for (f, n) in record.fingerHitCounts { fingerHits[f, default: 0] += n }
            for (f, n) in record.fingerErrorCounts { fingerErrors[f, default: 0] += n }
            for (p, n) in record.confusionPairs { pairs[p, default: 0] += n }
        }
        let speeds = fingerSpeeds(profile)
        let top = pairs.sorted { $0.value > $1.value }.prefix(3)
        let maxCount = top.first?.value ?? 1
        // 最弱手指：样本 ≥ 20 次里准确率最低的那个（样本太小不判定）
        var weakest: (finger: Finger, acc: Double)?
        for (raw, hits) in fingerHits {
            guard let finger = Finger(rawValue: raw), finger != .none else { continue }
            let total = hits + (fingerErrors[raw] ?? 0)
            guard total >= 20 else { continue }
            let acc = Double(hits) / Double(total)
            if weakest == nil || acc < weakest!.acc { weakest = (finger, acc) }
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                ZenSectionLabel(text: "指法诊断")
                Spacer()
                Text("该多练哪根手指")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.muted)
            }
            if fingerHits.isEmpty && fingerErrors.isEmpty {
                emptyHint("完成第一次练习后，这里会长出你的指法画像", icon: "hand.raised")
            } else {
                // 九指准确率 + 均速
                VStack(alignment: .leading, spacing: 8) {
                    Text("各手指准确率")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.muted)
                    HStack(spacing: 6) {
                        ForEach([Finger.leftPinky, .leftRing, .leftMiddle, .leftIndex, .thumb,
                                 .rightIndex, .rightMiddle, .rightRing, .rightPinky], id: \.self) { finger in
                            let hits = fingerHits[finger.rawValue] ?? 0
                            let errs = fingerErrors[finger.rawValue] ?? 0
                            let total = hits + errs
                            let acc: Double? = total > 0 ? Double(hits) / Double(total) : nil
                            let speed = speeds[finger.rawValue]
                            VStack(spacing: 4) {
                                Text(finger.shortName)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(DS.muted)
                                Text(acc.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                                    .font(.system(size: 13, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(accuracyColor(acc))
                                Text(speed.map { "\(Int($0.rounded())) 字/分" } ?? " ")
                                    .font(.system(size: 10))
                                    .monospacedDigit()
                                    .foregroundStyle(speedColor(cpm: speed))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(acc.map { accuracySoft($0) }
                                          ?? DS.divider)
                            )
                        }
                    }
                }
                .help("小字是该手指的平均速度，越大越快；颜色由目标速度换算")
                // 混淆键对 Top 3
                if !top.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("最容易打错的键 TOP 3")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DS.muted)
                        ForEach(Array(top), id: \.key) { pair, count in
                            HStack(spacing: 10) {
                                Text(pair.replacingOccurrences(of: "→", with: " → "))
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(DS.ink)
                                    .frame(width: 76, alignment: .leading)
                                GeometryReader { proxy in
                                    Capsule()
                                        .fill(DS.danger.opacity(0.55))
                                        .frame(width: proxy.size.width * CGFloat(count) / CGFloat(maxCount),
                                               height: 7, alignment: .leading)
                                }
                                .frame(height: 7)
                                Text("\(count) 次")
                                    .font(.system(size: 10, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(DS.muted)
                                    .frame(width: 36, alignment: .trailing)
                            }
                        }
                    }
                }
                if let weakest {
                    HStack(spacing: 7) {
                        Image(systemName: "hand.point.up.left")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.warning)
                        Text("\(weakest.finger.displayName)准确率 \(Int((weakest.acc * 100).rounded()))%，是最值得多练的手指")
                            .font(.system(size: 12))
                            .foregroundStyle(DS.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).fill(DS.warningSoft))
                }
            }
        }
        .padding(18)
        .courseCard()
    }

    private func accuracyColor(_ acc: Double?) -> Color {
        guard let acc else { return DS.faint }
        if acc >= 0.95 { return Duo.green }
        if acc >= 0.88 { return DS.warning }   // 警示语义归陶土，金只属于奖励
        return Duo.red
    }

    /// 软底与 accuracyColor 同阈值，但走 Soft 令牌——手写 color.opacity(0.07)
    /// 在星空深底上会发灰消失，Soft 令牌两种外观各有专档
    private func accuracySoft(_ acc: Double) -> Color {
        if acc >= 0.95 { return DS.accentSoft }
        if acc >= 0.88 { return DS.warningSoft }
        return DS.dangerSoft
    }

    /// 手指均速着色：与掌握度同一把尺（目标 60 CPM → 置信度 = 1000ms ÷ 均速毫秒）
    private func speedColor(cpm: Double?) -> Color {
        guard let cpm else { return DS.faint.opacity(0) }   // 无数据占位隐藏
        return MasteryLevel(confidence: cpm / MasteryModel.defaultTargetCPM).duoColor
    }

    // MARK: 词书进度：书房里正在练的词书推进（原「学习报告」数据面并入）

    private func vocabBooksCard(_ profile: PlayerProfile) -> some View {
        // 只讲「在练的书」：68 本没动过的书是书房的选书台，不是这个孩子的成长数据，
        // 全量陈列只会把真正在推进的进度埋掉（挑书回书房）
        let started = appModel.curriculum.vocabWorlds
            .filter { appModel.curriculum.bookProgress(of: $0, stars: profile.stageStars).done > 0 }
        return Group {
            if !started.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        ZenSectionLabel(text: "词书进度")
                        Spacer()
                        Text("\(started.count) 本在练")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DS.muted)
                    }
                    ForEach(started) { book in
                        let progress = appModel.curriculum.bookProgress(of: book, stars: profile.stageStars)
                        let palette = Duo.worldPalette(book.colorHex)
                        HStack(spacing: 14) {
                            Image(systemName: Duo.categoryIcon(book.category))
                                .foregroundStyle(palette.color)
                                .frame(width: 22)
                            Text(book.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(DS.ink)
                                .frame(width: 90, alignment: .leading)
                                .lineLimit(1)
                            DuoProgress(value: progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0,
                                        color: palette.color, height: 6)
                            Text("\(progress.done)/\(progress.total)")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(DS.muted)
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                }
                .padding(18)
                .courseCard()
            }
        }
    }

    // MARK: 生词本速览：打错的词与 FSRS 到期（只读；一键复习入口在书房页顶）

    /// 到期时间的相对文案（明天 / N 天后 / 已到期）。
    /// 先比绝对时刻再算日历日：明天上午到期的词 dateComponents 算出 0 天，
    /// 直接显示「已到期」会与到期判定的真实口径（due ≤ now）打架
    private static func dueLabel(_ due: Date) -> String {
        if due <= Date() { return "已到期" }
        let days = Calendar.current.dateComponents([.day],
                                                   from: Calendar.current.startOfDay(for: Date()),
                                                   to: due).day ?? 0
        return days <= 1 ? "明天" : "\(days)天后"
    }

    private func vocabMistakesCard(_ profile: PlayerProfile) -> some View {
        let mistakes = VocabNotebook.mistakes(profile: profile)
        let reviewPlan = VocabNotebook.reviewPlan(profile: profile,
                                                  curriculum: appModel.curriculum)
        return Group {
            if !mistakes.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        ZenSectionLabel(text: "生词本")
                        Spacer()
                        // 一键复习直达：看到错词就能立刻复习，不必记住"去书房"这条链路。
                        // 按钮数字与实局一致：一局只装 15 词，到期+生词更多时如实标注
                        if let plan = reviewPlan {
                            let count = VocabNotebook.reviewCount(profile: profile)
                            Button {
                                onPush(.vocabReview(plan))
                            } label: {
                                Label(count > 15 ? "去复习 15 词(共 \(count))" : "去复习 \(count) 词",
                                      systemImage: "arrow.uturn.forward.circle.fill")
                                    .labelStyle(.titleAndIcon)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DS.onFill)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(DS.ink))
                            }
                            .buttonStyle(.plain)
                            .cursor(.pointingHand)
                            .help(count > 15 ? "该复习的词排前面，最久没碰的先来；每轮 15 词" : "该复习的词排前面，最久没碰的先来")
                        } else {
                            Text("\(mistakes.count) 个词在记")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(DS.muted)
                        }
                    }
                    let maxScore = mistakes.first?.score ?? 1
                    ForEach(mistakes.prefix(3)) { item in
                        HStack(spacing: 10) {
                            Text(item.word)
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .foregroundStyle(Duo.red)
                                .frame(width: 120, alignment: .leading)
                                .lineLimit(1)
                            Text(appModel.curriculum.meta(for: item.word)?.translation ?? "")
                                .font(.system(size: 11))
                                .foregroundStyle(DS.muted)
                                .lineLimit(1)
                                .frame(maxWidth: 170, alignment: .leading)
                            GeometryReader { proxy in
                                Capsule()
                                    .fill(Duo.red.opacity(0.6))
                                    .frame(width: proxy.size.width * CGFloat(item.score / maxScore),
                                           height: 8, alignment: .leading)
                            }
                            .frame(height: 8)
                            // FSRS 记忆调度：下次复习时间（老生词复习一次即入轨）
                            if let due = profile.vocabFSRS[item.word]?.due {
                                Text(Self.dueLabel(due))
                                    .font(.system(size: 10, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(Duo.blue)
                                    .frame(width: 58, alignment: .trailing)
                                    .help("复习时间按你每次的记忆表现来安排")
                            }
                        }
                    }
                }
                .padding(18)
                .courseCard()
            } else {
                // 生词本空态：不是整卡消失（省略式），而是一句邀请——
                // 生词来自打错的词，先去练一局才有"在记的词"
                VStack(alignment: .leading, spacing: 12) {
                    ZenSectionLabel(text: "生词本")
                    HStack(spacing: 10) {
                        Image(systemName: "tray")
                            .font(.system(size: 15))
                            .foregroundStyle(DS.faint)
                        Text("打错的词会自动收进这里，攒出复习节奏——先去练一局吧。")
                            .font(.system(size: DS.FontSize.footnote))
                            .foregroundStyle(DS.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.inner)
                            .fill(DS.canvas)
                            .overlay(
                                RoundedRectangle(cornerRadius: DS.Radius.inner)
                                    .strokeBorder(DS.line, lineWidth: 1))
                    )
                }
                .padding(18)
                .courseCard()
            }
        }
    }

    // MARK: 徽章：成就图鉴（锁定为单色剪影，点击看解锁条件）
    // 星乐场战绩不另设卡：局数/技能点/纪录是星乐场 Tab 页头的固定陈列，本页只留徽章回声

    private func badgeCard(_ profile: PlayerProfile) -> some View {
        let owned = Set(profile.badges)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                ZenSectionLabel(text: "徽章")
                Spacer()
                Text("\(owned.count) / \(BadgeEngine.catalog.count)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DS.muted)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(BadgeEngine.catalog) { badge in
                    let has = owned.contains(badge.id)
                    Button {
                        selectedBadge = badge
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: badge.icon)
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(has ? Duo.yellowEdge : DS.faint)
                                .frame(width: 40, height: 40)
                                .background(RoundedRectangle(cornerRadius: DS.Radius.inner)
                                    .fill(has ? DS.goldSoft.opacity(0.6) : DS.divider))
                            Text(badge.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(has ? DS.ink : DS.muted)
                        }
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .cursor(.pointingHand)
                    .help("「\(badge.name)」\(badge.detail)")
                }
            }
        }
        .padding(18)
        .courseCard()
        .popover(item: $selectedBadge) { badge in
            badgeDetailPopover(badge, profile: profile)
        }
    }

    private func badgeDetailPopover(_ badge: Badge, profile: PlayerProfile) -> some View {
        let has = Set(profile.badges).contains(badge.id)
        return VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(has ? DS.goldSoft : DS.divider)
                    .frame(width: 56, height: 56)
                Image(systemName: badge.icon)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(has ? Duo.yellowEdge : DS.faint)
            }
            VStack(spacing: 4) {
                Text(badge.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(DS.ink)
                Text(badge.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(DS.muted)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 5) {
                Image(systemName: has ? "checkmark.seal.fill" : "lock.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text(has ? "已解锁" : "尚未解锁")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(has ? DS.accent : DS.muted)
        }
        .padding(18)
        .frame(width: 210)
    }

    // MARK: 新手邀请卡：还没练过时的唯一内容卡——讲清这页会长成什么样，不摆空壳占位
    // 足迹/走势/诊断/词书/生词各卡都在有数据后才出现（渐进披露），
    // 否则新用户面对的是六张「空提示卡」叠成的占位墙

    private func inviteCard(_ profile: PlayerProfile) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(DS.accent)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text("这是 \(profile.name) 的成长主页")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DS.ink)
                Text("完成第一次练习后，这里会长出练习足迹、能力走势和指法画像——到「练习」页开始第一次打字吧。")
                    .font(.system(size: 12))
                    .foregroundStyle(DS.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .courseCard()
    }

    // MARK: 空态提示（居中一行：图标 + 引导文案）

    private func emptyHint(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 15))
                .foregroundStyle(DS.faint)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(DS.muted)
            Spacer()
        }
        .padding(.vertical, 20)
    }
}

/// 迷你走势线：末点叶绿圆点 + 灰线；一个点只画点，两个起连线
private struct MiniSparkline: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let points = Self.points(values: values, in: geo.size)
            ZStack {
                if points.count >= 2 {
                    Path { path in
                        path.move(to: points[0])
                        points.dropFirst().forEach { path.addLine(to: $0) }
                    }
                    .stroke(DS.muted.opacity(0.45),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                if let last = points.last {
                    Circle().fill(DS.accent)
                        .frame(width: 5, height: 5)
                        .position(last)
                }
            }
        }
        .frame(height: 26)
    }

    /// 归一化布点：上下各留 3pt 给圆点；值全相等时画水平中线（不做除零）
    private static func points(values: [Double], in size: CGSize) -> [CGPoint] {
        guard !values.isEmpty else { return [] }
        let lo = values.min() ?? 0
        let hi = values.max() ?? 0
        let usable = size.height - 6
        return values.enumerated().map { index, value in
            let x = values.count == 1
                ? size.width / 2
                : size.width * CGFloat(index) / CGFloat(values.count - 1)
            let y: CGFloat = hi - lo < 1e-9
                ? size.height / 2
                : 3 + usable * CGFloat(1 - (value - lo) / (hi - lo))
            return CGPoint(x: x, y: y)
        }
    }
}

#if DEBUG
extension View {
    /// 无头截图钩子（仅诊断流程，release 不参与编译）：TYPESTAR_DIAG_SCROLL=bottom
    /// 让 ScrollView 初始布局即停在内容底部——成长/报告页高超出屏幕，补拍底部卡片用。
    /// 纯程序内布局行为，不注入任何鼠标/滚轮等系统输入事件。
    @ViewBuilder
    func diagScrollAnchor() -> some View {
        if ProcessInfo.processInfo.environment[AppDiagnostics.diagScroll] == "bottom" {
            self.defaultScrollAnchor(.bottom)
        } else {
            self
        }
    }
}
#endif
