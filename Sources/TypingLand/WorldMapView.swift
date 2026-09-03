import SwiftUI
import TypingLandCore

/// 多邻国式学习路径：章节横幅 + 之字形节点 + 虚线路径 + 当前关卡 START 气泡。
/// （课程 JSON 里的 x/y 坐标保留作兼容，此视图按节点序号计算之字形槽位。）
struct WorldMapView: View {
    @Environment(AppModel.self) private var appModel
    @State private var path: [Route] = []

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
            ScrollView {
                VStack(spacing: 44) {
                    ForEach(appModel.curriculum.worlds) { world in
                        worldSection(world)
                    }
                }
                .padding(.horizontal, 48)
                .padding(.vertical, 32)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(Duo.bg)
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

    // MARK: 章节区块

    private func worldSection(_ world: WorldData) -> some View {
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
            pathArea(world, palette: palette, unlocked: unlocked)
        }
        .opacity(unlocked ? 1 : 0.6)
    }

    /// 之字形节点路径（虚线连接 + START 气泡）
    private func pathArea(_ world: WorldData, palette: (color: Color, edge: Color), unlocked: Bool) -> some View {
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

                    PathNodeView(
                        index: stage.index,
                        gameIcon: GameKind(id: stage.lessons.first?.game).icon,
                        tint: palette.color,
                        edge: palette.edge,
                        stars: stars,
                        isBoss: stage.isBoss,
                        isUnlocked: nodeUnlocked,
                        title: stage.title
                    ) {
                        guard nodeUnlocked else { return }
                        path.append(.stage(stage.id))
                    }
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
    let onTap: () -> Void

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
                Circle().strokeBorder(.white, lineWidth: 4)
            )
            .scaleEffect(hovered && isUnlocked ? 1.1 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: hovered)

            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: i < stars ? "star.fill" : "star")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(i < stars ? Duo.yellow : Duo.border)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            hovered = hovering
            if hovering && isUnlocked { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .onTapGesture(perform: onTap)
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
