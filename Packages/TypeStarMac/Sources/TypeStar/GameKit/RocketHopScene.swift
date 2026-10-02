import Foundation
import SpriteKit
import TypeStarCore

/// 「火箭跳跳」：打对一键喷一次火焰、火箭升一格；打错掉一格；打完整词
/// 穿过星星环再冲两格。高度是 0...12 的整数状态，事件当帧更新，
/// 火箭的位置和高度计只做表现。落地（0 格）不判负——这局练的是节奏，
/// 不给孩子"坠毁"的挫败。
final class RocketHopScene: TypingGameScene {

    private var rocketNode = SKNode()
    private var flameNode = SKShapeNode()
    /// 火焰容器：yScale 由 altitude 同步驱动（高度即推力），
    /// 内层 flameNode 自己做待机闪烁——两层缩放互不覆盖
    private var flameHolder = SKNode()
    private var wordPill = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var meterFill = SKShapeNode()

    private var altitude = 0
    private var ringCount = 0
    private let maxAltitude = 12
    private var backdrop: SKSpriteNode?

    private var rocketPoint: CGPoint {
        let t = CGFloat(altitude) / CGFloat(maxAltitude)
        return CGPoint(x: size.width * 0.30,
                       y: 46 + t * (size.height - 120))
    }

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .rocketHop)
        backgroundColor = SKColor(red: 0.72, green: 0.86, blue: 0.96, alpha: 1)
        backdrop = GameBackdrop.sprite(named: "rocketSky", opacity: 0.9)
        if let backdrop { addChild(backdrop) }
        buildScenery()
        buildRocket()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        layoutScenery()
        rocketNode.position = rocketPoint
    }

    // MARK: 场景

    private func buildScenery() {
        for (i, cx) in [0.25, 0.6, 0.88].enumerated() {
            let cloud = GameArt.cloudNode(scale: 0.8 - CGFloat(i) * 0.12)
            cloud.name = "cloud\(i)"
            cloud.zPosition = -14
            let drift = SKAction.sequence([
                .moveBy(x: -30, y: 0, duration: 8 + TimeInterval(i) * 2),
                .moveBy(x: 30, y: 0, duration: 8 + TimeInterval(i) * 2),
            ])
            drift.timingMode = .easeInEaseOut
            cloud.run(.repeatForever(drift))
            addChild(cloud)
        }

        let ground = SKShapeNode(rectOf: CGSize(width: max(size.width, 800), height: 64), cornerRadius: 8)
        ground.fillColor = SKColor(red: 0.58, green: 0.72, blue: 0.55, alpha: 1)
        ground.strokeColor = .clear
        ground.name = "ground"
        addChild(ground)

        // 星星环：终点方向的"穿环"意象，装饰
        let ring = SKShapeNode(ellipseOf: CGSize(width: 26, height: 84))
        ring.strokeColor = SKColor(red: 1, green: 0.82, blue: 0.3, alpha: 0.85)
        ring.fillColor = .clear
        ring.lineWidth = 5
        ring.name = "bigRing"
        addChild(ring)

        // 高度计：底板 + 状态填充条（填充高度 = altitude，事件当帧重画）
        let meterBack = SKShapeNode(rectOf: CGSize(width: 22, height: 200), cornerRadius: 11)
        meterBack.fillColor = SKColor(white: 1, alpha: 0.75)
        meterBack.strokeColor = SKColor(red: 0.45, green: 0.60, blue: 0.75, alpha: 1)
        meterBack.lineWidth = 2
        meterBack.position = CGPoint(x: 40, y: size.height / 2)
        meterBack.name = "meterBack"
        addChild(meterBack)
        meterFill = SKShapeNode(rectOf: CGSize(width: 14, height: 10), cornerRadius: 7)
        meterFill.fillColor = SKColor(red: 0.98, green: 0.55, blue: 0.25, alpha: 1)
        meterFill.strokeColor = .clear
        meterFill.position = CGPoint(x: 40, y: 60)
        meterFill.name = "meterFill"
        addChild(meterFill)

        // 词挂在前方飞艇云牌上（奶油卡，全局统一词卡）；卡随字加高
        wordPill = SKShapeNode(rectOf: CGSize(width: 200, height: 48), cornerRadius: 22)
        wordPill.fillColor = GameArt.cardFill
        wordPill.strokeColor = GameArt.cardBorder
        wordPill.lineWidth = 2.5
        wordPill.name = "wordPillNode"
        addChild(wordPill)
        wordLabel.name = "wordLabelNode"
        addChild(wordLabel)

        layoutScenery()
    }

    private func layoutScenery() {
        childNode(withName: "ground")?.position = CGPoint(x: size.width / 2, y: 22)
        childNode(withName: "bigRing")?.position = CGPoint(x: size.width * 0.62, y: size.height * 0.55)
        childNode(withName: "meterBack")?.position = CGPoint(x: 40, y: size.height / 2)
        let wordPoint = CGPoint(x: size.width * 0.62, y: size.height * 0.72)
        childNode(withName: "wordPillNode")?.position = wordPoint
        childNode(withName: "wordLabelNode")?.position = wordPoint
        for (i, cx) in [0.25, 0.6, 0.88].enumerated() {
            childNode(withName: "cloud\(i)")?.position =
                CGPoint(x: size.width * cx, y: size.height * (0.30 + 0.22 * CGFloat(i)))
        }
    }

    private func buildRocket() {
        rocketNode.name = "rocket"
        let body = SKShapeNode(rectOf: CGSize(width: 28, height: 76), cornerRadius: 14)
        body.fillColor = SKColor(red: 0.94, green: 0.95, blue: 0.98, alpha: 1)
        body.strokeColor = SKColor(red: 0.55, green: 0.60, blue: 0.70, alpha: 1)
        body.lineWidth = 3
        rocketNode.addChild(body)
        let nose = SKShapeNode(path: {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -14, y: 34))
            p.addLine(to: CGPoint(x: 0, y: 56))
            p.addLine(to: CGPoint(x: 14, y: 34))
            p.closeSubpath()
            return p
        }())
        nose.fillColor = SKColor(red: 0.92, green: 0.36, blue: 0.30, alpha: 1)
        nose.strokeColor = .clear
        rocketNode.addChild(nose)
        let window = SKShapeNode(circleOfRadius: 7)
        window.fillColor = SKColor(red: 0.55, green: 0.80, blue: 0.95, alpha: 1)
        window.strokeColor = SKColor(red: 0.45, green: 0.50, blue: 0.60, alpha: 1)
        window.lineWidth = 2.5
        window.position = CGPoint(x: 0, y: 14)
        rocketNode.addChild(window)
        for dx in [-14.0, 14.0] {
            let fin = SKShapeNode(path: {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: dx, y: -18))
                p.addLine(to: CGPoint(x: dx * 1.9, y: -34))
                p.addLine(to: CGPoint(x: dx, y: -30))
                p.closeSubpath()
                return p
            }())
            fin.fillColor = SKColor(red: 0.92, green: 0.36, blue: 0.30, alpha: 1)
            fin.strokeColor = .clear
            rocketNode.addChild(fin)
        }
        // 火焰路径以喷口为原点（尖朝下），容器缩放时从喷口伸缩而不是从中心
        flameNode = SKShapeNode(path: {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -8, y: 0))
            p.addLine(to: CGPoint(x: 0, y: -20))
            p.addLine(to: CGPoint(x: 8, y: 0))
            p.closeSubpath()
            return p
        }())
        flameNode.fillColor = SKColor(red: 1, green: 0.72, blue: 0.2, alpha: 1)
        flameNode.strokeColor = .clear
        flameNode.position = CGPoint(x: 0, y: -32)
        flameHolder.addChild(flameNode)
        rocketNode.addChild(flameHolder)
        // 待机小火苗（装饰）
        flameNode.run(.repeatForever(.sequence([
            .scaleY(to: 0.6, duration: 0.18),
            .scaleY(to: 1, duration: 0.18),
        ])))
        addChild(rocketNode)
    }

    /// 高度计重画：状态当帧落定，不依赖动画。火焰长度与高度计同源——
    /// "飞得高 = 推力大"孩子一眼就能读
    private func renderMeter() {
        let t = CGFloat(altitude) / CGFloat(maxAltitude)
        let height = max(10, 180 * t)
        meterFill.path = CGPath(roundedRect: CGRect(x: -7, y: 0, width: 14, height: height),
                                cornerWidth: 7, cornerHeight: 7, transform: nil)
        meterFill.position = CGPoint(x: 40, y: 60)
        flameHolder.yScale = 0.7 + 0.9 * t
    }

    /// 火箭滑到当前高度（纯表现）
    private func glideRocket() {
        rocketNode.run(.move(to: rocketPoint, duration: 0.16), withKey: "glide")
    }

    // MARK: 表现钩子

    override func resetGame() {
        altitude = 0
        ringCount = 0
        renderMeter()
        rocketNode.removeAction(forKey: "glide")
        rocketNode.position = rocketPoint
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew { removeAction(forKey: "wrongFlash") }
        // 字母是主角：字号给足，例句级长词才收缩防溢出云牌
        let fontSize: CGFloat = unit.count > 14 ? 19 : (unit.count > 8 ? 24 : 30)
        let pillW = max(130, CGFloat(unit.count) * (fontSize * 0.64) + 28)
        wordPill.path = CGPath(roundedRect: CGRect(x: -pillW / 2, y: -24, width: pillW, height: 48),
                               cornerWidth: 22, cornerHeight: 22, transform: nil)
        wordLabel.attributedText = styled(unit: unit, typed: typed, fontSize: fontSize)
    }

    override func onCorrect() {
        altitude = min(altitude + 1, maxAltitude)
        renderMeter()
        glideRocket()
        // 喷口火苗猛蹿一下
        flameNode.removeAction(forKey: "burst")
        flameNode.run(.sequence([.scale(to: 1.6, duration: 0.08), .scale(to: 1, duration: 0.12)]),
                      withKey: "burst")
        if streak >= 3 {
            comboShout(streak: streak, at: CGPoint(x: size.width * 0.30, y: rocketPoint.y + 74))
        }
    }

    override func onWrong() {
        altitude = max(altitude - 1, 0)
        renderMeter()
        glideRocket()
        shakeNode(rocketNode)
        // 掉高时冒口青烟
        let smoke = SKShapeNode(circleOfRadius: 7)
        smoke.fillColor = SKColor(white: 0.6, alpha: 0.55)
        smoke.strokeColor = .clear
        smoke.position = rocketNode.position
        smoke.zPosition = -1
        addChild(smoke)
        smoke.run(.sequence([
            .group([.moveBy(x: 6, y: -20, duration: 0.4), .fadeAlpha(to: 0, duration: 0.4)]),
            .removeFromParent(),
        ]))
    }

    override func onUnitCompleted() {
        ringCount += 1
        altitude = min(altitude + 2, maxAltitude)
        renderMeter()
        glideRocket()
        // 穿环要有"穿"的实感：替身火箭从真身位置水平冲刺穿过星环，
        // 擦出一串星尘——计数与画面终于讲同一个故事
        let flyer = SKNode()
        let miniBody = SKShapeNode(rectOf: CGSize(width: 16, height: 40), cornerRadius: 8)
        miniBody.fillColor = SKColor(red: 0.94, green: 0.95, blue: 0.98, alpha: 1)
        miniBody.strokeColor = SKColor(red: 0.55, green: 0.60, blue: 0.70, alpha: 1)
        miniBody.lineWidth = 2
        flyer.addChild(miniBody)
        let miniNose = SKShapeNode(path: {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -8, y: 18))
            p.addLine(to: CGPoint(x: 0, y: 30))
            p.addLine(to: CGPoint(x: 8, y: 18))
            p.closeSubpath()
            return p
        }())
        miniNose.fillColor = SKColor(red: 0.92, green: 0.36, blue: 0.30, alpha: 1)
        miniNose.strokeColor = .clear
        flyer.addChild(miniNose)
        flyer.position = rocketNode.position
        flyer.zPosition = 1
        addChild(flyer)
        let ringPoint = CGPoint(x: size.width * 0.62, y: size.height * 0.55)
        let dash = SKAction.move(to: CGPoint(x: ringPoint.x + 90, y: ringPoint.y), duration: 0.4)
        dash.timingMode = .easeIn
        flyer.run(.sequence([
            .move(to: CGPoint(x: ringPoint.x - 110, y: ringPoint.y), duration: 0.02),
            dash,
            .removeFromParent(),
        ]))
        run(.wait(forDuration: 0.18)) { [weak self] in
            guard let self else { return }
            self.burstStars(at: ringPoint, count: 9)
            self.rewardText("⭐ +1", at: CGPoint(x: ringPoint.x, y: ringPoint.y + 66), fontSize: 20)
            // 环被穿过时晃一下，像真的被撞到
            self.childNode(withName: "bigRing")?.run(
                .sequence([.rotate(toAngle: 0.06, duration: 0.07),
                           .rotate(toAngle: -0.04, duration: 0.08),
                           .rotate(toAngle: 0, duration: 0.06)]))
        }
    }

    override func celebrationText() -> String { "🚀 冲上云霄！" }

    /// 结算层徽标：穿过几道环是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "target", text: "穿过 \(ringCount) 个星环")
    }
}
