import SwiftUI
import TypeStarCore

// MARK: - 练习场视图（课程关卡 / 自由练习共用）
// 本文件是练习场的装配骨架：顶栏 + 双列布局 + 输入/焦点处理 + 结算装配。
// 打字卡见 Practice/TypingCardView.swift；键盘见 KeyboardView.swift；
// 统计面板 / 介绍屏 / 结算层 / ViewModel 各居 Practice/ 下自己的文件。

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
    /// 0 星降级出口：回上一关复习（由入口组装上一关计划；nil = 无前置关不显示）
    var onReview: (() -> Void)? = nil
    /// 错键特训直达（结算层「去特训」）：由入口把导航栈顶换成特训局计划
    ///（nil = 不显示入口）
    var onDrill: ((SessionPlan) -> Void)? = nil
    let onSessionEnd: (SessionResult, SessionDiagnostics?) -> SessionOutcome?

    @State private var vm: ArenaViewModel
    @FocusState private var focused: Bool
    @State private var showResult = false
    @State private var outcome: SessionOutcome?
    /// 分享卡家长门（儿童档案卡上含档案名，与家长报告同一隐私口径）
    @State private var showShareGate = false
    /// 已开打后退出需确认（误触 Esc 丢整局太伤）
    @State private var confirmExit = false
    /// 重开确认（⌘R/重开按钮）：丢整局进度的操作与退出同级保护，
    /// 已开打未结束先确认——误触 ⌘R 清空整局太伤
    @State private var confirmRestart = false
    /// 任一确认弹窗开着（引擎与场景冻结、按键全吞的统一判定）
    private var anyConfirmDialog: Bool { confirmExit || confirmRestart }
    #if DEBUG
    /// autoplay 结算后自动触发「下一关」直达的信号（经 onChange 中转拿最新闭包）
    @State private var diagFireNext = false
    #endif
    @State private var gameScene: TypingGameScene?
    /// 跨局键位掌握度热力（进场时算一次；局中不重算，避免练习时热力图乱跳）
    @State private var masteryLevels: [Character: MasteryLevel] = [:]
    /// 手型引导档位（auto = 熟练后自动收起；持久化在 AppPreferences）
    @State private var handGuideSetting: HandGuideMode = .auto
    /// 手型自动收起的提示气泡（>0 显示；每次触发 +1 重启计时）
    @State private var handGuideToastTick = 0
    /// 练习字号（持久化；介绍屏等专用界面不受影响）
    @State private var fontScale: PracticeFontScale = .normal
    /// 严格模式容错档（0=必须打对 / 1=容错1键 / 2=容错2键；下一局生效）
    @State private var blockTolerance = 0
    /// 新键介绍课完成（跳过结算层，短暂庆祝后自动续下一课）
    @State private var introCompleted = false
    /// 结算层是否由按钮动作关闭（再来一局/下一课/返回）。false 的关闭 =
    /// macOS sheet 的 Esc 取消——此时局面已结束且成绩已落库，安全默认是
    /// 直接退出练习场，不能落回一个「引擎已结束、无人接管」的中间态
    @State private var resultActionTaken = false
    /// 系统输入源切换监视（切回英文 → 提示条自动收起）
    @State private var imeMonitor = InputSourceMonitor.shared
    /// 护眼提醒（v1.2 N2）：连续练习满 20 分钟滑入一次温和提示，非阻断
    @State private var showRestBanner = false
    @State private var sessionStart = Date()
    @State private var restReminderOn = AppPreferences.bool(forKey: AppPreferences.restReminder) ?? true
    /// 连续练习提醒阈值（秒）——Typing Land 的「休息提醒」被教师列为推荐理由
    private static let restInterval: TimeInterval = 20 * 60

    // MARK: 伴学小星（v1.3 动态吉祥物，右栏统计卡顶部）
    // 基础态随局面：未开打/已结束 idle 待机，开打后 write。瞬态覆盖：听写朗读
    // listen、断连击（断前 ≥3）error、每 10 连击里程碑 success——反馈要双向，
    // 小星不能只在孩子受挫时才动。系统时刻优先级最高：输入法警告 alert、
    // 护眼横幅 sleep（小星带头休息，戳不醒）。瞬态由 .task(id: flashTick)
    // 计时收回落，tick 递增保证重复同姿态也重置倒计时。
    @State private var mascotFlash: DotsMascotView.Pose?
    @State private var mascotFlashTick = 0
    /// 上次按键时的连击数（断连击检测基线；onChange 里读到的 vm.combo 已复位）
    @State private var lastSeenCombo = 0

    /// 右栏吉祥物当前姿态：系统时刻 > 瞬态 > 基础态
    private var companionPose: DotsMascotView.Pose {
        if vm.imeWarning { return .alert }
        if showRestBanner { return .sleep }
        if let mascotFlash { return mascotFlash }
        return vm.engine.hasStarted && !vm.engine.isFinished ? .write : .idle
    }

    private func flashCompanion(_ pose: DotsMascotView.Pose) {
        mascotFlash = pose
        mascotFlashTick += 1
    }

    /// 右栏伴学小星：统计卡上方的一行——吉祥物（姿态随局面）+ 本局目标一句话。
    /// 旧版是钉在页头正下方的全宽横带，72pt 的大块头压着打字卡上沿，孩子的
    /// 第一眼先落在吉祥物、再去找句子，打字主轴被抢了焦点（走查反馈）。移进
    /// 右栏窄列后仍是练习场常驻角色，但退出了「句卡 → 键盘」的阅读路径；
    /// 列宽与统计卡同宽（250），目标句折两行排
    private var companionPanel: some View {
        HStack(alignment: .center, spacing: 10) {
            DotsMascotView(pose: companionPose)
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
                .onTapGesture { flashCompanion(.success) }
                // 瞬态（listen/error/success）展示 1.6s 后回基础态；
                // tick 换新即取消上一个倒计时
                .task(id: mascotFlashTick) {
                    guard mascotFlash != nil else { return }
                    try? await Task.sleep(for: .seconds(1.6))
                    mascotFlash = nil
                }
            Text(companionText)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DS.muted)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(width: 250, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("伴学小星，\(companionText)")
    }

    /// 右栏的那句话：关卡说目标（结算前孩子看不到门槛，先亮出来），介绍课
    /// 说玩法，游戏说目标词在哪，自由练给一句轻引导
    private var companionText: String {
        if isKeyIntro { return "认识新键 · 跟着键盘上的手型敲，不用管速度" }
        if plan.game != .plain { return "边玩边练 · 敲亮屏幕上的目标词" }
        if plan.kind == .library || plan.kind == .poem { return "静心连打 · 让手指跟着文字走" }
        if plan.stageId != nil {
            let accuracy = Int((plan.goals.accuracy * 100).rounded())
            return "过关目标 · 准确率 ≥\(accuracy)% · 速度 \(plan.goals.cpmMax) 字/分"
        }
        return "自由练一局 · 跟着键盘上的蓝键提示敲"
    }

    init(plan: SessionPlan,
         nextLabel: String? = nil,
         onNext: (() -> Void)? = nil,
         onReview: (() -> Void)? = nil,
         onDrill: ((SessionPlan) -> Void)? = nil,
         onSessionEnd: @escaping (SessionResult, SessionDiagnostics?) -> SessionOutcome?) {
        self.plan = plan
        self.nextLabel = nextLabel
        self.onNext = onNext
        self.onReview = onReview
        self.onDrill = onDrill
        self.onSessionEnd = onSessionEnd
        _vm = State(initialValue: ArenaViewModel(plan: plan))
    }

    /// 练习区主栈：页头 + 左列（练习内容 + 键盘）+ 右列（伴学小星 + 统计卡），
    /// 底部两条浮动提示
    private var practiceStack: some View {
        VStack(spacing: 0) {
            header
            // 纵向可滚动兜底：内容超过一屏时滚动；比一屏矮时（大窗口常态）
            // 整块内容竖向居中，不再顶着上沿留一截空底
            GeometryReader { geo in
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        HStack(alignment: .top, spacing: 16) {
                            // 左列：练习区与虚拟键盘同宽，边缘对齐
                            VStack(alignment: .leading, spacing: 12) {
                                if isKeyIntro {
                                    KeyIntroArea(vm: vm, plan: plan,
                                                 flashWrong: vm.flashWrong,
                                                 introCompleted: introCompleted)
                                } else if plan.game != .plain {
                                    gameArea
                                } else if plan.kind == .library {
                                    ProseCardView(vm: vm, goals: plan.goals, fontScale: fontScale)
                                } else {
                                    TypingCardView(vm: vm, goals: plan.goals, fontScale: fontScale)
                                }
                                // 键盘是纯教学装饰层：对辅助技术整棵隐藏，避免干扰正文朗读
                                KeyboardView(layout: vm.layout,
                                             // 看义打词/听写不亮下一键提示，否则照着键盘"抄"词失去回忆价值
                                             expected: vm.drill.hidesKeyHint ? nil : vm.engine.expected,
                                             press: vm.lastPress.map { (key: $0.key, correct: $0.correct, version: vm.pressVersion) },
                                             // 游戏进行中不显掌握度热力点：图例已随键盘下图例移除，
                                             // 孩子无从知道点的含义，打字时是纯噪音（数据仍归成长页）
                                             mastery: plan.game == .plain ? masteryLevels : [:],
                                             handGuide: handGuideResolved,
                                             availableHeight: keyboardHeightBudget(in: geo.size.height))
                                    // 游戏局键盘与游戏卡同宽 clamp：超宽窗口下键盘键帽
                                    // 等比放大到滑稽尺寸，且失去与练习区的边缘对齐
                                    .frame(maxWidth: plan.game != .plain ? GameKind.viewportMaxWidth : nil)
                                    .accessibilityHidden(true)
                            }
                            // 右列：伴学小星退到窄栏，陪伴但不进「句卡 → 键盘」阅读主轴
                            VStack(alignment: .leading, spacing: 10) {
                                companionPanel
                                if isKeyIntro {
                                    KeyIntroSideCard(vm: vm)
                                } else {
                                    StatsPanel(engine: vm.engine, goals: plan.goals)
                                }
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 8)
                        .frame(maxWidth: .infinity)
                        // 底部内边距的余量：大窗口下整列竖向居中不留死边
                        .frame(minHeight: max(geo.size.height - 16, 0), alignment: .center)
                    }
                }
            }
            // 输入法提示浮动在内容上方而非推挤布局：练习区纵向已按一屏排满，
            // 推挤会把键盘空格行挤出窗口（键盘是打字时必须始终可见的教学层）。
            // 锚在底部而非顶部：旧版横跨全窗宽、正好压住「第 x/x 单元」标签、
            // 打字卡上缘和右侧统计卡，黄框撞白卡像界面坏了；常规窗口下
            // 键盘下方正好是留白区，toast 零遮挡。极端小窗可能轻碰键盘卡下缘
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
            // 手型自动收起提示：与 IME 提示同锚位（二者不会同时出现）
            .overlay(alignment: .bottom) {
                handGuideToast
                    .padding(.bottom, 16)
                    .animation(Motion.smooth, value: handGuideToastTick > 0)
            }
        }

    }

    /// 键盘纵向预算：一屏高度扣除左列里键盘以外的内容（练习卡/游戏区/上下文行）。
    /// 只在矮窗口起作用——键帽随之收缩、换键盘整卡始终完整可见（比滚出视野的
    /// 兜底更对，键盘是打字时必须可见的教学层）；大窗口下宽度先顶死键帽，
    /// 预算不参与。预算压到键帽下限仍放不下时，仍由 ScrollView 滚动兜底
    private func keyboardHeightBudget(in availableHeight: CGFloat) -> CGFloat {
        let nonKeyboardReserve: CGFloat
        if isKeyIntro {
            nonKeyboardReserve = 280
        } else if plan.game != .plain {
            // 游戏区定高 272 + 行间距与页面上下边距
            nonKeyboardReserve = 315
        } else if plan.kind == .library {
            // 散文卡底高（3 行 + 卡内预告行）+ 列间距 + 页面上下边距
            nonKeyboardReserve = 216
        } else {
            nonKeyboardReserve = 100
        }
        return max(availableHeight - nonKeyboardReserve, 0)
    }

    /// 背景、标题、焦点与进场装配 + 诊断/设置持久化 + 介绍课续课
    private var chromeAndFocus: some View {
        practiceStack
            .background(Theme.background.ignoresSafeArea())
            // 页头即身份（Chrome v2）：原生标题栏已隐藏，不再需要 navigationTitle
            // 提示条出现/自动收起时平滑推挤下方内容，不做生硬的突现突消
            .animation(Motion.smooth, value: vm.imeWarning)
            .focusable(true)
            .focused($focused)
            // 焦点环只在视图顶部露出一条蓝带（左右底被窗口裁掉），像卡死的加载条；
            // 失焦状态已有遮罩提示，关掉系统焦点光晕
            .focusEffectDisabled(true)
            .onAppear {
                onAppearSetup()
            }
            .onDisappear {
                practiceDidDisappear()
            }
            .onChange(of: vm.engine.unitIndex) { _, _ in
                // 听写模式：进入新词自动朗读
                if vm.drill == .dictation, let unit = vm.engine.currentUnit, !vm.engine.isFinished {
                    speakForDictation(unit)
                }
            }
            .onChange(of: focused) { _, isFocused in
                vm.setPaused(!isFocused)
                // 场景与引擎一起冻结:旧版只停引擎,词堆/动画在「已暂停」遮罩
                // 后面照跑,回来时词堆已顶到警戒带;摘词的速度加成也按爬升量
                // 计价,不冻结就对暂停时间不公平
                gameScene?.isPaused = !isFocused
            }
            #if DEBUG
            // 诊断钩子：TYPESTAR_DIAG_AUTOPLAY=fast|fail|fix 自动打字，无头验证游戏中态与结算页。
            // fast 每键都对（速度达标 → 满星）；fail 每键先错一个再打对（准确率不过门槛 → 0 星）；
            // fix 每键先打错→退格→重打对（验证退格链路：词面无红字、误击统计照记、词正常收尾）。
            // 间隔 140ms > 引擎 100ms 防抖阈值，避免同字符连击被忽略
            .task {
                await runAutoplayDiag()
            }
            // 诊断钩子：TYPESTAR_DIAG_EXIT_DIALOG=1 先打几个键（本局进度 > 0，
            // 弹窗上的进度块才有内容）再拉起退出确认弹窗，配 TYPESTAR_DIAG=1 自截出图。
            // 5s 起弹：自截节拍 4s 截"未弹"状态、8s 截"已弹"状态，开合两态各占一拍
            .task {
                guard ProcessInfo.processInfo.environment[AppDiagnostics.diagExitDialog] == "1" else { return }
                AppRoot.diagLog("[exitdiag] hook started, confirmExit=\(confirmExit)")
                try? await Task.sleep(for: .seconds(5))
                for _ in 0..<4 where !vm.engine.isFinished {
                    if let expected = vm.engine.expected { vm.submit(expected) }
                    try? await Task.sleep(for: .milliseconds(140))
                }
                confirmExit = true
                AppRoot.diagLog("[exitdiag] confirmExit set -> \(confirmExit)")
            }
            #endif
            // 用户按 ⌃空格 切回英文输入法 → 提示条自动收起，不必再点"知道了"。
            // 输入源切换常一次触发两条系统通知（选中源变化 + 启用集合变化），
            // changeTick 同帧 +2 会让 onChange 在一帧内重复写状态（SwiftUI 运行时
            // 警告）；task(id:) 按帧合并，一帧只响应一次
            .task(id: imeMonitor.changeTick) {
                dismissIMETipIfSwitchedBack()
            }
            .onChange(of: handGuideSetting) { _, mode in
                AppPreferences.set(mode.rawValue, forKey: AppPreferences.handGuide)
                refreshHandGuide()
            }
            // 伴学小星反馈：打对即振作 + 里程碑同庆（每 10 连击与 comboMilestone
            // 音效同帧）；受挫只在断 ≥3 连击（或已难过时又错）才闪 error——
            // 零星误击不打扰，鼓励不是惩罚
            .onChange(of: vm.pressVersion) { _, _ in
                defer { lastSeenCombo = vm.combo }
                guard let press = vm.lastPress else { return }
                if press.correct {
                    if mascotFlash == .error { mascotFlash = nil }
                    if vm.combo > 0, vm.combo % 10 == 0 { flashCompanion(.success) }
                } else if (lastSeenCombo >= 3 && vm.combo == 0) || mascotFlash == .error {
                    flashCompanion(.error)
                }
            }
            .onChange(of: fontScale) { _, scale in
                AppPreferences.set(scale.rawValue, forKey: AppPreferences.practiceFontScale)
            }
            .onChange(of: blockTolerance) { _, value in
                AppPreferences.set(value, forKey: AppPreferences.blockTolerance)
            }
            // 新键介绍课完成：短暂庆祝后自动推进（有下一课进下一课，否则返回）
            .task(id: introCompleted) {
                guard introCompleted else { return }
                try? await Task.sleep(for: .seconds(1.5))
                if let onNext {
                    onNext()
                } else {
                    dismiss()
                }
            }
    }

    /// 输入处理与焦点丢失遮罩
    private var inputHandlers: some View {
        chromeAndFocus
            .onTapGesture { focused = true }
            .onKeyPress(.escape) {
                // Esc 退出练习：课程/训练是 NavigationStack push（弹回启动页），
                // 生词本复习是 sheet（收起）。所有练习入口都可退，不再有"内嵌无处可退"的形态。
                // 已开打的局面先确认——误触 Esc 丢掉整局太伤；未开始/已结束直接退
                if confirmExit || confirmRestart {
                    // 确认弹窗开着时 Esc = 挽留（与幕布点按、主按钮同义）
                    confirmExit = false
                    confirmRestart = false
                    focused = true
                    return .handled
                }
                guard !showResult else { return .ignored }
                if vm.engine.hasStarted && !vm.engine.isFinished {
                    confirmExit = true
                } else {
                    dismiss()
                }
                return .handled
            }
            .onKeyPress(.return) {
                // 弹窗开着时回车 = 安全默认（继续练习）；正常打字中回车不参与引擎
                if confirmExit || confirmRestart {
                    confirmExit = false
                    confirmRestart = false
                    focused = true
                    return .handled
                }
                return .ignored
            }
            .onKeyPress(.tab) {
                if anyConfirmDialog { return .handled }
                if vm.drill == .dictation, let unit = vm.engine.currentUnit, !vm.engine.isFinished {
                    speakForDictation(unit)
                    return .handled
                }
                return .ignored
            }
            .onKeyPress { press in
                // 弹窗期间吞掉一切按键：引擎已冻结，键入不能偷偷推进局面
                if anyConfirmDialog { return .handled }
                return vm.handle(press)
            }
            // 焦点丢失遮罩：打字静默失效是最糟糕的体验，必须显式提示
            //（确认弹窗开着时让位：幕布本身已是全屏遮罩，不再叠"已暂停"）
            .overlay {
                if !focused && !anyConfirmDialog && !vm.engine.isFinished {
                    ZStack {
                        Rectangle().fill(Color.black.opacity(0.55))
                        VStack(spacing: 14) {
                            Image(systemName: "keyboard")
                                .font(.system(size: 44))
                                .foregroundStyle(Theme.accent)
                            Text("已暂停——点击任意位置继续")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("离开时计时已暂停")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.white.opacity(0.75))
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { focused = true }
                    .transition(.opacity)
                    .animation(Motion.flash, value: focused)
                }
            }
    }

    /// 本局错键特训计划（结算层「去特训」入口的数据）：重点 = 本局误击最多的
    /// 至多 2 个字母键，参训池 = 本局课文出现过的字母 ∪ 错键——只练刚打过的
    /// 范围（与 AdaptivePlanner 同一教学纪律）。无误击返回 nil
    private var sessionDrill: AdaptiveDrillPlan? {
        let misses = vm.engine.mistypes
            .filter { $0.key.isLetter && $0.key.isASCII }
            .sorted { $0.value > $1.value }
        guard !misses.isEmpty else { return nil }
        let context = Set(plan.units.flatMap { $0.lowercased() })
            .filter { $0.isLetter && $0.isASCII }
        let pool = (appModel.curriculum.wordSets["commonBasic"] ?? [])
            + (appModel.curriculum.wordSets["commonMid"] ?? [])
        return AdaptivePlanner.sessionDrill(focus: misses.map(\.key),
                                            context: context, wordPool: pool)
    }

    var body: some View {
        // 引擎是普通类不被 Observable 追踪：显式读版本号注册依赖，保证每键必刷
        inputHandlers
            .sheet(isPresented: $showResult) {
                ResultSheet(result: vm.engine.result, outcome: outcome, stageMode: plan.stageId != nil,
                            goals: plan.stageId != nil ? plan.goals : nil,
                            nextLabel: nextLabel,
                            // 成诗时刻：诗词馆整篇连打通关后给全诗诗笺
                            poemTitle: poemMoment?.title,
                            poemLines: poemMoment?.lines,
                            // 场景招牌统计（星雀局 = 穿门数）
                            gameBadge: gameScene?.sessionBadge,
                            // 先收结算层再换路径：入口会把导航栈顶的练习目的地整个换掉，
                            // 本视图（连同场景与引擎）随之销毁，无需也不能 restart 旧局
                            onNext: {
                                resultActionTaken = true
                                showResult = false
                                onNext?()
                            },
                            onReview: {
                                resultActionTaken = true
                                showResult = false
                                onReview?()
                            },
                            drillLabel: sessionDrill.map {
                                $0.focusKeys.map(String.init).joined(separator: "·")
                            },
                            onDrill: sessionDrill != nil ? {
                                resultActionTaken = true
                                showResult = false
                                if let drill = sessionDrill {
                                    onDrill?(SessionPlan(title: "自由练",
                                                         subtitle: drill.subtitle,
                                                         units: drill.units,
                                                         goals: StageGoals(),
                                                         stageId: nil,
                                                         game: .plain,
                                                         mode: .blockOnError,
                                                         profileId: plan.profileId))
                                }
                            } : nil,
                            onShare: appModel.current == nil ? nil : { requestShareCard() }) {
                    resultActionTaken = true
                    showResult = false
                    vm.restart()
                    gameScene?.bootstrap(engine: vm.engine, owner: plan.profileId?.uuidString)
                    focused = true
                } onExit: {
                    resultActionTaken = true
                    showResult = false
                    dismiss()
                }
            }
            .sheet(isPresented: $showShareGate) {
                // 家长门通过后 sheet 收起，稍候再出保存面板（与档案管理同款延迟处理）
                ParentGateSheet(purpose: "生成成绩分享卡（含档案名）") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exportShareCard() }
                }
            }
            // 结算层盖住画面时暂停场景：repeatForever 动画照跑会以 60fps 白耗电
            .onChange(of: showResult) { _, showing in
                gameScene?.isPaused = showing
                if showing {
                    resultActionTaken = false
                } else if !resultActionTaken, vm.engine.isFinished {
                    // Esc 关掉结算层（macOS sheet 的取消行为）：成绩已落库，
                    // 安全默认是直接退出练习场，否则会停在引擎已结束的死局面上
                    dismiss()
                }
                #if DEBUG
                // stderr：stdout 重定向到文件时按块缓冲，进程被杀会整段丢失。
                // nextLabel 必须在这里读：onChange 闭包随每次 body 求值刷新，
                // 拿到的是成绩入账（星级解锁下一关）之后的最新值
                if showing, ProcessInfo.processInfo.environment[AppDiagnostics.diagAutoplay] != nil {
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
                resultActionTaken = true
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
                    // 护眼提醒：按「连续练习时长」计（跨局累计），每次进入练习场
                    // 只弹一次；提醒不抢焦点不打断——孩子打完手上这个词自然会看到
                    if !showRestBanner, restReminderOn,
                       Date().timeIntervalSince(sessionStart) >= Self.restInterval {
                        showRestBanner = true
                    }
                    guard !vm.engine.isFinished, let scene = gameScene else { continue }
                    if scene.lastRenderedUnitIndex != vm.engine.unitIndex {
                        scene.renderCurrent(vm.engine)
                    }
                }
            }
            // 护眼横幅：温和提示不是警告（金色系），顶部滑入可关闭，不夺键盘焦点
            .overlay(alignment: .top) {
                if showRestBanner {
                    HStack(spacing: 10) {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(DS.warning)
                        Text("已连续练习 \(Int(Self.restInterval / 60)) 分钟——让眼睛休息一下，看看窗外")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DS.ink)
                        Spacer()
                        Button {
                            showRestBanner = false
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Duo.dim)
                                .frame(width: 20, height: 20)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭休息提醒")
                        .help("关闭休息提醒")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .frame(maxWidth: 520)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(DS.goldSoft)
                            .shadow(color: .black.opacity(0.10), radius: 8, y: 3)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(DS.gold.opacity(0.35), lineWidth: 1))
                    .padding(.horizontal, 80)
                    .offset(y: Chrome.headerHeight + 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(Motion.smooth, value: showRestBanner)
            // 退出/重开确认走自绘弹窗（ExitConfirmDialog，纸墨语言 + 小星压阵），
            // 挂在链尾保证盖过焦点遮罩与全部内容；弹窗开着时确认层是"另一个暂停"：
            // 冻结引擎与场景，用户犹豫的几秒里场景的词不能照落
            .overlay {
                ExitConfirmDialog(isPresented: $confirmExit,
                                  progress: vm.engine.progressFraction,
                                  onContinue: { focused = true },
                                  onExit: { dismiss() },
                                  // 介绍课无计分（恒 0 星），"结算已完成部分"无从谈起——
                                  // 且其结算链路会走 introCompleted 自动续课，与按钮
                                  // 承诺的"并退出"相悖，直接不给这个选项
                                  canSettle: !isKeyIntro && vm.engine.progressFraction >= 0.4,
                                  onSettle: { vm.settlePartial() })
            }
            .overlay {
                ExitConfirmDialog(isPresented: $confirmRestart,
                                  progress: vm.engine.progressFraction,
                                  onContinue: { focused = true },
                                  onExit: { restartNow() },
                                  intent: .restart)
            }
            .onChange(of: anyConfirmDialog) { _, showing in
                #if DEBUG
                if ProcessInfo.processInfo.environment[AppDiagnostics.diagExitDialog] == "1" {
                    AppRoot.diagLog("[exitdiag] onChange confirm=\(showing)")
                }
                #endif
                vm.setPaused(showing)
                gameScene?.isPaused = showing
            }
    }

    // MARK: 游戏区（SpriteKit）

    private var gameArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 目标词只在游戏场景里展示（苹果/敌人/气球上），键盘蓝键提示下一键，不再重复；
            // 词数计数归顶栏。连击计数并入场景内记分板（得分旁的 🔥 胶囊）——
            // 旧版连击 chip 挂右上角，与各场景自己的计数胶囊（摘词/敲掉/击碎…）
            // 系统性重叠，且「×11」与记分板倍率「×2」同为 ×N 语义打架
            if let gameScene {
                GameHostView(scene: gameScene)
                    .frame(maxWidth: GameKind.viewportMaxWidth)
                    .frame(height: GameKind.viewportHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DS.line, lineWidth: 1))
                    // 左列比 clamp 宽时游戏卡居中，与下方同宽 clamp 的键盘边缘对齐
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    // MARK: 成绩分享卡

    /// 儿童档案先过家长门（卡上含档案名），成人档案直达。
    /// 判定依据是档案受众（audience），与学习目标解耦——成人选「学打字」不再误过家长门
    private func requestShareCard() {
        if appModel.current?.audience == .child {
            showShareGate = true
        } else {
            exportShareCard()
        }
    }

    private func exportShareCard() {
        // 出图先物化吉祥物（异步），落盘仍走 NSSavePanel 主线程面板
        Task { await ShareCardExporter.export(result: vm.engine.result, contextTitle: plan.title,
                                              outcome: outcome, profile: appModel.current) }
    }

    /// 中文输入法提示 toast：淡琥珀警示卡（设计系统的"必须处理"警示层级，
    /// 区别于普通白卡信息条）。切回英文输入法后自动收起（见 dismissIMETipIfSwitchedBack），
    /// "知道了"只是不等切换时的手动通道
    private var imeBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "globe")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DS.warning)
                .frame(width: 32, height: 32)
                .background(Circle().fill(DS.warningSoft))
            VStack(alignment: .leading, spacing: 2) {
                Text("建议切换到英文输入法（⌃ 空格）")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DS.ink)
                Text("中文输入法会拦截按键，导致打了没反应；切回英文后这条提示会自动消失")
                    .font(.system(size: DS.FontSize.footnote))
                    .foregroundStyle(DS.muted)
            }
            Spacer(minLength: 12)
            Button {
                vm.imeWarning = false
                focused = true
            } label: {
                Text("知道了")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DS.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(DS.surface))
                    .overlay(Capsule().strokeBorder(DS.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(DS.warningSoft)
                .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 3)
        )
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(DS.line, lineWidth: 1))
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

    // 会话页头（chrome v2）：与根页头/推入页头同规格（Chrome.headerHeight），
    // 返回 = 退出练习（全 App 唯一返回入口的会话变体，替代旧版独立 xmark），
    // 尾部是本局的活状态——词数计数、进度条与设置/重开。
    private var header: some View {
        // 引擎是普通类（非 @Observable），词数计数/进度条读的是 engine 状态——
        // 必须显式读一次 version 建立观察依赖，否则整局冻结在第 1 词（验收实测踩中）
        let _ = vm.version
        return PageHeader(
            backLabel: "退出练习",
            // Esc 由练习场的按键流接管：开打后先弹确认再退，不走页头快捷键，
            // 避免"快捷键 + onKeyPress"两条通路同帧触发两次 dismiss
            escHint: false,
            helpText: "退出练习 (Esc)",
            onBack: requestExit,
            title: vm.title,
            subtitle: vm.subtitle,
            // 单行标题（走查反馈：练习页头部信息已密，两排标题块显得突兀）
            inlineSubtitle: true) {
            // 词数计数与进度条是一体的：条给"比例"，计数给"还剩几个"的精确值
            //（monospacedDigit 保证 9→10 跳变时宽度不抖）
            Text(wordIndexLabel)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Duo.dim)
                .fixedSize()

            DuoProgress(value: vm.engine.progressFraction)
                .frame(width: 120)

            practiceSettingsMenu

            Button {
                // 已开打未结束先确认：丢整局进度与退出同级保护；未开始/已结束直接重开
                if vm.engine.hasStarted && !vm.engine.isFinished {
                    confirmRestart = true
                } else {
                    restartNow()
                }
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(DuoIconButtonStyle())
            .help("重新开始 (⌘R)")
            .keyboardShortcut("r", modifiers: .command)
        }
    }

    /// 真正执行重开（确认弹窗的退出动作与免确认路径共用）
    private func restartNow() {
        vm.restart()
        gameScene?.bootstrap(engine: vm.engine, owner: plan.profileId?.uuidString)
        focused = true
    }

    /// 听写朗读 + 伴学小星 listen 瞬态（三处朗读入口共用）
    private func speakForDictation(_ unit: String) {
        WordSpeaker.shared.speak(unit)
        flashCompanion(.listen)
    }

    /// 退出练习：已开打的局面先确认（误触返回/Esc 丢整局太伤），未开始/已结束直接退
    private func requestExit() {
        if vm.engine.hasStarted && !vm.engine.isFinished {
            confirmExit = true
        } else {
            dismiss()
        }
    }

    private var wordIndexLabel: String {
        let engine = vm.engine
        if isKeyIntro {
            return "热身 \(min(engine.unitIndex + 1, engine.units.count)) / \(engine.units.count) 次"
        }
        // 文库/例句单元是句子，其余按词计；文库局无逐词提示也要显示句计数
        let noun: String
        switch (plan.kind, vm.drill) {
        case (.library, _), (_, .sentence): noun = "句"
        default: noun = "词"
        }
        if engine.isFinished { return "完成！" }
        if vm.unitHints != nil || plan.kind == .library {
            return "第 \(min(engine.unitIndex + 1, engine.units.count)) / \(engine.units.count) \(noun)"
        }
        return "第 \(min(engine.unitIndex + 1, engine.units.count)) / \(engine.units.count) 单元"
    }

    // MARK: 手型引导

    /// 解析后的手型档位（介绍课强制双手；auto 档按掌握度解析出 both/off）
    @State private var handGuideResolved: HandGuideMode = .both

    /// 重算解析档位；auto 档从"有手型"收起为"无手型"时轻声告知
    /// （固定档是用户主动选择，不打扰）
    private func refreshHandGuide() {
        let resolved = computeHandGuide()
        if handGuideResolved != .off, resolved == .off, handGuideSetting == .auto {
            handGuideToastTick += 1
        }
        handGuideResolved = resolved
    }

    /// 手型档位解析：介绍课强制双手聚光（介绍屏的意义就在手型引导）；
    /// auto 档按跨局掌握度解析——当局涉及键位全部"达标"时收起手型（脚手架渐撤）；
    /// 无任何掌握度数据的新档案始终显示。
    private func computeHandGuide() -> HandGuideMode {
        if isKeyIntro { return .both }
        let setting = handGuideSetting
        guard setting == .auto else { return setting }
        if masteryLevels.isEmpty { return .both }
        let allChars: Set<Character> = Set(plan.units.joined())
        let chars: Set<Character> = allChars.subtracting([" "])
        let tracked: [Character] = chars.filter { masteryLevels[$0] != nil }
        guard tracked.count == chars.count, tracked.count >= 3 else { return .both }
        // ≥80% 键位达标即收起手型：全部达标太苛刻，跨排/混合词汇课几乎永远
        // 挂着双手，脚手架撤不下来；个别弱键靠键帽掌握度点继续提示
        let masteredCount = tracked.filter { masteryLevels[$0] == .mastered }.count
        return Double(masteredCount) / Double(tracked.count) >= 0.8 ? .off : .both
    }

    /// 是否为新键介绍课
    private var isKeyIntro: Bool { plan.keyIntro }

    /// 成诗时刻：诗词馆整篇连打局才有——诗题（计划标题去掉书名段）+ 按序全诗汉字行
    private var poemMoment: (title: String, lines: [String])? {
        guard plan.kind == .poem, plan.drill == .fullPoem else { return nil }
        let lines = plan.units.compactMap { plan.unitHints?[$0]?.translation }
        guard !lines.isEmpty else { return nil }
        var parts = plan.title.split(separator: "·", omittingEmptySubsequences: false)
        guard parts.count > 1 else { return (plan.title, lines) }
        parts.removeFirst()
        let title = parts.joined(separator: "·").trimmingCharacters(in: .whitespaces)
        return (title, lines)
    }

    /// 练习设置菜单（手型引导 / 字号 / 打错容错 / 音效，选择即时持久化）
    private var practiceSettingsMenu: some View {
        Menu {
            Picker("手型引导", selection: $handGuideSetting) {
                ForEach(HandGuideMode.allCases, id: \.self) { mode in
                    Label(mode.displayName, systemImage: mode.icon).tag(mode)
                }
            }
            Picker("练习字号", selection: $fontScale) {
                ForEach(PracticeFontScale.allCases, id: \.self) { scale in
                    Text(scale.displayName).tag(scale)
                }
            }
            if vm.mode == .blockOnError {
                Picker("打错时", selection: $blockTolerance) {
                    Text("必须打对").tag(0)
                    Text("容错 1 键").tag(1)
                    Text("容错 2 键").tag(2)
                }
            }
            Toggle("音效", isOn: Binding(
                get: { SoundEngine.shared.isEnabled },
                set: { SoundEngine.shared.isEnabled = $0 }))
        } label: {
            Image(systemName: "switch.2")
        }
        .buttonStyle(DuoIconButtonStyle())
        .help("练习设置：手型引导 / 字号 / 打错容错 / 音效")
    }

    /// auto 档收起手型时的一次性提示气泡
    @ViewBuilder
    private var handGuideToast: some View {
        if handGuideToastTick > 0 {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.slash")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Duo.green)
                Text("这些键你已经很熟练，手型引导已自动收起")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Duo.text)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(DS.surface)
                .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2))
            .overlay(Capsule().strokeBorder(DS.line, lineWidth: 1))
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: handGuideToastTick) {
                try? await Task.sleep(for: .seconds(2.8))
                handGuideToastTick = 0
            }
        }
    }
}

