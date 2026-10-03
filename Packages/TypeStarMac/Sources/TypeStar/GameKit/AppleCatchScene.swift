import Foundation
import SpriteKit
import TypeStarCore

/// 「接苹果」：当前词挂在树梢的苹果上，打对一键果色从青到红熟一分（ripen），
/// 打完整词苹果沿弧线落进篮子；打错苹果抖动闪红。约 3% 概率结出金苹果
/// （一局至多一颗），完词加 50 表现分。
/// 布景：渐变晨空 + 光晕太阳 + 贴纸云 + 双层山丘 + 结果树。
final class AppleCatchScene: TypingGameScene {

    private var wordCard: SKShapeNode = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var appleNode = SKNode()       // 锚点（resize 定位）
    private var appleFigure = SKNode()     // 摆动/挤压载体
    private var appleBody = SKShapeNode()
    private var appleDimple = SKShapeNode() // 蒂窝（ripen 同步换色）
    private var goldenBadge = SKShapeNode() // 金苹果徽记（右上的小金星）
    private var basketNode = SKNode()
    private var basketBody = SKShapeNode()

    private var caughtCount = 0

    // MARK: ripen 成熟度与金苹果

    /// 未熟青苹果（ripen 起点）与金苹果的 RGB 分量。插值直接在分量上做——
    /// SKColor 的分量读取跨平台 API 不同（NSColor/UIColor），不依赖它
    private static let unripeRGB = (r: CGFloat(0.52), g: CGFloat(0.72), b: CGFloat(0.34))

    /// 当前成熟度 0（青）…1（红）。renderUnit 当帧落定，不挂动画时钟（同步
    /// 状态机纪律）；打错闪红的回色也以它为准
    private var ripeness: CGFloat = 1
    /// 打错红闪结束后的回色（随 ripen 进度 / 金苹果变化，onWrong 引用）
    private var flashRestore = SKColor(red: 0.90, green: 0.36, blue: 0.32, alpha: 1)

    /// 金苹果：每词 3% 且一局至多一颗——稀有限量才保得住「哇」的成色
    private var isGolden = false
    private var goldenShown = false
    private var goldenCount = 0

    /// 苹果主体色（熟红 = ripen 终点）
    private var appleRed: SKColor { Self.ripenColor(1) }
    /// 金苹果果面
    private var goldFace: SKColor { SKColor(red: 0.98, green: 0.78, blue: 0.22, alpha: 1) }

    /// 成熟度 → 果面颜色（青 → 红线性插值）
    private static func ripenColor(_ t: CGFloat) -> SKColor {
        let k = min(max(t, 0), 1)
        return SKColor(red: unripeRGB.r + (0.90 - unripeRGB.r) * k,
                       green: unripeRGB.g + (0.36 - unripeRGB.g) * k,
                       blue: unripeRGB.b + (0.32 - unripeRGB.b) * k, alpha: 1)
    }

    /// ripen：苹果随打字进度逐键成熟。词卡文字变绿之外，孩子第一眼看的
    /// 果色也在讲进度——「我打的每个键都让果子更红一点」
    private func applyRipeness(_ ratio: CGFloat) {
        let t = min(max(ratio, 0), 1)
        ripeness = t
        let face = Self.ripenColor(t)
        appleBody.fillColor = face
        appleBody.strokeColor = GameArt.outline(face)
        appleDimple.fillColor = GameArt.shade(face, 0.8)
        flashRestore = face
    }

    /// 金苹果整套换色（果面/描边/蒂窝同源，回色也归它）
    private func applyGoldenLook() {
        appleBody.fillColor = goldFace
        appleBody.strokeColor = GameArt.outline(goldFace)
        appleDimple.fillColor = GameArt.shade(goldFace, 0.8)
        flashRestore = goldFace
    }

    private var basketPoint: CGPoint { CGPoint(x: size.width * 0.84, y: size.height * 0.20) }
    private var applePoint: CGPoint { CGPoint(x: size.width * 0.46, y: size.height * 0.60) }

