import Foundation
import SpriteKit
import TypingLandCore

/// 「打气球」：气球带着当前词升空，打对一键充气变大一分，
/// 打完整词气球爆裂成碎片；打错气球晃动着往下坠一点。
final class BalloonsScene: TypingGameScene {

    private var balloonNode = SKNode()
    private var balloonBody = SKShapeNode()
    private var balloonLabel = SKLabelNode(text: "")
    private var stringNode = SKShapeNode()
    private var poppedCount = 0
    private var poppedLabel = SKLabelNode(text: "0")

    private var balloonPoint: CGPoint { CGPoint(x: size.width * 0.5, y: size.height * 0.58) }

    /// 气球配色（随机轮换）
    private let palette: [SKColor] = [
        SKColor(red: 0.92, green: 0.32, blue: 0.30, alpha: 1),
        SKColor(red: 0.98, green: 0.66, blue: 0.20, alpha: 1),
        SKColor(red: 0.36, green: 0.62, blue: 0.94, alpha: 1),
        SKColor(red: 0.58, green: 0.40, blue: 0.86, alpha: 1),
        SKColor(red: 0.30, green: 0.72, blue: 0.52, alpha: 1),
    ]

    override init(size: CGSize) {
        super.init(size: size)
        buildSky()
        buildBalloon()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        poppedLabel.position = CGPoint(x: 60, y: size.height - 46)
        balloonNode.position = balloonPoint
    }

    // MARK: 场景

    private func buildSky() {
        // 漂浮的远气球（装饰）
        for i in 0..<4 {
            let deco = SKShapeNode(ellipseOf: CGSize(width: 34, height: 42))
            deco.fillColor = palette[i % palette.count].withAlphaComponent(0.35)
            deco.strokeColor = .clear
            deco.position = CGPoint(x: size.width * (0.12 + 0.25 * CGFloat(i)),
                                    y: size.height * 0.22)
            let float = SKAction.sequence([
                .moveBy(x: 0, y: 18, duration: 3 + TimeInterval(i)),
                .moveBy(x: 0, y: -18, duration: 3 + TimeInterval(i)),
            ])
            deco.run(.repeatForever(float))
            addChild(deco)
        }

        poppedLabel.fontName = "HelveticaNeue-Bold"
        poppedLabel.fontSize = 22
        poppedLabel.fontColor = SKColor(white: 0.25, alpha: 1)
        poppedLabel.position = CGPoint(x: 60, y: size.height - 46)
        addChild(poppedLabel)
    }

    private func buildBalloon() {
        balloonBody = SKShapeNode(ellipseOf: CGSize(width: 132, height: 158))
        balloonBody.strokeColor = SKColor(white: 1.0, alpha: 0.55)
        balloonBody.lineWidth = 3
        balloonNode.addChild(balloonBody)

        // 气球结
        let knot = SKShapeNode(rectOf: CGSize(width: 12, height: 8), cornerRadius: 2)
        knot.fillColor = SKColor(white: 1.0, alpha: 0.6)
        knot.strokeColor = .clear
        knot.position = CGPoint(x: 0, y: -82)
        balloonNode.addChild(knot)

        // 线
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -84))
        path.addQuadCurve(to: CGPoint(x: 0, y: -130), control: CGPoint(x: 14, y: -108))
        stringNode = SKShapeNode(path: path)
        stringNode.strokeColor = SKColor(white: 0.35, alpha: 0.7)
        stringNode.lineWidth = 2
        balloonNode.addChild(stringNode)

        balloonLabel.fontName = "HelveticaNeue-Bold"
        balloonLabel.verticalAlignmentMode = .center
        balloonLabel.zPosition = 2
        balloonNode.addChild(balloonLabel)

        balloonNode.position = balloonPoint
        balloonNode.isHidden = true
        addChild(balloonNode)

        // 缓慢漂移
        let drift = SKAction.sequence([
            .moveBy(x: 12, y: 8, duration: 2.2),
            .moveBy(x: -12, y: -8, duration: 2.2),
        ])
        balloonNode.run(.repeatForever(drift), withKey: "drift")
    }

    // MARK: 表现钩子

    override func resetGame() {
        poppedCount = 0
        poppedLabel.text = "0"
        balloonNode.isHidden = true
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            balloonBody.fillColor = palette.randomElement()!
            balloonNode.isHidden = false
            balloonNode.position = CGPoint(x: balloonPoint.x, y: -100)
            balloonNode.setScale(0.5)
            let rise = SKAction.group([
                .move(to: balloonPoint, duration: 0.4),
                .scale(to: 1.0, duration: 0.4),
            ])
            rise.timingMode = .easeOut
            balloonNode.run(rise)
        }
        balloonLabel.attributedText = styled(unit: unit, typed: typed,
                                             fontSize: unit.count > 10 ? 20 : 26)
        // 随进度充气
        let inflate = 1.0 + CGFloat(typed) * 0.05
        balloonNode.removeAction(forKey: "inflate")
        balloonNode.run(.scale(to: inflate, duration: 0.12), withKey: "inflate")
    }

    override func onCorrect() {
        // 充气脉冲
        let pulse = SKAction.sequence([
            .scale(to: 1.06, duration: 0.06),
            .scale(to: 1.0, duration: 0.08),
        ])
        balloonNode.run(pulse, withKey: "pulse")
    }

    override func onWrong() {
        // 晃动 + 下坠一点
        let wobble = SKAction.sequence([
            .rotate(toAngle: 0.12, duration: 0.08),
            .rotate(toAngle: -0.12, duration: 0.1),
            .rotate(toAngle: 0, duration: 0.08),
        ])
        balloonNode.run(wobble, withKey: "wobble")
        balloonNode.run(.moveBy(x: 0, y: -10, duration: 0.12), withKey: "dip")
    }

    override func onUnitCompleted() {
        poppedCount += 1
        poppedLabel.text = "\(poppedCount)"
        pop(at: balloonNode.position, color: balloonBody.fillColor)
        balloonNode.isHidden = true
    }

    /// 爆裂：碎片飞散 + 爆点
    private func pop(at point: CGPoint, color: SKColor) {
        for i in 0..<12 {
            let frag = SKShapeNode(rectOf: CGSize(width: 16, height: 20), cornerRadius: 5)
            frag.fillColor = i % 3 == 0 ? SKColor.white : color
            frag.strokeColor = .clear
            frag.position = point
            frag.zRotation = CGFloat.random(in: 0...(.pi * 2))
            frag.zPosition = 3
            addChild(frag)
            let angle = CGFloat(i) / 12 * .pi * 2 + CGFloat.random(in: -0.2...0.2)
            let dist = CGFloat.random(in: 60...110)
            let dest = CGPoint(x: point.x + cos(angle) * dist, y: point.y + sin(angle) * dist)
            let fly = SKAction.group([
                .move(to: dest, duration: 0.45),
                .rotate(byAngle: CGFloat.random(in: -2...2), duration: 0.45),
                .fadeAlpha(to: 0.1, duration: 0.45),
            ])
            frag.run(.sequence([fly, .removeFromParent()]))
        }
        burstStars(at: point, count: 8)
    }
}
