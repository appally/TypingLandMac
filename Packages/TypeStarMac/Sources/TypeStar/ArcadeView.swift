import SwiftUI
import TypeStarCore

// MARK: - 星乐场（一级模块）
// 游戏形式原本只由课程 JSON 的 lesson.game 绑定（Curriculum.LessonData 注释：
// 「用户不可选」），星乐场把全部小游戏摆成瓦片：统一记分（GameScoreKit 的
// 个人纪录就露在瓦片上），点开即玩——课程侧的「游戏课时」语义不变。
// v6 IA：星乐场从练习页第三分段升为一级入口（排在书房前）——游戏是孩子
// 打开 App 的高频动机，埋在分段里的可发现性撑不起这个角色。
// 解锁门槛（Typesy 模式）：儿童档案起步 3 款、每通关一个可见世界 +3——
// 游戏是通关奖励而非平行游乐场，防蚕食课程；成人档案全开（自控），
// 课程关卡绑定的游戏课时不受此门槛影响。
//
// v7 版式（本次重构，诊断见 docs 与截图回归）：
//   • 今日推荐升格为跨 2 列的英雄横幅：水彩底图从右侧渐入纸面、主名 20pt、
//     金杯纪录章、键帽播放钮。此前它困在单列瓦片里连名字都截断——根因是
//     SwiftUI 的 LazyVGrid 会吞掉 if-let 分支里的 gridCellColumns（跨列失效、
//     网格末行留洞）；dailyGame 改为非可选并无条件渲染，根治。
//   • 瓦片改为图主导的游戏卡：整幅水彩封面 + 左对齐名称 + 金杯纪录章；
//     封面上的图标涂改与渐变污渍移除（封面即预告，名字即身份）。
//   • 去掉外层大卡：页头、英雄卡、瓦片直接铺在画布上（同书房页面语言），
//     「画布套白卡套灰片」的三层嵌套减为两层。
//   • 共用 nightSky 底图的三款游戏按色相错开，三连同图不再出现。
//   • 纪录统一金杯语义（金 = 奖励），绿色让位给行动位；悬停 = 该游戏的
//     主题色描边 + 微浮起（同书房任务卡），每款游戏一枚专属莫兰迪主题色。

struct ArcadeView: View {
    @Environment(AppModel.self) private var appModel
    /// 推入统一导航栈（AppRoute 由 MainView 组装目的地与记档闭包）
    let onPush: (AppRoute) -> Void

    /// 可玩的全部游戏（标准练习不是游戏，不进乐场）
    private static let games: [GameKind] = GameKind.allCases.filter { $0 != .plain }

