import SwiftUI
import Carbon.HIToolbox
import TypeStarCore

// MARK: - 练习场 ViewModel

@MainActor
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
    /// 词书练习形式（非词书课时 = .seeWord 且无提示，行为与普通打字卡一致）
    let drill: VocabDrill
    /// 逐单元学习提示（词书课时才有值）
    let unitHints: [String: WordMeta]?
    /// 当前单元的学习提示（释义/音标/例句）
    var currentMeta: WordMeta? {
        guard let unit = engine.currentUnit else { return nil }
        return unitHints?[unit]
    }
    /// 本局逐词错误计数（生词本数据源；例句模式不归属到词）
    private(set) var wordMistakes: [String: Int] = [:]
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
    /// 基准测试限时（秒）；非 nil 时首键后开始倒计时，到点提前结算
    private(set) var benchmarkLimit: TimeInterval?
    /// 倒计时任务。用 [weak self] 驱动：VM 释放后 250ms 内自动退出，
    /// 生命周期内不需要在 deinit 里 cancel（deinit 无法触碰 MainActor 隔离的存储）
    private var benchmarkTask: Task<Void, Never>?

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
        drill = plan.drill
        unitHints = plan.unitHints
        benchmarkLimit = plan.benchmarkLimit
        if benchmarkLimit != nil {
            armBenchmark()
        }
    }

    /// 重开一局（同一组单元、同一目标、同一验证模式）
    func restart() {
        benchmarkTask?.cancel()
        engine = TypingEngine(units: engine.units, goals: goals, mode: mode)
        combo = 0
        lastPress = nil
        wordMistakes = [:]
        if drill == .dictation, let unit = engine.currentUnit {
            WordSpeaker.shared.speak(unit)
        }
        if benchmarkLimit != nil {
            armBenchmark()
        }
        version += 1
    }

    /// 基准测试倒计时：首键起算（0.25s 粒度），暂停（失焦）与结束都停止折算，到点提前结算
    private func armBenchmark() {
        guard let limit = benchmarkLimit else { return }
        benchmarkTask = Task { [weak self] in
            var remaining = limit
            while remaining > 0 {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                guard !self.engine.isFinished else { return }
                if self.engine.hasStarted, !self.engine.isPaused {
                    remaining -= 0.25
                }
            }
            guard let self, !Task.isCancelled, let result = self.engine.finish(),
                  case .sessionCompleted(let session) = result else { return }
            SoundEngine.shared.play(.sessionComplete(stars: session.stars))
            self.onFinish?(session)
            self.version += 1
        }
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
        let bigrams = engine.bigramTallies.mapValues(\.persisted)
        return SessionDiagnostics(confusionPairs: engine.mistypedPairs,
                                  keyMistypes: keyMistypes,
                                  fingerErrors: fingerErrors,
                                  fingerHits: fingerHits,
                                  bigramHistogram: bigrams,
                                  wordMistakes: wordMistakes)
    }

    /// 处理一次按键；command/option 组合键放行（均不参与计分）
    func handle(_ press: KeyPress) -> KeyPress.Result {
        guard !engine.isFinished,
              !press.modifiers.contains(.command),
              !press.modifiers.contains(.option) else { return .ignored }

        // 退格/前删必须显式接管，绝不能当普通字符流进计分输入。实测 macOS 的
        // onKeyPress 把 ⌫ 映射为 other("\u{7F}") 而非 .delete（⌦ 是私用区 U+F728），
        // 只判 press.key == .delete 会漏——漏掉的后果是退格被当成一次"打错"：
        // 宽松模式推进光标吃掉占位格、严格模式白扣误击，还污染误击键 TOP3 与生词本。
        // 行为：宽松模式回退一位让用户改错（backspace 内部保证统计不回滚、不跨词）；
        // 严格模式打错不推进、屏上永远是正确前缀，退格无事可做，静默吞掉即可。
        let first = press.characters.first
        if press.key == .delete || first == "\u{7F}" || first == "\u{F728}" {
            backspace()
            return .handled
        }

        // 只接受实际产生的可打印字符：方向键/F 键等按键 characters 为空，而 key.character
        // 是私用区标量（U+F700 等）——回退到它会把导航键计成误击、清掉连击
        guard let char = first, Self.isTypableText(char),
              !char.isWhitespace || char == " " else { return .ignored }

        submit(char)
        return .handled
    }

    /// 可打印文本字符：排除控制标量（U+0000…U+001F、DEL U+7F）与私用区标量
    /// （U+E000…U+F8FF，⌦ 的 U+F728、方向键的 U+F700 等都落在这里）。
    /// 这些"看不见的键"一旦混进 input()，宽松模式会推进光标吃掉占位格，
    /// 误击统计/生词本也会被污染，且用户完全看不出发生了什么
    static func isTypableText(_ char: Character) -> Bool {
        guard char.unicodeScalars.count == 1, let scalar = char.unicodeScalars.first else { return false }
        return scalar.value >= 0x20 && scalar.value != 0x7F
            && !(0xE000...0xF8FF).contains(scalar.value)
    }

    /// 退格入口：宽松模式回退一位并刷新界面；严格模式无可回退，静默吞掉
    /// （不刷版本号，避免无意义重渲染）
    func backspace() {
        if engine.backspace() { version += 1 }
    }

    /// 处理一个已过滤的输入字符（物理按键与 DEBUG 自动打字共用入口）
    func submit(_ char: Character) {
        // input 前快照：宽松模式打错会推进，之后 currentUnit/expected 都可能已变
        let expectedBefore = engine.expected
        let unitAtInput = engine.currentUnit
        let result = engine.input(char)
        // 误击不只发生在 .wrong：宽松模式下打错的收尾键会随 .unitCompleted /
        // .sessionCompleted 返回——反馈与生词本记账必须按"这一键是否打错"统一判断
        let wasWrong = result != nil && char != expectedBefore
        // 记录物理按键供键盘闪烁反馈
        if result != nil, let physical = layout.physicalKey(for: char)?.key {
            lastPress = (physical, !wasWrong)
            pressVersion += 1
        }
        if wasWrong {
            combo = 0
            flashWrong = true
            // 词书练习：打错的词记入生词本（例句模式不归属到词）。
            // 用 input 前的快照归属，收尾键打错时引擎已切到下一个词也不能记串
            if drill != .sentence, unitHints != nil, let unit = unitAtInput {
                wordMistakes[unit, default: 0] += 1
            }
            if !char.isASCII { imeWarning = true }
            SoundEngine.shared.play(.wrong)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                flashWrong = false
            }
        }
        switch result {
        case .correct:
            combo += 1
            // 里程碑那一下由琶音独自发声：琶音本身就是更强的一次「正确」反馈，
            // 叠在按键音上只会两音同帧打架（旧版听感混浊）
            if combo % 10 == 0 {
                SoundEngine.shared.play(.comboMilestone)
            } else {
                SoundEngine.shared.play(.correct(streak: combo))
            }
        case .unitCompleted where !wasWrong:
            combo += 1
            SoundEngine.shared.play(.unitComplete(game))
        case .sessionCompleted(let session):
            SoundEngine.shared.play(.sessionComplete(stars: session.stars))
            onFinish?(session)
        default:
            break
        }
        if let result { onEvent?(result, engine) }
        version += 1
    }
}

