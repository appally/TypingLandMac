import SwiftUI
import TypeStarCore

// MARK: - 结算弹层
// 全 App 唯一合法的整屏深空（仪式时刻）：小星压阵 → 星级逐颗弹出 → 核心三项
// → 诗笺收口 → 星尘/纪录 → 行动按钮。
//
// 深空纪律（v2.1 走查修正）：结算层是恒定的「另一个空间」，底与文字一律用
// Cosmos 固定令牌、不随外观翻转——纸面表的墨色/深绿是为浅底校准的，压在
// 暖炭黑上会发闷（对比 ≈3:1）。亮度预算只给三处：星级亮金、诗笺纸面、
// 主按钮行动绿；核心三项不再垫白瓦片（三块纯白是全屏最亮物，会压过星星
// 这个情感主角），数字直接排进深空（Zen 语法：层次靠留白不靠投影）。
// 入场一次性编排：压阵小星 → 标题 → 星级逐颗 → 数字 count-up → 诗笺
// → 星尘 → 按钮上浮；「减弱动态效果」下全部退化为快速淡入。

struct ResultSheet: View {
    let result: SessionResult?
    let outcome: SessionOutcome?
    let stageMode: Bool
    /// 关卡目标（nil = 星级提示不带目标数值，如基准测试/导入文本）
    var goals: StageGoals? = nil
    /// 「下一关/下一课」直达按钮文案（nil = 无下一站，不显示）
    var nextLabel: String? = nil
    /// 成诗时刻：整篇连打通关后的全诗诗笺（诗词馆专属，nil = 不显示）
    var poemTitle: String? = nil
    var poemLines: [String]? = nil
    /// 场景招牌统计（星雀局的穿门数等，nil = 不显示）：
    /// 玩法独有的成绩在结算层挂一行，身份感不随场景消失
    var gameBadge: (icon: String, text: String)? = nil
    var onNext: (() -> Void)? = nil
    /// 0 星降级出口（nil = 不显示）：卡关时除了"再来一局"还有"回上一关复习"——
    /// 前置关已解锁可重刷，把新键的先修内容再练一遍比原地硬试更有效
    var onReview: (() -> Void)? = nil
    /// 错键特训入口文案（如 "t·h"；nil = 本局无误击不显示）：
    /// 结算页的诊断不停在只读——哪里错，下一键直达特训局
    var drillLabel: String? = nil
    var onDrill: (() -> Void)? = nil
    /// 成绩分享卡（nil = 不显示入口；调用方负责儿童档案的家长门）
    var onShare: (() -> Void)? = nil
    let onRetry: () -> Void
    let onExit: () -> Void

    /// 已弹出的星星数（逐颗弹出动画）
    @State private var starsShown = 0
    /// 星尘入账行的飞入动画触发器（入场编排到奖励段才播）
    @State private var stardustFly = 0
    /// 入场编排总开关（onAppear 置位，各段带延迟跟进）
    @State private var appeared = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 压阵小星：满星用 success（弯眼笑），低星用 idle（眨眼陪伴，不惩罚）；
    /// 进化局套 EvolutionMomentView 仪式（仪式 2 秒后 onComplete 落回，双金环消隐）
    @ViewBuilder
    private var mascot: some View {
        let base = DotsMascotView(pose: (result?.stars ?? 0) >= 3 ? .success : .idle)
            .frame(width: 88, height: 88)
        if outcome?.evolvedFrom != nil, stageMode {
            EvolutionMomentView(onComplete: {}) { base }
        } else {
            base
        }
    }

