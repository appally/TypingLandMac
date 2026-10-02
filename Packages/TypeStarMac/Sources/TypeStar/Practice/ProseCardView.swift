import SwiftUI
import TypeStarCore

// MARK: - 长文打字卡（文库馆专属焦点区）
// 与 TypingCardView 同一套深色纪律与字符格语言，版式换成多行散文：
// 当前句按等宽格硬折行（打字机式，最多 3 行，装不下自动降字号），
// 上一句淡排引在卡上方、下一句起淡排收在卡内——句子在页里，页在书里。
// 高度 = 三行预算钉底（句子切换时视线锚不动摇）+ 纵向余量封顶内扩展：
// 大窗口的下方空白由卡面吃掉、换成一页里往后多排几句，不还给居中留白。

struct ProseCardView: View {
    let vm: ArenaViewModel
    let goals: StageGoals
    let fontScale: PracticeFontScale

    /// 打错的水平抖动（与词卡同款 ±3pt 两循环）
    @State private var shakeOffset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 基准字号（行数预算与卡高都随它走；句子过长自动降档到下限）
    private var baseFontSize: CGFloat { 26 * fontScale.multiplier }
    /// 最大行数：3 行以上散文会变成「阅读任务」，超出就降字号
    private static let maxLines = 3
    /// 卡面在底高之上最多再吃多少纵向余量：撑到这个数就收手，
    /// 再多的余量交还页面居中留白——一整面漆黑比一截留白更糟
    private static let maxExtraHeight: CGFloat = 180

    /// 底高 = 三行散文预算 + 卡内常驻的一行下文预告
    private var baseCardHeight: CGFloat {
        baseFontSize * 1.42 * CGFloat(Self.maxLines) + 44 + 30
    }