// MARK: - 练习场视图（课程关卡 / 自由练习共用）

/// 整体主线程隔离：vm 与 @State 只会在 UI 事件（按键/焦点/计时 Task）里被触碰
@MainActor
struct PracticeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    let plan: SessionPlan
    /// 结算层「下一关/下一课」直达按钮文案（nil = 无下一站，不显示）
    var nextLabel: String? = nil
    /// 点击直达按钮：由入口把导航栈顶的练习目的地替换为下一站计划
    var onNext: (() -> Void)? = nil
    let onSessionEnd: (SessionResult, SessionDiagnostics?) -> SessionOutcome?

    @State private var vm: ArenaViewModel
    @FocusState private var focused: Bool
    @State private var showResult = false
    @State private var outcome: SessionOutcome?
    /// 已开打后退出需确认（误触 Esc 丢整局太伤）
    @State private var confirmExit = false
    #if DEBUG
    /// autoplay 结算后自动触发「下一关」直达的信号（经 onChange 中转拿最新闭包）
    @State private var diagFireNext = false
    #endif
    @State private var gameScene: TypingGameScene?
    /// 跨局键位掌握度热力（进场时算一次；局中不重算，避免练习时热力图乱跳）
    @State private var masteryLevels: [Character: MasteryLevel] = [:]
    /// 系统输入源切换监视（切回英文 → 提示条自动收起）
    @State private var imeMonitor = InputSourceMonitor.shared

    init(plan: SessionPlan,
         nextLabel: String? = nil,
         onNext: (() -> Void)? = nil,
         onSessionEnd: @escaping (SessionResult, SessionDiagnostics?) -> SessionOutcome?) {
        self.plan = plan
        self.nextLabel = nextLabel
        self.onNext = onNext
        self.onSessionEnd = onSessionEnd
        _vm = State(initialValue: ArenaViewModel(plan: plan))
    }

    var body: some View {
        // 引擎是普通类不被 Observable 追踪：显式读版本号注册依赖，保证每键必刷
        let _ = vm.version
        VStack(spacing: 0) {
            header
            // 纵向可滚动兜底：内容超过一屏时滚动；比一屏矮时（大窗口常态）
            // 整块内容竖向居中，不再顶着上沿留一截空底
            GeometryReader { geo in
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
                                         // 看义打词/听写不亮下一键提示，否则照着键盘"抄"词失去回忆价值
                                         expected: vm.drill.hidesKeyHint ? nil : vm.engine.expected,
                                         press: vm.lastPress.map { (key: $0.key, correct: $0.correct, version: vm.pressVersion) },
                                         mastery: masteryLevels)
                        }
                        StatsPanel(engine: vm.engine, goals: plan.goals)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height, alignment: .center)
                }
            }
            // 输入法提示浮动在内容上方而非推挤布局：练习区纵向已按一屏排满，
            // 推挤会把键盘空格行挤出窗口（键盘是打字时必须始终可见的教学层）。
            // 锚在底部而非顶部：旧版横跨全窗宽、正好压住「第 x/x 单元」标签、
            // 打字卡上缘和右侧「即时 CPM」卡，黄框撞白卡像界面坏了；常规窗口下
            // 键盘下方正好是留白区，toast 零遮挡。极端小窗可能轻碰键盘图例
            // （静态参考层），可接受。转场从底部滑入，与锚点一致。
            .overlay(alignment: .bottom) {
                if vm.imeWarning {
                    // 限宽 720 居中浮动：全宽会变成"页脚条"，宽窗下确认按钮
                    // 离提示文案太远；窄窗也不至于挤压文案
                    imeBanner
                        .frame(minWidth: 480, maxWidth: 720)
                        .padding(.bottom, 16)
                }
            }
        }
        .background(Theme.background.ignoresSafeArea())
        // 标题栏回显课时名：推入练习场后窗口标题不再是笼统的「打字星球」
        .navigationTitle(vm.subtitle)
        // 提示条出现/自动收起时平滑推挤下方内容，不做生硬的突现突消
        .animation(.spring(response: 0.32, dampingFraction: 0.85), value: vm.imeWarning)
        .focusable(true)
        .focused($focused)
        // 焦点环只在视图顶部露出一条蓝带（左右底被窗口裁掉），像卡死的加载条；
        // 失焦状态已有遮罩提示，关掉系统焦点光晕
        .focusEffectDisabled(true)
        .onAppear {
            // 预热音频引擎：首键音效零延迟（AVAudioEngine 冷启动要创建 HAL 通道，
            // 等第一次正确键才启动会让开局第一声迟到）
            SoundEngine.shared.prepareForPlayback()
            // 局部常量 + 弱捕获：闭包存回 vm.onFinish，强捕获会成环
            // （vm→闭包→vm），每局泄漏一个 VM+SKScene 图；结算回调只会由 vm 自身触发，
            // 此时弱引用必然存活
            let model = vm
            model.onFinish = { [weak model] session in
                guard let model else { return }
                // 诊断数据必须在 restart 前收集、成绩要立即落库，这两件事不等庆祝
                let newOutcome = onSessionEnd(session, model.makeDiagnostics())
                // 场景内庆祝（彩带+横幅）先播 0.7s 再弹结算——立刻弹会把庆祝冻在半空
                //（sheet 弹出时场景被 isPaused）。期间用户可能 ⌘R 重开，引擎已不是
                // 完成态，此时放弃弹结算
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(700))
                    // 期间用户可能 ⌘R 重开，引擎已不是完成态，此时放弃弹结算
                    guard model.engine.isFinished else { return }
                    outcome = newOutcome
                    showResult = true
                }
            }
            masteryLevels = MasteryModel.masteryLevels(
                records: appModel.current?.sessionHistory ?? [])
            if plan.game != .plain, gameScene == nil, let scene = plan.game.makeScene() {
                gameScene = scene
                vm.onEvent = { result, engine in
                    scene.handle(result: result, engine: engine)
                }
                scene.bootstrap(engine: vm.engine)
            }
            // 输入法预检：IME 会把首键吞进组字窗（onKeyPress 收不到事件），
            // 等事后检测触发时孩子可能已经"打了几十键没反应"
            if currentInputSourceIsChineseIME() {
                vm.imeWarning = true
            }
            #if DEBUG
            // 诊断钩子：TYPINGLAND_DIAG_IME=1 在无中文输入法的机器上也能强制显示
            // 提示条（无头截图验证 toast 布局，与 AUTOPLAY/PUSH 钩子同款）；
            // TYPINGLAND_DIAG_WINDOW=1600x980 可指定截图窗口尺寸
            if ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_IME"] == "1" {
                vm.imeWarning = true
            }
            if let size = ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_WINDOW"],
               size.split(separator: "x").count == 2,
               let w = Double(size.split(separator: "x")[0]),
               let h = Double(size.split(separator: "x")[1]),
               let win = NSApp.windows.first(where: { $0.isVisible }) {
                win.setFrame(NSRect(x: win.frame.origin.x, y: win.frame.origin.y,
                                    width: w, height: h), display: true)
            }
            #endif
            // 听写模式：进场先读第一个词
            if vm.drill == .dictation, let unit = vm.engine.currentUnit {
                WordSpeaker.shared.speak(unit)
            }
            focused = true
        }
        .onChange(of: vm.engine.unitIndex) { _, _ in
            // 听写模式：进入新词自动朗读
            if vm.drill == .dictation, let unit = vm.engine.currentUnit, !vm.engine.isFinished {
                WordSpeaker.shared.speak(unit)
            }
        }
        .onChange(of: focused) { _, isFocused in
            vm.setPaused(!isFocused)
        }
        #if DEBUG
        // 诊断钩子：TYPINGLAND_DIAG_AUTOPLAY=fast|fail|fix 自动打字，无头验证游戏中态与结算页。
        // fast 每键都对（速度达标 → 满星）；fail 每键先错一个再打对（准确率不过门槛 → 0 星）；
        // fix 每键先打错→退格→重打对（验证退格链路：词面无红字、误击统计照记、词正常收尾）。
        // 间隔 140ms > 引擎 100ms 防抖阈值，避免同字符连击被忽略
        .task {
            let mode = ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_AUTOPLAY"]
            guard mode == "fast" || mode == "fail" || mode == "fix" else { return }
            try? await Task.sleep(for: .seconds(1))
            vm.setPaused(false)
            while !vm.engine.isFinished {
                if let expected = vm.engine.expected {
                    let wrong: Character = expected == "q" ? "j" : "q"
                    if mode == "fail" { vm.submit(wrong) }
                    if mode == "fix" {
                        vm.submit(wrong)
                        vm.backspace()
                    }
                    // 错误键可能把上一词打满推进到下一词：stale expected 会变成真实
                    // 误击污染验证画面，提交前重取当前期望字符
                    if let fresh = vm.engine.expected { vm.submit(fresh) }
                }
                try? await Task.sleep(for: .milliseconds(140))
            }
            // 结算层弹出后自动点一次「下一关」直达：无头验证换关链路
            // （结算层收起 → 导航栈顶目的地换成下一站 → 新练习场从零开局）。
            // 经 diagFireNext + onChange 中转，确保拿到成绩入账后的最新 onNext；
            // 无下一站时 onNext 为 nil，触发也无副作用
            try? await Task.sleep(for: .seconds(3))
            diagFireNext = showResult
        }
        #endif
        // 用户按 ⌃空格 切回英文输入法 → 提示条自动收起，不必再点"知道了"
        .onChange(of: imeMonitor.changeTick) { _, _ in
            dismissIMETipIfSwitchedBack()
        }
        .onTapGesture { focused = true }
        .onKeyPress(.escape) {
            // Esc 退出练习：课程/训练是 NavigationStack push（弹回启动页），
            // 生词本复习是 sheet（收起）。所有练习入口都可退，不再有"内嵌无处可退"的形态。
            // 已开打的局面先确认——误触 Esc 丢掉整局太伤；未开始/已结束直接退
            guard !showResult else { return .ignored }
            if vm.engine.hasStarted && !vm.engine.isFinished {
                confirmExit = true
            } else {
                dismiss()
            }
            return .handled
        }
        .onKeyPress(.tab) {
            if vm.drill == .dictation, let unit = vm.engine.currentUnit, !vm.engine.isFinished {
                WordSpeaker.shared.speak(unit)
                return .handled
            }
            return .ignored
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
                            .foregroundStyle(.white)
                        Text("离开时计时已冻结")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.75))
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
                .transition(.opacity)
                .animation(.easeOut(duration: 0.15), value: focused)
            }
        }
        .sheet(isPresented: $showResult) {
            ResultSheet(result: vm.engine.result, outcome: outcome, stageMode: plan.stageId != nil,
                        goals: plan.stageId != nil ? plan.goals : nil,
                        nextLabel: nextLabel,
                        // 先收结算层再换路径：入口会把导航栈顶的练习目的地整个换掉，
                        // 本视图（连同场景与引擎）随之销毁，无需也不能 restart 旧局
                        onNext: {
                            showResult = false
                            onNext?()
                        }) {
                showResult = false
                vm.restart()
                gameScene?.bootstrap(engine: vm.engine)
                focused = true
            } onExit: {
                showResult = false
                dismiss()
            }
        }
        // 结算层盖住画面时暂停场景：repeatForever 动画照跑会以 60fps 白耗电
        .onChange(of: showResult) { _, showing in
            gameScene?.isPaused = showing
            #if DEBUG
            // stderr：stdout 重定向到文件时按块缓冲，进程被杀会整段丢失。
            // nextLabel 必须在这里读：onChange 闭包随每次 body 求值刷新，
            // 拿到的是成绩入账（星级解锁下一关）之后的最新值
            if showing, ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_AUTOPLAY"] != nil {
                FileHandle.standardError.write(
                    ("[diag] 结算层弹出 stars=\(vm.engine.result?.stars ?? -1) nextLabel=\(nextLabel ?? "无")\n")
                        .data(using: .utf8)!)
            }
            #endif
        }
        #if DEBUG
        // autoplay 的自动点「下一关」走这里：onChange 闭包拿的是最新 onNext
        //（task 里直接读属性会拿到进场时捕获的旧值）
        .onChange(of: diagFireNext) { _, fire in
            guard fire else { return }
            showResult = false
            onNext?()
        }
        #endif
        // 墙钟对账（丢角色兜底）：换词状态本应全同步，但真机上出现过事件链/渲染
        // 停摆导致地鼠藏起来就不再出现。每 0.5s 核对一次，发现场景落后于引擎就
        // 立即补渲染——主体缺席超过半秒在机制上不再可能
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !vm.engine.isFinished, let scene = gameScene else { continue }
                if scene.lastRenderedUnitIndex != vm.engine.unitIndex {
                    scene.renderCurrent(vm.engine)
                }
            }
        }
        .confirmationDialog("退出练习？", isPresented: $confirmExit, titleVisibility: .visible) {
            Button("退出（本局不保存）", role: .destructive) { dismiss() }
            Button("继续练习", role: .cancel) { focused = true }
        } message: {
            Text("这一局还没有打完，退出后成绩不会记录。")
        }
    }

    // MARK: 游戏区（SpriteKit）

    private var gameArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 目标词只在游戏场景里展示（苹果/敌人/气球上），键盘蓝键提示下一键，不再重复；
            // 词数计数归顶栏，连击火焰挂场景右上角
            if let gameScene {
                GameHostView(scene: gameScene)
                    .frame(height: 272)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Duo.border, lineWidth: 2))
                    .overlay(alignment: .topTrailing) { comboAnchor }
            }
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    /// 连击火焰 chip 的挂点（游戏场景 / 打字卡右上角 overlay 用）：
    /// 出现、消失与数字跳变都随连击数平滑过渡
    @ViewBuilder
    private var comboAnchor: some View {
        comboChip
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: vm.combo)
            .padding(10)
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

    /// 中文输入法提示 toast：实心黄底 + 硬阴影唇边（设计系统的"必须处理"警示层级，
    /// 区别于半透明信息条）。切回英文输入法后自动收起（见 dismissIMETipIfSwitchedBack），
    /// "知道了"只是不等切换时的手动通道
    private var imeBanner: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Duo.snow)
                Image(systemName: "globe")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Duo.orange)
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("建议切换到英文输入法（⌃ 空格）")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                Text("中文输入法会拦截按键，导致打了没反应；切回英文后这条提示会自动消失")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.text.opacity(0.72))
            }
            Spacer(minLength: 12)
            Button {
                vm.imeWarning = false
                focused = true
            } label: {
                Text("知道了")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Duo.snow))
                    .overlay(Capsule().strokeBorder(Duo.yellowEdge.opacity(0.55), lineWidth: 1.5))
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Duo.yellow)
                .shadow(color: Duo.yellowEdge, radius: 0, x: 0, y: 3)
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// 输入源变化后复检：已不在中文 IME 就自动收起横幅。
    /// 通知到达瞬间 TIS 的当前源属性偶尔还没翻转，0.4s 后兜底再查一次。
    private func dismissIMETipIfSwitchedBack() {
        guard vm.imeWarning else { return }
        func check() {
            guard vm.imeWarning, !currentInputSourceIsChineseIME() else { return }
            vm.imeWarning = false   // 容器上的 animation(value:) 负责平滑收起
            focused = true
        }
        check()
        // @Sendable 闭包不继承 MainActor 隔离，用 Task 挂主线程等 0.4s 兜底复查
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            check()
        }
    }

    // 顶栏：左=课时身份（弹性宽，超长截断），中=词数计数 + 进度条，右=重开/退出。
    // 旧版标题钉死 190pt：长书名（"初中词汇 1600 · List 2"）与进度条零间隙互挤；
    // 「第 x/x 词」又浮在练习区左上角，成了第三块抢注意力的小字。
    // 现在进度信息（计数+条）归为一组，操作归右侧实体按钮，左中右三段各管一件事。
    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(vm.title)
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(vm.subtitle)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: 340, alignment: .leading)
            .layoutPriority(1)

            // 词数计数与进度条是一体的：条给"比例"，计数给"还剩几个"的精确值，
            // 两者相邻互相注解（monospacedDigit 保证 9→10 跳变时宽度不抖）
            Text(wordIndexLabel)
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Duo.dim)
                .fixedSize()

            DuoProgress(value: vm.engine.progressFraction)

            Button {
                vm.restart()
                gameScene?.bootstrap(engine: vm.engine)
                focused = true
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(DuoIconButtonStyle())
            .help("重新开始 (⌘R)")
            .keyboardShortcut("r", modifiers: .command)

            Button {
                if vm.engine.hasStarted && !vm.engine.isFinished {
                    confirmExit = true
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(DuoIconButtonStyle())
            .help("退出练习 (Esc)")
        }
        .padding(.horizontal, 24)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    // 打字区：白卡 + 当前单元（纯打字模式没有场景，卡片就是目标展示）
    // 词书模式在卡上方加学习提示栏：看词打字=辅助行；看义打词/听写=中文提示即题目。
    // 词数计数已归顶栏，连击火焰挂打字卡右上角
    private var typingArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            vocabHintBar
            Text(renderCurrentUnit)
                .font(.system(size: unitFontSize, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .center)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Duo.snow)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(vm.flashWrong ? Duo.red : Duo.border, lineWidth: 2)
                        )
                        .animation(.easeOut(duration: 0.15), value: vm.flashWrong)
                )
                .overlay(alignment: .topTrailing) { comboAnchor }
            if !vm.drill.hidesTarget {
                // 后续单元预览；看义打词/听写隐藏（避免剧透后面的词）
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
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    // MARK: 词书提示栏

    /// 学习提示：看词打字/例句为暗色辅助行；看义打词/听写为醒目题面（中文释义 + 音标 + 🔊）
    @ViewBuilder
    private var vocabHintBar: some View {
        if let meta = vm.currentMeta,
           meta.translation != nil || meta.phonetic != nil || vm.drill == .dictation {
            let prominent = vm.drill.hidesTarget
            HStack(spacing: 14) {
                VStack(alignment: .center, spacing: 4) {
                    if let trans = meta.translation, !trans.isEmpty {
                        Text(trans)
                            .font(.system(size: prominent ? 22 : 13,
                                          weight: prominent ? .heavy : .bold,
                                          design: .rounded))
                            .foregroundStyle(prominent ? Duo.text : Duo.dim)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                    if let phone = meta.phonetic, !phone.isEmpty {
                        Text("/\(phone)/")
                            .font(.system(size: prominent ? 15 : 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(Duo.blue)
                    }
                }
                .frame(maxWidth: .infinity)
                speakerButton
            }
            .padding(.horizontal, prominent ? 20 : 4)
            .padding(.vertical, prominent ? 12 : 0)
            .frame(maxWidth: .infinity)
            .background(prominent
                        ? RoundedRectangle(cornerRadius: 14).fill(Duo.blue.opacity(0.08))
                          .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Duo.blue.opacity(0.35), lineWidth: 2))
                        : nil)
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
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.blue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Duo.blue.opacity(0.12)))
                    }
                }
                .foregroundStyle(Duo.blue)
                .scaleEffect(WordSpeaker.shared.isSpeaking ? 1.12 : 1.0)
                .animation(.easeInOut(duration: 0.2), value: WordSpeaker.shared.isSpeaking)
            }
            .buttonStyle(.plain)
            .help(vm.drill == .dictation ? "重新朗读 (Tab)" : "朗读单词")
        }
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
        let noun = vm.drill == .sentence ? "句" : "词"
        if engine.isFinished { return "完成！" }
        if vm.unitHints != nil {
            return "第 \(min(engine.unitIndex + 1, engine.units.count)) / \(engine.units.count) \(noun)"
        }
        return "第 \(min(engine.unitIndex + 1, engine.units.count)) / \(engine.units.count) 单元"
    }

    /// 当前单元富文本：严格模式已打绿；宽松模式对绿错红；
    /// 下一字符蓝（下划线+浅底=光标感）、剩余灰；
    /// 看义打词/听写不显示目标词——已打字符 + 占位下划线
    private var renderCurrentUnit: AttributedString {
        if vm.drill.hidesTarget {
            return renderHiddenUnit(fontSize: unitFontSize)
        }
        return renderUnitText(fontSize: unitFontSize)
    }

    /// 占位渲染：已打字符对绿错红，未打部分只有 "_" 光标（不泄露字母）
    private func renderHiddenUnit(fontSize: CGFloat) -> AttributedString {
        guard let unit = vm.engine.currentUnit else {
            return AttributedString("🎉")
        }
        var str = AttributedString()
        for typed in vm.engine.typedChars {
            var seg = highlight(String(typed.char), fontSize: fontSize,
                                color: typed.correct ? Duo.green : Duo.red)
            if !typed.correct {
                seg.backgroundColor = Duo.red.opacity(0.12)
            }
            str.append(seg)
        }
        let remaining = unit.count - vm.engine.typedChars.count
        if remaining > 0 {
            var cursor = highlight("_", fontSize: fontSize, color: Duo.blue, bold: true)
            cursor.underlineStyle = .single
            str.append(cursor)
            if remaining > 1 {
                str.append(highlight(String(repeating: "_", count: remaining - 1),
                                     fontSize: fontSize, color: Duo.dim.opacity(0.45)))
            }
        }
        return str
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

// MARK: - 输入法检测

/// 当前输入源是否为中文输入法（按语言属性判断，覆盖系统拼音/注音及搜狗、百度等第三方）。
/// 课程数据是 ASCII，IME 组字窗会吞掉首键且 SwiftUI onKeyPress 收不到任何事件。
func currentInputSourceIsChineseIME() -> Bool {
    guard let tisSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let raw = TISGetInputSourceProperty(tisSource, kTISPropertyInputSourceLanguages)
    else { return false }
    let languages = Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as? [String] ?? []
    return languages.contains { $0.hasPrefix("zh") }
}

/// 系统输入源切换监视：中文 IME 提示条的自动收起依赖"用户切走了"这个事件。
/// DistributedNotificationCenter 与 NotificationCenter 不互通，必须独立注册观察者；
/// 同时监听"选中源变化"（⌃空格切换）与"启用源集合变化"（设置增删输入法）两个信号。
@Observable
final class InputSourceMonitor {
    static let shared = InputSourceMonitor()
    /// 每次系统输入源变化 +1，视图层用 onChange(of:) 订阅
    private(set) var changeTick = 0

    private init() {
        let bump: (Notification) -> Void = { [weak self] _ in
            DispatchQueue.main.async { self?.changeTick += 1 }
        }
        let center = DistributedNotificationCenter.default()
        // Carbon 常量以 CFString? 桥入 Swift，先解包再转名
        for cfName in [kTISNotifySelectedKeyboardInputSourceChanged,
                       kTISNotifyEnabledKeyboardInputSourcesChanged] {
            guard let cfName else { continue }
            center.addObserver(forName: Notification.Name(cfName as String),
                               object: nil, queue: .main, using: bump)
        }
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
                DuoStatTile(icon: "character.cursor.ibeam",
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
                    DuoStatTile(icon: "xmark.circle",
                                value: started ? "\(s.wrong)" : "—",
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
                                Text(verbatim: "“\(char)”")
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
    /// 关卡目标（nil = 星级提示不带目标数值，如基准测试/导入文本）
    var goals: StageGoals? = nil
    /// 「下一关/下一课」直达按钮文案（nil = 无下一站，不显示）
    var nextLabel: String? = nil
    var onNext: (() -> Void)? = nil
    let onRetry: () -> Void
    let onExit: () -> Void

    /// 已弹出的星星数（逐颗弹出动画）
    @State private var starsShown = 0

    /// 标题按星级分档：孩子打了低星不该看到千篇一律的"练习完成！"，
    /// 也不知道差在哪 —— 副标题直接告诉他下一颗星的条件
    private var headline: (text: String, color: Color, hint: String?) {
        switch result?.stars ?? 0 {
        case 3:
            return ("太棒了！", Duo.green, nil)
        case 2:
            return ("做得好！", Duo.green, goals.map { "速度到 \($0.cpmMax) CPM 就是满星" })
        case 1:
            return ("过关！", Duo.orange, goals.map { "速度到 \($0.cpm2) CPM 再拿一星" })
        default:
            guard let r = result else { return ("继续加油！", Duo.orange, nil) }
            if let g = goals {
                if r.accuracy < g.accuracy {
                    return ("就差一点！", Duo.orange,
                            "准确率达到 \(Int((g.accuracy * 100).rounded()))% 就能拿到星星")
                }
                return ("就差一点！", Duo.orange, "速度到 \(g.cpm1) CPM 就能拿到星星")
            }
            return ("继续加油！", Duo.orange, nil)
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            // 小星压阵：满星弯眼庆祝，低星温柔陪伴（失败时刻的情绪兜底）
            VStack(spacing: 10) {
                StarMascotView(expression: (result?.stars ?? 0) >= 3 ? .proud : .gentle,
                               sparkle: (result?.stars ?? 0) >= 3)
                    .frame(width: 76, height: 76)
                Text(headline.text)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(headline.color)
                if let hint = headline.hint {
                    Text(hint)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                }
            }

            // 星级逐颗弹出（0 星不渲染这行：一排空星星 + 留白只会放大挫败感）
            if (result?.stars ?? 0) > 0 {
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
                    guard total > 0 else { return }
                    for i in 1...total {
                        try? await Task.sleep(for: .milliseconds(220))
                        starsShown = min(i, total)
                        // 每颗星配一声递升「叮」（C6→E6→G6），与弹跳动画同帧
                        SoundEngine.shared.play(.starPing(index: i - 1))
                    }
                }
            }

            // 核心三项：速度、准确率、用时（逐键明细在成长页与历史导出里看）
            if let r = result {
                HStack(spacing: 12) {
                    DuoStatTile(icon: "speedometer", value: "\(Int(r.cpm.rounded()))",
                                label: "CPM", color: Duo.blue)
                    DuoStatTile(icon: "target", value: "\(Int((r.accuracy * 100).rounded()))%",
                                label: "准确率", color: Duo.green)
                    DuoStatTile(icon: "clock",
                                value: String(format: "%d:%02d", Int(r.duration) / 60, Int(r.duration) % 60),
                                label: "用时", color: Duo.orange)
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

            if stageMode, (result?.stars ?? 0) > 0 {
                if let onNext, let nextLabel {
                    // 拿到星后最顺的下一步是继续往前打：直达下一站是主按钮
                    Button(nextLabel, action: onNext)
                        .buttonStyle(DuoButtonStyle(color: Duo.green, edge: Duo.greenEdge))
                        .keyboardShortcut(.defaultAction)
                    HStack(spacing: 12) {
                        Button("再来一局", action: onRetry)
                            .buttonStyle(DuoSecondaryButtonStyle())
                        Button("返回", action: onExit)
                            .buttonStyle(DuoSecondaryButtonStyle())
                    }
                } else {
                    Button("完成", action: onExit)
                        .buttonStyle(DuoButtonStyle(color: Duo.green, edge: Duo.greenEdge))
                        .keyboardShortcut(.defaultAction)
                    Button("再来一局", action: onRetry)
                        .buttonStyle(DuoSecondaryButtonStyle())
                }
            } else if stageMode {
                // 没拿到星：把"再来一局"提为主按钮——此刻最该做的就是再试一次
                Button("再来一局", action: onRetry)
                    .buttonStyle(DuoButtonStyle(color: Duo.green, edge: Duo.greenEdge))
                    .keyboardShortcut(.defaultAction)
                Button("返回关卡", action: onExit)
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
        .frame(width: 480)
        .background(Duo.bg)
        // 成就音接在星星落定之后（星星动画总时长 + 0.2s 缓冲），且一次结算只播
        // 最重大的一个——升级 > 徽章（与结算页视觉行序一致，避免音效堆砌）；
        // 破纪录只靠视觉行表达，不再加声。挂顶层而非星星行：0 星也可能升级/得徽章
        .task {
            let stars = result?.stars ?? 0
            try? await Task.sleep(for: .milliseconds(220 * stars + 200))
            guard let o = outcome, stageMode else { return }
            if o.newLevel > o.oldLevel {
                SoundEngine.shared.play(.levelUp)
            } else if !o.newBadges.isEmpty {
                SoundEngine.shared.play(.badgeUnlocked)
            }
        }
    }
}
