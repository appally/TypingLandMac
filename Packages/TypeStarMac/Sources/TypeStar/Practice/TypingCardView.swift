import SwiftUI
import TypeStarCore

// MARK: - 打字卡（纯打字模式的核心焦点区）
// 深色时刻纪律：这里是全 App 两处合法深色之一。视线钉在目标词上，
// 所以键入反馈必须发生在字符本身（点亮/闪红/抖动），而不是卡片边缘。

/// 打字区 = 词书提示栏 + 深色打字卡 + 词速点 + 后续词预览
struct TypingCardView: View {
    let vm: ArenaViewModel
    let goals: StageGoals
    let fontScale: PracticeFontScale

    /// 打错的水平抖动（Task 序列驱动 ±3pt 两循环）
    @State private var shakeOffset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // 引擎非 Observable：显式读版本号注册依赖，保证每键必刷
        let _ = vm.version
        VStack(alignment: .leading, spacing: 8) {
            vocabHintBar
            typingCard
            wordSpeedDots
            if !vm.drill.hidesTarget {
                upcomingRow
            }
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .top)
        // 打错的视线内反馈：卡内文字水平抖两下（±3pt，净和为 0）。
        // 描边闪红归卡片 overlay，字符闪红归 ExpectedCharCell，这里管动
        .onChange(of: vm.flashWrong) { _, wrong in
            guard wrong, !reduceMotion else { return }
            Task { @MainActor in
                for offset: CGFloat in [3, -2.5, 2, -1.5, 0] {
                    withAnimation(.easeOut(duration: 0.05)) { shakeOffset = offset }
                    try? await Task.sleep(for: .milliseconds(52))
                }
                shakeOffset = 0
            }
        }
    }

    // MARK: 深色打字卡

    private var typingCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(DS.night)
            CosmosBackground(seed: 5, density: 0.22)
            GeometryReader { geo in
                unitContent(availableWidth: geo.size.width - 56)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .offset(x: shakeOffset)
                    .animation(Motion.smooth, value: vm.engine.unitIndex)
            }
            .padding(.horizontal, 28)
        }
        // 高度必须钉住：GeometryReader 纵向贪婪，放任它会吃掉左列全部剩余空间，
        // 把键盘压到窗口底、与输入法提示条重叠。高度随基准字号走（长句降档 → 卡变矮），
        // 与旧版「Text + 18pt 上下 padding」的高度节奏一致
        .frame(height: unitFontSizeKey * fontScale.multiplier * 1.25 + 36)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(vm.flashWrong ? DS.danger : DS.night, lineWidth: 2)
                .animation(Motion.flash, value: vm.flashWrong)
        )
        .overlay(alignment: .topTrailing) { ComboChipAnchor(vm: vm) }
        .animation(Motion.smooth, value: unitFontSizeKey)
    }

    /// 当前词的字符行：已打段 | 期望字符（光标） | 剩余段。
    /// monospaced 下逐字符独立视图与连续文本等宽，换来三件事：
    /// 期望字符可以挂光标与闪红底、最后一个字符可以点亮、错误字符可以独立着色
    @ViewBuilder
    private func unitContent(availableWidth: CGFloat) -> some View {
        if vm.engine.isFinished || vm.engine.currentUnit == nil {
            Text("完成！")
                .font(.system(size: 30, weight: .semibold, design: .monospaced))
                .foregroundStyle(Cosmos.typedGood)
        } else if let unit = vm.engine.currentUnit {
            let fontSize = fittedFontSize(for: unit, in: availableWidth)
            HStack(spacing: 0) {
                typedSegment(unit: unit, fontSize: fontSize)
                if let expected = vm.engine.expected {
                    ExpectedCharCell(displayChar: vm.drill.hidesTarget ? "_" : String(expected),
                                     fontSize: fontSize,
                                     flashing: vm.flashWrong,
                                     lastKeyPressAt: vm.lastKeyPressAt)
                }
                remainingSegment(unit: unit, fontSize: fontSize)
            }
            .lineLimit(1)
            // 词切换仪式：旧词微缩淡出、新词微沉落定——最高频的奖励时刻值得 180ms 的节拍
            .id(vm.engine.unitIndex)
            .transition(.asymmetric(
                insertion: .offset(y: 5).combined(with: .opacity),
                removal: .opacity.combined(with: .scale(scale: 0.98))))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText(for: unit))
        }
    }

    // MARK: 三段字符

    /// 已打段：宽松模式逐字符着色（对绿错红）；严格模式永远是正确前缀。
    /// 看义打词/听写一律按 typedChars 渲染——严格模式的 typedChars 即正确前缀，
    /// 但绝不能渲染 unit 前缀（那会直接把隐藏的词面泄露在屏上）。
    /// 最近一次打对的字符亮白一瞬（flashCorrect 由 VM 130ms 后复位）
    @ViewBuilder
    private func typedSegment(unit: String, fontSize: CGFloat) -> some View {
        if vm.drill.hidesTarget || vm.mode == .freeTyping {
            let chars = vm.engine.typedChars
            ForEach(Array(chars.enumerated()), id: \.offset) { i, typed in
                let isLast = i == chars.count - 1
                let lit = isLast && vm.flashCorrect
                charCell(String(typed.char),
                         fontSize: fontSize,
                         color: typed.correct
                            ? (lit ? .white : Cosmos.typedGood)
                            : Cosmos.typedWrong,
                         background: typed.correct ? nil : Cosmos.typedWrong.opacity(0.16))
            }
        } else {
            let prefix = Array(unit.prefix(vm.engine.charIndex))
            ForEach(Array(prefix.enumerated()), id: \.offset) { i, ch in
                let lit = i == prefix.count - 1 && vm.flashCorrect
                charCell(String(ch),
                         fontSize: fontSize,
                         color: lit ? .white : Cosmos.typedGood)
            }
        }
    }

    /// 剩余段：待打字符降档暖白；看义打词/听写渲染 "_" 占位（不泄露字母）
    @ViewBuilder
    private func remainingSegment(unit: String, fontSize: CGFloat) -> some View {
        if vm.drill.hidesTarget {
            let typed = vm.engine.typedChars.count
            let remaining = max(unit.count - typed - 1, 0)
            if remaining > 0 {
                charCell(String(repeating: "_", count: remaining),
                         fontSize: fontSize,
                         color: Cosmos.typedAhead)
            }
        } else if vm.engine.expected != nil {
            let rest = unit.suffix(max(0, unit.count - vm.engine.charIndex - 1))
            if !rest.isEmpty {
                charCell(String(rest), fontSize: fontSize, color: Cosmos.typedAhead)
            }
        }
    }

    /// 单个字符格：所有格子统一 1pt 水平内边距，保证 monospaced 连续排版不因底色增减而跳动
    private func charCell(_ text: String, fontSize: CGFloat, color: Color, background: Color? = nil) -> some View {
        Text(text)
            .font(.system(size: fontSize, weight: .medium, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 1)
            .background(background.map {
                RoundedRectangle(cornerRadius: fontSize * 0.14).fill($0)
            })
    }

    // MARK: 光标

    /// 期望字符格：暖白加粗 + 淡光标底；左缘立一根呼吸光标。
    /// 看义打词/听写时显示 "_"（占位即字符），光标照常落在其左侧
    private struct ExpectedCharCell: View {
        let displayChar: String
        let fontSize: CGFloat
        let flashing: Bool
        let lastKeyPressAt: Date?

        var body: some View {
            Text(displayChar)
                .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 1)
                .background(
                    RoundedRectangle(cornerRadius: fontSize * 0.14)
                        .fill(flashing ? Cosmos.typedWrong.opacity(0.32) : Color.white.opacity(0.14))
                )
                .overlay(alignment: .leading) {
                    CaretBar(fontSize: fontSize, lastKeyPressAt: lastKeyPressAt)
                        .offset(x: -3.5)
                }
                .animation(Motion.flash, value: flashing)
        }
    }

    /// 呼吸光标：击键流动时常亮（跟随版光标），停顿 0.8s 起以 1.1s 周期闪烁，
    /// 提示「该你了」；未开打时先闪，邀请第一键。TimelineView 只包住光标本身，
    /// 0.4s 一跳的开销可以忽略
    private struct CaretBar: View {
        let fontSize: CGFloat
        let lastKeyPressAt: Date?
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            TimelineView(.periodic(from: .now, by: 0.4)) { (context: TimelineViewDefaultContext) in
                let idle: TimeInterval = lastKeyPressAt.map { context.date.timeIntervalSince($0) } ?? 999
                // 击键流动时常亮；停顿 0.8s 起按 1.1s 周期闪烁（前 62% 可见）；
                // 表达式合并成一行：ViewBuilder 闭包里 if 语句会被当作条件视图
                let visible = reduceMotion || idle < 0.8
                    || context.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: 1.1) < 0.62
                Capsule()
                    .fill(Color.white.opacity(0.92))
                    .frame(width: max(3, fontSize * 0.07), height: fontSize * 1.06)
                    .opacity(visible ? 1.0 : 0.12)
            }
            .accessibilityHidden(true)
        }
    }

    // MARK: 尺寸

    /// 句子单元较长时降档（44/30/24，再乘用户字号档），并按可用宽度精确收缩——
    /// 取代旧版 minimumScaleFactor(0.4)：逐字符独立视图无法共用缩放因子，
    /// 且按 advance 比例预算宽度是确定性的，长句不会再被压到不可读
    private func fittedFontSize(for unit: String, in availableWidth: CGFloat) -> CGFloat {
        let base = unitFontSizeKey * fontScale.multiplier
        let cells = max(unit.count, 1)
        let perCell = availableWidth / CGFloat(cells)
        let maxByWidth = (perCell - 2) / 0.62   // 0.62 ≈ SF Mono ASCII advance(em)，2pt 为格内边距
        return max(min(base, maxByWidth), 13)
    }

    /// 基准字号（未乘字号档）
    private var unitFontSizeKey: CGFloat {
        let len = vm.engine.currentUnit?.count ?? 0
        if len > 36 { return 24 }
        if len > 24 { return 30 }
        return 44
    }

    // MARK: 词书提示栏

    /// 学习提示：看词打字/例句为暗色辅助行；看义打词/听写为醒目题面（中文释义 + 音标 + 🔊）。
    /// 随词切换同步淡换，与打字卡的词切换仪式同一节拍
    @ViewBuilder
    private var vocabHintBar: some View {
        if let meta = vm.currentMeta,
           meta.translation != nil || meta.phonetic != nil || vm.drill == .dictation {
            let prominent = vm.drill.hidesTarget
            HStack(spacing: 14) {
                VStack(alignment: .center, spacing: 4) {
                    if let trans = meta.translation, !trans.isEmpty {
                        HStack(spacing: 6) {
                            // 「我的句子」标记（v1.3）：这句例句是为你的孩子写的——
                            // aiViolet 是 AI 产物的专属色板（Cosmos 预留位启用）
                            if meta.isPersonal == true {
                                Text("我的句子")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Cosmos.aiViolet.lightened(0.30))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Cosmos.aiViolet.opacity(0.10)))
                                    .overlay(Capsule().strokeBorder(Cosmos.aiViolet.opacity(0.30), lineWidth: 1))
                                    .help("用孩子的兴趣档案生成：带上自己的世界，单词更好记")
                            }
                            Text(trans)
                                .font(.system(size: prominent ? 22 : 13,
                                              weight: prominent ? .semibold : .bold))
                                .foregroundStyle(prominent ? Duo.text : Duo.dim)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                        }
                    }
                    if let phone = meta.phonetic, !phone.isEmpty {
                        Text("/\(phone)/")
                            .font(.system(size: prominent ? 15 : 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(DS.muted)
                    }
                    // 词频层级 + 近义 scaffold：目标词被隐藏时（看义打词/听写），
                    // 给「这是什么难度的词 + 语义近邻」帮助回忆而非报答案；
                    // 系统无数据（词频表外/向量缺失）时自动消失
                    if prominent, let unit = vm.engine.currentUnit {
                        let tier = WordFrequency.shared.tier(unit)
                        let synonyms = SynonymIndex.shared.synonyms(for: unit)
                        if tier != nil || !synonyms.isEmpty {
                            HStack(spacing: 8) {
                                if let tier {
                                    Text(tier.displayName)
                                        .font(.system(size: 10, weight: .semibold))
                                        // 打字卡恒为 night 深底：accent 叶绿(2.8:1)不可读，
                                        // 用 Cosmos.leaf 浅叶绿(6.7:1)——夜卡上的绿色物件色
                                        .foregroundStyle(Cosmos.leaf)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Cosmos.leaf.opacity(0.12)))
                                        .overlay(Capsule().strokeBorder(Cosmos.leaf.opacity(0.30), lineWidth: 1))
                                }
                                if !synonyms.isEmpty {
                                    Text("近义 " + synonyms.joined(separator: " · "))
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Duo.dim)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                speakerButton
            }
            .padding(.horizontal, prominent ? 20 : 4)
            .padding(.vertical, prominent ? 12 : 0)
            .frame(maxWidth: .infinity)
            .background(prominent
                        ? RoundedRectangle(cornerRadius: 12).fill(DS.surface)
                          .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DS.line, lineWidth: 1))
                        : nil)
            .id(vm.engine.unitIndex)
            .animation(Motion.smooth, value: vm.engine.unitIndex)
            .transition(.opacity.combined(with: .offset(y: 3)))
        }
    }

    /// 🔊 朗读按钮（词书课时显示；听写模式是重听入口）
    @ViewBuilder
    private var speakerButton: some View {
        if vm.unitHints != nil, let unit = vm.engine.currentUnit, !vm.engine.isFinished {
            Button {
                WordSpeaker.shared.speak(unit)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: WordSpeaker.shared.isSpeaking ? "speaker.wave.3.fill" : "speaker.wave.2.fill")
                        .font(.system(size: vm.drill.hidesTarget ? 18 : 15, weight: .bold))
                    if vm.drill == .dictation {
                        Text("Tab")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DS.muted)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(DS.hover))
                    }
                }
                .foregroundStyle(DS.accent)
                .scaleEffect(WordSpeaker.shared.isSpeaking ? 1.12 : 1.0)
                .animation(Motion.smooth, value: WordSpeaker.shared.isSpeaking)
            }
            .buttonStyle(.plain)
            .help(vm.drill == .dictation ? "重新朗读 (Tab)" : "朗读单词")
        }
    }

    // MARK: 词速点 / 后续词预览

    /// 已完成单元的速度点行：每打完一词落一枚圆点，按词距 CPM 对照星级门槛三档着色，
    /// 悬停显示词与键速——让"节奏"从侧栏数字变成孩子视线内的即时反馈
    @ViewBuilder
    private var wordSpeedDots: some View {
        let timings = vm.engine.unitTimings
        if !timings.isEmpty {
            HStack(spacing: 6) {
                Text("词速")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Duo.dim)
                ForEach(Array(timings.suffix(14).enumerated()), id: \.offset) { _, t in
                    Circle()
                        .fill(wordDotColor(t))
                        .frame(width: 7, height: 7)
                        .help(wordDotTooltip(t))
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .animation(Motion.pop, value: timings.count)
        }
    }

    private func wordDotColor(_ t: UnitTiming) -> Color {
        guard t.cpm > 0 else { return Duo.dim.opacity(0.35) }
        if t.cpm >= Double(goals.cpm2) { return Duo.green }
        if t.cpm >= Double(goals.cpm1) { return Duo.yellow }
        return Duo.red
    }

    private func wordDotTooltip(_ t: UnitTiming) -> String {
        let word = t.index < vm.engine.units.count ? vm.engine.units[t.index] : "?"
        return t.cpm > 0 ? "「\(word)」 · \(Int(t.cpm)) 字/分" : "「\(word)」"
    }

    /// 后续单元预览：第一词稍亮形成注意力梯度，越往后越退后
    private var upcomingRow: some View {
        let engine = vm.engine
        let start = min(engine.unitIndex + 1, engine.units.count)
        let upcoming = (start..<engine.units.count).prefix(4).map { engine.units[$0] }
        return HStack(spacing: 20) {
            ForEach(Array(upcoming.enumerated()), id: \.offset) { i, unit in
                Text(unit)
                    .font(.system(size: 17, design: .monospaced))
                    .foregroundStyle(Duo.dim.opacity(i == 0 ? 0.85 : 0.5))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .animation(Motion.smooth, value: engine.unitIndex)
    }

    private func accessibilityText(for unit: String) -> String {
        let progress = min(vm.engine.charIndex, unit.count)
        return "当前词 \(unit)，已打 \(progress) / \(unit.count)"
    }
}

// MARK: - 连击 chip（仅标准练习的打字卡挂点；游戏模式并入场景内记分板）

/// 连击计数 chip：白瓷面 + 金色火苗。旧版文案「×N」与记分板的倍率角标「×2」
/// 同为 ×N 却语义不同（计数 vs 倍率）——现在统一为「连击 N」，倍率到档
/// （20/50）用热度档表达：描边转金、×3 再垫金底；每 25 连击一次星光迸发
struct ComboChipAnchor: View {
    let vm: ArenaViewModel
    @State private var bump = false

    var body: some View {
        ComboChipView(combo: vm.combo, bump: bump)
            .overlay {
                StarBurstView(trigger: vm.combo / 25, radius: 42)
                    .frame(width: 150, height: 72)
            }
            .animation(Motion.pop, value: vm.combo)
            // task(id:) 订阅连击：一帧内连击多次跳变时 onChange 会在同一帧重复
            // 写状态（SwiftUI 运行时警告，未来会升级为错误），task 按帧合并只跑一次
            .task(id: vm.combo) {
                guard vm.combo >= 3 else {
                    // 连击中断的重启路径没有 150ms 兜底，必须在此复位弹跳态
                    bump = false
                    return
                }
                bump = true
                do {
                    try await Task.sleep(for: .milliseconds(150))
                    bump = false
                } catch {
                    // 新一跳连击重启了本任务：bump 已由新任务置起，不能在这里压灭
                }
            }
            .padding(10)
    }

    private struct ComboChipView: View {
        let combo: Int
        let bump: Bool

        /// 倍率热度档(1/2/3):唯一出处 GameScoreboard,与场景内记分板同阈值
        private var heat: Int { GameScoreboard.multiplier(forCombo: combo) }

        var body: some View {
            if combo >= 3 {
                HStack(spacing: 5) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: heat >= 2 ? 14 : 12, weight: .semibold))
                        .foregroundStyle(DS.gold)
                    Text("连击 \(combo)")
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(DS.ink)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(heat >= 3 ? DS.goldSoft : DS.surface.opacity(0.94)))
                .overlay(Capsule().strokeBorder(heat >= 2 ? DS.gold : DS.line, lineWidth: 1))
                .shadow(color: .black.opacity(0.06), radius: 5, x: 0, y: 2)
                .scaleEffect(bump ? (heat >= 2 ? 1.2 : 1.14) : 1)
                .animation(.spring(response: 0.2, dampingFraction: 0.5), value: bump)
                .transition(.scale.combined(with: .opacity))
            }
        }
    }
}
