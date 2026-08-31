import Foundation
import SpriteKit
import TypingLandCore

/// 「武士刀」：敌人举着当前词从右侧逼近，打对一键斩出一道刀痕，
/// 打完整词敌人被斩成两半；打错敌人向前突进一步（压迫感）。
final class SwordScene: TypingGameScene {

    private var heroNode = SKNode()
    private var enemyNode = SKNode()
    private var enemyBody = SKShapeNode()
    private var enemyLabel = SKLabelNode(text: "")
    private var enemyHomeX: CGFloat { size.width * 0.72 }
    private var enemyY: CGFloat { size.height * 0.42 }
    private var heroX: CGFloat { size.width * 0.14 }
    private var defeatedCount = 0
    private var scoreLabel = SKLabelNode(text: "0")

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = SKColor(red: 0.94, green: 0.90, blue: 0.82, alpha: 1)   // 道场纸色
        buildDojo()
        buildHero()
        buildEnemy()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        childNode(withName: "floor")?.position = CGPoint(x: size.width / 2, y: 34)
        heroNode.position = CGPoint(x: heroX, y: size.height * 0.42)
        enemyNode.position = CGPoint(x: enemyHomeX, y: enemyY)
        scoreLabel.position = CGPoint(x: size.width - 64, y: size.height - 46)
    }

    // MARK: 场景

    private func buildDojo() {
        // 地板
        let floor = SKShapeNode(rectOf: CGSize(width: max(size.width, 800), height: 68), cornerRadius: 8)
        floor.fillColor = SKColor(red: 0.72, green: 0.58, blue: 0.42, alpha: 1)
        floor.strokeColor = .clear
        floor.name = "floor"
        floor.position = CGPoint(x: size.width / 2, y: 34)
        addChild(floor)

        // 远处的山（圆弧）
        let mount = SKShapeNode(circleOfRadius: 130)
        mount.fillColor = SKColor(red: 0.55, green: 0.66, blue: 0.60, alpha: 0.6)
        mount.strokeColor = .clear
        mount.position = CGPoint(x: size.width * 0.5, y: -40)
        mount.name = "mount"
        addChild(mount)

        // 挂轴
        let scroll = SKShapeNode(rectOf: CGSize(width: 60, height: 110), cornerRadius: 6)
        scroll.fillColor = SKColor(red: 0.96, green: 0.95, blue: 0.90, alpha: 1)
        scroll.strokeColor = SKColor(red: 0.35, green: 0.28, blue: 0.18, alpha: 1)
        scroll.lineWidth = 3
        scroll.position = CGPoint(x: size.width * 0.5, y: size.height * 0.74)
        scroll.name = "scroll"
        addChild(scroll)
        let kanji = SKLabelNode(text: "刀")
        kanji.fontName = "HiraginoSans-W6"
        kanji.fontSize = 42
        kanji.fontColor = SKColor(red: 0.25, green: 0.20, blue: 0.12, alpha: 1)
        kanji.verticalAlignmentMode = .center
        kanji.position = scroll.position
        addChild(kanji)

        scoreLabel.fontName = "HelveticaNeue-Bold"
        scoreLabel.fontSize = 22
        scoreLabel.fontColor = SKColor(red: 0.35, green: 0.25, blue: 0.12, alpha: 1)
        scoreLabel.position = CGPoint(x: size.width - 64, y: size.height - 46)
        addChild(scoreLabel)
    }

    private func buildHero() {
        // 身体
        let body = SKShapeNode(rectOf: CGSize(width: 34, height: 58), cornerRadius: 14)
        body.fillColor = SKColor(red: 0.22, green: 0.30, blue: 0.52, alpha: 1)   // 靛蓝道服
        body.strokeColor = .clear
        heroNode.addChild(body)
        // 头
        let head = SKShapeNode(circleOfRadius: 16)
        head.fillColor = SKColor(red: 0.96, green: 0.82, blue: 0.66, alpha: 1)
        head.strokeColor = .clear
        head.position = CGPoint(x: 0, y: 44)
        heroNode.addChild(head)
        // 头带
        let band = SKShapeNode(rectOf: CGSize(width: 34, height: 7), cornerRadius: 3)
        band.fillColor = SKColor(red: 0.80, green: 0.18, blue: 0.16, alpha: 1)
        band.strokeColor = .clear
        band.position = CGPoint(x: 0, y: 50)
        heroNode.addChild(band)
        // 刀（收势在身侧）
        let blade = SKShapeNode(rectOf: CGSize(width: 4, height: 64), cornerRadius: 2)
        blade.fillColor = SKColor(white: 0.92, alpha: 1)
        blade.strokeColor = .clear
        blade.zRotation = .pi / 2.6
        blade.position = CGPoint(x: 16, y: 26)
        blade.name = "blade"
        heroNode.addChild(blade)

        heroNode.position = CGPoint(x: heroX, y: size.height * 0.42)
        heroNode.zPosition = 3
        addChild(heroNode)
    }

    private func buildEnemy() {
        // 鬼怪身体
        enemyBody = SKShapeNode(ellipseOf: CGSize(width: 96, height: 118))
        enemyBody.fillColor = SKColor(red: 0.48, green: 0.30, blue: 0.58, alpha: 1)
        enemyBody.strokeColor = SKColor(red: 0.32, green: 0.18, blue: 0.40, alpha: 1)
        enemyBody.lineWidth = 3
        enemyNode.addChild(enemyBody)
        // 角
        for dx in [-30.0, 30.0] {
            let horn = SKShapeNode(rectOf: CGSize(width: 10, height: 30), cornerRadius: 4)
            horn.fillColor = SKColor(white: 0.94, alpha: 1)
            horn.strokeColor = .clear
            horn.zRotation = dx < 0 ? 0.5 : -0.5
            horn.position = CGPoint(x: dx, y: 62)
            enemyNode.addChild(horn)
        }
        // 眼睛
        for dx in [-15.0, 15.0] {
            let eye = SKShapeNode(circleOfRadius: 5.5)
            eye.fillColor = .black
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: 26)
            enemyNode.addChild(eye)
        }

        enemyLabel.fontName = "HelveticaNeue-Bold"
        enemyLabel.fontColor = .white
        enemyLabel.verticalAlignmentMode = .center
        enemyLabel.position = CGPoint(x: 0, y: -4)
        enemyLabel.zPosition = 2
        enemyNode.addChild(enemyLabel)

        enemyNode.position = CGPoint(x: enemyHomeX, y: enemyY)
        enemyNode.zPosition = 2
        enemyNode.isHidden = true
        addChild(enemyNode)
    }

    // MARK: 表现钩子

    override func resetGame() {
        defeatedCount = 0
        scoreLabel.text = "0"
        enemyNode.isHidden = true
        enemyNode.position = CGPoint(x: enemyHomeX, y: enemyY)
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            enemyNode.isHidden = false
            enemyNode.position = CGPoint(x: size.width + 80, y: enemyY)
            let enter = SKAction.moveTo(x: enemyHomeX, duration: 0.3)
            enter.timingMode = .easeOut
            enemyNode.run(enter)
        }
        enemyLabel.attributedText = styled(unit: unit, typed: typed,
                                           fontSize: unit.count > 10 ? 20 : 26)
        // 敌人随进度被逼退
        let retreat = enemyHomeX + CGFloat(typed) * 4
        enemyNode.removeAction(forKey: "move")
        enemyNode.run(.moveTo(x: retreat, duration: 0.15), withKey: "move")
    }

    override func onCorrect() {
        // 斩击闪光：一道白色斜线扫过敌人
        let slash = SKShapeNode(rectOf: CGSize(width: 130, height: 5), cornerRadius: 2.5)
        slash.fillColor = SKColor(white: 1.0, alpha: 0.95)
        slash.strokeColor = .clear
        slash.zRotation = -0.6
        slash.position = enemyNode.position
        slash.zPosition = 6
        addChild(slash)
        slash.run(.sequence([
            .group([.fadeAlpha(to: 0, duration: 0.18),
                    .scale(to: 1.4, duration: 0.18)]),
            .removeFromParent(),
        ]))
        // 英雄挥刀
        if let blade = heroNode.childNode(withName: "blade") {
            blade.removeAction(forKey: "swing")
            let swing = SKAction.sequence([
                .rotate(byAngle: -1.2, duration: 0.07),
                .rotate(byAngle: 1.2, duration: 0.15),
            ])
            blade.run(swing, withKey: "swing")
        }
    }

    override func onWrong() {
        // 敌人突进一步再退回，英雄晃动
        let lunge = SKAction.sequence([
            .moveBy(x: -34, y: 0, duration: 0.09),
            .moveBy(x: 34, y: 0, duration: 0.16),
        ])
        enemyNode.run(lunge)
        shakeNode(heroNode, amplitude: 9)
    }

    override func onUnitCompleted() {
        defeatedCount += 1
        scoreLabel.text = "\(defeatedCount)"
        splitEnemy()
        // 英雄冲刺
        let dash = SKAction.sequence([
            .moveBy(x: 60, y: 0, duration: 0.12),
            .moveBy(x: -60, y: 0, duration: 0.25),
        ])
        heroNode.run(dash)
    }

    /// 敌人被斩成两半：上下半身分离翻转淡出
    private func splitEnemy() {
        let point = enemyNode.position
        enemyNode.isHidden = true
        burstStars(at: point, count: 8)

        for (dy, dir) in [(44.0, 1.0), (-30.0, -1.0)] {
            let half = SKShapeNode(rectOf: CGSize(width: 92, height: 52), cornerRadius: 16)
            half.fillColor = SKColor(red: 0.48, green: 0.30, blue: 0.58, alpha: 1)
            half.strokeColor = .clear
            half.position = CGPoint(x: point.x, y: point.y + dy)
            half.zPosition = 4
            addChild(half)
            let tumble = SKAction.group([
                .moveBy(x: dir * 70, y: dir * 50, duration: 0.5),
                .rotate(byAngle: dir * 1.4, duration: 0.5),
                .fadeAlpha(to: 0, duration: 0.5),
            ])
            half.run(.sequence([tumble, .removeFromParent()]))
        }
    }
}
