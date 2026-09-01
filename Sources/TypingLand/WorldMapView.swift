import SwiftUI
import TypingLandCore

/// 世界地图：每个世界一张卡片，关卡节点按数据坐标摆放
struct WorldMapView: View {
    @Environment(AppModel.self) private var appModel
    @State private var path: [Route] = []

    enum Route: Hashable {
        case stage(Int)
        case practice(SessionPlan)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 22) {
                    ForEach(appModel.curriculum.worlds) { world in
                        worldCard(world)
                    }
                }
                .padding(24)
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

    @ViewBuilder
    private func practiceView(_ plan: SessionPlan) -> some View {
        PracticeView(plan: plan) { result in
            if let stageId = plan.stageId {
                appModel.record(result, stageId: stageId)
            } else {
                appModel.recordFree(result)
            }
        }
    }

    // MARK: 世界卡片

    private func worldCard(_ world: WorldData) -> some View {
        let stars = appModel.current?.stageStars ?? [:]
        let unlocked = appModel.curriculum.isWorldUnlocked(world, stars: stars)
        let earned = world.stages.reduce(0) { $0 + (stars[$1.id] ?? 0) }
        let total = world.stages.count * 3
        let tint = Color(hex: world.colorHex)

        return VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(world.name)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text(world.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textDim)
                }
                Spacer()
                if unlocked {
                    Text("★ \(earned) / \(total)")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint)
                } else {
                    Label("通关上一世界解锁", systemImage: "lock.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textDim)
                }
            }
            .padding(18)

            mapArea(world, tint: tint, unlocked: unlocked)
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
        }
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
    }

    /// 关卡节点地图（连线 + 圆形节点）
    private func mapArea(_ world: WorldData, tint: Color, unlocked: Bool) -> some View {
        GeometryReader { geo in
            let size = CGSize(width: geo.size.width, height: geo.size.height)
            ZStack {
                // 依 index 连线
                Path { p in
                    let points = world.stages
                        .map { CGPoint(x: size.width * $0.x, y: size.height * $0.y) }
                    guard points.count > 1 else { return }
                    p.move(to: points[0])
                    points.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(tint.opacity(unlocked ? 0.35 : 0.15),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [7, 6]))

                ForEach(world.stages) { stage in
                    StageNodeView(
                        stage: stage,
                        tint: tint,
                        dimmed: !unlocked,
                        stars: appModel.stars(for: stage),
                        isUnlocked: appModel.isUnlocked(stage)
                    ) {
                        guard unlocked, appModel.isUnlocked(stage) else { return }
                        path.append(.stage(stage.id))
                    }
                    .position(x: size.width * stage.x, y: size.height * stage.y)
                }
            }
        }
        .frame(height: 250)
    }
}

/// 单个关卡节点
struct StageNodeView: View {
    let stage: StageData
    let tint: Color
    let dimmed: Bool
    let stars: Int
    let isUnlocked: Bool
    let onTap: () -> Void

    @State private var hovered = false

    private var interactive: Bool { isUnlocked && !dimmed }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(fillColor)
                    .frame(width: 54, height: 54)
                    .overlay(Circle().strokeBorder(borderColor, lineWidth: 2.5))
                    .shadow(color: interactive ? tint.opacity(hovered ? 0.7 : 0.4) : .clear,
                            radius: interactive ? (hovered ? 11 : 7) : 0)
                if interactive {
                    Text("\(stage.index)")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(textOnFill)
                    if stage.isBoss {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.yellow)
                            .offset(y: -22)
                    }
                } else {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.textDim)
                }
            }
            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: i < stars ? "star.fill" : "star")
                        .font(.system(size: 8))
                        .foregroundStyle(i < stars ? .yellow : Theme.textDim.opacity(0.4))
                }
            }
            Text(stage.title)
                .font(.system(size: 10))
                .foregroundStyle(hovered && interactive ? Theme.textPrimary : Theme.textDim)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.black.opacity(hovered && interactive ? 0.55 : 0.35)))
                .frame(width: 92)
        }
        .opacity(dimmed ? 0.45 : 1)
        .scaleEffect(hovered && interactive ? 1.12 : 1)
        .animation(.spring(response: 0.2, dampingFraction: 0.6), value: hovered)
        .contentShape(Rectangle())
        .onHover { hovering in
            hovered = hovering
            if hovering && interactive { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
        .onTapGesture(perform: onTap)
        .help(stage.title)
    }

    private var fillColor: Color {
        guard isUnlocked, !dimmed else { return Theme.keycap }
        return stars >= 3 ? tint : tint.opacity(0.85)
    }

    private var borderColor: Color {
        guard isUnlocked, !dimmed else { return Theme.keycap }
        return tint
    }

    private var textOnFill: Color { .black.opacity(0.85) }
}