    /// 瓦片分行（Grid 版式，见 gridSection）：英雄横幅占首行 2 列 + 头两款，
    /// 其余每行 4 款——14 款恰好 2+4+4+4 整除，末行不再留洞。
    /// （此前用 LazyVGrid + gridCellColumns(2)：该修饰符在本运行时的
    /// LazyVGrid 上无论条件与否都会被吞掉，跨列失效、英雄卡被底图撑出列界；
    /// Grid 对跨列的支持可靠，15 张小卡的急切构建开销可忽略）
    private static let heroRowGames: [GameKind] = Array(games.prefix(2))
    private static let tileRows: [[GameKind]] = {
        // Array() 重新取基：dropFirst 的 ArraySlice 保留原始下标，直接切片会越界
        let rest = Array(games.dropFirst(2))
        return stride(from: 0, to: rest.count, by: 4)
            .map { Array(rest[$0..<min($0 + 4, rest.count)]) }
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headLine
                gridSection
            }
            .padding(.horizontal, Chrome.contentGutter)
            .padding(.top, 22)
            .padding(.bottom, 40)
            .frame(maxWidth: Chrome.contentWidth)
            .frame(maxWidth: .infinity)
        }
        .background(CourseStyle.canvas)
    }

    // MARK: 页头（页名 + 定位语 + 战绩一览）

    /// 与书房「今天」行同构：大页名 + 灰说明，右侧纯文字战绩一览；
    /// 玩过才出现——非玩家不出空数字
    private var headLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("星乐场")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(DS.ink)
            Text("边玩边练 · 每局统一记分")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Duo.dim)
            Spacer()
            if let profile = appModel.current, profile.gameSessions > 0 {
                digest(profile)
            }
        }
        .modifier(EntryReveal(delay: 0.02, distance: 10))
    }

    /// 战绩一览：技能点 · 局数 · 破纪录（纯文字轻量化，同书房三项一览；
    /// 破纪录配金杯——全页的奖励语义只在金一处）
    private func digest(_ profile: PlayerProfile) -> some View {
        HStack(spacing: 6) {
            digestItem("技能点", profile.gameSP)
            digestDot
            digestItem("局数", profile.gameSessions)
            if profile.gameRecordBreaks > 0 {
                digestDot
                digestItem("破纪录", profile.gameRecordBreaks, icon: "trophy.fill")
            }
        }
    }

    private func digestItem(_ label: String, _ value: Int, icon: String? = nil) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Duo.dim)
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DS.gold)
            }
            Text(value.formatted())
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DS.ink)
        }
    }

    private var digestDot: some View {
        Text("·")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(DS.faint)
    }

    // MARK: 游戏网格（卡头 + 英雄横幅 + 14 瓦片，直接铺在画布上）

    private var gridSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    // Grid 对 gridCellColumns 的支持可靠（LazyVGrid 会吞掉跨列，
                    // 见 tileRows 注释）；dailyGame 非可选，无条件渲染
                    heroCard(dailyGame)
                        .gridCellColumns(2)
                    ForEach(Self.heroRowGames) { game in
                        gameTile(game)
                    }
                }
                ForEach(Self.tileRows.indices, id: \.self) { row in
                    GridRow {
                        ForEach(Self.tileRows[row]) { game in
                            gameTile(game)
                        }
                    }
                }
            }
        }
        .modifier(EntryReveal(delay: 0.06, distance: 14))
    }

    /// 瓦片装配（网格三处共用同一份状态推导）
    private func gameTile(_ game: GameKind) -> some View {
        GameTileView(game: game,
                     unlocked: isUnlocked(game),
                     ready: isUnlocked(game) && keyPoolNonEmpty,
                     unlockHint: unlockHint(game),
                     record: GameScoreboard.record(for: game)) {
            launch(game)
        }
    }

    /// 卡头：全部游戏 + 右侧解锁进度（儿童档案；全解锁时不占位）
    private var sectionHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "gamecontroller")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(DS.muted)
            Text("全部游戏")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DS.ink)
            Text("\(Self.games.count) 款")
                .font(.system(size: 12))
                .foregroundStyle(DS.muted)
            Spacer(minLength: 12)
            if unlockedCount < Self.games.count {
                HStack(spacing: 8) {
                    Text("已解锁 \(unlockedCount)/\(Self.games.count)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(DS.muted)
                    ProgressBackground(width: 64,
                                       ratio: Double(unlockedCount) / Double(Self.games.count),
                                       color: DS.accent)
                }
            }
        }
    }

    // MARK: 今日推荐（每日轮换已解锁游戏：给"打开乐场不知道玩什么"一个默认答案）
    // 跨 2 列的英雄横幅：水彩底图从右缘渐入纸面（瓦片即游戏预告），
    // 文字区留在左侧纸上——它是乐场唯一的主动行动位，材质必须一眼区别于瓦片。

    private func heroCard(_ game: GameKind) -> some View {
        Button {
            launch(game)
        } label: {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 12).fill(DS.surface)
                heroArt(game)
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(DS.accent)
                            Text("今日推荐")
                                .font(.system(size: 11, weight: .bold))
                                .tracking(1)
                                .foregroundStyle(DS.accent)
                        }
                        Text(game.displayName)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(DS.ink)
                            .lineLimit(1)
                        heroMeta(game)
                    }
                    Spacer(minLength: 12)
                    KeycapDot(diameter: 44, icon: "play.fill", iconSize: 15)
                        .padding(.trailing, 4)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(hovered ? DS.accent.opacity(0.45) : DS.line, lineWidth: 1.5))
            .scaleEffect(hovered ? 1.01 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(CardPressStyle())
        .cursor(.pointingHand)
        .onHover { hovered = $0 }
        .animation(.spring(response: 0.22, dampingFraction: 0.7), value: hovered)
        .disabled(!keyPoolNonEmpty)
        .opacity(keyPoolNonEmpty ? 1 : 0.55)
        .help(keyPoolNonEmpty
              ? "今日推荐 · \(game.displayName)"
              : "综合词库暂不可用（课程数据缺失），暂不能开始游戏")
    }

    @State private var hovered = false

    /// 英雄横幅的底图：右缘起约 55% 宽渐入纸面，向左淡出——
    /// 图是氛围不是幕布，文字区必须保持在纸上；罩色随遮罩一起淡入（同瓦片封面）
    private func heroArt(_ game: GameKind) -> some View {
        Group {
            if let cover = GameBackdrop.cover(for: game) {
                HStack {
                    Spacer(minLength: 0)
                    Image(nsImage: cover)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 250)
                        .frame(maxHeight: .infinity)
                        .clipped()
                        .overlay(Rectangle()
                            .fill(game.tint.opacity(game.coverWashOpacity)))
                }
                .mask(
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0), location: 0.42),
                        .init(color: .black.opacity(0.9), location: 0.85),
                    ], startPoint: .leading, endPoint: .trailing)
                )
            } else {
                // 缺素材回退：淡主题色托盘，功能不受影响（同 GameBackdrop 纪律）
                Rectangle().fill(game.tint.opacity(0.12))
            }
        }
        .allowsHitTesting(false)
    }

    /// 英雄横幅的纪录行：有纪录 = 金杯 + 纪录分 + 局规；无纪录 = 局规 + 邀请语
    private func heroMeta(_ game: GameKind) -> some View {
        let record = GameScoreboard.record(for: game)
        return HStack(spacing: 5) {
            if record > 0 {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DS.gold)
                Text("纪录 \(record)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DS.ink)
                Text("·")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.faint)
            }
            Text(record > 0 ? "12 词一局" : "12 词一局 · 点开即玩")
                .font(.system(size: 11))
                .foregroundStyle(DS.muted)
        }
    }

    /// 按年内天数轮换（已解锁范围内），次日自动换一款。
    /// 非可选：儿童档案起步即 3 款、成人全开，前缀实际永不为空——
    /// 回退首款只为让英雄卡在任何状态下都可渲染
    private var dailyGame: GameKind {
        let unlocked = Self.games.prefix(max(unlockedCount, 1))
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        return unlocked[day % unlocked.count]
    }

    // MARK: 解锁门槛（儿童档案：起步 3 款 + 每通关一个可见世界 3 款）

    private var unlockedCount: Int {
        guard appModel.current?.audience == .child else { return Self.games.count }
        let stars = appModel.current?.stageStars ?? [:]
        let cleared = appModel.curriculum.visibleWorlds
            .filter { world in
                !world.stages.isEmpty && world.stages.allSatisfy { (stars[$0.id] ?? 0) >= 1 }
            }
            .count
        return min(Self.games.count, 3 + cleared * 3)
    }

    /// 解锁条件文案（瓦片状态行用，具体到还要通关几个单元）
    private func unlockHint(_ game: GameKind) -> String {
        guard let idx = Self.games.firstIndex(of: game) else { return "通关解锁" }
        let worldsNeeded = Int(ceil(Double(idx + 1 - 3) / 3.0))
        return worldsNeeded <= 1 ? "通关 1 个单元解锁" : "通关 \(worldsNeeded) 个单元解锁"
    }

    private func isUnlocked(_ game: GameKind) -> Bool {
        guard let idx = Self.games.firstIndex(of: game) else { return false }
        return idx < unlockedCount
    }

    /// 综合词池是否非空（唯一实现在 CurriculumStore，训练页共用）
    private var keyPoolNonEmpty: Bool {
        CurriculumStore.compositeWordPoolAvailable(appModel.curriculum.wordSets)
    }

    /// 启动一局（瓦片与今日推荐共用）
    private func launch(_ game: GameKind) {
        guard let plan = makePlan(for: game) else { return }
        onPush(.training(plan, .arcade))
    }

    /// 乐场计划：按玩家分层词池抽 12 词，严格模式（游戏的事件流依赖正确前缀推进）。
    /// 儿童档案按推进世界分层展开（游戏不打未学过的键）；成人档案全词池；
    /// 分层词池意外为空时 arcadeWordPool 已回退全词池
    private func makePlan(for game: GameKind) -> SessionPlan? {
        let sets = appModel.curriculum.wordSets
        let pool: [String]
        if appModel.current?.audience == .adult {
            pool = (sets["homeShort"] ?? [])
                + (sets["topShort"] ?? []) + (sets["topMix"] ?? [])
                + (sets["bottomShort"] ?? []) + (sets["bottomMix"] ?? [])
                + (sets["commonBasic"] ?? []) + (sets["commonMid"] ?? [])
        } else {
            let reached = CurriculumStore.arcadeReachedWorld(
                stars: appModel.current?.stageStars ?? [:])
            pool = appModel.curriculum.arcadeWordPool(reachedWorld: reached)
        }
        guard !pool.isEmpty else { return nil }
        return SessionPlan(title: "星乐场",
                           subtitle: game.displayName,
                           units: CurriculumStore.session(from: pool, count: 12),
                           goals: StageGoals(),
                           stageId: nil,
                           game: game,
                           mode: .blockOnError,
                           profileId: appModel.current?.id)
    }
}