    /// 标题按星级分档：孩子打了低星不该看到千篇一律的"练习完成！"，
    /// 也不知道差在哪 —— 副标题直接告诉他下一颗星的条件。
    /// 本局触发小星进化时（v1.2）：进化是比星级更重的情感事件，标题让位给进化。
    /// 标题色只用深空暖白（进化局用庆祝金）：庆祝的彩色由星星与吉祥物承担，
    /// 绿色只属于行动按钮（深空上的色彩语义分工）
    private var headline: (text: String, color: Color, hint: String?) {
        if let from = outcome?.evolvedFrom, stageMode {
            let to = MascotStage(rawValue: from.rawValue + 1)?.displayName ?? "新形态"
            return ("小星进化了！", Cosmos.gold, "\(from.displayName) → \(to) · 新的伙伴形态")
        }
        switch result?.stars ?? 0 {
        case 5:
            return ("白金星！", Cosmos.gold, nil)
        case 4:
            return ("惊人速度！", Cosmos.starlight,
                    goals.map { "近乎零错且速度到 \($0.resolvedCpm4) 字/分 = 白金星" })
        case 3:
            return ("满星！", Cosmos.starlight,
                    goals.map { "速度到 \($0.resolvedCpm3) 字/分 再拿一星" })
        case 2:
            return ("做得好！", Cosmos.starlight, goals.map { "速度到 \($0.cpmMax) 字/分 就是满星" })
        case 1:
            return ("过关！", Cosmos.starlight, goals.map { "速度到 \($0.cpm2) 字/分 再拿一星" })
        default:
            guard let r = result else { return ("继续加油！", Cosmos.starlight, nil) }
            if let g = goals {
                if r.accuracy < g.accuracy {
                    return ("就差一点！", Cosmos.starlight,
                            "准确率达到 \(Int((g.accuracy * 100).rounded()))% 就能拿到星星")
                }
                return ("就差一点！", Cosmos.starlight, "速度到 \(g.cpm1) 字/分 就能拿到星星")
            }
            return ("继续加油！", Cosmos.starlight, nil)
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            // 庆祝段：小星 + 标题 + 下一颗星的条件
            VStack(spacing: 10) {
                mascot
                Text(headline.text)
                    .font(.system(size: 31, weight: .semibold))
                    .foregroundStyle(headline.color)
                if let hint = headline.hint {
                    Text(hint)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Cosmos.moonlight)
                }
            }
            .ceremonyEntrance(appeared, delay: 0.05)

            // 星级逐颗弹出（0 星不渲染这行：一排空星星 + 留白只会放大挫败感）
            if (result?.stars ?? 0) > 0 {
                HStack(spacing: 10) {
                    ForEach(0..<5, id: \.self) { i in
                        // 第五颗是白金星：高速度且近乎零错的精通认证，银白配色
                        CeremonyStarView(platinum: i == 4)
                            .frame(width: 40, height: 40)
                            .scaleEffect(i < starsShown ? 1 : 0.1)
                            .opacity(i < starsShown ? 1 : 0)
                            .animation(reduceMotion ? nil : Motion.celebrate, value: starsShown)
                    }
                }
                .overlay {
                    // 白金星落定的瞬间一次星光迸发（事件触发不常驻）
                    StarBurstView(trigger: (result?.stars ?? 0) >= 5 && starsShown >= 5 ? 1 : 0,
                                  radius: 80)
                        .frame(width: 300, height: 160)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(result?.stars ?? 0) 颗星，满分 5 颗")
                .task {
                    let total = result?.stars ?? 0
                    guard total > 0 else { return }
                    if reduceMotion {
                        // 减弱动态：整排直接落定，只以最高一声「叮」确认
                        starsShown = total
                        SoundEngine.shared.play(.starPing(index: total - 1))
                        return
                    }
                    for i in 1...total {
                        try? await Task.sleep(for: .milliseconds(220))
                        starsShown = min(i, total)
                        // 每颗星配一声递升「叮」（C6→E6→G6），与弹跳动画同帧
                        SoundEngine.shared.play(.starPing(index: i - 1))
                    }
                }
            }

            // 核心三项：速度、准确率、用时（逐键明细在成长页与历史导出里看）。
            // 无瓦片直排深空，速度/准确率 count-up——成果是"长出来"的，不是砸出来的；
            // 用时不跳数（滚动的计时读数会被误读成"还在计时"）
            if let r = result {
                HStack(spacing: 0) {
                    CosmosMetric(value: CountUpNumber(target: Int(r.cpm.rounded()), delay: 0.5),
                                 label: "速度 字/分",
                                 a11y: "速度每分钟 \(Int(r.cpm.rounded())) 字")
                    metricDivider
                    CosmosMetric(value: CountUpNumber(target: Int((r.accuracy * 100).rounded()),
                                                      suffix: "%", delay: 0.5),
                                 label: "准确率",
                                 a11y: "准确率 \(Int((r.accuracy * 100).rounded()))%")
                    metricDivider
                    CosmosMetric(value: Text(String(format: "%d:%02d",
                                                    Int(r.duration) / 60, Int(r.duration) % 60))
                                        .monospacedDigit(),
                                 label: "用时",
                                 a11y: String(format: "用时 %d 分 %d 秒",
                                              Int(r.duration) / 60, Int(r.duration) % 60))
                }
                .padding(.horizontal, 8)
                .ceremonyEntrance(appeared, delay: 0.45)
            }

            // 场景招牌统计：紧贴核心三项，moonlight 弱化不抢星级与诗笺的戏
            if let gameBadge {
                HStack(spacing: 6) {
                    Image(systemName: gameBadge.icon)
                        .font(.system(size: 11, weight: .bold))
                    Text(gameBadge.text)
                        .font(.system(size: DS.FontSize.body, weight: .semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(Cosmos.moonlight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(gameBadge.text)
                .ceremonyEntrance(appeared, delay: 0.55)
            }

            // 结算诗笺（v1.2 美之章）：一句诗收口本局——「结算即诗笺」。
            // 诗词通关局已有成诗时刻大诗笺，通用小笺让位（一局一笺不叠纸）
            if stageMode, let r = result, poemTitle == nil {
                let card = VerseComposer.compose(stars: r.stars, cpm: r.cpm,
                                                 accuracy: r.accuracy)
                ResultVerseCard(verse: card.verse, colophon: card.colophon,
                                rhythm: VerseComposer.rhythmPhrase(consistency: r.consistency))
                    .ceremonyEntrance(appeared, delay: 0.65)
            }

            // 成诗时刻：整首诗打完，先给一张诗笺——全诗排版 + 已背朱印，
            // 这是诗词用户的「多邻国正确音效」级情感时刻（书房重设计 P2）
            if (result?.stars ?? 0) > 0, let poemTitle, let poemLines, !poemLines.isEmpty {
                PoemMomentCard(title: poemTitle, lines: poemLines)
                    .ceremonyEntrance(appeared, delay: 0.65)
            }

            // 奖励段：星尘入账（Core 账本纯挣取）+ 纪录刷新 / 升级 / 新徽章。
            // 星尘 chip 化——「入账」要像拿到一枚实体金币，裸金字在深空上飘
            if let earned = outcome?.stardustEarned, earned > 0, stageMode {
                ZStack {
                    StardustFlyView(trigger: stardustFly)
                        .frame(width: 260, height: 80)
                    HStack(spacing: 5) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Cosmos.goldInk)
                        Text("+\(earned) 星尘")
                            .font(.system(size: 14, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Cosmos.goldInk)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background {
                        // 金币的下沉唇边（与 StardustChip 同一构造）
                        Capsule().fill(Cosmos.gold.darkened(0.18)).offset(y: 2)
                        Capsule().fill(Cosmos.gold)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("获得星尘 \(earned)")
                }
                .ceremonyEntrance(appeared, delay: 0.85)
                .task {
                    // 与奖励段入场同步：星星落定、诗笺展完，星点才开始飞
                    try? await Task.sleep(for: .seconds(reduceMotion ? 0.2 : 0.85))
                    stardustFly = 1
                }
            }

            if let o = outcome, stageMode {
                VStack(spacing: 10) {
                    if o.improved && o.previousBest > 0 {
                        HStack(spacing: 7) {
                            Image(systemName: "arrow.up.circle.fill")
                                .foregroundStyle(Cosmos.gold)
                            Text("刷新纪录！此前最佳 ★\(o.previousBest)")
                                .foregroundStyle(Cosmos.starlight)
                        }
                        .font(.system(size: 13, weight: .bold))
                    }
                    if o.newLevel > o.oldLevel {
                        HStack(spacing: 7) {
                            Image(systemName: "level.fill")
                                .foregroundStyle(Cosmos.gold)
                            Text("升级！Lv.\(o.oldLevel) → Lv.\(o.newLevel)")
                                .foregroundStyle(Cosmos.starlight)
                        }
                        .font(.system(size: 13, weight: .semibold))
                    }
                    ForEach(o.newBadges) { badge in
                        HStack(spacing: 8) {
                            Image(systemName: badge.icon)
                                .foregroundStyle(Cosmos.gold)
                            Text(badge.name)
                                .foregroundStyle(Cosmos.starlight)
                                .font(.system(size: 13, weight: .semibold))
                            Text(badge.detail)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Cosmos.moonlight)
                        }
                    }
                }
                .ceremonyEntrance(appeared, delay: 0.95)
            }

            // 错键特训入口：本局诊断的一键行动。深空上的安静链接（moonlight
            // + 指向光标），不与行动按钮抢层级——看见了能懂、想练一点就走
            if let drillLabel, let onDrill {
                Button(action: onDrill) {
                    HStack(spacing: 6) {
                        Image(systemName: "target")
                            .font(.system(size: 11, weight: .bold))
                        Text("本局 \(drillLabel) 易错 · 去特训")
                            .font(.system(size: DS.FontSize.body, weight: .semibold))
                    }
                    .foregroundStyle(Cosmos.moonlight)
                }
                .buttonStyle(.plain)
                .cursor(.pointingHand)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("本局 \(drillLabel) 易错，去特训")
                .ceremonyEntrance(appeared, delay: 1.0)
            }

            actions
        }
        .padding(28)
        .frame(width: 480)
        // 结算模态是「另一个空间」：Cosmos 星空整屏铺底
        .background {
            CosmosBackground(seed: 42)
        }
        .onAppear { appeared = true }
        // 成就音接在星星落定之后（星星动画总时长 + 0.2s 缓冲），且一次结算只播
        // 最重大的一个——进化 > 升级 > 徽章（与结算页视觉行序一致，避免音效堆砌）；
        // 破纪录只靠视觉行表达，不再加声。挂顶层而非星星行：0 星也可能升级/得徽章
        .task {
            let stars = result?.stars ?? 0
            try? await Task.sleep(for: .milliseconds(220 * stars + 200))
            guard let o = outcome, stageMode else { return }
            if o.evolvedFrom != nil {
                SoundEngine.shared.play(.levelUp)
            } else if o.newLevel > o.oldLevel {
                SoundEngine.shared.play(.levelUp)
            } else if !o.newBadges.isEmpty {
                SoundEngine.shared.play(.badgeUnlocked)
            }
        }
    }

    /// 数字格之间的发丝分隔（深空上 = 微光竖线，代替瓦片的硬边界）
    private var metricDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.10))
            .frame(width: 1, height: 34)
    }

    /// 行动按钮：拿到星最顺的下一步是继续往前打（下一站直达为主按钮）；
    /// 没拿到星则把「再来一局」提为主按钮——此刻最该做的就是再试一次
    private var actions: some View {
        Group {
            if stageMode, (result?.stars ?? 0) > 0 {
                VStack(spacing: 12) {
                    if let onNext, let nextLabel {
                        Button(action: onNext) {
                            HStack(spacing: 8) {
                                Text(nextLabel)
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 12, weight: .bold))
                            }
                        }
                        .buttonStyle(CosmosPrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                        HStack(spacing: 12) {
                            if let onShare {
                                Button("分享成绩卡", action: onShare)
                                    .buttonStyle(CosmosSecondaryButtonStyle())
                            }
                            Button("再来一局", action: onRetry)
                                .buttonStyle(CosmosSecondaryButtonStyle())
                            Button("返回关卡", action: onExit)
                                .buttonStyle(CosmosSecondaryButtonStyle())
                        }
                    } else {
                        Button("完成", action: onExit)
                            .buttonStyle(CosmosPrimaryButtonStyle())
                            .keyboardShortcut(.defaultAction)
                        HStack(spacing: 12) {
                            if let onShare {
                                Button("分享成绩卡", action: onShare)
                                    .buttonStyle(CosmosSecondaryButtonStyle())
                            }
                            Button("再来一局", action: onRetry)
                                .buttonStyle(CosmosSecondaryButtonStyle())
                        }
                    }
                }
            } else if stageMode {
                VStack(spacing: 12) {
                    Button("再来一局", action: onRetry)
                        .buttonStyle(CosmosPrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                    HStack(spacing: 12) {
                        if let onReview {
                            Button("回上一关复习", action: onReview)
                                .buttonStyle(CosmosSecondaryButtonStyle())
                        }
                        Button("返回关卡", action: onExit)
                            .buttonStyle(CosmosSecondaryButtonStyle())
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Button("再来一局", action: onRetry)
                        .buttonStyle(CosmosPrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                    Button("返回", action: onExit)
                        .buttonStyle(CosmosSecondaryButtonStyle())
                }
            }
        }
        .ceremonyEntrance(appeared, delay: 1.0)
    }
}

// MARK: - 深空数字格：大数字 + 小标签直排星空（Zen 数值格的深空版）
// 无卡无底——深空结算层的亮度预算属于星星与纸笺，数字靠字号与暖白立住

struct CosmosMetric<Value: View>: View {
    let value: Value
    let label: String
    /// VoiceOver 读法（"速度 字/分"是排版文案，读出来要是一句话）
    let a11y: String

    var body: some View {
        VStack(spacing: 7) {
            value
                .font(.system(size: 27, weight: .semibold))
                .foregroundStyle(Cosmos.starlight)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Cosmos.moonlight)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11y)
    }
}

/// 数字 count-up：0.9s easeOut 滚到终值，播完移除时间线（空闲零渲染成本，
/// 与 StarBurst 同一纪律）；「减弱动态效果」下直接显示终值
struct CountUpNumber: View {
    let target: Int
    var suffix: String = ""
    /// 与入场编排对齐的起跑延迟
    var delay: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate: Date?
    @State private var playing = false

    private static let duration = 0.9

    var body: some View {
        Group {
            if playing, let startDate {
                TimelineView(.animation) { timeline in
                    let t = min(max(timeline.date.timeIntervalSince(startDate) / Self.duration, 0), 1)
                    Text("\(Int((Double(target) * Self.easeOutCubic(t)).rounded()))\(suffix)")
                }
            } else {
                Text("\(target)\(suffix)")
            }
        }
        .monospacedDigit()
        .task(id: target) {
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(delay))
            startDate = .now
            playing = true
            try? await Task.sleep(for: .seconds(Self.duration + 0.05))
            playing = false
        }
    }

    private static func easeOutCubic(_ t: Double) -> Double {
        1 - pow(1 - t, 3)
    }
}

// MARK: - 星级奖star：与小星吉祥物同一套画法（亮金本体 + 墨色勾线 + 下沉唇边）
// SF Symbol 的 star.fill 是冷扁平，和戴头盔的吉祥物不同种——深空里的星星
// 必须和它「同源」，孩子才认得这是同一个伙伴撒下的

struct CeremonyStarView: View {
    /// 白金星（第五星）：高速度且近乎零错的精通认证，银白配色与金星区分
    var platinum: Bool = false

