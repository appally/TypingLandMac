import SwiftUI
import TypeStarCore

/// 多邻国式学习路径：章节横幅 + 星星进度行 + 平滑蜿蜒节点路径 + 当前关脉冲光环 + START 气泡。
/// （课程 JSON 里的 x/y 坐标保留作兼容，此视图按节点序号计算蜿蜒槽位。）
struct WorldMapView: View {
    @Environment(AppModel.self) private var appModel
    @State private var path: [Route] = []
    /// 键盘导航焦点（扁平关卡列表的下标；nil = 未进入键盘模式）
    @State private var keyboardIndex: Int?
    @FocusState private var mapFocused: Bool
    /// 是否已做过“回到当前关”的初始定位
    @State private var hasPositioned = false
    /// 点击锁定关卡时弹出的解锁条件气泡（关卡 id；nil = 不显示）
    @State private var lockedPopoverId: Int?

    enum Route: Hashable {
        case stage(Int)
        case practice(SessionPlan)
    }

    /// 蜿蜒槽位（水平归一化位置），按节点序号循环
    private let slots: [CGFloat] = [0.5, 0.24, 0.72, 0.32, 0.64]
    private let rowHeight: CGFloat = 118
    private let nodeSize: CGFloat = 66

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 48) {
                        welcomeCard
                        // 只画可见世界：词书馆的隐藏世界（hidden == true）不进地图，
                        // 否则 40+ 本词书 × 9 关全画上蜿蜒路径，主线程能卡十几秒
                        ForEach(Array(mapWorlds.enumerated()), id: \.element.id) { worldIndex, world in
                            worldSection(world,
                                         previous: worldIndex > 0 ? mapWorlds[worldIndex - 1] : nil,
                                         baseIndex: worldBaseIndex(worldIndex))
                                .id(world.id)
                        }
                    }
                    .padding(.horizontal, 48)
                    .padding(.top, 32)
                    .padding(.bottom, 80)   // 底部留白：最后一关的星行不被窗口底边裁切
                    .frame(maxWidth: 880)
                    .frame(maxWidth: .infinity)
                }
                .background(Duo.bg)
                .overlay(alignment: .bottomTrailing) {
                    jumpToCurrentButton(proxy)
                }
                .focusable(true)
                .focused($mapFocused)
                .focusEffectDisabled()   // 键盘焦点不用系统蓝环（地图用自己的蓝色焦点环）
                .defaultFocus($mapFocused, true)
                .onKeyPress { press in
                    handleMapKey(press, proxy: proxy)
                }
                // 诊断模式：1.5 秒后滚动定位（默认滚到最后一个世界，配合 AppRoot 的第二张自截；
                // TYPINGLAND_DIAG_MAP=current 改为滚到当前关，截"进行中"的地图视觉）
                .task {
                    guard ProcessInfo.processInfo.environment["TYPINGLAND_DIAG"] == "1" else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    if ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_MAP"] == "current" {
                        if let id = currentStageId { proxy.scrollTo("stage-\(id)", anchor: .center) }
                    } else if let last = appModel.curriculum.visibleWorlds.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                #if DEBUG
                // 诊断钩子：TYPINGLAND_DIAG_PUSH=stage 直达当前关详情；=practice 直达该关
                // 第一课时的练习场（无头截图验证布局用，与 StatsView 的 report 钩子同款）。
                // TYPINGLAND_DIAG_GAME=sword|appleCatch|whackMoles|balloons|plain 可强制指定
                // 游戏场景，验证四种玩法在真实窗口比例下的布局
                .task {
                    let env = ProcessInfo.processInfo.environment
                    let push = env["TYPINGLAND_DIAG_PUSH"]
                    guard push == "stage" || push == "practice" else { return }
                    let stars = appModel.current?.stageStars ?? [:]
                    let stage = mapWorlds.flatMap(\.stages).first { appModel.isUnlocked($0) && (stars[$0.id] ?? 0) == 0 }
                        ?? mapWorlds.flatMap(\.stages).first
                    guard let stage else { return }
                    if push == "stage" {
                        path.append(.stage(stage.id))
                        return
                    }
                    guard let lesson = stage.lessons.first else { return }
                    var mode: ValidationMode = .blockOnError
                    if case .wordSet(let id, _) = lesson.content, id == "sentences" { mode = .freeTyping }
                    let game = env["TYPINGLAND_DIAG_GAME"].map { GameKind(id: $0) }
                        ?? GameKind(id: lesson.game)
                    path.append(.practice(SessionPlan(
                        title: stage.title, subtitle: lesson.title,
                        units: appModel.curriculum.makeUnits(for: lesson),
                        goals: appModel.curriculum.resolvedGoals(for: stage),
                        stageId: stage.id, game: game, mode: mode,
                        profileId: appModel.current?.id, lessonId: lesson.id)))
                }
                #endif
                .onAppear {
                    mapFocused = true
                    positionOnFirstAppear(proxy)
                }
                // 窗口每次变为 key（启动、⌘Tab 回来）都恢复键盘焦点，否则方向键静默失效
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                    mapFocused = true
                }
                .onChange(of: path) { old, new in
                    // 从练习返回（详情 + 练习两层）→ 重新定位到推进后的当前关
                    if old.count == 2 && new.isEmpty {
                        keyboardIndex = nil
                        mapFocused = true
                        if let id = currentStageId {
                            withAnimation(.easeOut(duration: 0.3)) {
                                proxy.scrollTo("stage-\(id)", anchor: .center)
                            }
                        }
                    }
                }
                .onChange(of: appModel.tabResetTick["map"]) { _, _ in
                    path.removeAll()
                }
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .stage(let id):
                        if let stage = appModel.curriculum.stage(id: id) {
                            StageDetailView(stage: stage) { plan in
                                path.append(.practice(plan))
                            }
                        }
                    case .practice(let plan):
                        practiceView(plan)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func practiceView(_ plan: SessionPlan) -> some View {
        let next = appModel.nextStagePlan(after: plan)
        // .id：直达下一关时强制重建练习场（引擎/场景/计时全部随新计划重来），
        // 防止同一路径槽位复用旧局 @State
        PracticeView(plan: plan,
                     nextLabel: next.map { $0.stageId == plan.stageId ? "下一课" : "下一关" },
                     onNext: next.map { n in { path[path.count - 1] = .practice(n) } }) { result, diagnostics in
            if let stageId = plan.stageId {
                appModel.record(result, stageId: stageId, diagnostics: diagnostics,
                                forProfile: plan.profileId)
            } else {
                appModel.recordFree(result, diagnostics: diagnostics,
                                    forProfile: plan.profileId)
            }
        }
        .id(plan.id)
    }

    // MARK: 新玩家引导（第一次进入且尚未拿星时显示）

    @ViewBuilder
    private var welcomeCard: some View {
        if let profile = appModel.current,
           profile.sessionHistory.isEmpty,
           profile.stageStars.values.allSatisfy({ $0 == 0 }) {
            HStack(spacing: 14) {
                StarMascotView(expression: .gentle)
                    .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text("欢迎来到打字星球！")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(Duo.text)
                    Text("点击地图上的绿色圆钮开始第一关，打字时跟着下方键盘亮起的键位敲就好。")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                }
                Spacer()
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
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

    /// 当前进行中的关卡（第一个已解锁且未拿星的；隐藏词书世界不参与主线定位）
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

    /// 首次进入：已有进度的玩家直接定位到当前关；新玩家停在顶部看引导卡
    private func positionOnFirstAppear(_ proxy: ScrollViewProxy) {
        guard !hasPositioned else { return }
        hasPositioned = true
        let earned = appModel.current?.stageStars.values.reduce(0, +) ?? 0
        guard earned > 0, let id = currentStageId else { return }
        proxy.scrollTo("stage-\(id)", anchor: .center)
    }

    /// 悬浮“回到当前关”按钮：滚远了也能一键回位（多邻国右下角同款）
    @ViewBuilder
    private func jumpToCurrentButton(_ proxy: ScrollViewProxy) -> some View {
        if let id = currentStageId {
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    proxy.scrollTo("stage-\(id)", anchor: .center)
                }
            } label: {
                Image(systemName: "location.fill")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(
                        Circle()
                            .fill(Duo.green)
                            .shadow(color: Duo.greenEdge, radius: 0, x: 0, y: 4)
                    )
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .cursor(.pointingHand)
            .help("定位到当前关卡")
            .padding(24)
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
            if let i = keyboardIndex, stages.indices.contains(i), stageUnlocked(stages[i]) {
                path.append(.stage(stages[i].id))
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

    // MARK: 章节区块

    private func worldSection(_ world: WorldData, previous: WorldData?, baseIndex: Int) -> some View {
        let palette = Duo.worldPalette(world.colorHex)
        let stars = appModel.current?.stageStars ?? [:]
        let unlocked = appModel.curriculum.isWorldUnlocked(world, stars: stars)
        let earned = world.stages.reduce(0) { $0 + (stars[$1.id] ?? 0) }
        let total = world.stages.count * 3

        return VStack(alignment: .leading, spacing: 16) {
            // 锁定世界的横幅整体去色：鲜亮主题色会暗示"这里能玩"，
            // 灰阶横幅 + 节点灰 + 解锁条件行构成统一的"未开放"视觉语言
            DuoSectionBanner(title: "世界 \(world.id) · \(world.name)",
                             subtitle: world.subtitle,
                             color: unlocked ? palette.color : Duo.lockedBanner,
                             edge: unlocked ? palette.edge : Duo.lockedBannerEdge)
            worldStatusRow(palette: palette, unlocked: unlocked,
                           earned: earned, total: total, previous: previous)
            pathArea(world, palette: palette, unlocked: unlocked, baseIndex: baseIndex)
        }
    }

    /// 章节进度行：已解锁 = 星数 + 主题色进度条；锁定 = 解锁条件说明
    @ViewBuilder
    private func worldStatusRow(palette: (color: Color, edge: Color), unlocked: Bool,
                                earned: Int, total: Int, previous: WorldData?) -> some View {
        if unlocked {
            HStack(spacing: 10) {
                Image(systemName: "star.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Duo.yellow)
                Text("\(earned) / \(total)")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Duo.text)
                DuoProgress(value: total > 0 ? Double(earned) / Double(total) : 0,
                            color: palette.color, height: 10)
            }
            .padding(.leading, 2)
        } else {
            Label(previous.map { "完成「世界 \($0.id) · \($0.name)」解锁" } ?? "完成前置世界解锁",
                  systemImage: "lock.fill")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Duo.lockedIcon)
                .padding(.leading, 2)
        }
    }

    /// 蜿蜒节点路径（平滑虚线 + 脉冲光环 + START 气泡 + 锁定关解锁气泡）
    private func pathArea(_ world: WorldData, palette: (color: Color, edge: Color), unlocked: Bool, baseIndex: Int) -> some View {
        let stages = world.stages
        let height = rowHeight * CGFloat(stages.count)

        return GeometryReader { geo in
            let width = geo.size.width
            let center: (Int) -> CGPoint = { index in
                CGPoint(x: width * self.slots[index % self.slots.count],
                        y: self.rowHeight * CGFloat(index) + self.rowHeight / 2)
            }

            ZStack(alignment: .topLeading) {
                // 平滑蜿蜒的虚线路径（三次贝塞尔，控制点取垂直中点 → 丝带般的 S 曲线）
                Path { p in
                    guard stages.count > 1 else { return }
                    var prev = center(0)
                    p.move(to: prev)
                    for i in 1..<stages.count {
                        let next = center(i)
                        let midY = (prev.y + next.y) / 2
                        p.addCurve(to: next,
                                   control1: CGPoint(x: prev.x, y: midY),
                                   control2: CGPoint(x: next.x, y: midY))
                        prev = next
                    }
                }
                .stroke(Duo.border, style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: [1, 14]))

                // 节点
                ForEach(Array(stages.enumerated()), id: \.element.id) { i, stage in
                    let stars = appModel.stars(for: stage)
                    let nodeUnlocked = unlocked && appModel.isUnlocked(stage)
                    // START 气泡挂在"当前进行中"的关卡（第一个未拿星的已解锁关）
                    let isCurrent = unlocked && nodeUnlocked && stars == 0
                        && world.stages.prefix(i + 1).allSatisfy { appModel.isUnlocked($0) }
                        && !world.stages.prefix(i).contains { appModel.stars(for: $0) == 0 && appModel.isUnlocked($0) }

                    if isCurrent {
                        PulseRing(color: palette.color)
                            .frame(width: nodeSize, height: nodeSize)
                            .position(center(i))
                    }

                    Button {
                        if nodeUnlocked {
                            keyboardIndex = nil
                            path.append(.stage(stage.id))
                        } else {
                            lockedPopoverId = stage.id
                        }
                    } label: {
                        PathNodeView(
                            index: stage.index,
                            gameIcon: GameKind(id: stage.lessons.first?.game).icon,
                            tint: palette.color,
                            edge: palette.edge,
                            stars: stars,
                            isBoss: stage.isBoss,
                            isUnlocked: nodeUnlocked,
                            title: stage.title,
                            isKeyboardFocused: keyboardIndex == baseIndex + i
                        )
                        .id("stage-\(stage.id)")
                    }
                    .buttonStyle(.plain)
                    .position(center(i))
                    .popover(isPresented: lockedBinding(stage), arrowEdge: .bottom) {
                        lockedPopover(stage)
                    }

                    if isCurrent {
                        StartBubble(label: "开始")
                            .position(x: center(i).x, y: center(i).y - 78)
                            .onTapGesture {
                                path.append(.stage(stage.id))
                            }
                    }
                }
            }
        }
        .frame(height: height)
    }

    /// 锁定关 popover 的显示绑定（一次只弹一个）
    private func lockedBinding(_ stage: StageData) -> Binding<Bool> {
        Binding(get: { lockedPopoverId == stage.id },
                set: { shown in
                    if !shown && lockedPopoverId == stage.id { lockedPopoverId = nil }
                })
    }

    /// 锁定关的解锁条件气泡：列出前置关卡与各自的星星状态
    private func lockedPopover(_ stage: StageData) -> some View {
        let prereqs = stage.requires.compactMap { appModel.curriculum.stage(id: $0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Duo.lockedIcon)
                Text(stage.title)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
            }
            if prereqs.isEmpty {
                Text("完成前面的关卡后解锁")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
            } else {
                Text("以下关卡每关至少 1 颗星：")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                ForEach(prereqs) { p in
                    let got = appModel.stars(for: p) > 0
                    HStack(spacing: 6) {
                        Image(systemName: got ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(got ? Duo.green : Duo.lockedIcon)
                        Text(p.title)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Duo.text)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 240, alignment: .leading)
    }
}

/// 学习路径节点：3D 圆钮（硬阴影唇边）+ 游戏图标 + 星级
struct PathNodeView: View {
    let index: Int
    let gameIcon: String
    let tint: Color
    let edge: Color
    let stars: Int
    let isBoss: Bool
    let isUnlocked: Bool
    let title: String
    /// 键盘导航焦点环（方向键选中时显示）
    var isKeyboardFocused = false

    @State private var hovered = false

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if isUnlocked {
                    Image(systemName: gameIcon)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(y: -6)
                    Text("\(index)")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                        .offset(y: 16)
                    if isBoss {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Duo.yellow)
                            .offset(x: 30, y: -30)
                    }
                } else {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Duo.lockedIcon)
                }
            }
            .frame(width: 66, height: 66)
            .background(
                Circle()
                    .fill(isUnlocked ? tint : Duo.locked)
                    .shadow(color: isUnlocked ? edge : Duo.lockedEdge,
                            radius: 0, x: 0, y: hovered ? 2 : 5)
            )
            .overlay(
                // 键盘导航焦点：白色描边变蓝（比外圈焦点环更醒目）
                Circle().strokeBorder(isKeyboardFocused ? Duo.blue : .white, lineWidth: 4)
            )
            .scaleEffect((hovered || isKeyboardFocused) && isUnlocked ? 1.1 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: hovered)
            .animation(.easeOut(duration: 0.15), value: isKeyboardFocused)

            HStack(spacing: 2) {
                if isUnlocked {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < stars ? "star.fill" : "star")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(i < stars ? Duo.yellow : Duo.border)
                    }
                } else {
                    // 锁定关不画星：一排空星 × 9 关全是灰噪点，锁 ICON 已经说明状态
                    Color.clear.frame(height: 9)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            hovered = hovering
            if hovering && isUnlocked { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .accessibilityLabel("\(title)，第 \(index) 关，\(stars) 颗星\(isUnlocked ? "" : "，未解锁")")
        .help(isUnlocked ? "第 \(index) 关 · \(title)" : "「\(title)」未解锁，点击查看解锁条件")
    }
}