// MARK: - 游戏瓦片（图主导的游戏卡）

/// 纵向三段：整幅水彩封面（上圆角）+ 名称 + 状态行，左对齐排版——
/// 207pt 宽的格子里居中排版会把卡片读成设置开关，左对齐读作「一张游戏卡」。
/// 已解锁 = 纸面卡 + 主题色悬停描边（同书房任务卡）；锁定 = 封面去色压暗 +
/// 居中锁章，沿用课程页锁定卡的语义。悬停微浮起 + 按下沉（CardPressStyle）。
struct GameTileView: View {
    let game: GameKind
    let unlocked: Bool
    let ready: Bool
    let unlockHint: String
    let record: Int
    let onStart: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: onStart) {
            VStack(alignment: .leading, spacing: 0) {
                cover
                VStack(alignment: .leading, spacing: 3) {
                    Text(game.displayName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(unlocked ? DS.ink : DS.muted)
                        .lineLimit(1)
                    statusRow
                }
                .padding(.horizontal, 12)
                .padding(.top, 9)
                .padding(.bottom, 11)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(unlocked ? DS.surface : DS.lockedFill))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(hovered && ready ? game.tint.opacity(0.5) : DS.line,
                              lineWidth: hovered && ready ? 1.5 : 1))
            .scaleEffect(hovered && ready ? 1.015 : 1)
            .opacity(ready ? 1 : 0.85)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(CardPressStyle())
        .cursor(.pointingHand)
        .disabled(!ready)
        .onHover { hover in
            guard ready else { return }
            hovered = hover
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.7), value: hovered)
        .help(unlocked
              ? "\(game.displayName)\(record > 0 ? " · 纪录 \(record)" : "")"
              : "\(game.displayName) · \(unlockHint)")
    }

    /// 封面带：与游戏内水彩底图同源（瓦片即预告），整幅铺满上圆角。
    /// 不再叠图标与渐变污渍——封面承担氛围，名字承担身份。
    /// 共用 nightSky 的三款游戏按 coverHueShift 错开色相，三连同图不再出现；
    /// 锁定态去色压暗 + 居中锁章；缺素材回退主题色托盘 + 图标（纪律同 GameBackdrop）
    @ViewBuilder
    private var cover: some View {
        ZStack {
            if let cover = GameBackdrop.cover(for: game) {
                Image(nsImage: cover)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle().fill(game.tint.opacity(0.14))
                Image(systemName: game.icon)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(game.tint.opacity(0.75))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 92)
        .saturation(unlocked ? 1 : 0)
        .opacity(unlocked ? 1 : 0.5)
        .clipped()
        // 主题色罩：默认极淡（统一整面网格的响度）；共用 nightSky 的三款
        // 加重罩色互相错开（hueRotation 对 Image(nsImage:) 实测不生效）
        .overlay(Rectangle()
            .fill(game.tint.opacity(unlocked ? game.coverWashOpacity : 0)))
        .overlay {
            if !unlocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.muted)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(DS.surface.opacity(0.92)))
                    .overlay(Circle().strokeBorder(DS.line, lineWidth: 1))
            }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 12,
                                          topTrailingRadius: 12,
                                          style: .continuous))
    }

    /// 状态行：锁定 = 解锁条件；有纪录 = 金杯 + 纪录分；无纪录 = 邀请语。
    /// 金杯是全页唯一的奖励色语义，绿色让位给行动位
    @ViewBuilder
    private var statusRow: some View {
        if !unlocked {
            Text(unlockHint)
                .font(.system(size: 11))
                .foregroundStyle(DS.faint)
        } else if record > 0 {
            HStack(spacing: 4) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(DS.gold)
                Text("纪录 \(record)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(DS.ink)
            }
        } else {
            Text("等你挑战")
                .font(.system(size: 11))
                .foregroundStyle(DS.faint)
        }
    }
}

