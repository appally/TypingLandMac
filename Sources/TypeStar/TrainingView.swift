import SwiftUI
import TypeStarCore

// MARK: - 指法训练：点卡片直接开练，零配置
// 「选意图 → 调参数 → 按开始」的三步流程对回访用户是纯摩擦。
// 这里把每张意图卡片本身做成开始按钮：键位练习 = 综合键位 + 标准练习，
// 基准测试 = 1 分钟限时，点下即进练习场；想按行逐级学走「课程」页。
// 记档仍走 recordFree（.freePractice / .adaptive / .benchmark），引擎侧零改动。

struct TrainingLauncherView: View {
    @Environment(AppModel.self) private var appModel

    /// 路由同时携带记档模式：点卡那一刻就定死这局怎么记账
    enum Route: Hashable { case practice(SessionPlan, PracticeMode) }
    @State private var path: [Route] = []

    /// 弱点特训计划（nil = 练习数据不足，卡片置灰）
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
            case .keys: return "综合键位 · 标准练习，点击直接开始"
            case .weak: return "智能挑选你最弱的键重点打"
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

        var tint: (color: Color, edge: Color) {
            switch self {
            case .keys: return (Duo.blue, Duo.blueEdge)
            case .weak: return (Duo.purple, Duo.purpleEdge)
            case .benchmark: return (Duo.orange, Duo.orangeEdge)
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("想练什么？")
                                .font(.system(size: 24, weight: .heavy, design: .rounded))
                                .foregroundStyle(Duo.text)
                            Text("点一张卡片，直接开始")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(Duo.dim)
                        }
                        VStack(spacing: 14) {
                            ForEach(Kind.allCases) { kind in
                                startCard(kind)
                            }
                        }
                    }
                    .padding(.horizontal, 48)
                    .padding(.top, 28)
                    .padding(.bottom, 40)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                    // 三张卡在竖向空间里居中，大窗口不再一屏空底
                    .frame(minHeight: geo.size.height, alignment: .center)
                }
            }
            .background(Duo.bg)
            .onChange(of: appModel.tabResetTick["training"]) { _, _ in
                path.removeAll()
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .practice(let plan, let mode):
                    PracticeView(plan: plan) { result, diagnostics in
                        appModel.recordFree(result,
                                            diagnostics: diagnostics,
                                            mode: mode,
                                            forProfile: plan.profileId)
                    }
                }
            }
        }
        .onAppear { recomputeWeakPlan() }
        .onChange(of: appModel.current?.id) { _, _ in recomputeWeakPlan() }
        #if DEBUG
        // 诊断钩子：TYPINGLAND_DIAG_PUSH=training 直达「键位练习」练习场
        // （无头截图验证练习场布局，与 WorldMapView / StatsView 的 push 钩子同款；
        // 需配合 MainView 的同名钩子先落到本 Tab）
        .task {
            guard ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_PUSH"] == "training",
                  let plan = makePlan(for: .keys) else { return }
            path.append(.practice(plan, recordMode(for: .keys)))
        }
        #endif
    }

    // MARK: 开始卡片（整卡即按钮或内嵌时长选择）

    @ViewBuilder
    private func startCard(_ kind: Kind) -> some View {
        let palette = kind.tint
        let ready = isReady(kind)
        if kind == .benchmark {
            benchmarkCard(palette: palette)
        } else {
            Button {
                if let plan = makePlan(for: kind) {
                    path.append(.practice(plan, recordMode(for: kind)))
                }
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(ready ? palette.color : Duo.locked)
                            .frame(width: 46, height: 46)
                            .shadow(color: ready ? palette.edge : Duo.lockedEdge, radius: 0, x: 0, y: 3)
                        Image(systemName: kind.icon)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(ready ? .white : Duo.lockedIcon)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(kind.title)
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.text)
                        Text(kind.subtitle)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(Duo.dim)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        statusChip(kind)
                    }
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(ready ? palette.color : Duo.locked)
                            .frame(width: 40, height: 40)
                            .shadow(color: ready ? palette.edge : Duo.lockedEdge, radius: 0, x: 0, y: 3)
                        Image(systemName: ready ? "play.fill" : "lock.fill")
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(ready ? .white : Duo.lockedIcon)
                    }
                }
                .padding(16)
                .frame(minHeight: 96)
                .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(ready ? palette.color.opacity(0.55) : Duo.border, lineWidth: 2)
                )
                .contentShape(RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(CardPressStyle())
            .disabled(!ready)
            .opacity(ready ? 1 : 0.8)
            .cursor(ready ? .pointingHand : .arrow)
        }
    }

    /// 基准测试专有卡片（支持 1/3/5 分钟无感切档）
    private func benchmarkCard(palette: (color: Color, edge: Color)) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(palette.color)
                    .frame(width: 46, height: 46)
                    .shadow(color: palette.edge, radius: 0, x: 0, y: 3)
                Image(systemName: Kind.benchmark.icon)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(Kind.benchmark.title)
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                Text(Kind.benchmark.subtitle)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    Text("测试时长:")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                    ForEach([60, 180, 300], id: \.self) { seconds in
                        let selected = benchmarkDuration == seconds
                        Button {
                            benchmarkDuration = seconds
                        } label: {
                            Text("\(seconds / 60) 分钟")
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .foregroundStyle(selected ? .white : Duo.text)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .background(
                                    Capsule().fill(selected ? palette.color : Duo.border.opacity(0.4))
                                )
                        }
                        .buttonStyle(.plain)
                        .cursor(.pointingHand)
                    }
                }
                .padding(.top, 2)
            }
            Spacer()
            Button {
                if let plan = makePlan(for: .benchmark) {
                    path.append(.practice(plan, recordMode(for: .benchmark)))
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .heavy))
                    Text("开始测速")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(palette.color)
                        .shadow(color: palette.edge, radius: 0, x: 0, y: 3)
                )
            }
            .buttonStyle(CardPressStyle())
            .cursor(.pointingHand)
        }
        .padding(16)
        .frame(minHeight: 96)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(palette.color.opacity(0.55), lineWidth: 2)
        )
    }

    /// 卡片上的实时状态：不用点就能看出这意图现在能不能练、练什么
    @ViewBuilder
    private func statusChip(_ kind: Kind) -> some View {
        switch kind {
        case .keys:
            if !keyPoolNonEmpty {
                chip("词库暂不可用", color: Duo.dim)
            }
        case .weak:
            if let plan = weakPlan {
                chip("重点 \(plan.focusKeys.map(String.init).joined(separator: " · "))",
                     color: kind.tint.color)
            } else {
                chip("先完成几次练习解锁", color: Duo.dim)
            }
        case .benchmark:
            EmptyView()
        }
    }

    private func chip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .heavy, design: .rounded))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.12)))
            .padding(.top, 3)
    }

    // MARK: 就绪判断与计划组装

    private func isReady(_ kind: Kind) -> Bool {
        switch kind {
        case .keys: return keyPoolNonEmpty
        case .weak: return weakPlan != nil
        case .benchmark: return true
        }
    }

    /// 综合词池是否非空（内置课程损坏/词包整包跳过时置灰，不把空场推进练习场）
    private var keyPoolNonEmpty: Bool {
        let sets = appModel.curriculum.wordSets
        return !(sets["homeShort"] ?? []).isEmpty
            || !(sets["topShort"] ?? []).isEmpty || !(sets["topMix"] ?? []).isEmpty
            || !(sets["bottomShort"] ?? []).isEmpty || !(sets["bottomMix"] ?? []).isEmpty
            || !(sets["commonBasic"] ?? []).isEmpty || !(sets["commonMid"] ?? []).isEmpty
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
            return SessionPlan(title: "指法训练",
                               subtitle: "综合键位",
                               units: CurriculumStore.session(from: pool, count: 15),
                               goals: StageGoals(),
                               stageId: nil,
                               game: .plain,
                               mode: .blockOnError,
                               profileId: appModel.current?.id)
        case .weak:
            guard let drill = weakPlan else { return nil }
            return SessionPlan(title: "指法训练",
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
            return SessionPlan(title: "指法训练",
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

// MARK: - 卡片按下下沉（多邻国 3D 语言，配合硬阴影唇边）

private struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .offset(y: configuration.isPressed ? 1 : 0)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