// MARK: - 进场装配与诊断钩子

extension PracticeView {

    /// onAppear 装配：音效预热、结算回调、掌握度快照、设置读档、场景搭建
    private func onAppearSetup() {
        // 存在信号：换肤重建会整树销毁本局（外观切换的推迟保护见 AppRoot）
        PracticePresence.shared.enter()
        // 预热音频引擎：首键音效零延迟（AVAudioEngine 冷启动要创建 HAL 通道，
        // 等第一次正确键才启动会让开局第一声迟到）
        SoundEngine.shared.prepareForPlayback()
        installFinishHandler()
        masteryLevels = MasteryModel.masteryLevels(
            records: appModel.current?.sessionHistory ?? [])
        handGuideSetting = HandGuideMode(
            rawValue: AppPreferences.string(forKey: AppPreferences.handGuide) ?? "") ?? .auto
        fontScale = PracticeFontScale(
            rawValue: AppPreferences.string(forKey: AppPreferences.practiceFontScale) ?? "") ?? .normal
        blockTolerance = AppPreferences.int(forKey: AppPreferences.blockTolerance) ?? 0
        refreshHandGuide()
        if plan.game != .plain, gameScene == nil, let scene = plan.game.makeScene() {
            // 流星护卫的压力档：主线 W4 起（stageId 百位 ≥ 4）开启自主漂移，
            // 停手太久陨石会一格一格逼近，档位越高间隔越短（W4=7s → W6=5.5s
            // → W8=4s）；W1-3 给温和待机漂移（15s 不打才走一格）——世界活着，
            // 但不构成压力。局内每击碎 3 颗再渐强收紧（场景内实现）
            if let meteorScene = scene as? MeteorGuardScene {
                let stage = (plan.stageId ?? 0) / 100
                meteorScene.driftEnabled = true
                meteorScene.driftInterval = stage >= 8 ? 4 : (stage >= 6 ? 5.5 : (stage >= 4 ? 7 : 15))
            }
            gameScene = scene
            vm.onEvent = { result, engine in
                scene.handle(result: result, engine: engine)
            }
            scene.bootstrap(engine: vm.engine, owner: plan.profileId?.uuidString)
        }
        // 输入法预检：IME 会把首键吞进组字窗（onKeyPress 收不到事件），
        // 等事后检测触发时孩子可能已经"打了几十键没反应"
        if currentInputSourceIsChineseIME() {
            vm.imeWarning = true
        }
        applyDiagImeAndWindow()
        // 听写模式：进场先读第一个词
        if vm.drill == .dictation, let unit = vm.engine.currentUnit {
            speakForDictation(unit)
        }
        focused = true
    }

