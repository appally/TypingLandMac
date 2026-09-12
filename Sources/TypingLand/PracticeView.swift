import SwiftUI
import TypingLandCore

// MARK: - 练习场 ViewModel

@Observable
final class ArenaViewModel {
    /// 手动版本号：引擎是普通类，靠它驱动 SwiftUI 刷新
    private(set) var version = 0
    private(set) var engine: TypingEngine
    private let goals: StageGoals
    let layout: KeyboardLayout
    let title: String
    let subtitle: String
    let game: GameKind
    let mode: ValidationMode
    /// 当前连击数（音效升调 + 界面 chip 共用）
    private(set) var combo = 0
    /// 最近一次物理按键（供键盘闪烁反馈），version 用于驱动 SwiftUI onChange
    private(set) var lastPress: (key: KeyDef, correct: Bool)?
    private(set) var pressVersion = 0

    var onFinish: ((SessionResult) -> Void)?
    var onEvent: ((KeyResult, TypingEngine) -> Void)?
    var flashWrong = false
    /// 打出非 ASCII 字符（几乎必然是中文输入法拦截了按键）时提示切换输入法
    var imeWarning = false { didSet { version += 1 } }

    init(plan: SessionPlan) {
        let layoutName = UserDefaults.standard.string(forKey: "TypingLand.keyboardLayout") ?? "KeyboardUS"
        layout = (try? KeyboardLayout.load(named: layoutName))
            ?? (try? KeyboardLayout.load(named: "KeyboardUS"))
            ?? KeyboardLayout(name: "Empty", rows: [])
        goals = plan.goals
        engine = TypingEngine(units: plan.units, goals: plan.goals, mode: plan.mode)
        title = plan.title
        subtitle = plan.subtitle
        game = plan.game
        mode = plan.mode
    }

    /// 重开一局（同一组单元、同一目标、同一验证模式）
    func restart() {
        engine = TypingEngine(units: engine.units, goals: goals, mode: mode)
        combo = 0
        lastPress = nil
        version += 1
    }

    /// 窗口失焦 → 冻结计时；回来 → 继续
    func setPaused(_ paused: Bool) {
        paused ? engine.pause() : engine.resume()
    }

    /// 结算时收集一局诊断数据（必须在 restart 之前调用）
    func makeDiagnostics() -> SessionDiagnostics {
        var keyMistypes: [String: Int] = [:]
        var fingerErrors: [Int: Int] = [:]
        for (char, count) in engine.mistypes {
            keyMistypes[String(char), default: 0] += count
            if let finger = layout.physicalKey(for: char)?.key.fingerKind, finger != .none {
                fingerErrors[finger.rawValue, default: 0] += count
            }
        }
        var fingerHits: [Int: Int] = [:]
        for (char, count) in engine.correctByChar {
            if let finger = layout.physicalKey(for: char)?.key.fingerKind, finger != .none {
                fingerHits[finger.rawValue, default: 0] += count
            }
        }
        return SessionDiagnostics(confusionPairs: engine.mistypedPairs,
                                  keyMistypes: keyMistypes,
                                  fingerErrors: fingerErrors,
                                  fingerHits: fingerHits)
    }

    /// 处理一次按键；command/option 组合键放行给系统
    func handle(_ press: KeyPress) -> KeyPress.Result {
        guard !engine.isFinished,
              !press.modifiers.contains(.command),
              !press.modifiers.contains(.option) else { return .ignored }

        let char = press.characters.first ?? press.key.character
        guard !char.isNewline, !char.isWhitespace || char == " " else { return .ignored }

        let result = engine.input(char)
        // 记录物理按键供键盘闪烁反馈
        if let result, let physical = layout.physicalKey(for: char)?.key {
            var correct = true
            if case .wrong = result { correct = false }
            lastPress = (physical, correct)
            pressVersion += 1
        }
        switch result {
        case .wrong:
            combo = 0
            flashWrong = true
            if !char.isASCII { imeWarning = true }
            SoundEngine.shared.play(.wrong)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                flashWrong = false
            }
        case .correct:
            combo += 1
            SoundEngine.shared.play(.correct(streak: combo))
        case .unitCompleted:
            combo += 1
            SoundEngine.shared.play(.unitComplete(game))
        case .sessionCompleted(let session):
            SoundEngine.shared.play(.sessionComplete)
            onFinish?(session)
        case nil:
            break
        }
        if let result { onEvent?(result, engine) }
        version += 1
        return .handled
    }
}

