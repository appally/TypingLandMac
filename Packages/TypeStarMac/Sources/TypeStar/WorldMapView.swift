import SwiftUI
import TypeStarCore

/// 练习页：课程与自由练二合一 ——「继续学习」hero 回答"接下来做什么"，
/// 其下一枚分段（课程 / 自由练）承载两种练法：课程 = 大纲式单元章节清单；
/// 自由练 = 键位练习 / 弱点特训 / 基准测试（原「指法训练」页并入，见 FreePracticeSection）。
/// 星乐场已升为一级模块（见 ArcadeView）。
/// 点「继续学习」/ 关卡行 / 回车即一键直达练习场：关卡详情过渡页已移除，
/// 目标与星级信息由课程页行内与结算层承载。
struct WorldMapView: View {
    @Environment(AppModel.self) private var appModel
    /// 推入统一导航栈（AppRoute 由 MainView 组装目的地与记档闭包）
    let onPush: (AppRoute) -> Void
    /// 从练习场返回时 +1：据此重新定位到推进后的当前关
    let courseReturnTick: Int

    /// 练习页分段：课程大纲 / 自由练
    enum Segment: Hashable { case course, free }
    @State private var segment: Segment = .course

    /// 键盘导航焦点（扁平关卡列表的下标；nil = 未进入键盘模式）
    @State private var keyboardIndex: Int?
    @FocusState private var mapFocused: Bool
    /// 是否已做过“回到当前关”的初始定位
    @State private var hasPositioned = false
    /// 点击锁定关卡时弹出的解锁条件气泡（关卡 id；nil = 不显示）
    @State private var lockedPopoverId: Int?
    /// 结业证书（全部主线通关后从完成卡领取）
    @State private var showCertificate = false

