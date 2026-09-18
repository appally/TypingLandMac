import Foundation
import SpriteKit
import TypeStarCore

/// 「接苹果」：当前词挂在树梢的苹果上，打对一键词变绿一分，
/// 打完整词苹果落入篮子；打错苹果抖动变红。
final class AppleCatchScene: TypingGameScene {

    private let caughtLabel = SKLabelNode(text: "0")
    private var appleLabel = SKLabelNode(text: "")
    private var applePill = SKShapeNode()
    private var appleBody = SKShapeNode()
    private var appleNode = SKNode()
    private var basketNode = SKNode()

    private var caughtCount = 0

    private var basketPoint: CGPoint { CGPoint(x: size.width * 0.84, y: size.height * 0.16) }
    private var applePoint: CGPoint { CGPoint(x: size.width * 0.5, y: size.height * 0.66) }

    override init(size: CGSize) {
        super.init(size: size)
        buildScenery()
        buildApple()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        layoutScenery()
        basketNode.position = basketPoint
        appleNode.position = applePoint
    }

    // MARK: 场景

    private func buildScenery() {
        let sun = SKShapeNode(circleOfRadius: 26)
        sun.fillColor = SKColor(red: 1.0, green: 0.85, blue: 0.3, alpha: 1)
        sun.strokeColor = .clear
        sun.name = "sun"
        addChild(sun)

        // 云只在这里创建一次；位置统一由 layoutScenery 按比例摆（resize 安全）
        for (i, _) in [0.3, 0.62, 0.86].enumerated() {
            let cloud = makeCloud()
            cloud.name = "cloud\(i)"
            let drift = SKAction.sequence([
                .moveBy(x: 26, y: 0, duration: 6 + TimeInterval(i) * 2),
                .moveBy(x: -26, y: 0, duration: 6 + TimeInterval(i) * 2),
            ])
            cloud.run(.repeatForever(drift))
            addChild(cloud)
        }

        let grass = SKShapeNode(rectOf: CGSize(width: max(size.width, 800), height: 90), cornerRadius: 12)
        grass.fillColor = SKColor(red: 0.45, green: 0.73, blue: 0.36, alpha: 1)
        grass.strokeColor = .clear
        grass.name = "grass"
        addChild(grass)

        // 树：节点锚定在 (0,0)，子件全是相对坐标，resize 只挪 tree 一处
        let tree = SKNode()
        tree.name = "tree"
        let trunk = SKShapeNode(rectOf: CGSize(width: 22, height: 110), cornerRadius: 8)
        trunk.fillColor = SKColor(red: 0.52, green: 0.36, blue: 0.22, alpha: 1)
        trunk.strokeColor = .clear
        trunk.position = CGPoint(x: 0, y: 150)
        tree.addChild(trunk)
        for (dx, dy, r) in [(0.0, 235.0, 58.0), (-48.0, 200.0, 44.0), (48.0, 200.0, 44.0)] {
            let blob = SKShapeNode(circleOfRadius: r)
            blob.fillColor = SKColor(red: 0.29, green: 0.60, blue: 0.30, alpha: 1)
            blob.strokeColor = .clear
            blob.position = CGPoint(x: dx, y: dy)
            tree.addChild(blob)
        }
        addChild(tree)

        basketNode.name = "basket"
        let basketBody = SKShapeNode(rectOf: CGSize(width: 92, height: 54), cornerRadius: 14)
        basketBody.fillColor = SKColor(red: 0.78, green: 0.55, blue: 0.28, alpha: 1)
        basketBody.strokeColor = SKColor(red: 0.58, green: 0.38, blue: 0.18, alpha: 1)
        basketBody.lineWidth = 3
        basketNode.addChild(basketBody)
        let rim = SKShapeNode(rectOf: CGSize(width: 104, height: 14), cornerRadius: 7)
        rim.fillColor = SKColor(red: 0.62, green: 0.42, blue: 0.20, alpha: 1)
        rim.strokeColor = .clear
        rim.position = CGPoint(x: 0, y: 28)
        basketNode.addChild(rim)
        caughtLabel.fontName = "HelveticaNeue-Bold"
        caughtLabel.fontSize = 26
        caughtLabel.fontColor = SKColor(red: 0.30, green: 0.20, blue: 0.08, alpha: 1)
        caughtLabel.verticalAlignmentMode = .center
        caughtLabel.position = CGPoint(x: 0, y: 2)
        basketNode.addChild(caughtLabel)
        basketNode.position = basketPoint
        addChild(basketNode)

        layoutScenery()
    }