// MARK: - 练习场视图（课程关卡 / 自由练习共用）

struct PracticeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    let plan: SessionPlan
    let onSessionEnd: (SessionResult, SessionDiagnostics?) -> SessionOutcome?

    @State private var vm: ArenaViewModel
    @FocusState private var focused: Bool
    @State private var showResult = false
    @State private var outcome: SessionOutcome?
    @State private var gameScene: TypingGameScene?

    init(plan: SessionPlan,
         onSessionEnd: @escaping (SessionResult, SessionDiagnostics?) -> SessionOutcome?) {
        self.plan = plan
        self.onSessionEnd = onSessionEnd
        _vm = State(initialValue: ArenaViewModel(plan: plan))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if vm.imeWarning {
                imeBanner
            }
            // 纵向可滚动兜底：默认窗口下一屏刚好放下，不出现滚动条
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 16) {
                    // 左列：练习区与虚拟键盘同宽，边缘对齐
                    VStack(alignment: .leading, spacing: 12) {
                        if plan.game != .plain {
                            gameArea
                        } else {
                            typingArea
                        }
                        KeyboardView(layout: vm.layout,
                                     expected: vm.engine.expected,
                                     press: vm.lastPress.map { (key: $0.key, correct: $0.correct, version: vm.pressVersion) })
                    }
                    StatsPanel(engine: vm.engine, goals: plan.goals)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
        }
        .padding(.top, 10)
        .background(Theme.background.ignoresSafeArea())
        .focusable(true)
        .focused($focused)
        // 焦点环只在视图顶部露出一条蓝带（左右底被窗口裁掉），像卡死的加载条；
        // 失焦状态已有遮罩提示，关掉系统焦点光晕
        .focusEffectDisabled(true)
        .onAppear {
            vm.onFinish = { session in
                outcome = onSessionEnd(session, vm.makeDiagnostics())
                showResult = true
            }
            if plan.game != .plain, gameScene == nil, let scene = plan.game.makeScene() {
                gameScene = scene
                vm.onEvent = { result, engine in
                    scene.handle(result: result, engine: engine)
                }
                scene.bootstrap(engine: vm.engine)
            }
            focused = true
        }
        .onChange(of: focused) { _, isFocused in
            vm.setPaused(!isFocused)
        }
        .onTapGesture { focused = true }
        .onKeyPress(.escape) {
            // 课程模式 Esc 退出练习；自由练习 Esc = 暂停（复用失焦遮罩，计时冻结）
            guard !showResult else { return .ignored }
            if plan.stageId != nil {
                dismiss()
            } else {
                focused = false
            }
            return .handled
        }
        .onKeyPress { press in vm.handle(press) }
        // 焦点丢失遮罩：打字静默失效是最糟糕的体验，必须显式提示
        .overlay {
            if !focused && !vm.engine.isFinished {
                ZStack {
                    Rectangle().fill(Color.black.opacity(0.55))
                    VStack(spacing: 14) {
                        Image(systemName: "keyboard")
                            .font(.system(size: 44))
                            .foregroundStyle(Theme.accent)
                        Text("已暂停 — 点击任意位置继续")
                            .font(.system(size: 18, weight: .semibold))
                        Text("离开时计时已冻结")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textDim)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
                .transition(.opacity)
                .animation(.easeOut(duration: 0.15), value: focused)
            }
        }
        .sheet(isPresented: $showResult) {
            ResultSheet(result: vm.engine.result, outcome: outcome, stageMode: plan.stageId != nil) {
                showResult = false
                vm.restart()
                gameScene?.bootstrap(engine: vm.engine)
                focused = true
            } onExit: {
                showResult = false
                // 课程模式退出整个练习；自由模式仅关闭结算层（练习内嵌在 Tab 里，无处可退）
                if plan.stageId != nil { dismiss() }
            }
        }
    }

    // MARK: 游戏区（SpriteKit）

    private var gameArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(wordIndexLabel.uppercased())
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                Spacer()
                comboChip
            }
            // 目标词只在游戏场景里展示（苹果/敌人/气球上），键盘蓝键提示下一键，不再重复
            if let gameScene {
                GameHostView(scene: gameScene)
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Duo.border, lineWidth: 2))
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    /// 连击火焰 chip：游戏区 / 打字卡共用
    @ViewBuilder
    private var comboChip: some View {
        if vm.combo >= 3 {
            Label("×\(vm.combo)", systemImage: "flame.fill")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.orange)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Capsule().fill(Duo.yellow.opacity(0.25)))
                .transition(.scale.combined(with: .opacity))
        }
    }

    /// 中文输入法提示横幅
    private var imeBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "globe")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Duo.orange)
            Text("检测到非英文按键，可能被中文输入法拦截 — 建议切换到 ABC 输入法（⌃ 空格）后继续练习")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Duo.text)
            Spacer()
            Button {
                vm.imeWarning = false
                focused = true
            } label: {
                Text("知道了")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.blue)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Duo.yellow.opacity(0.15))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Duo.yellow, lineWidth: 2))
        )
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .transition(.opacity)
    }

    // 顶栏：标题 + 分段进度条 + 重开
    private var header: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(vm.title)
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                Text(vm.subtitle)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
            }
            .frame(width: 190, alignment: .leading)

            DuoProgress(value: vm.engine.progressFraction)

            if plan.stageId != nil {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Duo.dim)
                }
                .buttonStyle(.plain)
                .help("退出练习 (Esc)")
            }

            Button {
                vm.restart()
                gameScene?.bootstrap(engine: vm.engine)
                focused = true
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Duo.dim)
            }
            .buttonStyle(.plain)
            .help("重新开始 (⌘R)")
            .keyboardShortcut("r", modifiers: .command)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    // 打字区：白卡 + 当前单元 + 连击火焰（纯打字模式没有场景，卡片就是目标展示）
    private var typingArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(wordIndexLabel.uppercased())
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                Spacer()
                comboChip
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: vm.combo)
            Text(renderCurrentUnit)
                .font(.system(size: unitFontSize, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .center)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Duo.snow)
                        .shadow(color: vm.flashWrong ? Duo.red.opacity(0.35) : Duo.border,
                                radius: 0, x: 0, y: 3)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(vm.flashWrong ? Duo.red : Duo.border, lineWidth: 2)
                        )
                        .animation(.easeOut(duration: 0.15), value: vm.flashWrong)
                )
            HStack(spacing: 20) {
                ForEach(Array(upcomingUnits.enumerated()), id: \.offset) { _, unit in
                    Text(unit)
                        .font(.system(size: 18, design: .monospaced))
                        .foregroundStyle(Duo.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    /// 句子单元较长时自动缩小字号
    private var unitFontSize: CGFloat {
        let len = vm.engine.currentUnit?.count ?? 0
        if len > 36 { return 24 }
        if len > 24 { return 30 }
        return 44
    }

    private var wordIndexLabel: String {
        let engine = vm.engine
        if engine.isFinished { return "完成！" }
        return "第 \(min(engine.unitIndex + 1, engine.units.count)) / \(engine.units.count) 单元"
    }

    /// 当前单元富文本：严格模式已打绿；宽松模式对绿错红；
    /// 下一字符蓝（下划线+浅底=光标感）、剩余灰
    private var renderCurrentUnit: AttributedString {
        renderUnitText(fontSize: unitFontSize)
    }

    private func renderUnitText(fontSize: CGFloat) -> AttributedString {
        guard let unit = vm.engine.currentUnit else {
            return AttributedString("🎉")
        }
        var str = AttributedString()
        if vm.mode == .freeTyping {
            for typed in vm.engine.typedChars {
                var seg = highlight(String(typed.char), fontSize: fontSize,
                                    color: typed.correct ? Duo.green : Duo.red)
                if !typed.correct {
                    seg.backgroundColor = Duo.red.opacity(0.12)
                }
                str.append(seg)
            }
        } else {
            str.append(highlight(String(unit.prefix(vm.engine.charIndex)), fontSize: fontSize, color: Duo.green))
        }
        if let expected = vm.engine.expected {
            var next = highlight(String(expected), fontSize: fontSize, color: Duo.blue, bold: true)
            next.underlineStyle = .single
            next.backgroundColor = Duo.blue.opacity(0.12)
            str.append(next)
            let remaining = unit.suffix(max(0, unit.count - vm.engine.charIndex - 1))
            str.append(highlight(String(remaining), fontSize: fontSize, color: Duo.dim.opacity(0.5)))
        }
        return str
    }

    private func highlight(_ text: String, fontSize: CGFloat, color: Color, bold: Bool = false) -> AttributedString {
        var str = AttributedString(text)
        str.foregroundColor = color
        if bold { str.font = .system(size: fontSize + 4, weight: .bold, design: .monospaced) }
        return str
    }

    private var upcomingUnits: [String] {
        let engine = vm.engine
        let start = min(engine.unitIndex + 1, engine.units.count)
        return (start..<engine.units.count).prefix(4).map { engine.units[$0] }
    }
}

// MARK: - 自由练习（无关卡记档，仅累计统计）

struct FreePracticeView: View {
    @Environment(AppModel.self) private var appModel

    enum FreeMode: String, CaseIterable, Identifiable {
        case homeRow = "主键行"
        case topRow = "上排键"
        case bottomRow = "下排键"
        case common = "常用词"
        case pairs = "键位组合"
        var id: String { rawValue }
    }

    // 记住上次选择：内容 / 玩法 / 容错
    @State private var mode: FreeMode = FreeMode(rawValue: UserDefaults.standard.string(forKey: "TypingLand.freeMode") ?? "") ?? .homeRow
    @State private var game: GameKind = GameKind(rawValue: UserDefaults.standard.string(forKey: "TypingLand.freeGame") ?? "") ?? .plain
    @State private var tolerance: Bool = UserDefaults.standard.bool(forKey: "TypingLand.freeTolerance")
    /// 导入的自定义文本单元；非空时出现“我的文本”入口
    @State private var importedUnits: [String]?
    @State private var useImported = false
    @State private var importError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("内容", selection: $mode) {
                    ForEach(FreeMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 360)
                .disabled(useImported)

                if let imported = importedUnits {
                    Button {
                        useImported.toggle()
                    } label: {
                        Label("我的文本 · \(imported.count) 词", systemImage: "doc.text")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(useImported ? .white : Duo.blue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(useImported ? Duo.blue : Duo.blue.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }

                Picker("容错", selection: $tolerance) {
                    Text("严格（错了重打）").tag(false)
                    Text("宽松（错了继续）").tag(true)
                }
                .pickerStyle(.menu)
                .frame(width: 190)
                .help("严格：打错须重打；宽松：标红继续，结算统一统计")

                Picker("玩法", selection: $game) {
                    ForEach(GameKind.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.menu)
                .frame(width: 150)
                .help("选择练习时的游戏形式")

                Button {
                    importText()
                } label: {
                    Label("导入文本…", systemImage: "square.and.arrow.down")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                }
                .buttonStyle(.bordered)
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)

            if let importError {
                Text(importError)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Duo.red)
                    .padding(.bottom, 8)
            }

            PracticeView(plan: currentPlan) { result, diagnostics in
                appModel.recordFree(result, diagnostics: diagnostics)
            }
            .id(planKey)   // 切换内容/形式/容错/导入时整体重建
            .onChange(of: mode) { _, v in UserDefaults.standard.set(v.rawValue, forKey: "TypingLand.freeMode") }
            .onChange(of: game) { _, v in UserDefaults.standard.set(v.rawValue, forKey: "TypingLand.freeGame") }
            .onChange(of: tolerance) { _, v in UserDefaults.standard.set(v, forKey: "TypingLand.freeTolerance") }
        }
    }

    private var planKey: String {
        "\(useImported ? "imported" : mode.rawValue)-\(game.rawValue)-\(tolerance)-\(importedUnits?.count ?? 0)"
    }

    // MARK: 文本导入

    private func importText() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选择要练习的文本文件（.txt / .md）"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let units = TextImport.parse(text)
            guard !units.isEmpty else {
                importError = "没有可练习的内容（需要 ASCII 单词，每词 ≤ 14 字符）"
                return
            }
            importError = nil
            importedUnits = units
            useImported = true
        } catch {
            importError = "读取失败：\(error.localizedDescription)"
        }
    }

    private var currentPlan: SessionPlan {
        let sets = appModel.curriculum.wordSets
        let units: [String]
        let subtitle: String
        if useImported, let imported = importedUnits {
            units = imported
            subtitle = "我的文本"
        } else {
            switch mode {
            case .homeRow: units = CurriculumStore.session(from: sets["homeShort"] ?? [], count: 15)
            case .topRow: units = CurriculumStore.session(from: (sets["topShort"] ?? []) + (sets["topMix"] ?? []), count: 15)
            case .bottomRow: units = CurriculumStore.session(from: (sets["bottomShort"] ?? []) + (sets["bottomMix"] ?? []), count: 15)
            case .common: units = CurriculumStore.session(from: (sets["commonBasic"] ?? []) + (sets["commonMid"] ?? []), count: 15)
            case .pairs: units = (0..<15).map { _ in
                String((0..<2).map { _ in CurriculumStore.baseKeys.randomElement()! })
            }
            }
            subtitle = mode.rawValue
        }
        return SessionPlan(title: "自由练习",
                           subtitle: subtitle,
                           units: units,
                           goals: StageGoals(),
                           stageId: nil,
                           game: game,
                           mode: tolerance ? .freeTyping : .blockOnError)
    }
}

// MARK: - 统计面板（多邻国统计瓦片）

struct StatsPanel: View {
    let engine: TypingEngine
    let goals: StageGoals

    var body: some View {
        // TimelineView 每秒刷新，实时重算引擎统计
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let s = engine.liveStats()
            // 未开始击键时显示“—”，避免一排 0 像坏了
            let started = s.keystrokes > 0
            VStack(spacing: 10) {
                DuoStatTile(icon: "hare.fill",
                            value: started ? "\(Int(s.rollingCPM.rounded()))" : "—",
                            label: "即时 CPM",
                            color: Duo.blue)
                DuoStatTile(icon: "book.fill",
                            value: started ? "\(Int(s.rollingWPM.rounded()))" : "—",
                            label: "即时 WPM",
                            color: Duo.green)
                DuoStatTile(icon: "speedometer",
                            value: started ? "\(Int(s.overallCPM.rounded()))" : "—",
                            label: "全程 CPM · 目标 \(goals.cpmMax)",
                            color: s.overallCPM >= Double(goals.cpmMax) ? Duo.green : Duo.orange)
                HStack(spacing: 12) {
                    DuoStatTile(icon: "target",
                                value: started ? accuracyText(s.accuracy) : "—",
                                label: "准确率", color: Duo.green)
                    DuoStatTile(icon: "xmark.circle", value: "\(s.wrong)",
                                label: "误击", color: Duo.red)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("误击键 TOP 3")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.dim)
                            .textCase(.uppercase)
                        Spacer()
                        Text("用时 \(timeText(s.elapsed))")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Duo.dim)
                    }
                    if s.mistypes.isEmpty {
                        Text("暂无误击 ✨")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Duo.green)
                    } else {
                        let maxCount = s.mistypes.first?.1 ?? 1
                        ForEach(s.mistypes.prefix(3), id: \.0) { char, count in
                            HStack(spacing: 8) {
                                Text("“\(char)”")
                                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(Duo.text)
                                    .frame(width: 30, alignment: .leading)
                                GeometryReader { proxy in
                                    Capsule()
                                        .fill(Duo.red.opacity(0.75))
                                        .frame(width: proxy.size.width * CGFloat(count) / CGFloat(maxCount),
                                               height: 8, alignment: .leading)
                                }
                                .frame(height: 8)
                                Text("\(count)")
                                    .font(.system(size: 10, weight: .bold)).monospacedDigit()
                                    .foregroundStyle(Duo.dim)
                            }
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Duo.border, lineWidth: 2))
            }
            .frame(width: 250)
        }
    }

    private func accuracyText(_ a: Double) -> String { "\(Int((a * 100).rounded()))%" }
    private func timeText(_ t: TimeInterval) -> String {
        String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
    }
}