    var body: some View {
        ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        resumeHero
                        completedCard
                        controlRow
                        // 只画可见世界：词书馆的隐藏世界（hidden == true）不进课程页，
                        // 否则 40+ 本词书 × 9 关全渲染成清单，主线程能卡十几秒
                        if segment == .course {
                            ForEach(Array(mapWorlds.enumerated()), id: \.element.id) { worldIndex, world in
                                worldSection(world,
                                             previous: mapWorlds.first { $0.id == world.id - 1 },
                                             sectionIndex: worldIndex)
                                    .id(world.id)
                                    .modifier(EntryReveal(delay: 0.08 + Double(min(worldIndex, 3)) * 0.06,
                                                           distance: 16))
                            }
                        } else {
                            FreePracticeSection(onPush: onPush)
                        }
                    }
                    .padding(.horizontal, Chrome.contentGutter)
                    .padding(.top, 22)
                    .padding(.bottom, 72)   // 底部留白：最后一行不被窗口底边裁切
                    .frame(maxWidth: Chrome.contentWidth)
                    .frame(maxWidth: .infinity)
                }
                .background(CourseStyle.canvas)
                .overlay(alignment: .bottomTrailing) {
                    if segment == .course {
                        jumpToCurrentButton(proxy)
                    }
                }
                .focusable(true)
                .focused($mapFocused)
                .focusEffectDisabled()   // 键盘焦点不用系统蓝环（列表用自己的蓝色焦点环）
                .defaultFocus($mapFocused, true)
                .onKeyPress { press in
                    handleMapKey(press, proxy: proxy)
                }
                #if DEBUG
                // 诊断模式：1.5 秒后滚动定位（默认滚到最后一个世界，配合 AppRoot 的第二张自截；
                // TYPESTAR_DIAG_MAP=current 改为滚到当前关，截"进行中"的课程视觉；
                // =top 停在页顶，验证页头/继续学习卡视觉）——与下方 PUSH 钩子同为 DEBUG 专属
                .task {
                    guard ProcessInfo.processInfo.environment[AppDiagnostics.diag] == "1" else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    if ProcessInfo.processInfo.environment[AppDiagnostics.diagMap] == "current" {
                        if let id = currentStageId { proxy.scrollTo("stage-\(id)", anchor: .center) }
                    } else if ProcessInfo.processInfo.environment[AppDiagnostics.diagMap] == "top" {
                        // 停在页顶，不滚动
                    } else if let last = appModel.curriculum.visibleWorlds.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                #endif
                #if DEBUG
                // 诊断钩子：TYPESTAR_DIAG_PUSH=practice 直达当前关第一课时的练习场
                // （无头截图验证布局用，与 StatsView 的 report 钩子同款）。
                // TYPESTAR_DIAG_GAME=sword|appleCatch|whackMoles|balloons|plain 可强制指定
                // 游戏场景，验证四种玩法在真实窗口比例下的布局
                .task {
                    let env = ProcessInfo.processInfo.environment
                    guard env[AppDiagnostics.diagPush] == "practice" else { return }
                    let stars = appModel.current?.stageStars ?? [:]
                    let stage = mapWorlds.flatMap(\.stages).first { appModel.isUnlocked($0) && (stars[$0.id] ?? 0) == 0 }
                        ?? mapWorlds.flatMap(\.stages).first
                    guard let stage else { return }
                    // 强制指定游戏机位时跳过新键介绍课：介绍课恒为 plain 键盘教学屏，
                    // 落在它上面会让 TYPESTAR_DIAG_GAME 静默失效（截图机位截到引导页）
                    let lesson = env[AppDiagnostics.diagGame] != nil
                        ? (stage.lessons.first { if case .keyIntro = $0.content { return false }; return true }
                           ?? stage.lessons.first)
                        : stage.lessons.first
                    guard let lesson else { return }
                    let mode: ValidationMode = lesson.freeTyping == true ? .freeTyping : .blockOnError
                    let game = env[AppDiagnostics.diagGame].map { GameKind(id: $0) }
                        ?? GameKind(id: lesson.game)
                    var keyIntro = false
                    if case .keyIntro = lesson.content { keyIntro = true }
                    onPush(.course(SessionPlan(
                        title: stage.title, subtitle: lesson.title,
                        units: appModel.curriculum.makeUnits(for: lesson),
                        goals: keyIntro
                            ? StageGoals(accuracy: 1.01, cpm1: 0, cpm2: 0, cpmMax: 0)
                            : appModel.curriculum.resolvedGoals(for: stage),
                        stageId: stage.id, game: keyIntro ? .plain : game, mode: mode,
                        profileId: appModel.current?.id, lessonId: lesson.id,
                        keyIntro: keyIntro)))
                }
                #endif
                .onAppear {
                    mapFocused = true
                    // 诊断钩子：TYPESTAR_DIAG_TAB=training 落到自由练分段
                    // （指法训练页并入练习页后，截图链路保持同一入口名；
                    //  arcade 已是一级 Tab，由 MainView 直接落）
                    if ProcessInfo.processInfo.environment[AppDiagnostics.diagTab] == "training" {
                        segment = .free
                    }
                    positionOnFirstAppear(proxy)
                }
                // 窗口每次变为 key（启动、⌘Tab 回来）都恢复键盘焦点，否则方向键静默失效
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                    mapFocused = true
                }
                .onChange(of: courseReturnTick) { _, _ in
                    // 从练习返回 → 回到课程分段并重新定位到推进后的当前关
                    segment = .course
                    keyboardIndex = nil
                    mapFocused = true
                    if let id = currentStageId {
                        withAnimation(.easeOut(duration: 0.3)) {
                            proxy.scrollTo("stage-\(id)", anchor: .center)
                        }
                    }
                }
            }
    }

    // MARK: 页面骨架（继续学习 hero / 分段控制 / 完成）

    /// 「继续学习」hero：整页唯一的主动行动卡，回答"我接下来学什么"。
    /// 原品牌横幅（晨空 + 吉祥物 + 星尘）已并入成长页——练习页只留学习本身；
    /// 新玩家在此拿到第一课指引，不再单独弹欢迎卡。
    @ViewBuilder
    private var resumeHero: some View {
        if let id = currentStageId,
           let stage = appModel.curriculum.stage(id: id),
           let world = appModel.curriculum.world(of: id) {
            let palette = Duo.worldPalette(world.colorHex)
            let goals = appModel.curriculum.resolvedGoals(for: stage)
            let plan = appModel.directStagePlan(stage: stage)
            let isNew = (appModel.current?.stageStars.values.reduce(0, +) ?? 0) == 0
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Circle().fill(palette.color).frame(width: 6, height: 6)
                        ZenSectionLabel(text: "接下来 · 单元 \(world.id) \(world.name)")
                    }
                    Text("第 \(stage.index) 关 · \(stage.title)")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DS.ink)
                    Text(isNew
                         ? "打字时跟着下方键盘亮起的键位敲，从 F 和 J 开始"
                         : "目标：准确率 ≥ \(Int(goals.accuracy * 100))% · 速度 ≥ \(goals.cpm1) 字/分")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(DS.muted)
                }
                Spacer()
                Button {
                    keyboardIndex = nil
                    if let plan { onPush(.course(plan)) }
                } label: {
                    CourseCTALabel(title: isNew ? "开始学习" : "继续学习")
                }
                .buttonStyle(CourseButtonStyle())
                .keyboardShortcut(.defaultAction)
                .focusEffectDisabled()   // 默认按钮的系统焦点光圈在纸面白卡上显形为键帽上缘灰晕，压掉
                .disabled(plan == nil)
                .help(plan != nil ? "直接开始练习 (Return)" : "词包缺失，暂时无法开始")
            }
            .padding(20)
            .courseCard(strong: true)
            .modifier(EntryReveal(delay: 0.02, distance: 14))
        }
    }

    /// 分段控制行：课程 / 自由练 + 全课程进度（进度只在课程分段出现，
    /// 自由练没有"关卡数"的语义）
    private var controlRow: some View {
        HStack {
            DuoSegmentedPicker(options: [Segment.course, .free],
                               selection: $segment,
                               label: { segment in
                                   switch segment {
                                   case .course: return "课程"
                                   case .free: return "自由练"
                                   }
                               })
            Spacer()
            if segment == .course {
                overallProgress
            }
        }
        .animation(Motion.smooth, value: segment)
    }

    /// 全课程进度（已通过关卡数；星数是奖励，不在头部展示）
    private var overallProgress: some View {
        let stages = appModel.curriculum.visibleStages
        let stars = appModel.current?.stageStars ?? [:]
        let passed = stages.filter { (stars[$0.id] ?? 0) >= 1 }.count
        let ratio = stages.isEmpty ? 0 : Double(passed) / Double(stages.count)
        return HStack(spacing: 10) {
            Text("\(passed)/\(stages.count) 关")
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(DS.muted)
            ProgressBackground(width: 88, ratio: ratio, color: DS.accent)
        }
    }

    /// 全部通关状态：课程页不出现"无当前关"的空白，给一个明确的完成面；
    /// 通关即解锁结业证书（N1 成果证明：名字 + 日期 + 三项成绩，可导出留念）
    @ViewBuilder
    private var completedCard: some View {
        let stars = appModel.current?.stageStars ?? [:]
        let earned = appModel.curriculum.visibleStages.reduce(0) { $0 + (stars[$1.id] ?? 0) }
        if currentStageId == nil, earned > 0 {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Duo.green)
                Text("全部关卡已完成")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Duo.text)
                Text("可以回头挑战白金星，或去「书房」扩展词汇量")
                    .font(.system(size: 12))
                    .foregroundStyle(Duo.dim)
                Spacer()
                if let profile = appModel.current {
                    Button {
                        showCertificate = true
                    } label: {
                        Label("结业证书", systemImage: "seal.fill")
                    }
                    .buttonStyle(DuoButtonStyle(color: DS.goldSoft, textColor: DS.ink))
                    .fixedSize()
                    .sheet(isPresented: $showCertificate) {
                        CertificateView(profile: profile,
                                        worldCount: mapWorlds.count,
                                        stageCount: appModel.curriculum.visibleStages.count,
                                        // 星数与 completedCard 同口径：只算可见世界
                                        // （词书/文库的章节星记在同一本账，混入会超分母）
                                        totalStars: appModel.curriculum.visibleStages
                                            .reduce(0) { $0 + (profile.stageStars[$1.id] ?? 0) },
                                        onClose: { showCertificate = false })
                    }
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(DS.accentSoft))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(DS.accent.opacity(0.18), lineWidth: 1))
        }
    }

    /// 地图上的世界：与 StatsView 世界进度同口径，只含可见世界
    private var mapWorlds: [WorldData] {
        appModel.curriculum.visibleWorlds
    }

    // MARK: 定位与键盘导航

    /// 扁平关卡列表（世界顺序展开）
    private var flatStages: [StageData] {
        mapWorlds.flatMap(\.stages)
    }

    private func worldBaseIndex(_ worldIndex: Int) -> Int {
        mapWorlds.prefix(worldIndex).reduce(0) { $0 + $1.stages.count }
    }

    private func stageUnlocked(_ stage: StageData) -> Bool {
        guard let world = appModel.curriculum.world(of: stage.id) else { return false }
        let stars = appModel.current?.stageStars ?? [:]
        return appModel.curriculum.isWorldUnlocked(world, stars: stars) && appModel.isUnlocked(stage)
    }

    /// 当前进行中的关卡（第一个已解锁且未通过的；隐藏词书世界不参与主线定位）
    private var currentStageId: Int? {
        let stars = appModel.current?.stageStars ?? [:]
        for world in mapWorlds
        where appModel.curriculum.isWorldUnlocked(world, stars: stars) {
            if let stage = world.stages.first(where: { appModel.isUnlocked($0) && (stars[$0.id] ?? 0) == 0 }) {
                return stage.id
            }
        }
        return nil
    }

    /// 首次进入：已有进度的玩家直接定位到当前关；新玩家停在顶部看「继续学习」卡
    private func positionOnFirstAppear(_ proxy: ScrollViewProxy) {
        guard !hasPositioned else { return }
        hasPositioned = true
        // 诊断钩子 TYPESTAR_DIAG_MAP=top：停在页顶截页头/继续学习卡
        if ProcessInfo.processInfo.environment[AppDiagnostics.diagMap] == "top" { return }
        let earned = appModel.current?.stageStars.values.reduce(0, +) ?? 0
        guard earned > 0, let id = currentStageId else { return }
        proxy.scrollTo("stage-\(id)", anchor: .center)
    }

    /// 悬浮「回到当前关」按钮：滚远了也能一键回位（白底描边 + 柔和投影，克制版）
    @ViewBuilder
    private func jumpToCurrentButton(_ proxy: ScrollViewProxy) -> some View {
        if let id = currentStageId {
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    proxy.scrollTo("stage-\(id)", anchor: .center)
                }
            } label: {
                Image(systemName: "location.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DS.muted)
                    .frame(width: 38, height: 38)
                    .background(
                        Circle()
                            .fill(DS.surface)
                            .shadow(color: .black.opacity(0.08), radius: 8, x: 0, y: 2)
                    )
                    .overlay(Circle().strokeBorder(DS.line, lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .cursor(.pointingHand)
            .help("定位到当前关卡")
            .padding(20)
        }
    }

    private func handleMapKey(_ press: KeyPress, proxy: ScrollViewProxy) -> KeyPress.Result {
        let stages = flatStages
        guard !stages.isEmpty else { return .ignored }
        lockedPopoverId = nil
        switch press.key {
        case .downArrow, .rightArrow:
            moveFocus(stages, delta: 1, proxy: proxy)
            return .handled
        case .upArrow, .leftArrow:
            moveFocus(stages, delta: -1, proxy: proxy)
            return .handled
        case .return:
            if let i = keyboardIndex, stages.indices.contains(i), stageUnlocked(stages[i]),
               let plan = appModel.directStagePlan(stage: stages[i]) {
                onPush(.course(plan))
                return .handled
            }
            return .ignored
        default:
            return .ignored
        }
    }

    /// 上/下移动键盘焦点，跳过锁定关卡并滚动到可见
    private func moveFocus(_ stages: [StageData], delta: Int, proxy: ScrollViewProxy) {
        var i = keyboardIndex ?? currentStageId.flatMap { id in
            stages.firstIndex { $0.id == id }
        } ?? -1
        repeat {
            i += delta
        } while stages.indices.contains(i) && !stageUnlocked(stages[i])
        guard stages.indices.contains(i) else { return }
        keyboardIndex = i
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("stage-\(stages[i].id)", anchor: .center)
        }
    }

    // MARK: 单元章节（章节头 + 关卡清单卡）

    private func worldSection(_ world: WorldData, previous: WorldData?, sectionIndex: Int) -> some View {
        let palette = Duo.worldPalette(world.colorHex)
        let stars = appModel.current?.stageStars ?? [:]
        let unlocked = appModel.curriculum.isWorldUnlocked(world, stars: stars)
        let passed = world.stages.filter { (stars[$0.id] ?? 0) >= 1 }.count
        let total = world.stages.count
        let worldIndex = mapWorlds.firstIndex { $0.id == world.id } ?? 0

        return VStack(alignment: .leading, spacing: 12) {
            worldHeader(world, palette: palette, unlocked: unlocked,
                        passed: passed, total: total, previous: previous)
            stageListCard(world, palette: palette, unlocked: unlocked,
                          baseIndex: worldBaseIndex(worldIndex), sectionIndex: sectionIndex)
        }
    }

    /// 章节头 = 行星星站：参数化行星徽章 + 单元名（白）与副标题，右侧进度条
    /// （锁定 = 解锁条件）。行星即星座路径上的站点
    private func worldHeader(_ world: WorldData, palette: (color: Color, edge: Color), unlocked: Bool,
                             passed: Int, total: Int, previous: WorldData?) -> some View {
        HStack(spacing: 12) {
            let theme: PlanetNodeView.Theme = {
                // 内置六世界（含数字群岛、标点海湾）直接用预设；词包世界从主题色派生通用样式
                if world.id >= 1, world.id <= PlanetNodeView.worldPresets.count {
                    return PlanetNodeView.worldPresets[world.id - 1]
                }
                return PlanetNodeView.Theme(base: world.colorHex, land: "#FFFFFF",
                                            landEdge: "#D8DCE8", style: .spots)
            }()
            PlanetNodeView(theme: theme, ring: true, face: unlocked)
                .frame(width: 44, height: 44)
                .opacity(unlocked ? 1 : 0.35)
            VStack(alignment: .leading, spacing: 2) {
                Text("单元 \(world.id) · \(world.name)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Duo.text)
                Text(world.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Duo.dim)
            }
            Spacer()
            if unlocked {
                Text("\(passed)/\(total)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Duo.dim)
                ProgressBackground(width: 64, ratio: total > 0 ? Double(passed) / Double(total) : 0,
                                   color: palette.color)
            } else {
                Label(previous.map { "完成「\($0.name)」后解锁" } ?? "完成前置单元后解锁",
                      systemImage: "lock.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Duo.lockedIcon)
            }
        }
        .padding(.leading, 4)
    }

    /// 关卡清单卡：悬浮白卡（锁定 = 哑光平底卡，读作"未激活层"），行间发丝分隔线
    private func stageListCard(_ world: WorldData, palette: (color: Color, edge: Color),
                               unlocked: Bool, baseIndex: Int, sectionIndex: Int) -> some View {
        let stars = appModel.current?.stageStars ?? [:]
        let currentId = currentStageId

        return VStack(spacing: 0) {
            ForEach(Array(world.stages.enumerated()), id: \.element.id) { i, stage in
                let nodeUnlocked = unlocked && appModel.isUnlocked(stage)
                stageRow(stage, palette: palette, unlocked: nodeUnlocked,
                         stars: stars[stage.id] ?? 0, isCurrent: stage.id == currentId,
                         isKeyboardFocused: keyboardIndex == baseIndex + i,
                         entryDelay: Double(min(i, 8)) * 0.03 + Double(min(sectionIndex, 3)) * 0.06)
                    .id("stage-\(stage.id)")
                if i < world.stages.count - 1 {
                    Rectangle()
                        .fill(CourseStyle.divider)
                        .frame(height: 1)
                        .padding(.leading, 56)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 14)
            .fill(unlocked ? Duo.snow : CourseStyle.lockedFill))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(unlocked ? 0.045 : 0), radius: 11, x: 0, y: 3)
        .overlay(
            // 已解锁卡靠阴影浮起不描边；锁定卡无阴影，一道发丝线守住轮廓
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(unlocked ? Color.clear : CourseStyle.hairline, lineWidth: 1)
        )
    }

    /// 单个关卡行：状态圆标 + 标题/内容 + 星级（当前关 = 淡染底 + 主题色条 + 开始按钮）。
    /// 点击即一键开练：未通关从首课时进（新键介绍课在前），已通关回刷计分课时
    private func stageRow(_ stage: StageData, palette: (color: Color, edge: Color),
                          unlocked: Bool, stars: Int, isCurrent: Bool,
                          isKeyboardFocused: Bool, entryDelay: Double) -> some View {
        Button {
            if unlocked {
                keyboardIndex = nil
                if let plan = appModel.directStagePlan(stage: stage) {
                    onPush(.course(plan))
                }
            } else {
                lockedPopoverId = stage.id
            }
        } label: {
            StageRowView(stage: stage, palette: palette, unlocked: unlocked,
                         stars: stars, isCurrent: isCurrent,
                         isKeyboardFocused: isKeyboardFocused, entryDelay: entryDelay)
        }
        .buttonStyle(.plain)
        .popover(isPresented: lockedBinding(stage), arrowEdge: .bottom) {
            lockedPopover(stage)
        }
    }

    /// 锁定关 popover 的显示绑定（一次只弹一个）
    private func lockedBinding(_ stage: StageData) -> Binding<Bool> {
        Binding(get: { lockedPopoverId == stage.id },
                set: { shown in
                    if !shown && lockedPopoverId == stage.id { lockedPopoverId = nil }
                })
    }

    /// 锁定关的解锁条件气泡：列出前置关卡与各自的通过状态
    private func lockedPopover(_ stage: StageData) -> some View {
        let prereqs = stage.requires.compactMap { appModel.curriculum.stage(id: $0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Duo.lockedIcon)
                Text(stage.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Duo.text)
            }
            if prereqs.isEmpty {
                Text("完成前面的关卡后解锁")
                    .font(.system(size: 12))
                    .foregroundStyle(Duo.dim)
            } else {
                Text("需要先通过以下关卡：")
                    .font(.system(size: 12))
                    .foregroundStyle(Duo.dim)
                ForEach(prereqs) { p in
                    let got = appModel.stars(for: p) > 0
                    HStack(spacing: 6) {
                        Image(systemName: got ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(got ? Duo.green : Duo.lockedIcon)
                        Text(p.title)
                            .font(.system(size: 13))
                            .foregroundStyle(Duo.text)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 250, alignment: .leading)
    }
}

/// 词表 id → 孩子能读懂的名字（关卡行副标题用）。漏网 id 一律落「常用词」
/// 兜底，绝不把内部标识符裸露在界面上
private func wordSetLabel(_ id: String) -> String {
    switch id {
    case "homeShort": return "主键行短词"
    case "homeMore": return "主键行词"
    case "topShort": return "上排词"
    case "topMore": return "上排巩固词"
    case "topMix": return "跨排词"
    case "bottomShort": return "下排词"
    case "bottomMix": return "下排进阶词"
    case "bottomMore": return "下排巩固词"
    case "commonBasic": return "三字母常用词"
    case "commonMid": return "进阶常用词"
    case "commonLong": return "长常用词"
    case "numberWords": return "数字词"
    case "shiftWords": return "大写词"
    case "sentences": return "句子"
    case "realSentences": return "真实句子"
    case "pinyinInitials": return "声母"
    case "pinyinFinals": return "韵母"
    case "pinyinV": return "含 ü 的拼音词"
    case "pinyinWhole": return "整体认读音节"
    case "pinyinSyllables": return "拼音音节"
    case "pinyinWords": return "拼音词"
    case "pinyinPhrases": return "拼音短语"
    case "punctBasic": return "基础标点"
    case "punctPeriod": return "句号"
    case "punctQuote": return "引号"
    case "punctApos": return "撇号"
    case "punctMixed": return "标点混合"
    case "punctShift": return "上档标点"
    default: return "常用词"
    }
}

/// 课时内容摘要（关卡行副标题用它预告"这一关练什么"）
private func lessonContentSummary(_ lesson: LessonData) -> String {
    switch lesson.content {
    case .wordSet(let id, let count):
        return "词表 · \(wordSetLabel(id)) ×\(count)"
    case .characters(let chars, let count):
        return "字符练习 · \(chars) ×\(count)"
    case .pairs(let count):
        return "基准键随机对 ×\(count)"
    case .keyIntro(let chars, let count):
        return "新键热身 · \(chars) ×\(count)"
    }
}

/// 关卡清单行：状态圆标（完成 ✓ / 当前关主题色 / 未解锁锁形）+ 标题与内容 + 紧凑星级。
/// 悬停有淡灰底和手型光标；键盘焦点为蓝色描边环；入场级联淡入（尊重"减弱动态"）。
private struct StageRowView: View {
    let stage: StageData
    let palette: (color: Color, edge: Color)
    let unlocked: Bool
    let stars: Int
    let isCurrent: Bool
    var isKeyboardFocused = false
    var entryDelay: Double = 0

    @State private var hovered = false

    var body: some View {
        HStack(spacing: 14) {
            statusBadge
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(stage.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(unlocked ? Duo.text : Duo.dim)
                    if stage.isBoss {
                        Text("测验")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.color)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(palette.color.opacity(0.12)))
                    }
                }
                Text(rowSubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Duo.dim)
                    .lineLimit(1)
            }
            Spacer()
            if isCurrent {
                Text("开始")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DS.onFill)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    // 多邻国式键帽：圆角矩形面 + 向下探出的厚唇边（与继续学习同款
                    // KeycapChrome；胶囊的 offset 唇边会在两端露细条，故用圆角矩形）
                    .modifier(KeycapChrome(pressed: false,
                                           face: DS.accent,
                                           edge: DS.accentDeep,
                                           cornerRadius: 9,
                                           lipDepth: 3))
            } else if stars > 0 {
                CourseStarsView(stars: stars, count: 5)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background {
            if isCurrent {
                // 当前关 = 3px 强调色边条 + 极淡同色衬底，全页唯一的"进行中"标记
                HStack(spacing: 0) {
                    Rectangle().fill(DS.accent).frame(width: 3)
                    Rectangle().fill(DS.accent.opacity(0.045))
                }
            } else if hovered && unlocked {
                Rectangle().fill(DS.hover)
            }
        }
        .overlay {
            if isKeyboardFocused {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(DS.accent, lineWidth: 2)
                    .padding(2)
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            hovered = hovering
            if hovering { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .animation(Motion.hover, value: hovered)
        .animation(Motion.hover, value: isKeyboardFocused)
        .modifier(EntryReveal(delay: entryDelay, distance: 6))
        .accessibilityLabel("\(stage.title)，第 \(stage.index) 关，\(stars) 颗星\(unlocked ? "" : "，未解锁")")
        .help(unlocked ? "第 \(stage.index) 关 · \(stage.title)"
                       : "「\(stage.title)」未解锁，点击查看解锁条件")
    }

    private var rowSubtitle: String {
        // 锁定行也展示课时内容：锁形圆标已说明状态，副标题承担"预告学什么"的信息
        if stage.lessons.count == 1, let lesson = stage.lessons.first {
            return lessonContentSummary(lesson)
        }
        return "\(stage.lessons.count) 个课时"
    }

    /// 状态圆标：完成 = 绿色淡染勾；当前 = 主题色实心序号；可练未打 = 描边序号；锁定 = 灰锁
    @ViewBuilder
    private var statusBadge: some View {
        let diameter: CGFloat = 26
        if !unlocked {
            Image(systemName: "lock.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Duo.lockedIcon)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(Duo.border.opacity(0.35)))
        } else if stars > 0 {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Duo.green)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(DS.accentSoft))
        } else if isCurrent {
            Text("\(stage.index)")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DS.onFill)
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(DS.accent))
        } else {
            Text("\(stage.index)")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Duo.dim)
                .frame(width: diameter, height: diameter)
                .background(Circle().strokeBorder(Duo.border, lineWidth: 1.5))
        }
    }
}

/// 统一规格的迷你进度条（页面头 96pt / 章节头 64pt）：低透明度黑轨道，
/// 首次出现时从 0 弹簧展开（尊重"减弱动态"）
struct ProgressBackground: View {
    let width: CGFloat
    let ratio: Double
    let color: Color
    /// 轨道色覆盖（深空页用白 18%，默认日间黑 7%）
    var track: Color? = nil

    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(track ?? DS.divider)
            if ratio > 0 {
                Capsule()
                    .fill(color)
                    .frame(width: appeared ? max(4, width * CGFloat(min(max(ratio, 0), 1))) : 0)
            }
        }
        .frame(width: width, height: 4)
        .onAppear {
            guard !appeared else { return }
            withAnimation(reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.9).delay(0.15)) {
                appeared = true
            }
        }
        // ratio 后续更新（过关归来重定位）平滑过渡——此前只在入场时动，数值瞬跳
        .animation(reduceMotion ? nil : Motion.smooth, value: ratio)
    }
}

/// 级联入场：淡入 + 上浮（弹簧物理），尊重"减弱动态"无障碍设置；
/// 只动 transform/opacity，不触发布局重排
struct EntryReveal: ViewModifier {
    let delay: Double
    var distance: CGFloat = 16
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : distance)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.88).delay(delay)) {
                        shown = true
                    }
                }
            }
    }
}