    var body: some View {
        Canvas { ctx, size in
            var ctx = ctx
            ctx.scaleBy(x: size.width / 100, y: size.height / 100)
            let edge = starPath(center: CGPoint(x: 50, y: 61), radius: 36)
            let star = starPath(center: CGPoint(x: 50, y: 58), radius: 36)
            if platinum {
                ctx.fill(edge, with: .color(Color(hex: "#8FA8C4")))
                ctx.fill(star, with: .color(Color(hex: "#F2F7FF")))
            } else {
                ctx.fill(edge, with: .color(Color(hex: "#E0AC00")))
                ctx.fill(star, with: .color(Cosmos.gold))
            }
            ctx.stroke(star, with: .color(Color(hex: "#14203B")),
                       style: StrokeStyle(lineWidth: 3, lineJoin: .round))
        }
        .aspectRatio(contentMode: .fit)
    }

    /// 内径 0.58 的胖五角星（与品牌星同一套几何）
    private func starPath(center: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        for i in 0..<10 {
            let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
            let r = i.isMultiple(of: 2) ? radius : radius * 0.58
            let pt = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

// MARK: - 深空按钮（结算层专属）：主 = 行动绿键帽，次 = 微光描边键帽
// 与 Duo 按钮同一套键帽物理语言（渐变受光面 + 唇边侧壁 + 敲击下沉），只换深空固定色——
// 纸面的白瓷次按钮在深空上会亮成三块白牌，重演瓦片的老问题；
// 深底上接触影加浓才可见（纸面的 0.07 在深空上读不出）

struct CosmosPrimaryButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(DS.night)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .modifier(KeycapChrome(pressed: pressed, hovered: hovered,
                                   face: Cosmos.leaf,
                                   edge: Cosmos.leaf.darkened(0.32),
                                   cornerRadius: 9,
                                   shadowOpacity: 0.30))
            .cursor(.pointingHand)
            .onHover { hovered = $0 }
    }
}

struct CosmosSecondaryButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Cosmos.starlight)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            // 深空上的实体键帽：暖炭灰面（比深空底抬一档）+ 更深的唇边——与主按钮
            // 「下一关」同一套 KeycapChrome 物理语言（面/唇/接触影），只是换了安静色。
            // 旧的"黑玻璃 + 白描边"读作扁平色块，与全 App 键帽族不一致，已弃用；
            // 白瓷次按钮在深空上会亮成三块白牌，也不可取
            .modifier(KeycapChrome(pressed: pressed,
                                   hovered: hovered,
                                   face: Color(hex: "#3E3C34"),
                                   edge: Color(hex: "#1B1A16"),
                                   cornerRadius: 8,
                                   lipDepth: 2.5,
                                   shadowOpacity: 0.30))
            .cursor(.pointingHand)
            .onHover { hovered = $0 }
    }
}