    /// 布景里所有依赖场景尺寸的锚点统一在这里摆。
    /// 旧版云和树只在 init 时按当时尺寸定位一次，resize 后不重排——
    /// 视口比 780×360 设计稿矮时云被顶边裁切、树冠溢出（.resizeFill 会改 scene.size）。
    private func layoutScenery() {
        childNode(withName: "sun")?.position = CGPoint(x: 60, y: size.height - 60)
        childNode(withName: "grass")?.position = CGPoint(x: size.width / 2, y: 30)
        childNode(withName: "tree")?.position = CGPoint(x: size.width * 0.12, y: 0)
        for (i, cx) in [0.3, 0.62, 0.86].enumerated() {
            childNode(withName: "cloud\(i)")?.position =
                CGPoint(x: size.width * cx, y: size.height * (0.86 - 0.06 * CGFloat(i)))
        }
    }

    private func makeCloud() -> SKNode {
        let cloud = SKNode()
        for (dx, dy, r) in [(-22.0, 0.0, 16.0), (0.0, 8.0, 22.0), (22.0, 0.0, 16.0)] {
            let puff = SKShapeNode(circleOfRadius: r)
            puff.fillColor = SKColor(white: 1.0, alpha: 0.92)
            puff.strokeColor = .clear
            puff.position = CGPoint(x: dx, y: dy)
            cloud.addChild(puff)
        }
        return cloud
    }

    private func buildApple() {
        appleBody = SKShapeNode(circleOfRadius: 40)
        appleBody.fillColor = SKColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
        appleBody.strokeColor = SKColor(red: 0.68, green: 0.14, blue: 0.12, alpha: 1)
        appleBody.lineWidth = 3
        appleNode.addChild(appleBody)

        // 果柄：让"苹果挂在树上"的叙事成立（以前苹果是悬空的一颗红圆）
        let stem = SKShapeNode(rectOf: CGSize(width: 4, height: 14), cornerRadius: 2)
        stem.fillColor = SKColor(red: 0.45, green: 0.30, blue: 0.16, alpha: 1)
        stem.strokeColor = .clear
        stem.position = CGPoint(x: 0, y: 44)
        appleNode.addChild(stem)

        let leaf = SKShapeNode(ellipseOf: CGSize(width: 26, height: 13))
        leaf.fillColor = SKColor(red: 0.30, green: 0.66, blue: 0.34, alpha: 1)
        leaf.strokeColor = .clear
        leaf.position = CGPoint(x: 14, y: 48)
        appleNode.addChild(leaf)

        applePill = SKShapeNode(rectOf: CGSize(width: 80, height: 32), cornerRadius: 12)
        applePill.fillColor = SKColor(red: 0.12, green: 0.05, blue: 0.05, alpha: 0.65)
        applePill.strokeColor = SKColor(white: 1.0, alpha: 0.22)
        applePill.lineWidth = 1
        applePill.position = CGPoint(x: 0, y: 0)
        applePill.zPosition = 0.9
        appleNode.addChild(applePill)

        appleLabel.fontName = "HelveticaNeue-Bold"
        appleLabel.fontColor = .white
        appleLabel.verticalAlignmentMode = .center
        appleLabel.zPosition = 1
        appleNode.addChild(appleLabel)

        appleNode.position = applePoint
        appleNode.isHidden = true
        addChild(appleNode)

        let bob = SKAction.sequence([
            .moveBy(x: 0, y: 7, duration: 1.4),
            .moveBy(x: 0, y: -7, duration: 1.4),
        ])
        appleNode.run(.repeatForever(bob), withKey: "bob")
    }

    // MARK: 表现钩子


    #if DEBUG
    var appleHiddenForTest: Bool { appleNode.isHidden }
    #endif