// MARK: - 结算弹层

struct ResultSheet: View {
    let result: SessionResult?
    let outcome: SessionOutcome?
    let stageMode: Bool
    let onRetry: () -> Void
    let onExit: () -> Void

    /// 已弹出的星星数（逐颗弹出动画）
    @State private var starsShown = 0

    var body: some View {
        VStack(spacing: 20) {
            Text("练习完成！")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.green)

            // 星级逐颗弹出
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: (result?.stars ?? 0) > i ? "star.fill" : "star")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(Duo.yellow)
                        .scaleEffect(i < starsShown ? 1 : 0.1)
                        .opacity(i < starsShown ? 1 : 0)
                        .animation(.spring(response: 0.3, dampingFraction: 0.55), value: starsShown)
                }
            }
            .task {
                let total = result?.stars ?? 0
                for i in 1...max(total, 1) {
                    try? await Task.sleep(for: .milliseconds(220))
                    starsShown = min(i, total)
                }
            }

            // 彩色统计瓦片
            if let r = result {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        DuoStatTile(icon: "speedometer", value: "\(Int(r.cpm.rounded()))",
                                    label: "CPM", color: Duo.blue)
                        DuoStatTile(icon: "textformat.abc", value: "\(Int(r.wpm.rounded()))",
                                    label: "WPM", color: Duo.green)
                        DuoStatTile(icon: "target", value: "\(Int((r.accuracy * 100).rounded()))%",
                                    label: "准确率", color: Duo.green)
                    }
                    HStack(spacing: 12) {
                        DuoStatTile(icon: "checkmark.circle", value: "\(r.correct)",
                                    label: "正确", color: Duo.purple)
                        DuoStatTile(icon: "xmark.circle", value: "\(r.wrong)",
                                    label: "误击", color: Duo.red)
                        DuoStatTile(icon: "clock", value: String(format: "%d:%02d", Int(r.duration) / 60, Int(r.duration) % 60),
                                    label: "用时", color: Duo.orange)
                    }
                }
            }

            // 记录刷新 / 升级 / 新徽章
            if let o = outcome, stageMode {
                VStack(spacing: 10) {
                    if o.improved && o.previousBest > 0 {
                        Label("刷新纪录！此前最佳 ★\(o.previousBest)", systemImage: "arrow.up.circle.fill")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Duo.green)
                    }
                    if o.newLevel > o.oldLevel {
                        Label("升级！Lv.\(o.oldLevel) → Lv.\(o.newLevel)", systemImage: "level.fill")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.orange)
                    }
                    ForEach(o.newBadges) { badge in
                        HStack(spacing: 8) {
                            Image(systemName: badge.icon)
                                .foregroundStyle(Duo.yellow)
                            Text(badge.name).font(.system(size: 13, weight: .heavy, design: .rounded))
                                .foregroundStyle(Duo.text)
                            Text(badge.detail)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Duo.dim)
                        }
                    }
                }
            }

            if stageMode {
                Button("继续", action: onExit)
                    .buttonStyle(DuoButtonStyle(color: Duo.green, edge: Duo.greenEdge))
                    .keyboardShortcut(.defaultAction)
                Button("再来一局", action: onRetry)
                    .buttonStyle(DuoSecondaryButtonStyle())
            } else {
                Button("再来一局", action: onRetry)
                    .buttonStyle(DuoButtonStyle(color: Duo.green, edge: Duo.greenEdge))
                    .keyboardShortcut(.defaultAction)
                Button("返回", action: onExit)
                    .buttonStyle(DuoSecondaryButtonStyle())
            }
        }
        .padding(32)
        .frame(width: 560)
        .background(Duo.bg)
    }
}