/// 当前关卡的呼吸光环：一圈从节点边缘扩散淡出的主题色圆环，让“你在这里”一眼可见
struct PulseRing: View {
    let color: Color
    @State private var pulse = false

    var body: some View {
        Circle()
            .stroke(color, lineWidth: 4)
            .scaleEffect(pulse ? 1.5 : 1.05)
            .opacity(pulse ? 0 : 0.55)
            .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)
            .onAppear { pulse = true }
            .allowsHitTesting(false)
    }
}

/// 当前关卡的 START 气泡（带尾巴、上下弹跳）
struct StartBubble: View {
    let label: String
    @State private var bob = false

    var body: some View {
        VStack(spacing: -2) {
            Text(label.uppercased())
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.text)
                .padding(.horizontal, 22)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Duo.snow)
                        .shadow(color: Duo.border, radius: 0, x: 0, y: 3)
                )
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Duo.border, lineWidth: 2))
            // 尾巴
            Triangle()
                .fill(Duo.snow)
                .frame(width: 14, height: 9)
                .overlay(
                    Triangle().stroke(Duo.border, lineWidth: 2)
                        .frame(width: 16, height: 11)
                )
                .zIndex(-1)
        }
        .offset(y: bob ? -6 : 0)
        .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: bob)
        .onAppear { bob = true }
        .contentShape(Rectangle())
    }
}

/// 向下的三角（气泡尾巴）
struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