// MARK: - 入场编排：一次性 stagger（庆祝顶点只此一遍，不循环）。
// 「减弱动态效果」= 退化为 0.18s 快速淡入（无位移、无弹簧——反馈还在，
// 前庭负担摘掉）

private struct CeremonyEntrance: ViewModifier {
    let appeared: Bool
    let delay: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 12)
            .animation(reduceMotion
                ? .easeOut(duration: 0.18).delay(min(delay * 0.4, 0.25))
                : Motion.smooth.delay(delay),
                value: appeared)
    }
}

extension View {
    func ceremonyEntrance(_ appeared: Bool, delay: Double) -> some View {
        modifier(CeremonyEntrance(appeared: appeared, delay: delay))
    }
}

// MARK: - 结算诗笺（v1.2 美之章）：宣纸横笺 + 七字诗 + 题跋小字 + 朱印。
// 深空结算层里的一页纸物——「结算即诗笺」，成绩的文学化收口。

struct ResultVerseCard: View {
    let verse: String
    let colophon: String
    /// 韵律签：击键稳定性译成的诗意短语（「打字即演奏」的落款）
    var rhythm: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verse)
                    .font(.system(size: 17, weight: .semibold, design: .serif))
                    .foregroundStyle(PoemInk.ink)
                HStack(spacing: 8) {
                    Text(colophon)
                        .font(.system(size: DS.FontSize.caption, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(PoemInk.ink.opacity(0.62))
                    if let rhythm {
                        Text(rhythm)
                            .font(.system(size: DS.FontSize.caption, weight: .bold))
                            .foregroundStyle(PoemInk.sealRed.opacity(0.75))
                    }
                }
            }
            Spacer(minLength: 12)
            // 朱印「星」：手工钤印的微斜（-4°），奖励语义的红不是错误语义的红
            ZStack {
                RoundedRectangle(cornerRadius: 3.5)
                    .fill(PoemInk.sealRed)
                Text("星")
                    .font(.system(size: 12, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
            }
            .frame(width: 22, height: 22)
            .rotationEffect(.degrees(-4))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .frame(width: 400)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(PoemInk.paper)
                .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 5)
        )
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(PoemInk.sealRed.opacity(0.20), lineWidth: 1))
    }
}

// MARK: - 诗笺卡（成诗时刻）：宣纸卡 + 宋体全诗 + 朱红「已背」印
// 挂在深空结算层里，纸卡自然浮起——打完一首诗的仪式感收口。

struct PoemMomentCard: View {
    let title: String
    let lines: [String]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .serif))
                    .foregroundStyle(PoemInk.ink)
                    .lineLimit(1)
                ZStack {
                    RoundedRectangle(cornerRadius: 3.5)
                        .fill(PoemInk.sealRed)
                    Text("背")
                        .font(.system(size: 11, weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                }
                .frame(width: 20, height: 20)
            }
            VStack(spacing: 5) {
                ForEach(lines, id: \.self) { line in
                    Text(line)
                        .font(.system(size: 15, weight: .medium, design: .serif))
                        .foregroundStyle(PoemInk.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(width: 350)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(PoemInk.paper)
                .shadow(color: .black.opacity(0.25), radius: 12, x: 0, y: 6)
        )
        .overlay(RoundedRectangle(cornerRadius: 14)
            .strokeBorder(PoemInk.sealRed.opacity(0.22), lineWidth: 1))
    }
}
