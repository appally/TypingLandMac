import Foundation
import SpriteKit
import TypingLandCore

/// 「打地鼠」：地鼠举着当前词从草地洞口弹出，打对一键锤子敲一下，
/// 打完整词地鼠缩回洞里；打错地鼠左右扭动嘲笑。
final class WhackMolesScene: TypingGameScene {

    private var moleNode = SKNode()
    private var moleBody = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var bubbleNode = SKShapeNode()
    private var hammerNode = SKNode()
    private var scoreLabel = SKLabelNode(text: "0")

    private var caughtCount = 0
    private var currentHoleIndex = 1

    private var holePoints: [CGPoint] {
        [0.22, 0.5, 0.78].map { CGPoint(x: size.width * $0, y: size.height * 0.24) }
    }

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = SKColor(red: 0.68, green: 0.87, blue: 0.55, alpha: 1)
        buildField()
        buildMole()
        buildHammer()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        childNode(withName: "sky")?.position = CGPoint(x: size.width / 2, y: size.height * 0.82)
        layoutHoles()
        moleNode.position = holePoints[currentHoleIndex]
    }

    // MARK: 场景

    private func buildField() {
        // 天空条
        let sky = SKShapeNode(rectOf: CGSize(width: max(size.width, 800), height: size.height * 0.42))
        sky.fillColor = SKColor(red: 0.78, green: 0.91, blue: 0.99, alpha: 1)
        sky.strokeColor = .clear
        sky.name = "sky"
        sky.position = CGPoint(x: size.width / 2, y: size.height * 0.82)
        addChild(sky)

        layoutHoles()

        scoreLabel.fontName = "HelveticaNeue-Bold"
        scoreLabel.fontSize = 22
        scoreLabel.fontColor = SKColor(red: 0.25, green: 0.35, blue: 0.15, alpha: 1)
        scoreLabel.position = CGPoint(x: 60, y: size.height - 46)
        scoreLabel.name = "score"
        addChild(scoreLabel)
    }

    private func layoutHoles() {
        enumerateChildNodes(withName: "//hole*") { node, _ in node.removeFromParent() }
        for (i, point) in holePoints.enumerated() {
            let hole = SKShapeNode(ellipseOf: CGSize(width: 110, height: 34))
            hole.fillColor = SKColor(red: 0.32, green: 0.22, blue: 0.12, alpha: 1)
            hole.strokeColor = SKColor(red: 0.45, green: 0.32, blue: 0.18, alpha: 1)
            hole.lineWidth = 4
            hole.position = point
            hole.zPosition = 2
            hole.name = "hole\(i)"
            addChild(hole)
        }
    }

    private func buildMole() {
        // 身体（半圆丘形，用椭圆近似）
        moleBody = SKShapeNode(ellipseOf: CGSize(width: 84, height: 96))
        moleBody.fillColor = SKColor(red: 0.62, green: 0.44, blue: 0.28, alpha: 1)
        moleBody.strokeColor = SKColor(red: 0.45, green: 0.30, blue: 0.16, alpha: 1)
        moleBody.lineWidth = 3
        moleBody.zPosition = 3
        moleNode.addChild(moleBody)

        // 鼻子 + 眼睛
        let snout = SKShapeNode(ellipseOf: CGSize(width: 26, height: 18))
        snout.fillColor = SKColor(red: 0.88, green: 0.64, blue: 0.50, alpha: 1)
        snout.strokeColor = .clear
        snout.position = CGPoint(x: 0, y: -6)
        snout.zPosition = 4
        moleNode.addChild(snout)
        for dx in [-16.0, 16.0] {
            let eye = SKShapeNode(circleOfRadius: 5)
            eye.fillColor = .black
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: 20)
            eye.zPosition = 4
            moleNode.addChild(eye)
        }
        // 胡须
        for (dx, dy) in [(-24.0, -4.0), (24.0, -4.0)] {
            let whisker = SKShapeNode(rectOf: CGSize(width: 18, height: 2.5), cornerRadius: 1)
            whisker.fillColor = SKColor(white: 0.95, alpha: 0.8)
            whisker.strokeColor = .clear
            whisker.position = CGPoint(x: dx, y: dy)
            whisker.zPosition = 4
            moleNode.addChild(whisker)
        }

        // 词气泡（挂在头顶）
        bubbleNode = SKShapeNode(rectOf: CGSize(width: 190, height: 48), cornerRadius: 14)
        bubbleNode.fillColor = .white
        bubbleNode.strokeColor = SKColor(red: 0.80, green: 0.80, blue: 0.82, alpha: 1)
        bubbleNode.lineWidth = 2
        bubbleNode.position = CGPoint(x: 0, y: 92)
        bubbleNode.zPosition = 5
        moleNode.addChild(bubbleNode)

        wordLabel.fontName = "HelveticaNeue-Bold"
        wordLabel.fontColor = SKColor(white: 0.15, alpha: 1)
        wordLabel.verticalAlignmentMode = .center
        wordLabel.position = bubbleNode.position
        wordLabel.zPosition = 6
        moleNode.addChild(wordLabel)

        moleNode.position = holePoints[currentHoleIndex]
        moleNode.isHidden = true
        addChild(moleNode)
    }

    private func buildHammer() {
        let handle = SKShapeNode(rectOf: CGSize(width: 10, height: 58), cornerRadius: 5)
        handle.fillColor = SKColor(red: 0.72, green: 0.50, blue: 0.26, alpha: 1)
        handle.strokeColor = .clear
        handle.position = CGPoint(x: 0, y: 0)
        hammerNode.addChild(handle)
        let head = SKShapeNode(rectOf: CGSize(width: 46, height: 26), cornerRadius: 8)
        head.fillColor = SKColor(white: 0.75, alpha: 1)
        head.strokeColor = SKColor(white: 0.45, alpha: 1)
        head.lineWidth = 2
        head.position = CGPoint(x: 0, y: 34)
        hammerNode.addChild(head)
        hammerNode.zPosition = 8
        hammerNode.isHidden = true
        addChild(hammerNode)
    }

    // MARK: 表现钩子

    override func resetGame() {
        caughtCount = 0
        scoreLabel.text = "0"
        moleNode.isHidden = true
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 取消上一词残留的缩回动画，否则其末尾的 isHidden=true 会把刚弹出的新地鼠藏掉
            moleNode.removeAction(forKey: "duck")
            moleNode.alpha = 1
            // 换个洞口弹出
            let next = (0..<holePoints.count).filter { $0 != currentHoleIndex }.randomElement() ?? 0
            currentHoleIndex = next
            moleNode.position = holePoints[next]
            moleNode.isHidden = false
            moleNode.setScale(0.3)
            moleNode.alpha = 0.4
            let rise = SKAction.group([
                .scale(to: 1.0, duration: 0.22),
                .fadeAlpha(to: 1.0, duration: 0.22),
            ])
            moleNode.run(rise)
        }
        wordLabel.attributedText = styled(unit: unit, typed: typed,
                                          fontSize: unit.count > 10 ? 20 : 26)
    }

    override func onCorrect() {
        // 锤子落到地鼠头顶敲一下，地鼠被压扁一点
        hammerNode.isHidden = false
        hammerNode.position = CGPoint(x: moleNode.position.x, y: moleNode.position.y + 120)
        hammerNode.zRotation = 0.9
        let bonk = SKAction.sequence([
            .group([.moveBy(x: 0, y: -46, duration: 0.08),
                    .rotate(toAngle: 0.15, duration: 0.08)]),
            .wait(forDuration: 0.08),
            .moveBy(x: 0, y: 46, duration: 0.12),
            .run { [hammerNode] in hammerNode.isHidden = true },
        ])
        hammerNode.run(bonk)

        moleNode.removeAction(forKey: "squash")
        let squash = SKAction.sequence([
            .scaleX(to: 1.15, duration: 0.06),
            .scaleX(to: 1.0, duration: 0.1),
        ])
        moleNode.run(squash, withKey: "squash")
    }

    override func onWrong() {
        shakeNode(moleNode, amplitude: 10)
    }

    override func onUnitCompleted() {
        caughtCount += 1
        scoreLabel.text = "\(caughtCount)"
        burstStars(at: moleNode.position, count: 12)
        let duck = SKAction.sequence([
            .group([.scale(to: 0.3, duration: 0.22), .fadeAlpha(to: 0, duration: 0.22)]),
            .run { [moleNode] in moleNode.isHidden = true },
        ])
        moleNode.run(duck, withKey: "duck")
    }
}
