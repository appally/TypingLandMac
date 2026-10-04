import SwiftUI
import TypeStarCore

// MARK: - 自由练分区（原「指法训练」页并入练习页）
// 「选意图 → 调参数 → 按开始」的三步流程对回访用户是纯摩擦。
// 三种意图各占一行的清单卡：键位练习 = 综合键位 + 标准练习，基准测试 = 限时测速，
// 行内选时长，点行即进练习场；想按行逐级学走「课程」分段。
// 视觉与课程关卡行同一套语法（图标 + 标题 + 副题 + 尾部行动），不再彩色瓦片喊话。
// 记档仍走 recordFree（.freePractice / .adaptive / .benchmark），引擎侧零改动。

struct FreePracticeSection: View {
    @Environment(AppModel.self) private var appModel
    /// 推入统一导航栈（AppRoute 由 MainView 组装目的地与记档闭包）
    let onPush: (AppRoute) -> Void

    /// 弱点特训计划（nil = 练习数据不足，行置灰）
    @State private var weakPlan: AdaptiveDrillPlan?

    /// 基准测试时长（默认 60 秒 / 1 分钟）
    @State private var benchmarkDuration: Int = 60

    /// 训练意图
    enum Kind: CaseIterable, Identifiable {
        case keys          // 键位练习（综合键位，标准练习）
        case weak          // 弱点特训（掌握度模型挑最弱键）
        case benchmark     // 基准测试（限时测速）

        var id: Self { self }

        var title: String {
            switch self {
            case .keys: return "键位练习"
            case .weak: return "弱点特训"
            case .benchmark: return "基准测试"
            }
        }

        var subtitle: String {
            switch self {
            case .keys: return "综合键位 · 标准练习"
            case .weak: return "专挑你最弱的键，重点练"
            case .benchmark: return "限时测速，看看现在的真实打字水平"
            }
        }

        var icon: String {
            switch self {
            case .keys: return "keyboard"
            case .weak: return "target"
            case .benchmark: return "speedometer"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Kind.allCases) { kind in
                startRow(kind)
                if kind != Kind.allCases.last {
                    Rectangle()
                        .fill(CourseStyle.divider)
                        .frame(height: 1)
                        .padding(.leading, 52)
                }
            }
        }
        .courseCard()
        .onAppear { recomputeWeakPlan() }
        .onChange(of: appModel.current?.id) { _, _ in recomputeWeakPlan() }
        #if DEBUG
        // 诊断钩子：TYPESTAR_DIAG_PUSH=training 直达「键位练习」练习场
        // （无头截图验证练习场布局；需配合 MainView / WorldMapView 的同名钩子
        // 先落到练习页自由练分段——TAB=training 才能保证本视图在屏上）。
        // TYPESTAR_DIAG_TRAINING=benchmark 改落「基准测试」练习场——限时测速的
        // 结算面截图机位（配 AUTOPLAY + LATE 拍）；=weak 改落「弱点特训」——
        // 键帽掌握度热力点的截图机位（配 SEED 的双字计时种子）
        .task {
            guard ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "training" else { return }
            let training = ProcessInfo.processInfo.environment[AppDiagnostics.diagTraining]
            let kind: Kind = training == "benchmark" ? .benchmark
                : training == "weak" ? .weak : .keys
            guard let plan = makePlan(for: kind) else { return }
            onPush(.training(plan, recordMode(for: kind)))
        }
        #endif
    }

    // MARK: 意图行（整行即按钮；基准测试行内嵌时长选择）

    @ViewBuilder
    private func startRow(_ kind: Kind) -> some View {
        let ready = isReady(kind)
        HStack(spacing: 14) {
            // 图标：一枚墨灰线形符号，不带色块底——意图靠图形本身区分
            Image(systemName: kind.icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ready ? DS.muted : DS.faint)
                .frame(width: 24)
                .padding(.leading, 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(kind.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(ready ? DS.ink : DS.muted)
                HStack(spacing: 8) {
                    Text(kind.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(DS.muted)
                    statusChip(kind)
                }
                if kind == .benchmark {
                    durationPicker
                }
            }
            Spacer()
            if kind == .benchmark {
                benchmarkStartButton
            } else {
                Group {
                    if ready {
                        KeycapDot(diameter: 30, icon: "play.fill", iconSize: 12)
                    } else {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.faint)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(DS.divider))
                    }
                }
                .padding(.trailing, 18)
            }
        }
        .padding(.vertical, 14)
        .background(hoveredRow(kind) ? DS.hover : .clear)
        .contentShape(Rectangle())
        .onHover { hover in
            guard kind != .benchmark else { return }
            rowHover[kind] = hover
            if hover { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .onTapGesture {
            guard ready, kind != .benchmark, let plan = makePlan(for: kind) else { return }
            onPush(.training(plan, recordMode(for: kind)))
        }
        .opacity(ready ? 1 : 0.75)
    }

    /// 行悬停浅底（基准测试行有自己的按钮，不整行可点）
    @State private var rowHover: [Kind: Bool] = [:]
    private func hoveredRow(_ kind: Kind) -> Bool { rowHover[kind] == true }

    /// 基准测试时长（1/3/5 分钟无感切档，选中 = 墨色小药丸）
    private var durationPicker: some View {
        HStack(spacing: 4) {
            ForEach([60, 180, 300], id: \.self) { seconds in
                let selected = benchmarkDuration == seconds
                Button {
                    benchmarkDuration = seconds
                } label: {
                    Text("\(seconds / 60) 分钟")
                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                        // 选中芯片 = ink 令牌填充：星空模式下 ink 翻转为浅色，标签必须
                        // 跟随 onFill 换墨黑（硬编码 .white 会在暗色主题下沉进浅底）
                        .foregroundStyle(selected ? DS.onFill : DS.muted)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(selected ? DS.ink : DS.divider))
                }
                .buttonStyle(.plain)
                .cursor(.pointingHand)
            }
        }
        .padding(.top, 2)
    }

    /// 基准测试的行动按钮（时长在行内选，所以行动收敛到一枚按钮）
    private var benchmarkStartButton: some View {
        Button {
            if let plan = makePlan(for: .benchmark) {
                onPush(.training(plan, recordMode(for: .benchmark)))
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .semibold))
                Text("开始测速")
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(DS.onFill)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            // 多邻国式键帽：面 + 向下探出的厚唇边 + 底缘接触影（同 KeycapChrome 主按钮）
            .modifier(KeycapChrome(pressed: false,
                                   face: DS.accent,
                                   edge: DS.accentDeep,
                                   cornerRadius: 8,
                                   lipDepth: 3))
        }
        .buttonStyle(CardPressStyle())
        .cursor(.pointingHand)
        .padding(.trailing, 14)
    }

