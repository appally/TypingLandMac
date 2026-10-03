import SwiftUI
import SpriteKit

/// 练习形式：标准打字区 / 小游戏。
/// rawValue 是稳定 id（课程 JSON 里的 `game` 字段用它），显示名用 `displayName`。
enum GameKind: String, Hashable, CaseIterable, Identifiable {
    case plain
    case appleCatch
    case whackMoles
    case sword
    case balloons
    case growGarden
    case starMemory
    case cometTrain
    case rocketHop
    case meteorGuard
    case starMaze
    // Typesy 逆向移植的三种新玩法（docs/typesy-games-evaluation.md）
    case starFlap        // 击键=扑翼冲量（clumsy-bird 模型）：首个连续物理场景
    case risingWords     // 词堆上浮（rising-words 模型）：首个多词同屏场景
    case keyMemory       // Simon 键位序列记忆（key-memory 模型）
    // ZType 逆向移植（docs/ztype-analysis-and-integration-plan.md）：
    // 多舰同屏逼近防线，词长=舰体（短词快舰长词慢舰），护盾替代死亡
    case starDefense     // 星舰防线（ztype 模型）：首个「多舰逼近防线」场景

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plain: return "标准练习"
        case .appleCatch: return "接苹果"
        case .whackMoles: return "打地鼠"
        case .sword: return "武士刀"
        case .balloons: return "打气球"
        case .growGarden: return "育星花园"
        case .starMemory: return "星光记忆"
        case .cometTrain: return "彗星列车"
        case .rocketHop: return "火箭跳跳"
        case .meteorGuard: return "流星护卫"
        case .starMaze: return "星豆迷宫"
        case .starFlap: return "星雀振翅"
        case .risingWords: return "词云升空"
        case .keyMemory: return "键位记忆"
        case .starDefense: return "星舰防线"
        }
    }

    var icon: String {
        switch self {
        case .plain: return "doc.plaintext"
        case .appleCatch: return "apple.logo"
        case .whackMoles: return "hammer"
        case .sword: return "wind"
        case .balloons: return "party.popper"
        case .growGarden: return "leaf.fill"
        case .starMemory: return "brain.head.profile"
        case .cometTrain: return "tram.fill"
        // SF Symbols 无 rocket 系符号（本机实测 rocket.launch.fill 不渲染，
        // 瓦片图标空缺）：火箭跳跳的机制是"打对 = 火焰上跳"，取火焰
        case .rocketHop: return "flame.fill"
        case .meteorGuard: return "burst.fill"
        case .starMaze: return "square.grid.3x3.middle.filled"
        case .starFlap: return "bird.fill"
        case .risingWords: return "arrow.up.bin.fill"
        case .keyMemory: return "eyeglasses"
        case .starDefense: return "shield.lefthalf.filled"
        }
    }

    /// 统一记分的分档除数 K（Typesy 公式族 SP = ceil(1.5 × ceil(score/K))）。
    /// 分档原则：一局典型事件量越多 K 越大——普通键次游戏一局 ≈ 60-90 键、
    /// 15 词左右，基础分约 1000-1600，K=400 时 SP ≈ 5-8；记忆/解谜类事件少，
    /// K 取小值保证技能点仍有梯度。数值可调，只动这张表。
    var scoreDivisor: Int {
        switch self {
        case .plain: return 400
        case .appleCatch, .whackMoles, .sword, .balloons, .growGarden,
             .cometTrain, .rocketHop, .meteorGuard, .starMaze: return 400
        case .starFlap, .risingWords: return 400
        case .starMemory, .keyMemory: return 120
        case .starDefense: return 400
        }
    }

    /// 从课程数据解析；未知值回退标准
    init(id: String?) {
        self = GameKind(rawValue: id ?? "") ?? .plain
    }

    /// 小游戏场景的标准尺寸
    static let sceneSize = CGSize(width: 780, height: 360)

    /// 游戏视口最大宽度：练习左列在超宽窗口下会被拉到 1400pt+，而 resizeFill
    /// 场景里的玩法内容都沿中轴排布，两侧只剩空背景（词云升空实测：画面 85%
    /// 是纯氛围底图）。游戏卡与下方键盘 clamp 到同宽居中，保持「练习区与键盘
    /// 边缘对齐」的左列版式纪律；DiagSnapshot 的离屏视口必须与此一致
    static let viewportMaxWidth: CGFloat = 980

    /// 游戏视口的固定高度（PracticeView gameArea 与 DiagSnapshot 共用）
    static let viewportHeight: CGFloat = 272

    /// 场景工厂：新增小游戏在这里注册
    func makeScene() -> TypingGameScene? {
        switch self {
        case .plain: return nil
        case .appleCatch: return AppleCatchScene(size: Self.sceneSize)
        case .whackMoles: return WhackMolesScene(size: Self.sceneSize)
        case .sword: return SwordScene(size: Self.sceneSize)
        case .balloons: return BalloonsScene(size: Self.sceneSize)
        case .growGarden: return GrowGardenScene(size: Self.sceneSize)
        case .starMemory: return StarMemoryScene(size: Self.sceneSize)
        case .cometTrain: return CometTrainScene(size: Self.sceneSize)
        case .rocketHop: return RocketHopScene(size: Self.sceneSize)
        case .meteorGuard: return MeteorGuardScene(size: Self.sceneSize)
        case .starMaze: return StarMazeScene(size: Self.sceneSize)
        case .starFlap: return StarFlapScene(size: Self.sceneSize)
        case .risingWords: return RisingWordsScene(size: Self.sceneSize)
        case .keyMemory: return KeyMemoryScene(size: Self.sceneSize)
        case .starDefense: return StarDefenseScene(size: Self.sceneSize)
        }
    }
}

/// SpriteKit 场景宿主：SKView 包一层 NSViewRepresentable 放进 SwiftUI 布局
struct GameHostView: NSViewRepresentable {
    let scene: SKScene

    func makeNSView(context: Context) -> SKView {
        let view = SKView()
        view.presentScene(scene)
        view.ignoresSiblingOrder = true
        view.showsFPS = false
        view.showsNodeCount = false
        return view
    }

    func updateNSView(_ view: SKView, context: Context) {
        if view.scene == nil { view.presentScene(scene) }
    }
}