    /// 词卡挂在中轴附近（苹果 0.46w，长例句卡半宽可达 200pt），基类默认的顶部
    /// 中央记分板会恒定压住词卡下半截——让位到左下草地：篮子在右、树在左上，
    /// 左下是全场最空的角落（scoreHudCenter 是基类文档化的子类让位点）
    override var scoreHudCenter: CGPoint { CGPoint(x: 112, y: 38) }

    /// +N 词分从苹果起飞（基类默认场景中央，正好落在苹果身上）
    override var wordScoreAnchor: CGPoint { applePoint }

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .appleCatch)
        backgroundColor = SKColor(red: 0.62, green: 0.83, blue: 0.96, alpha: 1)
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "orchardSky", opacity: 0.85)
        if let backdrop { addChild(backdrop) }
        buildScenery()
        buildApple()
        buildBasket()
        layoutScenery()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -10 垫底）
    private var backdrop: SKSpriteNode?

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        GameArt.relayoutSky(in: self)
        layoutScenery()
        appleNode.position = applePoint
    }

    /// 地面/亮边/远山同天空一样是构建时定宽的（见 GameArt.relayoutSky 注释），
    /// didChangeSize 时按新视口重建 path
    private func relayoutBackdropGeometry() {
        let groundWidth = max(size.width * 1.2, 800)
        if let ground = childNode(withName: "ground") as? SKShapeNode {
            ground.path = CGPath(roundedRect: CGRect(x: -groundWidth / 2, y: -55,
                                                     width: groundWidth, height: 110),
                                 cornerWidth: 10, cornerHeight: 10, transform: nil)
        }
        if let grassRim = childNode(withName: "grassRim") as? SKShapeNode {
            grassRim.path = CGPath(roundedRect: CGRect(x: -(groundWidth - 12) / 2, y: -3,
                                                       width: groundWidth - 12, height: 6),
                                   cornerWidth: 3, cornerHeight: 3, transform: nil)
        }
        if let farHill = childNode(withName: "farHill") as? SKShapeNode {
            farHill.path = CGPath(ellipseIn: CGRect(x: -size.width * 0.75, y: -130,
                                                    width: size.width * 1.5, height: 260),
                                  transform: nil)
        }
    }

    // MARK: 场景

    private func buildScenery() {
        // 渐变晨空（SKRenderer 不画 backgroundColor，布景自铺：离屏快照与 App 内一致）
        GameArt.sky(in: size,
                    top: SKColor(red: 0.47, green: 0.76, blue: 0.95, alpha: 1),
                    bottom: SKColor(red: 0.85, green: 0.94, blue: 0.99, alpha: 1),
                    parent: self)

        let sun = GameArt.sunNode(radius: 26)
        sun.name = "sun"
        sun.zPosition = -18
        addChild(sun)

        // 贴纸云：错落三朵，缓速漂移（云由双层剪影拼成，自带统一描边）
        for (i, cx) in [0.30, 0.58, 0.82].enumerated() {
            let cloud = GameArt.cloudNode(scale: 0.9 - CGFloat(i) * 0.16)
            cloud.name = "cloud\(i)"
            cloud.zPosition = -14
            let drift = SKAction.sequence([
                .moveBy(x: 22, y: 0, duration: 6 + TimeInterval(i) * 2),
                .moveBy(x: -22, y: 0, duration: 6 + TimeInterval(i) * 2),
            ])
            drift.timingMode = .easeInEaseOut
            cloud.run(.repeatForever(drift))
            addChild(cloud)
        }

        // 远山（淡雾绿）+ 草地（全宽底部锚定，resize 只重排）
        let farHill = GameArt.hillNode(width: size.width * 1.5, height: 260,
                                       fill: SKColor(red: 0.72, green: 0.86, blue: 0.66, alpha: 1))
        farHill.name = "farHill"
        farHill.zPosition = -12
        addChild(farHill)
        let ground = SKShapeNode(rectOf: CGSize(width: max(size.width * 1.2, 800), height: 110),
                                 cornerRadius: 10)
        ground.fillColor = SKColor(red: 0.55, green: 0.78, blue: 0.42, alpha: 1)
        ground.strokeColor = .clear
        ground.name = "ground"
        ground.zPosition = -10
        addChild(ground)
        // 草地顶缘一条亮边（「阳光照在草尖上」的体积感来源）
        let grassRim = SKShapeNode(rectOf: CGSize(width: max(size.width * 1.2, 800) - 12, height: 6),
                                   cornerRadius: 3)
        grassRim.fillColor = SKColor(red: 0.68, green: 0.87, blue: 0.52, alpha: 1)
        grassRim.strokeColor = .clear
        grassRim.name = "grassRim"
        grassRim.zPosition = -9
        addChild(grassRim)

        buildTree()
        buildFlowers()
    }

    /// 结果树：双色树冠 + 统一外描边 + 冠上小苹果。节点锚定 (0,0)（树根），
    /// 子件全是相对坐标，resize 只挪 tree 一处。整体按 272 高视口定尺寸，
    /// 树冠顶 y ≈ 264 留出天空呼吸感
    private func buildTree() {
        let tree = SKNode()
        tree.name = "tree"
        tree.zPosition = -6

        // 树干：深描边矩形 + 浅色内条
        let trunk = GameArt.stickerRect(size: CGSize(width: 22, height: 96), corner: 9,
                                        fill: SKColor(red: 0.55, green: 0.39, blue: 0.25, alpha: 1))
        trunk.position = CGPoint(x: 0, y: 58)
        tree.addChild(trunk)
        let trunkLight = SKShapeNode(rectOf: CGSize(width: 7, height: 78), cornerRadius: 3.5)
        trunkLight.fillColor = GameArt.shade(trunk.fillColor, 1.35)
        trunkLight.strokeColor = .clear
        trunkLight.position = CGPoint(x: -4, y: 58)
        tree.addChild(trunkLight)

        // 树冠：后层描边色大圆 + 前层双色团（外圈只有一圈，不会露内部接缝）
        let canopyGreen = SKColor(red: 0.36, green: 0.62, blue: 0.38, alpha: 1)
        let canopyBack: [(CGFloat, CGFloat, CGFloat)] = [(0, 128, 47.5), (-40, 104, 37), (40, 104, 37), (0, 92, 31)]
        for (dx, dy, r) in canopyBack {
            let rim = SKShapeNode(circleOfRadius: r + 3.5)
            rim.fillColor = GameArt.outline(canopyGreen)
            rim.strokeColor = .clear
            rim.position = CGPoint(x: dx, y: dy)
            tree.addChild(rim)
        }
        let canopyFront: [(CGFloat, CGFloat, CGFloat, SKColor)] = [
            (-40, 104, 37, SKColor(red: 0.33, green: 0.58, blue: 0.35, alpha: 1)),
            (40, 104, 37, SKColor(red: 0.33, green: 0.58, blue: 0.35, alpha: 1)),
            (0, 128, 44, SKColor(red: 0.40, green: 0.66, blue: 0.40, alpha: 1)),
            (0, 92, 31, SKColor(red: 0.46, green: 0.71, blue: 0.43, alpha: 1)),
        ]
        for (dx, dy, r, color) in canopyFront {
            let blob = SKShapeNode(circleOfRadius: r)
            blob.fillColor = color
            blob.strokeColor = .clear
            blob.position = CGPoint(x: dx, y: dy)
            tree.addChild(blob)
        }
        // 冠顶高光斑
        let glint = SKShapeNode(ellipseOf: CGSize(width: 30, height: 12))
        glint.fillColor = SKColor(white: 1, alpha: 0.28)
        glint.strokeColor = .clear
        glint.position = CGPoint(x: -16, y: 150)
        glint.zRotation = -0.35
        tree.addChild(glint)
        // 冠上点缀的两颗小苹果
        for (dx, dy) in [(-33.0, 112.0), (29.0, 132.0)] {
            let deco = SKShapeNode(circleOfRadius: 7)
            deco.fillColor = appleRed
            // 与贴纸风统一：小果也要深色外描边，无描边的红点读作装饰噪点
            deco.strokeColor = GameArt.outline(appleRed)
            deco.lineWidth = 1.5
            deco.position = CGPoint(x: dx, y: dy)
            tree.addChild(deco)
            let shine = SKShapeNode(circleOfRadius: 2)
            shine.fillColor = SKColor(white: 1, alpha: 0.85)
            shine.strokeColor = .clear
            shine.position = CGPoint(x: dx - 2.2, y: dy + 2.2)
            tree.addChild(shine)
        }
        addChild(tree)
    }

    /// 草地小花两朵。挪到苹果与篮子之间的草地：左下角让给了记分板胶囊
    /// （scoreHudCenter），低位左侧的花在窄窗口会撞上连击胶囊
    private func buildFlowers() {
        for (i, (fx, fy, color)) in [(0.66, 0.16, SKColor(red: 0.99, green: 0.80, blue: 0.30, alpha: 1)),
                                     (0.74, 0.12, SKColor(red: 0.98, green: 0.55, blue: 0.62, alpha: 1))]
            .enumerated() {
            let flower = SKNode()
            flower.name = "flower\(i)"
            flower.zPosition = -8
            for p in 0..<5 {
                let petal = SKShapeNode(circleOfRadius: 4.5)
                petal.fillColor = color
                petal.strokeColor = .clear
                let a = CGFloat(p) / 5 * .pi * 2
                petal.position = CGPoint(x: cos(a) * 5, y: sin(a) * 5)
                flower.addChild(petal)
            }
            let center = SKShapeNode(circleOfRadius: 3.2)
            center.fillColor = SKColor(white: 1, alpha: 0.95)
            center.strokeColor = .clear
            flower.addChild(center)
            flower.setScale(1.15)
            addChild(flower)
        }
    }

    private func buildApple() {
        // 脚下挂影投在冠下草地上太远，改为苹果自带轻微「外发光」轮廓：
        // 描边 + 左上高光，读作一颗立体的果子
        appleBody = SKShapeNode(circleOfRadius: 40)
        appleBody.fillColor = appleRed
        appleBody.strokeColor = GameArt.outline(appleRed)
        appleBody.lineWidth = 3.5
        appleFigure.addChild(appleBody)
        // 顶部凹陷（苹果蒂窝）
        let dimple = SKShapeNode(ellipseOf: CGSize(width: 20, height: 8))
        dimple.fillColor = GameArt.shade(appleRed, 0.8)
        dimple.strokeColor = .clear
        dimple.position = CGPoint(x: 0, y: 33)
        appleDimple = dimple
        appleFigure.addChild(dimple)
        // 左上高光（受光面）
        let shine = SKShapeNode(ellipseOf: CGSize(width: 18, height: 26))
        shine.fillColor = SKColor(white: 1, alpha: 0.35)
        shine.strokeColor = .clear
        shine.position = CGPoint(x: -15, y: 13)
        shine.zRotation = 0.5
        appleFigure.addChild(shine)
        // 果柄 + 叶
        let stem = SKShapeNode(rectOf: CGSize(width: 5, height: 15), cornerRadius: 2.5)
        stem.fillColor = SKColor(red: 0.45, green: 0.30, blue: 0.16, alpha: 1)
        stem.strokeColor = .clear
        stem.position = CGPoint(x: 0, y: 45)
        appleFigure.addChild(stem)
        let leaf = SKShapeNode(ellipseOf: CGSize(width: 27, height: 13))
        leaf.fillColor = SKColor(red: 0.42, green: 0.68, blue: 0.38, alpha: 1)
        leaf.strokeColor = GameArt.outline(SKColor(red: 0.42, green: 0.68, blue: 0.38, alpha: 1))
        leaf.lineWidth = 2
        leaf.position = CGPoint(x: 15, y: 50)
        leaf.zRotation = -0.35
        appleFigure.addChild(leaf)
        // 微笑脸：孩子对「有脸」的果子更有感情
        for dx in [-9.0, 9.0] {
            let eye = SKShapeNode(circleOfRadius: 3)
            eye.fillColor = SKColor(red: 0.20, green: 0.12, blue: 0.08, alpha: 1)
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: 8)
            appleFigure.addChild(eye)
            let glint = SKShapeNode(circleOfRadius: 1.1)
            glint.fillColor = .white
            glint.strokeColor = .clear
            glint.position = CGPoint(x: dx + 1.1, y: 9.2)
            appleFigure.addChild(glint)
        }
        let smile = SKShapeNode(path: {
            let p = CGMutablePath()
            p.addArc(center: .zero, radius: 8, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
            return p
        }())
        smile.strokeColor = SKColor(red: 0.20, green: 0.12, blue: 0.08, alpha: 1)
        smile.lineWidth = 2.4
        smile.position = CGPoint(x: 0, y: -1)
        appleFigure.addChild(smile)
        for dx in [-17.0, 17.0] {
            let blush = SKShapeNode(ellipseOf: CGSize(width: 9, height: 5.5))
            blush.fillColor = SKColor(red: 1.0, green: 0.55, blue: 0.50, alpha: 0.55)
            blush.strokeColor = .clear
            blush.position = CGPoint(x: dx, y: 0)
            appleFigure.addChild(blush)
        }
        // 金苹果徽记：果面右上一颗小金星，isGolden 时才显形（挂 appleFigure
        // 随摆动/挤压一起动）
        let badge = SKShapeNode(path: Self.starPath(radius: 10))
        badge.fillColor = SKColor(red: 1.0, green: 0.90, blue: 0.45, alpha: 1)
        badge.strokeColor = SKColor(red: 0.95, green: 0.62, blue: 0.18, alpha: 1)
        badge.lineWidth = 1.5
        badge.position = CGPoint(x: 26, y: 30)
        badge.zRotation = 0.2
        badge.isHidden = true
        goldenBadge = badge
        appleFigure.addChild(badge)
        appleNode.addChild(appleFigure)

        // 词卡挂在果子上方（奶油底，替代旧黑胶囊）。卡随字加高后 80 会让卡在
        // popIn 过冲（×1.09）瞬间顶出场景上缘；76 留出余量，卡底与叶尖仍有数 pt 呼吸
        let (container, card, label) = GameArt.makeWordCard()
        wordCard = card
        wordLabel = label
        container.position = CGPoint(x: 0, y: 76)
        container.zPosition = 4
        appleNode.addChild(container)

        appleNode.position = applePoint
        appleNode.zPosition = 3
        appleNode.isHidden = true
        addChild(appleNode)

        // 挂在枝头轻轻摇（绕果柄顶点会太摆，整体小幅浮动 + 微转）
        let sway = SKAction.sequence([
            .group([.moveBy(x: 0, y: 5, duration: 1.5), .rotate(byAngle: 0.035, duration: 1.5)]),
            .group([.moveBy(x: 0, y: -5, duration: 1.5), .rotate(byAngle: -0.035, duration: 1.5)]),
        ])
        sway.timingMode = .easeInEaseOut
        appleFigure.run(.repeatForever(sway), withKey: "sway")
    }

    private func buildBasket() {
        basketNode.name = "basket"
        let wood = SKColor(red: 0.80, green: 0.62, blue: 0.38, alpha: 1)
        basketBody = GameArt.stickerRect(size: CGSize(width: 96, height: 56), corner: 16, fill: wood)
        basketBody.position = CGPoint(x: 0, y: 0)
        basketNode.addChild(basketBody)
        // 编织纹：两条深色横条
        for dy in [-8.0, 8.0] {
            let weave = SKShapeNode(rectOf: CGSize(width: 84, height: 4), cornerRadius: 2)
            weave.fillColor = GameArt.shade(wood, 0.85)
            weave.strokeColor = .clear
            weave.position = CGPoint(x: 0, y: dy)
            basketNode.addChild(weave)
        }
        let rim = GameArt.stickerRect(size: CGSize(width: 110, height: 16), corner: 8,
                                      fill: SKColor(red: 0.64, green: 0.48, blue: 0.28, alpha: 1))
        rim.position = CGPoint(x: 0, y: 30)
        basketNode.addChild(rim)
        basketNode.zPosition = 2
        addChild(basketNode)
    }

    /// 布景里所有依赖场景尺寸的锚点统一在这里摆（resize 安全）
    private func layoutScenery() {
        childNode(withName: "sun")?.position = CGPoint(x: size.width - 78, y: size.height - 52)
        childNode(withName: "ground")?.position = CGPoint(x: size.width / 2, y: 42)
        childNode(withName: "grassRim")?.position = CGPoint(x: size.width / 2, y: 93)
        childNode(withName: "farHill")?.position = CGPoint(x: size.width * 0.4, y: 26)
        // 树根落在草地顶缘略下，树冠顶约 y 264（272 高视口留 8px 天空）
        childNode(withName: "tree")?.position = CGPoint(x: size.width * 0.10, y: 88)
        for (i, cx) in [0.30, 0.58, 0.82].enumerated() {
            childNode(withName: "cloud\(i)")?.position =
                CGPoint(x: size.width * cx, y: size.height * (0.84 - 0.09 * CGFloat(i)))
        }
        for (i, (fx, fy, _)) in [(0.66, 0.16, 0), (0.74, 0.12, 0)].enumerated() {
            childNode(withName: "flower\(i)")?.position = CGPoint(x: size.width * fx, y: size.height * fy)
        }
        basketNode.position = basketPoint
    }

    // MARK: 表现钩子

    #if DEBUG
    var appleHiddenForTest: Bool { appleNode.isHidden }
    #endif

    /// 封面姿势：苹果挂枝头、篮子挪近在下方张口等——「打对词、果子落篮」。
    /// 道具类封面不叠词牌（牌会盖住主角），主角即玩法（简洁纪律，下同）
    override func applyCoverPose() {
        appleNode.isHidden = false
        appleNode.setScale(1.2)
        appleNode.position = CGPoint(x: size.width * 0.42, y: size.height * 0.56)
        basketNode.position = CGPoint(x: size.width * 0.66, y: basketPoint.y)
        wordCard.isHidden = true
        wordLabel.isHidden = true
    }

    override func resetGame() {
        caughtCount = 0
        goldenCount = 0
        goldenShown = false
        isGolden = false
        goldenBadge.isHidden = true
        applyRipeness(1)
        appleNode.isHidden = true
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 取消上一词残留的打错红闪，否则其补丁动作会把新苹果染红一下
            removeAction(forKey: "wrongFlash")
            isGolden = !goldenShown && Double.random(in: 0..<1) < 0.03
            if isGolden { goldenShown = true }
            goldenBadge.isHidden = !isGolden
            if isGolden { applyGoldenLook() } else { applyRipeness(0) }
            appleNode.isHidden = false
            popIn(appleNode, withKey: "pop")
        } else if !isGolden {
            // 打对一键熟一分（金苹果不走 ripen，全程金面）
            applyRipeness(CGFloat(typed) / CGFloat(max(unit.count, 1)))
        }
        // 字母是主角：低龄课堂以 ≤7 字短词为主（这正是每 2 秒要读的那行），
        // 字号给到 38、卡身加高配套；例句级长词才逐档收缩防溢出卡片
        let fontSize: CGFloat = unit.count > 16 ? 19 : (unit.count > 12 ? 24 : (unit.count > 7 ? 30 : 38))
        GameArt.layoutWordCard(wordCard, label: wordLabel,
                               unit: unit, typed: typed, fontSize: fontSize,
                               height: unit.count > 7 ? 44 : 54)
    }

    override func onCorrect() {
        squashPulse(appleFigure, amount: 0.09)
        if streak >= 3 {
            comboShout(streak: streak, at: applePoint)
        }
    }

    override func onWrong() {
        shakeNode(appleNode)
        // 双闪比单次变红更醒目：跳红→回色→再跳红，孩子扫一眼也能捕捉到。
        // 回色取 flashRestore（ripen 进度色/金面），不能回熟红——否则半熟
        // 的苹果挨一次打错就「被催熟」了
        let flash = SKColor(red: 0.95, green: 0.16, blue: 0.14, alpha: 1)
        let restore = flashRestore
        appleBody.fillColor = flash
        let flashAction = SKAction.sequence([
            .repeat(.sequence([
                .wait(forDuration: 0.09),
                .run { [appleBody] in appleBody.fillColor = restore },
                .wait(forDuration: 0.09),
                .run { [appleBody] in appleBody.fillColor = flash },
            ]), count: 2),
            .run { [appleBody] in appleBody.fillColor = restore },
        ])
        run(flashAction, withKey: "wrongFlash")
    }

    override func onUnitCompleted() {
        caughtCount += 1
        // 立即隐藏真实苹果，新词的苹果同步弹出（全同步状态机）
        appleNode.isHidden = true
        let ghostGolden = isGolden
        if ghostGolden {
            goldenCount += 1
            isGolden = false
            // 加成走统一记分（喂局分与技能点），不碰星尘——星尘只能由
            // 「正确键 × 准确率」在结算层入账（产品红线）
            scoreBonus(50)
            SoundEngine.shared.play(.lapComplete)
            rewardText("金苹果 +50", at: CGPoint(x: applePoint.x, y: applePoint.y + 64),
                       color: goldFace, fontSize: 22)
        }
        dropGhostApple(golden: ghostGolden)
    }

    /// 结算层徽标：接到几颗是本局的招牌成绩（篮子上的常驻计数已退役）
    override var sessionBadge: (icon: String, text: String)? {
        goldenCount > 0
            ? (icon: "basket.fill", text: "接到 \(caughtCount) 个苹果 · 金苹果 ×\(goldenCount)")
            : (icon: "basket.fill", text: "接到 \(caughtCount) 个苹果")
    }

    /// 落篮替身：沿弧线飞进篮子，落定回弹 + 星星迸发 + 飘字
    private func dropGhostApple(golden: Bool = false) {
        let ghost = SKNode()
        let face = golden ? goldFace : appleRed
        let body = SKShapeNode(circleOfRadius: 38)
        body.fillColor = face
        body.strokeColor = GameArt.outline(face)
        body.lineWidth = 3
        ghost.addChild(body)
        let shine = SKShapeNode(ellipseOf: CGSize(width: 14, height: 20))
        shine.fillColor = SKColor(white: 1, alpha: 0.4)
        shine.strokeColor = .clear
        shine.position = CGPoint(x: -13, y: 11)
        shine.zRotation = 0.5
        ghost.addChild(shine)
        let stem = SKShapeNode(rectOf: CGSize(width: 5, height: 14), cornerRadius: 2.5)
        stem.fillColor = SKColor(red: 0.45, green: 0.30, blue: 0.16, alpha: 1)
        stem.strokeColor = .clear
        stem.position = CGPoint(x: 0, y: 42)
        ghost.addChild(stem)
        ghost.position = applePoint
        ghost.zPosition = 1
        addChild(ghost)

        // 弧线：先抛后落（easeOut 起跳、easeIn 落篮的假重力）
        let path = CGMutablePath()
        let start = applePoint
        let end = basketPoint
        path.move(to: start)
        path.addQuadCurve(to: end,
                          control: CGPoint(x: (start.x + end.x) / 2, y: max(start.y, end.y) + 90))
        let fly = SKAction.follow(path, asOffset: false, orientToPath: false, duration: 0.5)
        fly.timingMode = .easeIn
        ghost.run(.sequence([
            // 飞行带一点前滚（刚体平移像贴纸滑动）；扑通声必须在落篮帧而非起飞帧
            // 播——音画差 0.5s，篮子回弹那一刻反而是无声的
            .group([fly, .rotate(byAngle: -0.9, duration: 0.5)]),
            .run { [weak self] in
                guard let self else { return }
                SoundEngine.shared.play(.unitComplete(.appleCatch))
                // 落篮瞬间：篮子回弹 + 星星 + 计数飘字（纯装饰，允许挂动画时钟）
                self.basketNode.removeAction(forKey: "thud")
                let squash = SKAction.sequence([
                    .group([.scaleX(to: 1.12, duration: 0.07), .scaleY(to: 0.88, duration: 0.07)]),
                    .group([.scaleX(to: 1.0, duration: 0.12), .scaleY(to: 1.0, duration: 0.12)]),
                ])
                self.basketNode.run(squash, withKey: "thud")
                self.burstStars(at: CGPoint(x: end.x, y: end.y + 34), count: golden ? 14 : 9)
                self.rewardText("+1", at: CGPoint(x: end.x, y: end.y + 62), fontSize: 22)
                ghost.run(.sequence([.group([.scale(to: 0.55, duration: 0.12),
                                             .fadeAlpha(to: 0, duration: 0.14)]),
                                     .removeFromParent()]))
            },
        ]))
    }
}
