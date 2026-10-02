import SwiftUI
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
    /// 本局的严格模式容错档（重开一局沿用同一档）
    let wrongTolerance: Int

    var onFinish: ((SessionResult) -> Void)?
    var onEvent: ((KeyResult, TypingEngine) -> Void)?
    /// 打错反馈：打字卡描边/期望字符闪红、卡内文字 shake（120ms 后复位）
    var flashWrong = false
    /// 打对反馈：刚打对的字符亮白一瞬再落回叶绿（120ms 后复位）
    var flashCorrect = false
    /// 最近一次实体击键时刻（打字卡光标的「停顿 → 开始闪烁」判定）
    private(set) var lastKeyPressAt: Date?
    /// 打出非 ASCII 字符（几乎必然是中文输入法拦截了按键）时提示切换输入法
    var imeWarning = false { didSet { version += 1 } }
    /// 基准测试限时（秒）；非 nil 时首键后开始倒计时，到点提前结算
    private(set) var benchmarkLimit: TimeInterval?
    /// 倒计时任务。用 [weak self] 驱动：VM 释放后 250ms 内自动退出，
    /// 生命周期内不需要在 deinit 里 cancel（deinit 无法触碰 MainActor 隔离的存储）
    private var benchmarkTask: Task<Void, Never>?
    /// 反馈复位任务（打对/打错的 120ms 高亮窗口），重开时统一撤销
    private var flashResetTask: Task<Void, Never>?

    init(plan: SessionPlan) {
        let layoutName = AppPreferences.string(forKey: AppPreferences.keyboardLayout) ?? "KeyboardUS"
        layout = (try? KeyboardLayout.load(named: layoutName))
            ?? (try? KeyboardLayout.load(named: "KeyboardUS"))
            ?? KeyboardLayout(name: "Empty", rows: [])
        goals = plan.goals
        // 严格课时的容错档来自练习设置（宽松课时天然全推进，档位无意义）
        let tolerance = plan.mode == .blockOnError
            ? (AppPreferences.int(forKey: AppPreferences.blockTolerance) ?? 0)
            : 0
        wrongTolerance = tolerance
        engine = TypingEngine.make(units: plan.units, goals: plan.goals,
                                   mode: plan.mode, wrongTolerance: tolerance)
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
        flashResetTask?.cancel()
        engine = TypingEngine.make(units: engine.units, goals: goals, mode: mode,
                                   wrongTolerance: wrongTolerance)
        combo = 0
        lastPress = nil
        wordMistakes = [:]
        flashWrong = false
        flashCorrect = false
        lastKeyPressAt = nil
        if drill == .dictation, let unit = engine.currentUnit {
            WordSpeaker.shared.speak(unit)
        }
        if benchmarkLimit != nil {
            armBenchmark()
        }
        version += 1
    }

    /// 中途结算（退出确认的「结算已完成部分」）：以当前状态提前收卷，已打内容
    /// 走正常结算链入账——星级按完成部分的 CPM/准确率折算，档案星级取历史
    /// 最高，不会因中途收卷拉低已有成绩。未开打（无计时基线）则无事发生
    func settlePartial() {
        guard let result = engine.finish(),
              case .sessionCompleted(let session) = result else { return }
        SoundEngine.shared.play(.sessionComplete(stars: session.stars))
        onFinish?(session)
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
        lastKeyPressAt = Date()
        // 记录物理按键供键盘闪烁反馈
        if result != nil, let physical = layout.physicalKey(for: char)?.key {
            lastPress = (physical, !wasWrong)
            pressVersion += 1
        }
        if wasWrong {
            combo = 0
            flashCorrect = false
            flashWrong = true
            // 词书练习：打错的词记入生词本（例句模式不归属到词）。
            // 用 input 前的快照归属，收尾键打错时引擎已切到下一个词也不能记串
            if drill != .sentence, unitHints != nil, let unit = unitAtInput {
                wordMistakes[unit, default: 0] += 1
            }
            if !char.isASCII { imeWarning = true }
            SoundEngine.shared.play(.wrong)
            scheduleFlashReset(wrong: true)
        }
        switch result {
        case .correct:
            combo += 1
            flashWrong = false
            flashCorrect = true
            scheduleFlashReset(wrong: false)
            playKeystrokeNote()
        case .unitCompleted where !wasWrong:
            combo += 1
            if game == .appleCatch {
                // 落篮「扑通」由场景在幽灵落篮帧播放（AppleCatchScene.dropGhostApple）：
                // 起飞≠落篮，在收尾帧播会音画差 0.5s。收尾键在这里补击键音——
                // 它是全词唯一没有音符的键，恰恰是最该被奖励的一下
                playKeystrokeNote()
            } else {
                SoundEngine.shared.play(.unitComplete(game))
            }
        case .sessionCompleted(let session):
            // 收尾键不经过 .correct/.unitCompleted——非误击时照常计入连击，
            // 与游戏场景 streak（sessionCompleted 分支补记）保持同源
            if !wasWrong { combo += 1 }
            SoundEngine.shared.play(.sessionComplete(stars: session.stars))
            onFinish?(session)
        default:
            break
        }
        if let result { onEvent?(result, engine) }
        version += 1
    }

    /// 击键音：里程碑那一下由琶音独自发声——琶音本身就是更强的一次「正确」反馈，
    /// 叠在按键音上只会两音同帧打架（旧版听感混浊）
    private func playKeystrokeNote() {
        if combo % 10 == 0 {
            SoundEngine.shared.play(.comboMilestone)
        } else {
            SoundEngine.shared.play(.correct(streak: combo))
        }
    }

    /// 打对/打错的高亮窗口结束：复位标志并刷一次版本号。
    /// 复位必须自己刷版本——不依赖下一键到来，否则最后一个反馈会冻在屏上
    private func scheduleFlashReset(wrong: Bool) {
        flashResetTask?.cancel()
        flashResetTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(wrong ? 240 : 130))
            guard let self, !Task.isCancelled else { return }
            if wrong { self.flashWrong = false } else { self.flashCorrect = false }
            self.version += 1
        }
    }
}
