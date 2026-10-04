import Foundation
import SpriteKit
import TypeStarCore

/// 「武士刀」：道场决斗。敌人举着当前词从右侧逼近，打对一键英雄挥刀斩击、
/// 敌人挨闪白光被逼退；打完整词敌人被斩成两半；打错敌人突进一步（压迫感）。
/// 布景：纸色道场 + 圆窗富士山 + 灯笼挂轴 + 飘落樱花。
/// 角色锚点都在脚底中心：贴地简单，呼吸/浮动动画以脚为轴不穿地。
final class SwordScene: TypingGameScene {

    // 角色
    private var heroNode = SKNode()        // 锚点：脚底中心（移动/受击摇晃）
    private var heroFigure = SKNode()      // 呼吸动画载体
    private var swordNode = SKNode()       // 刀（锚点：握把，静止姿态整体旋转）
    private var faceGroup = SKNode()       // 眉眼（眨眼载体）

    private var enemyNode = SKNode()       // 锚点：脚底中心（移动/突进）
    private var enemyInner = SKNode()      // 待机浮动载体
    private var enemyBody = SKShapeNode()
    private var enemyCardContainer = SKNode()  // 词卡锚点（钳出胶囊带按它定位）
    private var enemyCard = SKShapeNode()
    private var enemyLabel = SKLabelNode(text: "")

    // 布景
    private var windowGroup = SKNode()
    private var lanternGroup = SKNode()
    private var scrollGroup = SKNode()
    private var pillarL = SKShapeNode()
    private var pillarR = SKShapeNode()

    private var defeatedCount = 0

    // 刀姿态角（绝对角度基准）：挥刀用 toAngle 落回静止值，连打中断不漂移
    private static let swordRestAngle: CGFloat = -2.25
    private static let swordLiftAngle: CGFloat = -0.30

    // MARK: 布局

    /// 地板顶面（地板节点占 y 0~68）
    private var floorTop: CGFloat { 68 }
    private var heroX: CGFloat { size.width * 0.14 }
    private var enemyHomeX: CGFloat { size.width * 0.72 }

    /// 敌人配色：每个词随机换肤，描边自动加深
    private static let enemyPalette: [SKColor] = [
        SKColor(red: 0.48, green: 0.30, blue: 0.58, alpha: 1),
        SKColor(red: 0.76, green: 0.28, blue: 0.25, alpha: 1),
        SKColor(red: 0.24, green: 0.52, blue: 0.46, alpha: 1),
        SKColor(red: 0.30, green: 0.40, blue: 0.64, alpha: 1),
    ]

