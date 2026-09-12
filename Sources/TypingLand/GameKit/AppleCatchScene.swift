import Foundation
import SpriteKit
import TypingLandCore

/// 「接苹果」：当前词挂在树梢的苹果上，打对一键词变绿一分，
/// 打完整词苹果落入篮子；打错苹果抖动变红。
final class AppleCatchScene: TypingGameScene {

    private let caughtLabel = SKLabelNode(text: "0")
    private var appleLabel = SKLabelNode(text: "")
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
        childNode(withName: "sun")?.position = CGPoint(x: 60, y: size.height - 60)
        childNode(withName: "grass")?.position = CGPoint(x: size.width / 2, y: 30)
        basketNode.position = basketPoint
        appleNode.position = applePoint
    }

    // MARK: 场景

    private func buildScenery() {
        let sun = SKShapeNode(circleOfRadius: 26)
        sun.fillColor = SKColor(red: 1.0, green: 0.85, blue: 0.3, alpha: 1)
        sun.strokeColor = .clear
        sun.position = CGPoint(x: 60, y: size.height - 60)
        sun.name = "sun"
        addChild(sun)

        for (i, cx) in [0.3, 0.62, 0.86].enumerated() {
            let cloud = makeCloud()
            cloud.position = CGPoint(x: size.width * cx, y: size.height * (0.86 - 0.06 * CGFloat(i)))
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

        let tree = SKNode()
        tree.name = "tree"
        let trunk = SKShapeNode(rectOf: CGSize(width: 22, height: 110), cornerRadius: 8)
        trunk.fillColor = SKColor(red: 0.52, green: 0.36, blue: 0.22, alpha: 1)
        trunk.strokeColor = .clear
        trunk.position = CGPoint(x: size.width * 0.12, y: 150)
        tree.addChild(trunk)
        for (dx, dy, r) in [(0.0, 235.0, 58.0), (-48.0, 200.0, 44.0), (48.0, 200.0, 44.0)] {
            let blob = SKShapeNode(circleOfRadius: r)
            blob.fillColor = SKColor(red: 0.29, green: 0.60, blue: 0.30, alpha: 1)
            blob.strokeColor = .clear
            blob.position = CGPoint(x: size.width * 0.12 + dx, y: dy)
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

        let leaf = SKShapeNode(ellipseOf: CGSize(width: 26, height: 13))
        leaf.fillColor = SKColor(red: 0.30, green: 0.66, blue: 0.34, alpha: 1)
        leaf.strokeColor = .clear
        leaf.position = CGPoint(x: 14, y: 40)
        appleNode.addChild(leaf)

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

    override func resetGame() {
        caughtCount = 0
        caughtLabel.text = "0"
        appleNode.isHidden = true
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            appleNode.isHidden = false
            appleNode.setScale(0.2)
            appleNode.removeAction(forKey: "pop")
            let pop = SKAction.scale(to: 1.0, duration: 0.25)
            pop.timingMode = .easeInEaseOut
            appleNode.run(pop, withKey: "pop")
            appleBody.fillColor = SKColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
        }
        appleLabel.attributedText = styled(unit: unit, typed: typed,
                                           fontSize: unit.count > 12 ? 20 : 28)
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
        appleBody.fillColor = SKColor(red: 1.0, green: 0.1, blue: 0.08, alpha: 1)
        run(.wait(forDuration: 0.18)) { [appleBody] in
            appleBody.fillColor = SKColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
        }
    }

    override func onUnitCompleted() {
        caughtCount += 1
        // 立即隐藏真实苹果，避免与 0.35s 后的新词入场动画竞态（延迟隐藏会把刚出现的新苹果藏掉）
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

        let move = SKAction.move(to: basketPoint, duration: 0.4)
        move.timingMode = .easeIn
        ghost.run(.group([move, .scale(to: 0.45, duration: 0.4),
                          .sequence([.wait(forDuration: 0.38), .removeFromParent()])]))

        run(.wait(forDuration: 0.38)) { [weak self] in
            guard let self else { return }
            caughtLabel.text = "\(caughtCount)"
            burstStars(at: basketPoint)
        }
    }
}