    /// onDisappear：释放练习存在信号并通知 AppRoot——被推迟的换肤在本局
    /// 结束此刻补做（外观切换保护，见 AppRoot.appearanceGeneration）；
    /// 顺带挂起音频引擎（HAL 通道不再常驻到进程退出）
    private func practiceDidDisappear() {
        PracticePresence.shared.exit()
        NotificationCenter.default.post(name: .practiceDidEnd, object: nil)
        SoundEngine.shared.suspend()
    }

    /// 结算回调：先落库再庆祝；新键介绍课无计分不弹结算，短暂庆祝后自动续课
    private func installFinishHandler() {
        // 局部常量 + 弱捕获：闭包存回 vm.onFinish，强捕获会成环
        // （vm→闭包→vm），每局泄漏一个 VM+SKScene 图；结算回调只会由 vm 自身触发，
        // 此时弱引用必然存活
        let model = vm
        model.onFinish = { [weak model] session in
            guard let model else { return }
            // 诊断数据必须在 restart 前收集、成绩要立即落库，这两件事不等庆祝
            let newOutcome = onSessionEnd(session, model.makeDiagnostics())
            // 新键介绍课无计分不弹结算：成绩照记（恒 0 星），短暂庆祝后自动续课
            if plan.keyIntro {
                introCompleted = true
                return
            }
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
    }

    /// 诊断钩子的窗口尺寸与 IME 强制显示（见 AppDiagnostics）
    private func applyDiagImeAndWindow() {
        #if DEBUG
        // TYPESTAR_DIAG_IME=1 在无中文输入法的机器上也能强制显示提示条
        // （无头截图验证 toast 布局，与 AUTOPLAY/PUSH 钩子同款）；
        // TYPESTAR_DIAG_WINDOW=1600x980 可指定截图窗口尺寸
        if ProcessInfo.processInfo.environment[AppDiagnostics.diagIME] == "1" {
            vm.imeWarning = true
        }
        if let size = ProcessInfo.processInfo.environment[AppDiagnostics.diagWindow],
           size.split(separator: "x").count == 2,
           let w = Double(size.split(separator: "x")[0]),
           let h = Double(size.split(separator: "x")[1]),
           let win = NSApp.windows.first(where: { $0.isVisible }) {
            win.setFrame(NSRect(x: win.frame.origin.x, y: win.frame.origin.y,
                                width: w, height: h), display: true)
        }
        #endif
    }

    #if DEBUG
    /// autoplay 诊断：见 body 内 .task 的注释
    private func runAutoplayDiag() async {
        let mode = ProcessInfo.processInfo.environment[AppDiagnostics.diagAutoplay]
        guard mode == "fast" || mode == "fail" || mode == "fix" || mode == "wrong" else { return }
        try? await Task.sleep(for: .seconds(1))
        vm.setPaused(false)
        while !vm.engine.isFinished {
            if let expected = vm.engine.expected {
                let wrong: Character = expected == "q" ? "j" : "q"
                // wrong：全部打错（验证负反馈链路——如流星护卫的撞盾/护盾扣减/
                // 碎盾演出，词永远打不完，局面持续恶化）
                if mode == "wrong" {
                    vm.submit(wrong)
                    try? await Task.sleep(for: .milliseconds(140))
                    continue
                }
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
        // 结算层弹出后自动点一次「下一关」直达：无头验证换关链路。
        // 经 diagFireNext + onChange 中转，确保拿到成绩入账后的最新 onNext
        try? await Task.sleep(for: .seconds(3))
        diagFireNext = showResult
    }
    #endif
}