    var body: some View {
        // 引擎非 Observable：显式读版本号注册依赖，保证每键必刷
        let _ = vm.version
        VStack(alignment: .leading, spacing: 8) {
            contextRow
            proseCard
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .top)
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

    // MARK: 深色长文卡

    private var proseCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(DS.night)
            CosmosBackground(seed: 5, density: 0.22)
            GeometryReader { geo in
                proseContent(availableWidth: geo.size.width - 56, cardHeight: geo.size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .offset(x: shakeOffset)
                    .animation(Motion.smooth, value: vm.engine.unitIndex)
            }
            .padding(.horizontal, 28)
        }
        // 底高随字号档走（3 行预算 + 卡内预告行）：句子长短不齐时卡片不跳，
        // 换页/换章也不重排整列；大窗口往上涨余量（封顶 maxExtraHeight）
        .frame(minHeight: baseCardHeight, maxHeight: baseCardHeight + Self.maxExtraHeight)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(vm.flashWrong ? DS.danger : DS.night, lineWidth: 2)
                .animation(Motion.flash, value: vm.flashWrong)
        )
        .overlay(alignment: .topTrailing) { ComboChipAnchor(vm: vm) }
    }

    // MARK: 折行散文

    @ViewBuilder
    private func proseContent(availableWidth: CGFloat, cardHeight: CGFloat) -> some View {
        if vm.engine.isFinished || vm.engine.currentUnit == nil {
            Text("完成！")
                .font(.system(size: 30, weight: .semibold, design: .monospaced))
                .foregroundStyle(Cosmos.typedGood)
        } else if let unit = vm.engine.currentUnit {
            let fontSize = fittedFontSize(for: unit, in: availableWidth)
            let perLine = charsPerLine(width: availableWidth, fontSize: fontSize)
            VStack(alignment: .leading, spacing: fontSize * 0.42) {
                let lines = wrappedLines(unit, perLine: perLine)
                ForEach(Array(lines.enumerated()), id: \.offset) { lineIndex, line in
                    HStack(spacing: 0) {
                        lineCells(line, start: lineIndex * perLine, fontSize: fontSize)
                    }
                }
                upcomingFiller(after: vm.engine.unitIndex,
                               count: upcomingFillerCount(cardHeight: cardHeight))
            }
            // 句切换仪式：与词卡同节拍（新句微沉落定，旧句淡出）
            .id(vm.engine.unitIndex)
            .transition(.asymmetric(
                insertion: .offset(y: 5).combined(with: .opacity),
                removal: .opacity.combined(with: .scale(scale: 0.98))))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText(for: unit))
        }
    }

    /// 一行内的字符格：已打段（对绿错红）| 期望字符（光标）| 未打段（暖白降档）。
    /// 宽松模式下 typedChars 与 charIndex 同步推进/回退，位置 p 直接对照取色
    @ViewBuilder
    private func lineCells(_ line: Substring, start: Int, fontSize: CGFloat) -> some View {
        let engine = vm.engine
        let charIndex = engine.charIndex
        let typed = engine.typedChars
        ForEach(Array(line.enumerated()), id: \.offset) { i, ch in
            let position = start + i
            if position < charIndex, position < typed.count, let t = typed[safe: position] {
                charCell(String(t.char),
                         fontSize: fontSize,
                         color: t.correct ? Cosmos.typedGood : Cosmos.typedWrong,
                         background: t.correct ? nil : Cosmos.typedWrong.opacity(0.16))
            } else if position == charIndex {
                ExpectedCharCell(displayChar: String(ch),
                                 fontSize: fontSize,
                                 flashing: vm.flashWrong,
                                 lastKeyPressAt: vm.lastKeyPressAt)
            } else {
                charCell(String(ch), fontSize: fontSize, color: Cosmos.typedAhead)
            }
        }
    }

    /// 单个字符格：与词卡同参数（统一 1pt 内边距保证等宽连排）
    private func charCell(_ text: String, fontSize: CGFloat, color: Color, background: Color? = nil) -> some View {
        Text(text)
            .font(.system(size: fontSize, weight: .medium, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 1)
            .background(background.map {
                RoundedRectangle(cornerRadius: fontSize * 0.14).fill($0)
            })
    }

    /// 期望字符格 + 呼吸光标（与词卡同构造；空格位也有光标，打空格不吃哑键）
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

    /// 呼吸光标：与词卡同参数（流动常亮，停顿 0.8s 起闪烁）
    private struct CaretBar: View {
        let fontSize: CGFloat
        let lastKeyPressAt: Date?
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            TimelineView(.periodic(from: .now, by: 0.4)) { (context: TimelineViewDefaultContext) in
                let idle: TimeInterval = lastKeyPressAt.map { context.date.timeIntervalSince($0) } ?? 999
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

    // MARK: 上下文行

    /// 上一句（已打完）：淡排引在卡上方——散文的连续感来自「前面有话」
    @ViewBuilder
    private var contextRow: some View {
        let engine = vm.engine
        if engine.unitIndex > 0, engine.unitIndex <= engine.units.count {
            Text(engine.units[engine.unitIndex - 1])
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Duo.dim.opacity(0.65))
                .lineLimit(1)
                .truncationMode(.head)
                .padding(.horizontal, 6)
        } else {
            EmptyView()
        }
    }

    /// 卡面拉高后（纵向余量）在当前句下方淡排的「往后句」：页往下多排几行，
    /// 余量换内容而不是换留白。第一句稍亮（承接旧版卡下那行预告），
    /// 再往后更淡、最多三句——再多就从「翻页前的一眼」变成「阅读任务」了
    @ViewBuilder
    private func upcomingFiller(after unitIndex: Int, count: Int) -> some View {
        let start = unitIndex + 1
        ForEach(0..<count, id: \.self) { offset in
            let index = start + offset
            if index < vm.engine.units.count {
                Text(vm.engine.units[index])
                    .font(.system(size: offset == 0 ? 14 : 13, design: .monospaced))
                    .foregroundStyle(Cosmos.typedAhead.opacity(offset == 0 ? 0.5 : 0.32))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    // MARK: 排版计算（确定性：与渲染共用同一 perLine 公式）

    /// 卡面纵向余量 → 卡内淡排的往后句数：底高（三行 + 一句预告）之上每 22pt
    /// 多排一句，封顶 3。紧凑窗口回到一行预告，与旧版卡下预告行等价
    private func upcomingFillerCount(cardHeight: CGFloat) -> Int {
        let proseBlockHeight = baseFontSize * 1.42 * CGFloat(Self.maxLines) + 44
        let extra = cardHeight - proseBlockHeight
        return min(3, max(0, Int((extra - 8) / 22)))
    }

    /// 等宽格每行字数：SF Mono advance ≈ 0.62em + 2pt 格内边距
    private func charsPerLine(width: CGFloat, fontSize: CGFloat) -> Int {
        max(Int((width / (fontSize * 0.64 + 2)).rounded(.down)), 8)
    }

    /// 装进 maxLines 行的最高字号（基准起每档 -2 降，下限 15）
    private func fittedFontSize(for unit: String, in width: CGFloat) -> CGFloat {
        var size = baseFontSize
        let count = max(unit.count, 1)
        while size > 15 {
            let perLine = charsPerLine(width: width, fontSize: size)
            if (count + perLine - 1) / perLine <= Self.maxLines { break }
            size -= 2
        }
        return size
    }

    /// 按每行字数硬折行（打字机式：等宽 + 定宽切，单词跨行不断词意）
    private func wrappedLines(_ unit: String, perLine: Int) -> [Substring] {
        let chars = Array(unit)
        guard !chars.isEmpty else { return [] }
        return stride(from: 0, to: chars.count, by: perLine).map {
            let end = min($0 + perLine, chars.count)
            return Substring(chars[$0..<end])
        }
    }

    private func accessibilityText(for unit: String) -> String {
        let progress = min(vm.engine.charIndex, unit.count)
        return "当前句 \(unit)，已打 \(progress) / \(unit.count)"
    }
}

// MARK: - 数组安全取位（行内位置对照 typedChars 用）

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