    /// 行尾实时状态：不用点就能看出这意图现在能不能练、练什么
    @ViewBuilder
    private func statusChip(_ kind: Kind) -> some View {
        switch kind {
        case .keys:
            if !keyPoolNonEmpty {
                Text("词库暂不可用")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.muted)
            }
        case .weak:
            if let plan = weakPlan {
                Text("重点 \(plan.focusKeys.map(String.init).joined(separator: " · "))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.accent)
            } else {
                Text("先完成几次练习解锁")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.muted)
            }
        case .benchmark:
            EmptyView()
        }
    }

    // MARK: 就绪判断与计划组装

    private func isReady(_ kind: Kind) -> Bool {
        switch kind {
        case .keys: return keyPoolNonEmpty
        case .weak: return weakPlan != nil
        // 基准测试同样吃综合词池：空池时照常可点会推入 0 单元死局
        case .benchmark: return keyPoolNonEmpty
        }
    }

    /// 综合词池是否非空（唯一实现在 CurriculumStore，星乐场共用）
    private var keyPoolNonEmpty: Bool {
        CurriculumStore.compositeWordPoolAvailable(appModel.curriculum.wordSets)
    }

    /// 本局写入练习记录的模式
    private func recordMode(for kind: Kind) -> PracticeMode {
        switch kind {
        case .keys: return .freePractice
        case .weak: return .adaptive
        case .benchmark: return .benchmark
        }
    }

    private func makePlan(for kind: Kind) -> SessionPlan? {
        switch kind {
        case .keys:
            let sets = appModel.curriculum.wordSets
            let pool = (sets["homeShort"] ?? [])
                + (sets["topShort"] ?? []) + (sets["topMix"] ?? [])
                + (sets["bottomShort"] ?? []) + (sets["bottomMix"] ?? [])
                + (sets["commonBasic"] ?? []) + (sets["commonMid"] ?? [])
            return SessionPlan(title: "自由练",
                               subtitle: "综合键位",
                               units: CurriculumStore.session(from: pool, count: 15),
                               goals: StageGoals(),
                               stageId: nil,
                               game: .plain,
                               mode: .blockOnError,
                               profileId: appModel.current?.id)
        case .weak:
            guard let drill = weakPlan else { return nil }
            return SessionPlan(title: "自由练",
                               subtitle: drill.subtitle,
                               units: drill.units,
                               goals: StageGoals(),
                               stageId: nil,
                               game: .plain,
                               mode: .blockOnError,
                               profileId: appModel.current?.id)
        case .benchmark:
            let pool = (appModel.curriculum.wordSets["commonBasic"] ?? [])
                + (appModel.curriculum.wordSets["commonMid"] ?? [])
            let count = max(150, benchmarkDuration * 3)
            let minutes = benchmarkDuration / 60
            return SessionPlan(title: "自由练",
                               subtitle: "基准测试 · \(minutes) 分钟",
                               units: CurriculumStore.session(from: pool, count: count),
                               goals: StageGoals(),
                               stageId: nil,
                               game: .plain,
                               mode: .freeTyping,
                               benchmarkLimit: TimeInterval(benchmarkDuration),
                               profileId: appModel.current?.id)
        }
    }

    /// 弱点特训计划随档案/练习记录变化重算
    private func recomputeWeakPlan() {
        let pool = (appModel.curriculum.wordSets["commonBasic"] ?? [])
            + (appModel.curriculum.wordSets["commonMid"] ?? [])
            + (appModel.curriculum.wordSets["homeShort"] ?? [])
        weakPlan = AdaptivePlanner.plan(records: appModel.current?.sessionHistory ?? [],
                                        wordPool: pool)
    }
}

// MARK: - 行按下微沉（瓦片/行动按钮共用的按压反馈）

struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

