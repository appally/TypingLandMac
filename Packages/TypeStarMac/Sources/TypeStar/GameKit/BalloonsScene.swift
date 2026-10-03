import Foundation
import SpriteKit
import TypeStarCore

/// 「打气球」：气球带着当前词升空，打对一键充气变大一分，
/// 打完整词气球爆裂成碎片；打错气球晃动着往下坠一点。
/// 布景：渐变晨空 + 贴纸云 + 远山；气球带表情、高光和接缝，爆裂有冲击环。
final class BalloonsScene: TypingGameScene {

    private var balloonNode = SKNode()
    private var balloonFigure = SKNode()   // 充气缩放/表情载体
    private var balloonBody = SKShapeNode()
    private var balloonKnot = SKShapeNode()
    private var wordCard: SKShapeNode = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var poppedCount = 0
    /// 上一个气球配色下标（换色去重：连续两个同色气球像没换过）
    private var lastColorIndex = -1

    private var balloonPoint: CGPoint { CGPoint(x: size.width * 0.5, y: size.height * 0.56) }

    /// 气球配色（饱和但不刺眼的糖果色；随机轮换）
    private let palette: [SKColor] = [
        SKColor(red: 0.95, green: 0.42, blue: 0.40, alpha: 1),
        SKColor(red: 0.99, green: 0.72, blue: 0.26, alpha: 1),
        SKColor(red: 0.42, green: 0.68, blue: 0.95, alpha: 1),
        SKColor(red: 0.64, green: 0.46, blue: 0.90, alpha: 1),
        SKColor(red: 0.36, green: 0.75, blue: 0.56, alpha: 1),
    ]

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .balloons)
        buildScenery()
        buildBalloon()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -10 垫底）
    private var backdrop: SKSpriteNode?

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        GameArt.relayoutSky(in: self)
        layoutScenery()
        balloonNode.position = balloonPoint
    }

    // MARK: 场景

    private func buildScenery() {
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "balloonSky", opacity: 0.8)
        if let backdrop { addChild(backdrop) }
        GameArt.sky(in: size,
                    top: SKColor(red: 0.50, green: 0.78, blue: 0.95, alpha: 1),
                    bottom: SKColor(red: 0.90, green: 0.95, blue: 1.0, alpha: 1),
                    parent: self)

        let sun = GameArt.sunNode(radius: 24)
        sun.name = "sun"
        sun.zPosition = -18
        addChild(sun)

        for (i, cx) in [0.24, 0.72, 0.90].enumerated() {
            let cloud = GameArt.cloudNode(scale: 0.85 - CGFloat(i) * 0.14)
            cloud.name = "cloud\(i)"
            cloud.zPosition = -14
            let drift = SKAction.sequence([
                .moveBy(x: 20, y: 0, duration: 6 + TimeInterval(i) * 2),
                .moveBy(x: -20, y: 0, duration: 6 + TimeInterval(i) * 2),
            ])
            drift.timingMode = .easeInEaseOut
            cloud.run(.repeatForever(drift))
            addChild(cloud)
        }

        // 远山两叠（气球是高空戏，山压在画面底部垫层次）
        let hillFar = GameArt.hillNode(width: size.width * 1.6, height: 170,
                                       fill: SKColor(red: 0.74, green: 0.87, blue: 0.70, alpha: 1))
        hillFar.name = "hillFar"
        hillFar.zPosition = -12
        addChild(hillFar)
        let hillNear = GameArt.hillNode(width: size.width * 1.3, height: 120,
                                        fill: SKColor(red: 0.60, green: 0.80, blue: 0.50, alpha: 1))
        hillNear.name = "hillNear"
        hillNear.zPosition = -11
        addChild(hillNear)

        // 漂浮的装饰气球（带线、带高光，比色块更像气球）
        for i in 0..<4 {
            let deco = makeDecoBalloon(color: palette[i % palette.count], scale: 0.42)
            deco.name = "deco\(i)"
            deco.zPosition = -9
            let float = SKAction.sequence([
                .group([.moveBy(x: 0, y: 16, duration: 3 + TimeInterval(i)),
                        .rotate(byAngle: 0.06, duration: 3 + TimeInterval(i))]),
                .group([.moveBy(x: 0, y: -16, duration: 3 + TimeInterval(i)),
                        .rotate(byAngle: -0.06, duration: 3 + TimeInterval(i))]),
            ])
            float.timingMode = .easeInEaseOut
            deco.run(.repeatForever(float))
            addChild(deco)
        }
    }

    private func layoutScenery() {
        childNode(withName: "sun")?.position = CGPoint(x: 64, y: size.height - 52)
        childNode(withName: "hillFar")?.position = CGPoint(x: size.width * 0.42, y: -46)
        childNode(withName: "hillNear")?.position = CGPoint(x: size.width * 0.60, y: -66)
        for (i, cx) in [0.24, 0.72, 0.90].enumerated() {
            childNode(withName: "cloud\(i)")?.position =
                CGPoint(x: size.width * cx, y: size.height * (0.78 - 0.10 * CGFloat(i)))
        }
        for (i, (dx, dy)) in [(0.10, 0.24), (0.30, 0.14), (0.86, 0.20), (0.66, 0.10)].enumerated() {
            childNode(withName: "deco\(i)")?.position = CGPoint(x: size.width * dx, y: size.height * dy)
        }
    }

    /// 装饰气球：小号真气球（描边 + 高光 + 结 + 摆线）
    private func makeDecoBalloon(color: SKColor, scale: CGFloat) -> SKNode {
        let node = SKNode()
        let body = SKShapeNode(ellipseOf: CGSize(width: 34, height: 42))
        body.fillColor = color
        body.strokeColor = GameArt.outline(color)
        body.lineWidth = 2
        node.addChild(body)
        let shine = SKShapeNode(ellipseOf: CGSize(width: 7, height: 10))
        shine.fillColor = SKColor(white: 1, alpha: 0.5)
        shine.strokeColor = .clear
        shine.position = CGPoint(x: -6, y: 10)
        shine.zRotation = 0.4
        node.addChild(shine)
        let knot = SKShapeNode(rectOf: CGSize(width: 6, height: 5), cornerRadius: 1.5)
        knot.fillColor = GameArt.outline(color)
        knot.strokeColor = .clear
        knot.position = CGPoint(x: 0, y: -22)
        node.addChild(knot)
        let string = SKShapeNode(path: {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: -24))
            p.addQuadCurve(to: CGPoint(x: 4, y: -52), control: CGPoint(x: -6, y: -38))
            return p
        }())
        string.strokeColor = SKColor(white: 0.4, alpha: 0.5)
        string.lineWidth = 1.2
        node.addChild(string)
        node.setScale(scale)
        return node
    }

    private func buildBalloon() {
        balloonBody = SKShapeNode(ellipseOf: CGSize(width: 132, height: 158))
        balloonBody.fillColor = palette[0]
        balloonBody.strokeColor = GameArt.outline(palette[0])
        balloonBody.lineWidth = 3.5
        balloonFigure.addChild(balloonBody)
        // 纵向接缝（气球皮的立体线索）
        for dx in [-34.0, 0.0, 34.0] {
            let seam = SKShapeNode(path: {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: dx * 0.82, y: 74))
                p.addQuadCurve(to: CGPoint(x: dx * 0.82, y: -74),
                               control: CGPoint(x: dx * 1.28, y: 0))
                return p
            }())
            seam.strokeColor = SKColor(white: 0, alpha: 0.10)
            seam.lineWidth = 2
            balloonFigure.addChild(seam)
        }
        // 左上高光
        let shine = SKShapeNode(ellipseOf: CGSize(width: 26, height: 40))
        shine.fillColor = SKColor(white: 1, alpha: 0.42)
        shine.strokeColor = .clear
        shine.position = CGPoint(x: -34, y: 44)
        shine.zRotation = 0.45
        balloonFigure.addChild(shine)
        // 结 + 摆线
        balloonKnot = GameArt.stickerRect(size: CGSize(width: 14, height: 10), corner: 3,
                                          fill: GameArt.shade(palette[0], 0.85))
        balloonKnot.position = CGPoint(x: 0, y: -80)
        balloonFigure.addChild(balloonKnot)
        let string = SKShapeNode(path: {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: -84))
            p.addQuadCurve(to: CGPoint(x: 6, y: -138), control: CGPoint(x: -14, y: -110))
            return p
        }())
        string.strokeColor = SKColor(white: 0.4, alpha: 0.55)
        string.lineWidth = 2
        balloonFigure.addChild(string)
        // 表情（在词卡下方，打错时跟着晃）
        for dx in [-15.0, 15.0] {
            let eye = SKShapeNode(circleOfRadius: 4.5)
            eye.fillColor = SKColor(red: 0.20, green: 0.14, blue: 0.16, alpha: 1)
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: -22)
            balloonFigure.addChild(eye)
            let glint = SKShapeNode(circleOfRadius: 1.6)
            glint.fillColor = .white
            glint.strokeColor = .clear
            glint.position = CGPoint(x: dx + 1.5, y: -20.5)
            balloonFigure.addChild(glint)
        }
        for dx in [-25.0, 25.0] {
            let blush = SKShapeNode(ellipseOf: CGSize(width: 10, height: 6))
            blush.fillColor = SKColor(red: 1.0, green: 0.60, blue: 0.55, alpha: 0.5)
            blush.strokeColor = .clear
            blush.position = CGPoint(x: dx, y: -30)
            balloonFigure.addChild(blush)
        }
        let smile = SKShapeNode(path: {
            let p = CGMutablePath()
            p.addArc(center: .zero, radius: 8, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
            return p
        }())
        smile.strokeColor = SKColor(red: 0.20, green: 0.14, blue: 0.16, alpha: 1)
        smile.lineWidth = 2.4
        smile.position = CGPoint(x: 0, y: -32)
        balloonFigure.addChild(smile)
        balloonNode.addChild(balloonFigure)

        // 词卡贴在气球正面
        let (container, card, label) = GameArt.makeWordCard()
        wordCard = card
        wordLabel = label
        container.position = CGPoint(x: 0, y: 22)
        container.zPosition = 2
        balloonNode.addChild(container)

        balloonNode.position = balloonPoint
        balloonNode.zPosition = 1
        balloonNode.isHidden = true
        addChild(balloonNode)

        // 缓慢漂移（挂在 figure 上，别和充气 scale 打架）
        let drift = SKAction.sequence([
            .moveBy(x: 10, y: 7, duration: 2.2),
            .moveBy(x: -10, y: -7, duration: 2.2),
        ])
        drift.timingMode = .easeInEaseOut
        balloonFigure.run(.repeatForever(drift), withKey: "drift")
    }

    // MARK: 表现钩子

    #if DEBUG
    var balloonHiddenForTest: Bool { balloonNode.isHidden }
    #endif

    override func resetGame() {
        poppedCount = 0
        lastColorIndex = -1
        balloonNode.isHidden = true
    }

    /// 封面姿势：一只大气球悬在中天（放大 1.2）——装饰气球、词牌全部让位，
    /// 云天上只留主角（GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        balloonNode.isHidden = false
        balloonNode.setScale(1.2)
        balloonNode.position = CGPoint(x: size.width * 0.5, y: size.height * 0.52)
        for i in 0..<4 { childNode(withName: "deco\(i)")?.isHidden = true }
        wordCard.isHidden = true
        wordLabel.isHidden = true
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 换色不与上一个重复：连着两个同色气球看起来像"没换"
            var next = lastColorIndex
            while next == lastColorIndex {
                next = Int.random(in: 0..<palette.count)
            }
            lastColorIndex = next
            let color = palette[next]
            balloonBody.fillColor = color
            balloonBody.strokeColor = GameArt.outline(color)
            balloonKnot.fillColor = GameArt.shade(color, 0.85)
            balloonKnot.strokeColor = GameArt.outline(color)
            balloonNode.isHidden = false
            balloonNode.position = CGPoint(x: balloonPoint.x, y: -100)
            let rise = SKAction.move(to: balloonPoint, duration: 0.45)
            rise.timingMode = .easeOut
            balloonNode.removeAction(forKey: "rise")
            balloonNode.run(rise, withKey: "rise")
            popIn(balloonFigure, withKey: "pop")
        }
        // 字母是主角：字号给足，例句级长词才收缩防溢出卡片
        let fontSize: CGFloat = unit.count > 11 ? 21 : (unit.count > 7 ? 26 : 32)
        GameArt.layoutWordCard(wordCard, label: wordLabel,
                               unit: unit, typed: typed, fontSize: fontSize,
                               height: 44, minWidth: 86)
        // 随进度充气（缩放挂在 balloonNode：漂移在 figure 上，互不覆盖）
        let inflate = 1.0 + CGFloat(typed) * 0.05
        balloonNode.removeAction(forKey: "inflate")
        balloonNode.run(.scale(to: inflate, duration: 0.12), withKey: "inflate")
    }

    override func onCorrect() {
        // 充气脉冲：相对当前 scale 的呼吸感，不能用绝对 scale——
        // 那会把 renderUnit 里按进度充起来的气球打回 1.0，充气进度直接丢失
        squashPulse(balloonFigure, amount: 0.06)
        if streak >= 3 {
            comboShout(streak: streak, at: CGPoint(x: balloonPoint.x, y: balloonPoint.y + 40))
        }
    }

    override func onWrong() {
        // 晃动 + 沉一下再浮回（必须回正：moveBy 不回正的话，同词内打错多次
        // 气球会一路坠出场景底部）
        let wobble = SKAction.sequence([
            .rotate(toAngle: 0.12, duration: 0.08),
            .rotate(toAngle: -0.12, duration: 0.1),
            .rotate(toAngle: 0, duration: 0.08),
        ])
        balloonNode.run(wobble, withKey: "wobble")
        balloonNode.removeAction(forKey: "dip")
        let dip = SKAction.sequence([
            .moveBy(x: 0, y: -10, duration: 0.12),
            .moveBy(x: 0, y: 10, duration: 0.18),
        ])
        dip.timingMode = .easeInEaseOut
        balloonNode.run(dip, withKey: "dip")
    }

    override func onUnitCompleted() {
        poppedCount += 1
        pop(at: balloonNode.position, color: balloonBody.fillColor)
        balloonNode.isHidden = true
    }

    /// 结算层徽标：爆掉几颗是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "wind", text: "爆掉 \(poppedCount) 个气球")
    }

    /// 爆裂：白色冲击环 + 彩色碎片飞散 + 星星 + 飘字
    private func pop(at point: CGPoint, color: SKColor) {
        // 冲击环：快速扩张的描边圆，一闪即逝
        let ring = SKShapeNode(circleOfRadius: 20)
        ring.strokeColor = SKColor(white: 1, alpha: 0.9)
        ring.fillColor = .clear
        ring.lineWidth = 5
        ring.position = point
        ring.zPosition = 3
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 3.4, duration: 0.22), .fadeAlpha(to: 0, duration: 0.22)]),
            .removeFromParent(),
        ]))

        for i in 0..<12 {
            let frag = SKShapeNode(rectOf: CGSize(width: 16, height: 20), cornerRadius: 6)
            frag.fillColor = i % 3 == 0 ? SKColor.white : color
            frag.strokeColor = i % 3 == 0 ? .clear : GameArt.outline(color)
            frag.lineWidth = 1.5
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
        rewardText("砰！", at: CGPoint(x: point.x, y: point.y + 56), fontSize: 26)
    }
}