    override func resetGame() {
        caughtCount = 0
        caughtLabel.text = "0"
        appleNode.isHidden = true
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 取消上一词残留的打错红闪，否则其补丁动作会把新苹果染红一下
            removeAction(forKey: "wrongFlash")
            appleNode.isHidden = false
            appleNode.setScale(0.2)
            appleNode.removeAction(forKey: "pop")
            let pop = SKAction.scale(to: 1.0, duration: 0.25)
            pop.timingMode = .easeInEaseOut
            appleNode.run(pop, withKey: "pop")
            appleBody.fillColor = SKColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
        }
        // 字号按词长收缩：40pt 半径的圆面只装得下这么多字，例句课时一味用大字号
        // 会溢出圆面落到天上；同时加深色描边，字溢出苹果边缘也保持可读
        let fontSize: CGFloat = unit.count > 16 ? 13 : (unit.count > 12 ? 16 : (unit.count > 7 ? 21 : 28))
        let pillW = max(76, CGFloat(unit.count) * (fontSize * 0.62) + 22)
        applePill.path = CGPath(roundedRect: CGRect(x: -pillW/2, y: -16, width: pillW, height: 32), cornerWidth: 12, cornerHeight: 12, transform: nil)
        appleLabel.attributedText = outlined(styled(unit: unit, typed: typed, fontSize: fontSize))
    }

    /// 给词文字加深色描边（同武士刀）：长词超出红圆的部分不至于白字上青天看不见
    private func outlined(_ source: NSAttributedString) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: source)
        let full = NSRange(location: 0, length: out.length)
        out.addAttribute(.strokeWidth, value: -3.0, range: full)
        out.addAttribute(.strokeColor, value: SKColor(red: 0.35, green: 0.10, blue: 0.09, alpha: 0.9), range: full)
        return out
    }

    override func onCorrect() {
        appleNode.removeAction(forKey: "pulse")
        let pulse = SKAction.sequence([
            .scale(to: 1.08, duration: 0.07),
            .scale(to: 1.0, duration: 0.09),
        ])
        appleNode.run(pulse, withKey: "pulse")
    }

    override func onWrong() {
        shakeNode(appleNode)
        // 双闪比单次变红更醒目：跳红→回色→再跳红，孩子扫一眼也能捕捉到
        let normal = SKColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
        let flash = SKColor(red: 1.0, green: 0.1, blue: 0.08, alpha: 1)
        appleBody.fillColor = flash
        let flashAction = SKAction.sequence([
            .repeat(.sequence([
                .wait(forDuration: 0.09),
                .run { [appleBody] in appleBody.fillColor = normal },
                .wait(forDuration: 0.09),
                .run { [appleBody] in appleBody.fillColor = flash },
            ]), count: 2),
            .run { [appleBody] in appleBody.fillColor = normal },
        ])
        run(flashAction, withKey: "wrongFlash")
    }

    override func onUnitCompleted() {
        caughtCount += 1
        // 计数立即更新（状态不能等动画）；星星是纯装饰，可留在动画时钟
        caughtLabel.text = "\(caughtCount)"
        // 立即隐藏真实苹果，新词的苹果同步弹出（全同步状态机）
        appleNode.isHidden = true
        // 复制一颗苹果做落篮动画
        let ghost = SKNode()
        let body = SKShapeNode(circleOfRadius: 40)
        body.fillColor = SKColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
        body.strokeColor = .clear
        ghost.addChild(body)
        ghost.position = appleNode.position
        ghost.zPosition = -1
        addChild(ghost)

        // easeOut：替身快速离开弹出点，给同步弹出的新苹果让位（easeIn 会在原地
        // 磨蹭，和新苹果叠在一起）
        let move = SKAction.move(to: basketPoint, duration: 0.4)
        move.timingMode = .easeOut
        ghost.run(.group([move, .scale(to: 0.45, duration: 0.4),
                          .sequence([.wait(forDuration: 0.38), .removeFromParent()])]))

        // 纯装饰：星星在替身落篮时迸发（动画时钟停了只是没有星星，不影响状态）
        run(.wait(forDuration: 0.38)) { [weak self] in
            guard let self else { return }
            burstStars(at: basketPoint)
        }
    }
}