    private static func darken(_ color: SKColor, _ factor: CGFloat) -> SKColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return SKColor(red: r * factor, green: g * factor, blue: b * factor, alpha: a)
    }

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .sword)
        backgroundColor = SKColor(red: 0.94, green: 0.90, blue: 0.82, alpha: 1)   // 道场纸色
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "dojoSky", opacity: 0.7)
        if let backdrop { addChild(backdrop) }
        buildDojo()
        buildHero()
        buildEnemy()
        layoutScene()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -10 垫底）
    private var backdrop: SKSpriteNode?

    /// 布景装饰登记（buildDojo 产物：墙/梁/柱/窗/灯/轴/地板/樱花）。这些形状
    /// 全部按构建时的画幅画死，resizeFill 改变场景尺寸后必须整组重建——
    /// 英雄/敌人/词卡/HUD 是锚点定位，不在其列
    private var decor: [SKNode] = []

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        rebuildDojo()
        layoutScene()
    }

    /// 布景重建：清空登记的装饰后按当前尺寸重画（didChangeSize 每次触发）
    private func rebuildDojo() {
        for node in decor { node.removeFromParent() }
        decor.removeAll()
        buildDojo()
    }

    /// buildDojo 专用挂载：进场景的同时登记进 decor，重建时随组移除
    private func addDecor(_ node: SKNode) {
        decor.append(node)
        addChild(node)
    }

    /// 依赖场景宽度的锚点统一在这里摆（场景尺寸固定 780×360，这里只兜底布局变化）
    private func layoutScene() {
        // 圆窗按画幅收放：设计稿 360 高时窗径 92、窗心 y=200；矮视口（实际
        // 运行 272 高）等比缩小并下压——窗顶不出画、窗底不落地
        let windowScale = min(1, size.height * 0.3 / 92)
        windowGroup.setScale(windowScale)
        windowGroup.position = CGPoint(x: size.width * 0.70,
                                       y: min(200, size.height - 92 * windowScale - 12))
        lanternGroup.position = CGPoint(x: size.width * 0.19, y: size.height - 9)
        scrollGroup.position = CGPoint(x: size.width * 0.44, y: size.height * 0.74)
        pillarL.position = CGPoint(x: 9, y: size.height / 2)
        pillarR.position = CGPoint(x: size.width - 9, y: size.height / 2)
        heroNode.position = CGPoint(x: heroX, y: floorTop)
        enemyNode.position = CGPoint(x: enemyHomeX, y: floorTop)
    }

    /// 得分胶囊让位：顶部中轴偏左是挂轴（0.44w），胶囊按全局默认锚（0.5w）
    /// 摆放时左半边压在轴纸上——右移到挂轴与圆窗之间的空档
    override var scoreHudCenter: CGPoint {
        CGPoint(x: size.width * 0.5 + 40, y: size.height - 34)
    }

    // MARK: 布景

    private func buildDojo() {
        // 组节点每次重建换新实例：复用旧实例会把上一轮的子节点再叠一层
        windowGroup = SKNode()
        lanternGroup = SKNode()
        scrollGroup = SKNode()

        // 纸色墙面：显式矩形，不依赖 scene.backgroundColor（SKRenderer 不画它）
        let wall = SKShapeNode(rectOf: CGSize(width: size.width, height: size.height))
        wall.fillColor = SKColor(red: 0.94, green: 0.90, blue: 0.82, alpha: 1)
        wall.strokeColor = .clear
        wall.position = CGPoint(x: size.width / 2, y: size.height / 2)
        wall.zPosition = -10
        addDecor(wall)

        // 圆窗：黄昏富士山（敌人决斗位的背景；山和太阳都画在圆内接范围，免裁剪）
        let ring = SKShapeNode(circleOfRadius: 92)
        ring.fillColor = SKColor(red: 0.85, green: 0.79, blue: 0.67, alpha: 1)
        ring.strokeColor = SKColor(red: 0.42, green: 0.33, blue: 0.22, alpha: 1)
        ring.lineWidth = 4
        windowGroup.addChild(ring)
        let sky = SKShapeNode(circleOfRadius: 82)
        sky.fillColor = SKColor(red: 0.93, green: 0.67, blue: 0.50, alpha: 1)
        sky.strokeColor = .clear
        windowGroup.addChild(sky)
        let sun = SKShapeNode(circleOfRadius: 16)
        sun.fillColor = SKColor(red: 1.0, green: 0.90, blue: 0.72, alpha: 1)
        sun.strokeColor = .clear
        sun.position = CGPoint(x: 26, y: 40)
        windowGroup.addChild(sun)
        windowGroup.addChild(triangle(CGPoint(x: -58, y: -56), CGPoint(x: 58, y: -56), CGPoint(x: 0, y: 8),
                                      SKColor(red: 0.42, green: 0.44, blue: 0.58, alpha: 1)))
        windowGroup.addChild(triangle(CGPoint(x: -16, y: -9), CGPoint(x: 16, y: -9), CGPoint(x: 0, y: 8),
                                      SKColor(red: 0.97, green: 0.96, blue: 0.94, alpha: 1)))
        windowGroup.zPosition = 0.5
        addDecor(windowGroup)

        // 梁柱：顶梁 + 两侧柱。宽度/高度取当前画幅（重建时随 resize 流动）
        let beam = SKShapeNode(rectOf: CGSize(width: size.width + 4, height: 16))
        beam.fillColor = SKColor(red: 0.45, green: 0.34, blue: 0.24, alpha: 1)
        beam.strokeColor = .clear
        beam.position = CGPoint(x: size.width / 2, y: size.height - 7)
        beam.zPosition = 1
        addDecor(beam)
        pillarL = SKShapeNode(rectOf: CGSize(width: 18, height: size.height))
        pillarL.fillColor = SKColor(red: 0.52, green: 0.40, blue: 0.29, alpha: 1)
        pillarL.strokeColor = .clear
        pillarL.zPosition = 1
        addDecor(pillarL)
        pillarR = SKShapeNode(rectOf: CGSize(width: 18, height: size.height))
        pillarR.fillColor = SKColor(red: 0.52, green: 0.40, blue: 0.29, alpha: 1)
        pillarR.strokeColor = .clear
        pillarR.zPosition = 1
        addDecor(pillarR)

        // 纸灯笼（挂在顶梁上，轻轻摇）
        let cord = SKShapeNode(rectOf: CGSize(width: 2.5, height: 26))
        cord.fillColor = SKColor(red: 0.35, green: 0.27, blue: 0.18, alpha: 1)
        cord.strokeColor = .clear
        cord.position = CGPoint(x: 0, y: -13)
        lanternGroup.addChild(cord)
        for (y, w) in [(-28.0, 22.0), (-76.0, 22.0)] {
            let cap = SKShapeNode(rectOf: CGSize(width: w, height: 5), cornerRadius: 2)
            cap.fillColor = SKColor(red: 0.45, green: 0.20, blue: 0.15, alpha: 1)
            cap.strokeColor = .clear
            cap.position = CGPoint(x: 0, y: y)
            lanternGroup.addChild(cap)
        }
        let lampBody = SKShapeNode(ellipseOf: CGSize(width: 34, height: 44))
        lampBody.fillColor = SKColor(red: 0.86, green: 0.36, blue: 0.26, alpha: 1)
        lampBody.strokeColor = SKColor(red: 0.55, green: 0.20, blue: 0.14, alpha: 1)
        lampBody.lineWidth = 1.5
        lampBody.position = CGPoint(x: 0, y: -52)
        lanternGroup.addChild(lampBody)
        for y in [-42.0, -52.0, -62.0] {
            let rib = SKShapeNode(rectOf: CGSize(width: 28, height: 1.5))
            rib.fillColor = SKColor(white: 0, alpha: 0.18)
            rib.strokeColor = .clear
            rib.position = CGPoint(x: 0, y: y)
            lanternGroup.addChild(rib)
        }
        let tassel = SKShapeNode(rectOf: CGSize(width: 4, height: 10), cornerRadius: 2)
        tassel.fillColor = SKColor(red: 0.82, green: 0.66, blue: 0.30, alpha: 1)
        tassel.strokeColor = .clear
        tassel.position = CGPoint(x: 0, y: -83)
        lanternGroup.addChild(tassel)
        lanternGroup.zPosition = 1.2
        addDecor(lanternGroup)
        let sway = SKAction.sequence([
            SKAction.rotate(toAngle: 0.05, duration: 1.8),
            SKAction.rotate(toAngle: -0.05, duration: 1.8),
        ])
        sway.timingMode = .easeInEaseOut
        lanternGroup.run(.repeatForever(sway))

        // 挂轴：纸 + 上下轴杆
        let paper = SKShapeNode(rectOf: CGSize(width: 58, height: 106), cornerRadius: 3)
        paper.fillColor = SKColor(red: 0.965, green: 0.955, blue: 0.905, alpha: 1)
        paper.strokeColor = SKColor(red: 0.38, green: 0.30, blue: 0.20, alpha: 1)
        paper.lineWidth = 2.5
        scrollGroup.addChild(paper)
        for y in [57.0, -57.0] {
            let rod = SKShapeNode(rectOf: CGSize(width: 78, height: 9), cornerRadius: 4)
            rod.fillColor = SKColor(red: 0.40, green: 0.30, blue: 0.20, alpha: 1)
            rod.strokeColor = .clear
            rod.position = CGPoint(x: 0, y: y)
            scrollGroup.addChild(rod)
            for dx in [-41.0, 41.0] {
                let knob = SKShapeNode(circleOfRadius: 4)
                knob.fillColor = SKColor(red: 0.30, green: 0.22, blue: 0.14, alpha: 1)
                knob.strokeColor = .clear
                knob.position = CGPoint(x: dx, y: y)
                scrollGroup.addChild(knob)
            }
        }
        let tasselScroll = SKShapeNode(rectOf: CGSize(width: 5, height: 14), cornerRadius: 2)
        tasselScroll.fillColor = SKColor(red: 0.82, green: 0.66, blue: 0.30, alpha: 0.9)
        tasselScroll.strokeColor = .clear
        tasselScroll.position = CGPoint(x: 0, y: -68)
        scrollGroup.addChild(tasselScroll)
        let kanji = SKLabelNode(text: "刀")
        kanji.fontName = GameArt.cjkFont(40).fontName
        kanji.fontSize = 40
        kanji.fontColor = SKColor(red: 0.25, green: 0.20, blue: 0.12, alpha: 1)
        kanji.verticalAlignmentMode = .center
        kanji.zPosition = 1
        scrollGroup.addChild(kanji)
        scrollGroup.zPosition = 1.2
        addDecor(scrollGroup)

        // 木地板：面板 + 顶缘高光 + 板缝 + 前沿阴影
        let wood = SKColor(red: 0.72, green: 0.58, blue: 0.42, alpha: 1)
        let floorW = max(size.width, 800)
        let base = SKShapeNode(rectOf: CGSize(width: floorW, height: 68), cornerRadius: 8)
        base.fillColor = wood
        base.strokeColor = .clear
        base.position = CGPoint(x: size.width / 2, y: 34)
        base.zPosition = 1.5
        addDecor(base)
        let topEdge = SKShapeNode(rectOf: CGSize(width: floorW - 8, height: 5), cornerRadius: 2.5)
        topEdge.fillColor = SKColor(red: 0.81, green: 0.68, blue: 0.52, alpha: 1)
        topEdge.strokeColor = .clear
        topEdge.position = CGPoint(x: size.width / 2, y: 64.5)
        topEdge.zPosition = 1.6
        addDecor(topEdge)
        var x: CGFloat = 44
        while x < size.width - 16 {
            let seam = SKShapeNode(rectOf: CGSize(width: 2, height: 56))
            seam.fillColor = SKColor(white: 0, alpha: 0.10)
            seam.strokeColor = .clear
            seam.position = CGPoint(x: x, y: 32)
            seam.zPosition = 1.6
            addDecor(seam)
            x += 88
        }
        let frontShade = SKShapeNode(rectOf: CGSize(width: floorW - 8, height: 14))
        frontShade.fillColor = SKColor(white: 0, alpha: 0.10)
        frontShade.strokeColor = .clear
        frontShade.position = CGPoint(x: size.width / 2, y: 7)
        frontShade.zPosition = 1.6
        addDecor(frontShade)

        // 樱花：缓缓飘落的氛围粒子（命名以便封面姿势提前摆入画）
        for _ in 0..<7 {
            let petal = SKShapeNode(ellipseOf: CGSize(width: 9, height: 6))
            petal.name = "petal"
            petal.fillColor = SKColor(red: 0.93, green: 0.68, blue: 0.76, alpha: 1)
            petal.strokeColor = .clear
            petal.alpha = 0.55
            petal.zPosition = 7
            petal.zRotation = CGFloat.random(in: 0...(.pi))
            let startX = CGFloat.random(in: 20...max(20, size.width - 20))
            let start = CGPoint(x: startX, y: size.height + 40)
            petal.position = start
            addDecor(petal)
            let cycle = SKAction.sequence([
                .wait(forDuration: TimeInterval.random(in: 0...6)),
                .moveBy(x: CGFloat.random(in: -50...30),
                        y: -(size.height + 220), duration: TimeInterval.random(in: 7...12)),
                .move(to: start, duration: 0),
            ])
            petal.run(.repeatForever(cycle))
            petal.run(.repeatForever(.rotate(byAngle: .pi * 2, duration: TimeInterval.random(in: 2.5...4))))
        }
    }

    /// 直角三角形辅助
    private func triangle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ color: SKColor) -> SKShapeNode {
        let path = CGMutablePath()
        path.move(to: a)
        path.addLine(to: b)
        path.addLine(to: c)
        path.closeSubpath()
        let node = SKShapeNode(path: path)
        node.fillColor = color
        node.strokeColor = .clear
        return node
    }

    // MARK: 英雄

    private func buildHero() {
        // 脚下投影
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 46, height: 11))
        shadow.fillColor = SKColor(white: 0, alpha: 0.12)
        shadow.strokeColor = .clear
        shadow.position = CGPoint(x: 0, y: 1)
        shadow.zPosition = -1
        heroNode.addChild(shadow)

        // 腿（马步）
        for dx in [-8.0, 8.0] {
            let leg = SKShapeNode(rectOf: CGSize(width: 11, height: 18), cornerRadius: 4)
            leg.fillColor = SKColor(red: 0.17, green: 0.23, blue: 0.40, alpha: 1)
            leg.strokeColor = .clear
            leg.position = CGPoint(x: dx, y: 9)
            heroFigure.addChild(leg)
        }
        // 道服
        let body = SKShapeNode(rectOf: CGSize(width: 38, height: 50), cornerRadius: 13)
        body.fillColor = SKColor(red: 0.24, green: 0.33, blue: 0.56, alpha: 1)
        body.strokeColor = .clear
        body.position = CGPoint(x: 0, y: 42)
        heroFigure.addChild(body)
        // 衣领 V 字
        for (dx, rot) in [(-5.0, 0.45), (5.0, -0.45)] {
            let lapel = SKShapeNode(rectOf: CGSize(width: 8, height: 22), cornerRadius: 4)
            lapel.fillColor = SKColor(red: 0.93, green: 0.90, blue: 0.83, alpha: 1)
            lapel.strokeColor = .clear
            lapel.zRotation = rot
            lapel.position = CGPoint(x: dx, y: 55)
            heroFigure.addChild(lapel)
        }
        // 腰带
        let obi = SKShapeNode(rectOf: CGSize(width: 40, height: 9), cornerRadius: 4)
        obi.fillColor = SKColor(red: 0.62, green: 0.22, blue: 0.20, alpha: 1)
        obi.strokeColor = .clear
        obi.position = CGPoint(x: 0, y: 26)
        heroFigure.addChild(obi)

        // 刀（部件画成竖直向上，静止姿态靠整体旋转指向前下方）
        swordNode.position = CGPoint(x: 17, y: 45)
        swordNode.zRotation = Self.swordRestAngle
        let handle = SKShapeNode(rectOf: CGSize(width: 6, height: 18), cornerRadius: 2)
        handle.fillColor = SKColor(red: 0.30, green: 0.20, blue: 0.13, alpha: 1)
        handle.strokeColor = .clear
        handle.position = CGPoint(x: 0, y: -6)
        swordNode.addChild(handle)
        let guardShape = SKShapeNode(rectOf: CGSize(width: 14, height: 3.5), cornerRadius: 1)
        guardShape.fillColor = SKColor(red: 0.80, green: 0.64, blue: 0.32, alpha: 1)
        guardShape.strokeColor = .clear
        guardShape.position = CGPoint(x: 0, y: 3.5)
        swordNode.addChild(guardShape)
        let blade = SKShapeNode(rectOf: CGSize(width: 5, height: 56), cornerRadius: 2.5)
        blade.fillColor = SKColor(red: 0.93, green: 0.95, blue: 0.97, alpha: 1)
        blade.strokeColor = .clear
        blade.position = CGPoint(x: 0, y: 33)
        swordNode.addChild(blade)
        let edge = SKShapeNode(rectOf: CGSize(width: 1.6, height: 52), cornerRadius: 0.8)
        edge.fillColor = SKColor(white: 1, alpha: 0.9)
        edge.strokeColor = .clear
        edge.position = CGPoint(x: 1.1, y: 33)
        swordNode.addChild(edge)
        heroFigure.addChild(swordNode)

        // 持刀前臂 + 手
        let arm = SKShapeNode(rectOf: CGSize(width: 8, height: 13), cornerRadius: 3)
        arm.fillColor = SKColor(red: 0.19, green: 0.26, blue: 0.46, alpha: 1)
        arm.strokeColor = .clear
        arm.zRotation = -0.91
        arm.position = CGPoint(x: 13.5, y: 49.5)
        heroFigure.addChild(arm)
        let hand = SKShapeNode(circleOfRadius: 4)
        hand.fillColor = SKColor(red: 0.96, green: 0.83, blue: 0.67, alpha: 1)
        hand.strokeColor = .clear
        hand.position = CGPoint(x: 17, y: 45)
        heroFigure.addChild(hand)

        // 头 + 发髻
        let head = SKShapeNode(circleOfRadius: 15)
        head.fillColor = SKColor(red: 0.96, green: 0.83, blue: 0.67, alpha: 1)
        head.strokeColor = .clear
        head.position = CGPoint(x: 0, y: 84)
        heroFigure.addChild(head)
        let topknot = SKShapeNode(circleOfRadius: 4.5)
        topknot.fillColor = SKColor(red: 0.20, green: 0.15, blue: 0.12, alpha: 1)
        topknot.strokeColor = .clear
        topknot.position = CGPoint(x: -3, y: 100)
        heroFigure.addChild(topknot)

        // 头带（画在额头上方，别盖住眼睛）+ 脑后飘带
        let band = SKShapeNode(rectOf: CGSize(width: 33, height: 6.5), cornerRadius: 3)
        band.fillColor = SKColor(red: 0.80, green: 0.20, blue: 0.18, alpha: 1)
        band.strokeColor = .clear
        band.position = CGPoint(x: 0, y: 94)
        heroFigure.addChild(band)
        for (dx, rot, dur) in [(-16.0, 0.5, 0.55), (-19.0, 0.95, 0.7)] {
            let tail = SKShapeNode(rectOf: CGSize(width: 3.5, height: 15), cornerRadius: 1.5)
            tail.fillColor = SKColor(red: 0.80, green: 0.20, blue: 0.18, alpha: 1)
            tail.strokeColor = .clear
            tail.zRotation = rot
            tail.position = CGPoint(x: dx, y: 85)
            heroFigure.addChild(tail)
            tail.run(.repeatForever(.sequence([
                .rotate(byAngle: 0.18, duration: dur),
                .rotate(byAngle: -0.18, duration: dur),
            ])))
        }

        // 眉眼（成组，做眨眼）
        for dx in [-5.5, 5.5] {
            let eye = SKShapeNode(circleOfRadius: 2.4)
            eye.fillColor = SKColor(red: 0.15, green: 0.12, blue: 0.10, alpha: 1)
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: 86)
            faceGroup.addChild(eye)
            let brow = SKShapeNode(rectOf: CGSize(width: 7, height: 2), cornerRadius: 1)
            brow.fillColor = SKColor(red: 0.25, green: 0.18, blue: 0.12, alpha: 1)
            brow.strokeColor = .clear
            brow.zRotation = dx < 0 ? -0.18 : 0.18
            brow.position = CGPoint(x: dx, y: 89.5)
            faceGroup.addChild(brow)
        }
        heroFigure.addChild(faceGroup)
        faceGroup.run(.repeatForever(.sequence([
            .wait(forDuration: 2.4),
            .scaleY(to: 0.12, duration: 0.06),
            .scaleY(to: 1, duration: 0.08),
            .wait(forDuration: 1.4),
        ])))

        heroNode.addChild(heroFigure)
        // 呼吸：以脚为轴轻微起伏
        let breath = SKAction.sequence([
            SKAction.scaleY(to: 1.03, duration: 0.85),
            SKAction.scaleY(to: 1.0, duration: 0.85),
        ])
        breath.timingMode = .easeInEaseOut
        heroFigure.run(.repeatForever(breath))

        heroNode.zPosition = 3
        addChild(heroNode)
    }

    // MARK: 敌人

    private func buildEnemy() {
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 88, height: 14))
        shadow.fillColor = SKColor(white: 0, alpha: 0.12)
        shadow.strokeColor = .clear
        shadow.position = CGPoint(x: 0, y: 1)
        shadow.zPosition = -1
        enemyNode.addChild(shadow)

        enemyBody = SKShapeNode(ellipseOf: CGSize(width: 104, height: 124))
        enemyBody.fillColor = Self.enemyPalette[0]
        enemyBody.strokeColor = Self.darken(Self.enemyPalette[0], 0.62)
        enemyBody.lineWidth = 3
        enemyBody.position = CGPoint(x: 0, y: 62)
        enemyInner.addChild(enemyBody)
        // 肚皮浅斑
        let belly = SKShapeNode(ellipseOf: CGSize(width: 62, height: 72))
        belly.fillColor = SKColor(white: 1, alpha: 0.16)
        belly.strokeColor = .clear
        belly.position = CGPoint(x: 0, y: 46)
        enemyInner.addChild(belly)
        // 角
        for (dx, rot) in [(-34.0, 0.5), (34.0, -0.5)] {
            let horn = SKShapeNode(rectOf: CGSize(width: 11, height: 30), cornerRadius: 4)
            horn.fillColor = SKColor(red: 0.96, green: 0.93, blue: 0.86, alpha: 1)
            horn.strokeColor = .clear
            horn.zRotation = rot
            horn.position = CGPoint(x: dx, y: 116)
            enemyInner.addChild(horn)
        }
        // 怒眉 + 眼（微眯）
        for (dx, rot) in [(-13.0, -0.32), (13.0, 0.32)] {
            let brow = SKShapeNode(rectOf: CGSize(width: 18, height: 4.5), cornerRadius: 2)
            brow.fillColor = SKColor(red: 0.20, green: 0.12, blue: 0.16, alpha: 1)
            brow.strokeColor = .clear
            brow.zRotation = rot
            brow.position = CGPoint(x: dx, y: 101)
            enemyInner.addChild(brow)
        }
        for dx in [-13.0, 13.0] {
            let eye = SKShapeNode(ellipseOf: CGSize(width: 11, height: 9))
            eye.fillColor = SKColor(white: 0.05, alpha: 1)
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: 87)
            enemyInner.addChild(eye)
            let glint = SKShapeNode(circleOfRadius: 1.5)
            glint.fillColor = SKColor(white: 1, alpha: 0.9)
            glint.strokeColor = .clear
            glint.position = CGPoint(x: dx + 2.5, y: 89)
            enemyInner.addChild(glint)
        }
        // 獠牙嘴
        let mouth = SKShapeNode(rectOf: CGSize(width: 36, height: 17), cornerRadius: 8)
        mouth.fillColor = SKColor(red: 0.28, green: 0.10, blue: 0.12, alpha: 1)
        mouth.strokeColor = .clear
        mouth.position = CGPoint(x: 0, y: 64)
        enemyInner.addChild(mouth)
        for dx in [-9.0, 9.0] {
            let fang = triangle(CGPoint(x: -4.5, y: 0), CGPoint(x: 4.5, y: 0), CGPoint(x: 0, y: -7), .white)
            fang.position = CGPoint(x: dx, y: 71.5)
            enemyInner.addChild(fang)
        }

        // 词卡（奶油底）举在怪物头顶——全局统一的「当前词」载体。
        // 卡随字加高，锚点同步上移，卡底不压角尖
        let (container, card, label) = GameArt.makeWordCard()
        enemyCard = card
        enemyLabel = label
        enemyCardContainer = container
        container.position = CGPoint(x: 0, y: 158)
        container.zPosition = 2.2
        enemyInner.addChild(container)

        enemyNode.addChild(enemyInner)
        // 待机浮动：轻微压缩弹跳
        let bob = SKAction.sequence([
            SKAction.scaleY(to: 0.97, duration: 0.7),
            SKAction.scaleY(to: 1.0, duration: 0.7),
        ])
        bob.timingMode = .easeInEaseOut
        enemyInner.run(.repeatForever(bob))

        enemyNode.zPosition = 2
        enemyNode.isHidden = true
        addChild(enemyNode)
    }

    // MARK: 表现钩子


    #if DEBUG
    var enemyHiddenForTest: Bool { enemyNode.isHidden }
    #endif

    /// 封面姿势：双方向中线收拢放大成对峙——「出刀前的一瞬」。
    /// 词牌、灯笼、樱花全部让位（简洁）：一条对峙线就是全部叙事
    /// （GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        enemyNode.isHidden = false
        enemyNode.setScale(1.15)
        enemyNode.position = CGPoint(x: size.width * 0.68, y: floorTop)
        heroNode.setScale(1.15)
        heroNode.position = CGPoint(x: size.width * 0.26, y: floorTop)
        enemyCardContainer.isHidden = true
        lanternGroup.isHidden = true
        for petal in children where petal.name == "petal" { petal.isHidden = true }
    }


    override func resetGame() {
        defeatedCount = 0
        enemyNode.isHidden = true
        enemyNode.setScale(1)
        enemyNode.removeAction(forKey: "move")
        enemyNode.removeAction(forKey: "enter")
        enemyNode.removeAction(forKey: "lunge")
        enemyNode.position = CGPoint(x: enemyHomeX, y: floorTop)
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            let skin = Self.enemyPalette.randomElement()!
            enemyBody.fillColor = skin
            enemyBody.strokeColor = Self.darken(skin, 0.62)
            enemyNode.isHidden = false
            enemyNode.position = CGPoint(x: size.width + 80, y: floorTop)
            enemyNode.removeAction(forKey: "enter")
            // 入场：滑入略过冲再回正，带杀气
            let slide = SKAction.moveTo(x: enemyHomeX + 26, duration: 0.26)
            slide.timingMode = .easeOut
            let settle = SKAction.moveTo(x: enemyHomeX, duration: 0.14)
            settle.timingMode = .easeIn
            enemyNode.run(.sequence([slide, settle]), withKey: "enter")
        }
        // 字母是主角：字号给足，例句级长词才收缩防溢出卡片
        let size: CGFloat = unit.count > 12 ? 22 : (unit.count > 8 ? 27 : 32)
        GameArt.layoutWordCard(enemyCard, label: enemyLabel,
                               unit: unit, typed: typed, fontSize: size,
                               height: 44, minWidth: 86)
        clampEnemyCard(targetX: enemyHomeX + CGFloat(typed) * 4)
        // 敌人随进度被逼退
        let retreat = enemyHomeX + CGFloat(typed) * 4
        enemyNode.removeAction(forKey: "move")
        enemyNode.run(.moveTo(x: retreat, duration: 0.15), withKey: "move")
    }

    /// 词卡横向钳出右上胶囊带（与打地鼠 clampWordCard 同法）：卡随字号加宽后，
    /// 右路的敌人举长词时卡会探进「击破 N」胶囊的横向区间（卡与胶囊同为奶油色，
    /// 叠上就读成「卡片吞了胶囊」）。按敌人本词落点（而非滑入中的当前位置）钳制，
    /// 卡微微偏离怪物头顶，比撞 HUD 好
    private func clampEnemyCard(targetX: CGFloat) {
        let half = enemyCard.frame.width / 2
        let margin: CGFloat = 47 /* 胶囊半宽 */ + 76 /* 胶囊中心距边 */ + 12 /* 间隙 */
        let safe = margin + half
        if targetX > size.width - safe {
            enemyCardContainer.position.x = (size.width - safe) - targetX
        } else {
            enemyCardContainer.position.x = 0
        }
    }

    override func onCorrect() {
        swingSword()
        slashArc(at: enemyNode.position)
        enemyHitFlash()
        dashStreak()
        squashPulse(enemyNode, amount: 0.08)
        if streak >= 3 {
            comboShout(streak: streak, at: CGPoint(x: enemyNode.position.x, y: floorTop + 130))
        }
    }

    override func onWrong() {
        // 敌人突进一步再退回，英雄晃动，脚下扬尘
        enemyNode.removeAction(forKey: "lunge")
        let lunge = SKAction.sequence([
            .moveBy(x: -36, y: 0, duration: 0.09),
            .moveBy(x: 36, y: 0, duration: 0.16),
        ])
        enemyNode.run(lunge, withKey: "lunge")
        shakeNode(heroNode, amplitude: 9)
        dustPuff(at: enemyNode.position)
        fullFlash(SKColor(red: 0.85, green: 0.25, blue: 0.20, alpha: 1), 0.10, 0.18)
    }

    override func celebrationText() -> String { "⚔️ 剑术精进！" }

    /// 结算层徽标：击破数是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "scissors", text: "击破 \(defeatedCount) 名对手")
    }

    override func onUnitCompleted() {
        defeatedCount += 1
        rewardText("+1", at: CGPoint(x: enemyNode.position.x, y: floorTop + 168), fontSize: 22)
        // 终结斩：最后一击补一次挥刀 + 大刀光，然后斩半身
        swingSword()
        slashArc(at: enemyNode.position, scale: 1.3)
        killEnemy()
        heroDash()
    }

    // MARK: 特效

    /// 挥刀：整体绕握把上撩再收。必须用绝对角度起落：连打时上一轮 swing 会
    /// 被 removeAction 掐断在半路，byAngle 的相对旋转让静止角逐次漂移
    /// （squashPulse 注释里的同款连打复利问题），toAngle 保证无论何时打断
    /// 都落回静止姿态
    private func swingSword() {
        swordNode.removeAction(forKey: "swing")
        let swing = SKAction.sequence([
            .rotate(toAngle: Self.swordLiftAngle, duration: 0.06),
            .rotate(toAngle: Self.swordRestAngle, duration: 0.22),
        ])
        swordNode.run(swing, withKey: "swing")
    }

    /// 刀光：月牙弧贴着敌人扫过
    private func slashArc(at center: CGPoint, scale: CGFloat = 1) {
        let path = CGMutablePath()
        let a0 = CGFloat.pi - 0.85
        let a1 = CGFloat.pi + 0.85
        path.addArc(center: .zero, radius: 72, startAngle: a0, endAngle: a1, clockwise: false)
        path.addArc(center: .zero, radius: 54, startAngle: a1, endAngle: a0, clockwise: true)
        path.closeSubpath()
        let arc = SKShapeNode(path: path)
        arc.fillColor = SKColor(white: 1, alpha: 0.95)
        arc.strokeColor = .clear
        arc.zRotation = -0.5
        arc.position = CGPoint(x: center.x - 6, y: center.y + 66)
        arc.zPosition = 6
        arc.setScale(scale)
        addChild(arc)
        arc.run(.sequence([
            .group([.fadeAlpha(to: 0, duration: 0.18), .scale(to: scale * 1.3, duration: 0.18)]),
            .removeFromParent(),
        ]))
    }

    /// 敌人挨击白闪
    private func enemyHitFlash() {
        let flashShape = SKShapeNode(ellipseOf: CGSize(width: 104, height: 124))
        flashShape.fillColor = SKColor(white: 1, alpha: 0.85)
        flashShape.strokeColor = .clear
        flashShape.position = CGPoint(x: 0, y: 62)
        flashShape.zPosition = 5
        enemyInner.addChild(flashShape)
        flashShape.run(.sequence([.fadeAlpha(to: 0, duration: 0.14), .removeFromParent()]))
    }

    /// 挥刀速度线
    private func dashStreak() {
        for i in 0..<2 {
            let line = SKShapeNode(rectOf: CGSize(width: 44, height: 2.5), cornerRadius: 1.25)
            line.fillColor = SKColor(white: 1, alpha: 0.55)
            line.strokeColor = .clear
            line.position = CGPoint(x: heroX + 46 + CGFloat(i) * 16, y: 96 + CGFloat(i) * 26)
            line.zPosition = 4
            addChild(line)
            line.run(.sequence([
                .group([.moveBy(x: 26, y: 0, duration: 0.14), .fadeAlpha(to: 0, duration: 0.14)]),
                .removeFromParent(),
            ]))
        }
    }

    /// 突进扬尘
    private func dustPuff(at point: CGPoint) {
        for dx in [-16.0, 0, 16.0] {
            let d = SKShapeNode(circleOfRadius: 7)
            d.fillColor = SKColor(red: 0.55, green: 0.45, blue: 0.33, alpha: 0.5)
            d.strokeColor = .clear
            d.position = CGPoint(x: point.x + dx, y: point.y + 6)
            d.zPosition = 4
            addChild(d)
            d.run(.sequence([
                .group([.scale(to: 1.8, duration: 0.28), .fadeAlpha(to: 0, duration: 0.28)]),
                .removeFromParent(),
            ]))
        }
    }

    /// 全屏一闪（击杀白闪 / 出错红闪）
    private func fullFlash(_ color: SKColor, _ peak: CGFloat, _ dur: TimeInterval) {
        let rect = SKShapeNode(rectOf: CGSize(width: size.width, height: size.height))
        rect.fillColor = color
        rect.strokeColor = .clear
        rect.zPosition = 40
        rect.position = CGPoint(x: size.width / 2, y: size.height / 2)
        rect.alpha = peak
        addChild(rect)
        rect.run(.sequence([.fadeAlpha(to: 0, duration: dur), .removeFromParent()]))
    }

    /// 击杀：白闪 + 屏幕轻震 + 放射速度线 + 星点花瓣 + 斩成两半
    private func killEnemy() {
        let center = CGPoint(x: enemyNode.position.x, y: enemyNode.position.y + 62)
        let fill = enemyBody.fillColor
        enemyNode.isHidden = true
        enemyNode.removeAction(forKey: "move")
        fullFlash(.white, 0.35, 0.16)
        screenShake(intensity: 6)
        burstStars(at: center, count: 10)
        petalBurst(at: center)
        radialLines(at: center)
        splitEnemy(fill: fill)
    }

    /// 敌人斩成两半：半圆身体沿刀向分离翻转淡出
    private func splitEnemy(fill: SKColor) {
        let feet = enemyNode.position
        let cut = SKNode()
        cut.zRotation = -0.55                       // 与刀光同向的切面
        cut.position = CGPoint(x: feet.x, y: feet.y + 62)
        cut.zPosition = 4
        addChild(cut)

        let top = SKShapeNode(path: Self.halfBodyPath(top: true))
        top.fillColor = fill
        top.strokeColor = .clear
        cut.addChild(top)
        let bottom = SKShapeNode(path: Self.halfBodyPath(top: false))
        bottom.fillColor = Self.darken(fill, 0.85)
        bottom.strokeColor = .clear
        cut.addChild(bottom)

        top.run(.group([
            .moveBy(x: 55, y: 85, duration: 0.5),
            .rotate(byAngle: 1.4, duration: 0.5),
            .fadeAlpha(to: 0, duration: 0.5),
        ]))
        bottom.run(.group([
            .moveBy(x: -30, y: -80, duration: 0.5),
            .rotate(byAngle: -0.9, duration: 0.5),
            .fadeAlpha(to: 0, duration: 0.5),
        ]))
        cut.run(.sequence([.wait(forDuration: 0.55), .removeFromParent()]))
    }

    /// 半椭圆身体切面：单位半圆按身体半径缩放（只填充不描边，不怕非均匀缩放）
    private static func halfBodyPath(top: Bool) -> CGPath {
        let p = CGMutablePath()
        if top {
            p.addArc(center: .zero, radius: 1, startAngle: 0, endAngle: .pi, clockwise: false)
        } else {
            p.addArc(center: .zero, radius: 1, startAngle: .pi, endAngle: .pi * 2, clockwise: false)
        }
        p.closeSubpath()
        var t = CGAffineTransform(scaleX: 52, y: 62)
        return p.copy(using: &t)!
    }

    /// 花瓣迸散
    private func petalBurst(at point: CGPoint) {
        for _ in 0..<7 {
            let petal = SKShapeNode(ellipseOf: CGSize(width: 10, height: 7))
            petal.fillColor = SKColor(red: 0.93, green: 0.68, blue: 0.76, alpha: 1)
            petal.strokeColor = .clear
            petal.zPosition = 6
            petal.position = point
            addChild(petal)
            let dx = CGFloat.random(in: -70...70)
            let up = SKAction.moveBy(x: dx, y: CGFloat.random(in: 30...80), duration: 0.28)
            up.timingMode = .easeOut
            petal.run(.sequence([up, .moveBy(x: dx * 0.4, y: -60, duration: 0.4),
                                 .fadeAlpha(to: 0, duration: 0.15), .removeFromParent()]))
            petal.run(.repeatForever(.rotate(byAngle: 3, duration: 0.4)))
        }
    }

    /// 放射速度线（斩击瞬间）
    private func radialLines(at point: CGPoint) {
        for i in 0..<6 {
            let angle = CGFloat(i) / 6 * .pi * 2 + 0.3
            let line = SKShapeNode(rectOf: CGSize(width: 3, height: 30), cornerRadius: 1.5)
            line.fillColor = SKColor(white: 1, alpha: 0.85)
            line.strokeColor = .clear
            line.zPosition = 6
            line.zRotation = angle - .pi / 2
            line.position = CGPoint(x: point.x + cos(angle) * 46, y: point.y + sin(angle) * 46)
            addChild(line)
            line.run(.sequence([
                .group([.moveBy(x: cos(angle) * 34, y: sin(angle) * 34, duration: 0.22),
                        .fadeAlpha(to: 0, duration: 0.22)]),
                .removeFromParent(),
            ]))
        }
    }

    /// 英雄冲刺斩
    private func heroDash() {
        heroNode.removeAction(forKey: "dash")
        let dash = SKAction.sequence([
            .moveBy(x: 70, y: 0, duration: 0.1),
            .moveBy(x: -70, y: 0, duration: 0.24),
        ])
        dash.timingMode = .easeOut
        heroNode.run(dash, withKey: "dash")
    }
}
