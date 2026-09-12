import SwiftUI
import TypingLandCore

/// 多邻国式学习路径：章节横幅 + 之字形节点 + 虚线路径 + 当前关卡 START 气泡。
/// （课程 JSON 里的 x/y 坐标保留作兼容，此视图按节点序号计算之字形槽位。）
struct WorldMapView: View {
    @Environment(AppModel.self) private var appModel
    @State private var path: [Route] = []
    /// 键盘导航焦点（扁平关卡列表的下标；nil = 未进入键盘模式）
    @State private var keyboardIndex: Int?
    @FocusState private var mapFocused: Bool
    /// 是否已做过“回到当前关”的初始定位
    @State private var hasPositioned = false

    enum Route: Hashable {
        case stage(Int)
        case practice(SessionPlan)
    }

    /// 之字形槽位（水平归一化位置），按节点序号循环
    private let slots: [CGFloat] = [0.5, 0.26, 0.74]
    private let rowHeight: CGFloat = 112
    private let nodeSize: CGFloat = 66

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 44) {
                        welcomeCard
                        ForEach(Array(appModel.curriculum.worlds.enumerated()), id: \.element.id) { worldIndex, world in
                            worldSection(world, baseIndex: worldBaseIndex(worldIndex))
                                .id(world.id)
                        }
                    }
                    .padding(.horizontal, 48)
                    .padding(.top, 32)
                    .padding(.bottom, 80)   // 底部留白：最后一关的星行不被窗口底边裁切
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                }
                .background(Duo.bg)
                .focusable(true)
                .focused($mapFocused)
                .focusEffectDisabled()   // 键盘焦点不用系统蓝环（地图用自己的蓝色焦点环）
                .defaultFocus($mapFocused, true)
                .onKeyPress { press in
                    handleMapKey(press, proxy: proxy)
                }
                // 诊断模式：1.5 秒后滚到最后一个世界，配合 AppRoot 的第二张自截
                .task {
                    guard ProcessInfo.processInfo.environment["TYPINGLAND_DIAG"] == "1",
                          let last = appModel.curriculum.worlds.last else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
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
        PracticeView(plan: plan) { result, diagnostics in
            if let stageId = plan.stageId {
                appModel.record(result, stageId: stageId, diagnostics: diagnostics)
            } else {
                appModel.recordFree(result, diagnostics: diagnostics)
            }
        }
    }

    // MARK: 新玩家引导（第一次进入且尚未拿星时显示）

    @ViewBuilder
    private var welcomeCard: some View {
        if let profile = appModel.current,
           profile.sessionHistory.isEmpty,
           profile.stageStars.values.allSatisfy({ $0 == 0 }) {
            HStack(spacing: 14) {
                Text("👋").font(.system(size: 34))
                VStack(alignment: .leading, spacing: 4) {
                    Text("欢迎来到 Typing Land！")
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

    // MARK: 定位与键盘导航

    /// 扁平关卡列表（世界顺序展开）
    private var flatStages: [StageData] {
        appModel.curriculum.worlds.flatMap(\.stages)
    }

    private func worldBaseIndex(_ worldIndex: Int) -> Int {
        appModel.curriculum.worlds.prefix(worldIndex).reduce(0) { $0 + $1.stages.count }
    }

    private func stageUnlocked(_ stage: StageData) -> Bool {
        guard let world = appModel.curriculum.world(of: stage.id) else { return false }
        let stars = appModel.current?.stageStars ?? [:]
        return appModel.curriculum.isWorldUnlocked(world, stars: stars) && appModel.isUnlocked(stage)
    }

    /// 当前进行中的关卡（第一个已解锁且未拿星的）
    private var currentStageId: Int? {
        let stars = appModel.current?.stageStars ?? [:]
        for world in appModel.curriculum.worlds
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

    private func handleMapKey(_ press: KeyPress, proxy: ScrollViewProxy) -> KeyPress.Result {
        let stages = flatStages
        guard !stages.isEmpty else { return .ignored }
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

    private func worldSection(_ world: WorldData, baseIndex: Int) -> some View {
        let palette = Duo.worldPalette(world.colorHex)
        let stars = appModel.current?.stageStars ?? [:]
        let unlocked = appModel.curriculum.isWorldUnlocked(world, stars: stars)
        let earned = world.stages.reduce(0) { $0 + (stars[$1.id] ?? 0) }
        let total = world.stages.count * 3

        return VStack(alignment: .leading, spacing: 20) {
            DuoSectionBanner(title: "世界 \(world.id) · \(world.name)",
                             subtitle: world.subtitle,
                             color: palette.color, edge: palette.edge)
            if unlocked {
                Text("★ \(earned) / \(total)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                    .padding(.leading, 6)
            } else {
                Label("通关上一世界解锁", systemImage: "lock.fill")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.lockedIcon)
                    .padding(.leading, 6)
            }
            pathArea(world, palette: palette, unlocked: unlocked, baseIndex: baseIndex)
        }
        .opacity(unlocked ? 1 : 0.6)
    }

    /// 之字形节点路径（虚线连接 + START 气泡）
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
                // 虚线路径
                Path { p in
                    guard stages.count > 1 else { return }
                    p.move(to: center(0))
                    for i in 1..<stages.count {
                        p.addLine(to: center(i))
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

                    Button {
                        guard nodeUnlocked else { return }
                        keyboardIndex = nil
                        path.append(.stage(stage.id))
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
                    .disabled(!nodeUnlocked)
                    .position(center(i))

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
                ForEach(0..<3, id: \.self) { i in
                    // 锁定关的空星用更深的灰，避免灰叠灰看不清
                    Image(systemName: i < stars ? "star.fill" : "star")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(i < stars ? Duo.yellow : (isUnlocked ? Duo.border : Duo.lockedIcon))
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            hovered = hovering
            if hovering && isUnlocked { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .accessibilityLabel("\(title)，第 \(index) 关，\(stars) 颗星\(isUnlocked ? "" : "，未解锁")")
        .help(title)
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