// MARK: - 每款游戏的乐场主题色

extension GameKind {

    /// 乐场专属主题色（悬停描边 / 缺素材托盘）：一套莫兰迪——同一饱和度区间
    /// （S≈0.25–0.34、B≈0.55–0.70）取自各游戏的场景意象，与 Duo 色板同响度，
    /// 悬停时整面网格不会七嘴八舌
    var tint: Color {
        switch self {
        case .plain: return DS.accent
        case .appleCatch: return Color(hex: "#B96A50")   // 果园陶红
        case .whackMoles: return Color(hex: "#7E9A62")   // 草地绿
        case .sword: return Color(hex: "#6C87A3")        // 刀光青
        case .balloons: return Color(hex: "#6FA3C6")     // 气球天蓝
        case .growGarden: return Color(hex: "#6C9E77")   // 新叶绿
        case .starMemory: return Color(hex: "#6B7FA8")   // 星髓靛蓝
        case .cometTrain: return Color(hex: "#B8864E")   // 暮色橙
        case .rocketHop: return Color(hex: "#BE6E55")    // 尾焰陶红
        case .meteorGuard: return Color(hex: "#96789F")  // 流星暮紫
        case .starMaze: return Color(hex: "#5F9C90")     // 迷宫青碧
        case .starFlap: return Color(hex: "#C09A52")     // 峡谷金
        case .risingWords: return Color(hex: "#527E9A")  // 深海蓝
        case .keyMemory: return Color(hex: "#8B86A3")    // 记忆灰紫
        case .starDefense: return Color(hex: "#5F7E9E")  // 舰队石板蓝
        }
    }

    /// 封面色相错开量：starMemory / meteorGuard / starMaze 共用 nightSky 底图，
    /// 三张同图连排是网格里最刺眼的重复——用主题色罩错开（coverWashOpacity），
    /// hueRotation 对 Image(nsImage:) 实测不生效，故不用色相旋转
    var coverWashOpacity: Double {
        switch self {
        case .starMemory: return 0.22
        case .meteorGuard: return 0.32
        case .starMaze: return 0.32
        default: return 0.08
        }
    }
}
