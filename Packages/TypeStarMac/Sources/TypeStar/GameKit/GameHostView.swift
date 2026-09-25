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

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plain: return "标准练习"
        case .appleCatch: return "接苹果"
        case .whackMoles: return "打地鼠"
        case .sword: return "武士刀"
        case .balloons: return "打气球"
        }
    }

    var icon: String {
        switch self {
        case .plain: return "doc.plaintext"
        case .appleCatch: return "apple.logo"
        case .whackMoles: return "hammer"
        case .sword: return "wind"
        case .balloons: return "party.popper"
        }
    }

    /// 从课程数据解析；未知值回退标准
    init(id: String?) {
        self = GameKind(rawValue: id ?? "") ?? .plain
    }

    /// 小游戏场景的标准尺寸
    static let sceneSize = CGSize(width: 780, height: 360)

    /// 场景工厂：新增小游戏在这里注册
    func makeScene() -> TypingGameScene? {
        switch self {
        case .plain: return nil
        case .appleCatch: return AppleCatchScene(size: Self.sceneSize)
        case .whackMoles: return WhackMolesScene(size: Self.sceneSize)
        case .sword: return SwordScene(size: Self.sceneSize)
        case .balloons: return BalloonsScene(size: Self.sceneSize)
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
