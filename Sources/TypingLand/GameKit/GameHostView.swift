import SwiftUI
import SpriteKit

/// 练习形式：标准打字区 / 小游戏
enum GameKind: String, Hashable, CaseIterable, Identifiable {
    case plain = "标准练习"
    case appleCatch = "接苹果"

    var id: String { rawValue }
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
