import Foundation
import SpriteKit
import TypeStarCore

/// 「星光记忆」：看一眼，背下来，打出来。新词亮出全貌，打下第一个
/// 正确键的瞬间，剩下的字符就被星云遮住——之后的键全凭短时记忆补全。
/// 「遮住」这个状态切换发生在 renderUnit（事件处理当帧），不用任何延时，
/// 否则就违背基类注明的同步状态机纪律（历史上延迟载体真机全翻过车）。
final class StarMemoryScene: TypingGameScene {

    private var orbPill = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var orbNode = SKNode()
    private var hintLabel = SKLabelNode(text: "看一眼，记住它！")
    private var mistNode = SKShapeNode()
    /// 收集的水晶留存在右侧排成星座（连线 + 星点），一局一星座
    private var constellation: [CGPoint] = []
    private var constellationLine = SKShapeNode()

    private var caughtCount = 0
    private var backdrop: SKSpriteNode?

    /// 词卡上的展示配色（奶油画布上的夜空主题色）：
    /// 展示期全貌用深靛，回忆期已打部分用叶绿、未知位用雾灰问号
    private let revealColor = SKColor(red: 0.22, green: 0.24, blue: 0.46, alpha: 1)
    private let recalledColor = SKColor(red: 0.10, green: 0.62, blue: 0.35, alpha: 1)
    private let unknownColor = SKColor(red: 0.62, green: 0.65, blue: 0.74, alpha: 1)

    private var orbPoint: CGPoint { CGPoint(x: size.width * 0.5, y: size.height * 0.56) }
    /// 星座吊点：右上计分胶囊下方，从左往右排
    private var constellationPoints: [CGPoint] {
        (0..<7).map { i -> CGPoint in
            let x = size.width - 210 + CGFloat(i) * 26
            let y = size.height - 78 - CGFloat(i % 2) * 12
            return CGPoint(x: x, y: y)
        }
    }

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .starMemory)
        backgroundColor = SKColor(red: 0.10, green: 0.11, blue: 0.22, alpha: 1)
        backdrop = GameBackdrop.sprite(named: "nightSky", opacity: 0.5)
        if let backdrop { addChild(backdrop) }
        buildScenery()
        buildOrb()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        layoutScenery()
        orbNode.position = orbPoint
        // 星座点重算后，把已点亮的星和连线按新坐标重排
        let points = constellationPoints
        var placed: [CGPoint] = []
        var index = 0
        for node in children where node.name == "constellationStar" {
            let point = points[index % points.count]
            node.position = point
            if !placed.contains(point) { placed.append(point) }
            index += 1
        }
        if placed.count >= 2 {
            constellation = placed
            let line = CGMutablePath()
            line.move(to: placed[0])
            for p in placed.dropFirst() { line.addLine(to: p) }
            constellationLine.path = line
        }
    }

    // MARK: 场景

    private func buildScenery() {
        // 远景星野：固定一批小点，装饰性闪烁（动画时钟停了只是不闪，无状态）
        for i in 0..<26 {
            let star = SKShapeNode(circleOfRadius: CGFloat.random(in: 1.2...2.6))
            star.fillColor = SKColor(white: 1, alpha: CGFloat.random(in: 0.35...0.9))
            star.strokeColor = .clear
            star.position = CGPoint(x: CGFloat.random(in: 12...768), y: CGFloat.random(in: 12...348))
            star.name = "skyStar\(i)"
            addChild(star)
            let twinkle = SKAction.sequence([
                .fadeAlpha(to: 0.25, duration: TimeInterval.random(in: 0.8...1.8)),
                .fadeAlpha(to: 1, duration: TimeInterval.random(in: 0.8...1.8)),
            ])
            star.run(.repeatForever(twinkle))
        }

        // 星尘薄雾：遮字符的"帷幕"，平时收拢成小球贴在星球旁
        mistNode = SKShapeNode(circleOfRadius: 34)
        mistNode.fillColor = SKColor(red: 0.55, green: 0.50, blue: 0.85, alpha: 0.28)
        mistNode.strokeColor = SKColor(red: 0.70, green: 0.65, blue: 0.95, alpha: 0.5)
        mistNode.lineWidth = 2
        mistNode.zPosition = 1.6
        mistNode.name = "mist"
        addChild(mistNode)

        layoutScenery()
    }

    private func layoutScenery() {
        hintLabel.position = CGPoint(x: size.width / 2, y: size.height * 0.18)
        for i in 0..<26 {
            // 星野按当前尺寸比例铺（resize 后重新撒点代价高，按比例映射即可）
            if let star = childNode(withName: "skyStar\(i)") {
                let seed = CGFloat(i)
                star.position = CGPoint(
                    x: 12 + (seed * 97).truncatingRemainder(dividingBy: max(size.width - 24, 1)),
                    y: 12 + (seed * 61).truncatingRemainder(dividingBy: max(size.height - 24, 1)))
            }
        }
    }

    private func buildOrb() {
        orbNode.name = "orb"
        // 词牌：奶油卡 + 星球环（夜空里奶油卡高对比，比暗蓝胶囊友好得多）
        orbPill = SKShapeNode(rectOf: CGSize(width: 240, height: 92), cornerRadius: 30)
        orbPill.fillColor = GameArt.cardFill
        orbPill.strokeColor = SKColor(red: 0.56, green: 0.58, blue: 0.86, alpha: 1)
        orbPill.lineWidth = 3
        orbNode.addChild(orbPill)

        // 星球环：椭圆环横穿词牌，一秒读出"这是记忆星球"
        let ring = SKShapeNode(ellipseOf: CGSize(width: 290, height: 30))
        ring.strokeColor = SKColor(red: 0.62, green: 0.66, blue: 0.95, alpha: 0.7)
        ring.fillColor = .clear
        ring.lineWidth = 3
        ring.zRotation = -0.12
        ring.zPosition = -1
        orbNode.addChild(ring)

        wordLabel.verticalAlignmentMode = .center
        wordLabel.zPosition = 1.4
        orbNode.addChild(wordLabel)

        orbNode.position = orbPoint
        orbNode.isHidden = true
        addChild(orbNode)

        hintLabel.fontName = GameArt.cjkFont(18).fontName
        hintLabel.fontSize = 18
        hintLabel.fontColor = SKColor(red: 0.88, green: 0.89, blue: 1, alpha: 0.95)
        addChild(hintLabel)

        orbNode.run(.repeatForever(.sequence([
            .moveBy(x: 0, y: 6, duration: 1.6),
            .moveBy(x: 0, y: -6, duration: 1.6),
        ])), withKey: "bob")
    }

    // MARK: 表现钩子

    override func resetGame() {
        caughtCount = 0
        orbNode.isHidden = true
        hintLabel.text = "看一眼，记住它！"
        // 新一局重画星座
        for node in children where node.name == "constellationStar" {
            node.removeFromParent()
        }
        constellation.removeAll()
        constellationLine.path = nil
    }

    /// 封面姿势：展示期全貌——词牌大字深靛 + 右上三颗已点亮的水晶星座连线。
    /// 星云收起（静态帧里悬在半空读成一粒怪圆），提示语藏起
    /// （GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        hintLabel.isHidden = true
        orbNode.isHidden = false
        orbNode.setScale(1.08)
        let unit = "comet"
        let fontSize: CGFloat = 33
        wordLabel.attributedText = NSMutableAttributedString(string: unit, attributes: [
            .font: GameArt.latinFont(fontSize), .foregroundColor: revealColor,
        ])
        let pillW = max(150, CGFloat(max(unit.count, 4)) * (fontSize * 0.66) + 40)
        orbPill.path = CGPath(roundedRect: CGRect(x: -pillW / 2, y: -46, width: pillW, height: 92),
                              cornerWidth: 30, cornerHeight: 30, transform: nil)
        mistNode.isHidden = true
        // 预点亮三颗水晶星 + 连线：记忆游戏的「收藏星座」侧写，右上不空
        var lit: [CGPoint] = []
        for point in constellationPoints.prefix(3) {
            let star = SKShapeNode(path: Self.starPath(radius: 7))
            star.fillColor = SKColor(red: 1, green: 0.85, blue: 0.45, alpha: 1)
            star.strokeColor = .clear
            star.name = "constellationStar"
            star.position = point
            addChild(star)
            lit.append(point)
        }
        if lit.count >= 2 {
            let line = CGMutablePath()
            line.move(to: lit[0])
            for point in lit.dropFirst() { line.addLine(to: point) }
            constellationLine.path = line
        }
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            removeAction(forKey: "wrongFlash")
            orbNode.isHidden = false
            orbNode.setScale(0.4)
            orbNode.removeAction(forKey: "pop")
            let pop = SKAction.scale(to: 1.0, duration: 0.22)
            pop.timingMode = .easeInEaseOut
            orbNode.run(pop, withKey: "pop")
        }

        // 字母是主角：字号给足（展示期全貌尤其要大），例句级长词才收缩
        let fontSize: CGFloat = unit.count > 14 ? 21 : (unit.count > 9 ? 27 : 33)
        // 记忆玩法只对 3 字符以上的单元成立：太短时"遮字"是纯干扰，
        // 诚实退化为展示局（遮罩只在长词上启动）
        let memoryEligible = unit.count >= 3
        let text: NSAttributedString
        if typed == 0 || !memoryEligible {
            // 展示期：全貌大字亮出（深靛在奶油底上）
            let str = NSMutableAttributedString(string: unit, attributes: [
                .font: GameArt.latinFont(fontSize), .foregroundColor: revealColor,
            ])
            text = str
            mistNode.position = CGPoint(x: orbPoint.x - 150, y: orbPoint.y + 60)
            mistNode.setScale(0.5)
            hintLabel.text = memoryEligible ? "看一眼，记住它！" : "跟着星光打出来！"
        } else {
            // 回忆期：打过的亮着（叶绿），剩下的被雾灰问号占位——状态在同一帧里落定
            let str = NSMutableAttributedString()
            let known = String(unit.prefix(typed))
            let unknown = String(repeating: "?", count: max(0, unit.count - typed))
            str.append(NSAttributedString(string: known, attributes: [
                .font: GameArt.latinFont(fontSize), .foregroundColor: recalledColor,
            ]))
            str.append(NSAttributedString(string: unknown, attributes: [
                .font: GameArt.latinFont(fontSize), .foregroundColor: unknownColor,
            ]))
            text = str
            // 星云飘到词牌上方罩住，装饰动画与状态无耦合
            mistNode.run(.move(to: CGPoint(x: orbPoint.x, y: orbPoint.y + 58), duration: 0.25))
            mistNode.setScale(1.4)
            hintLabel.text = "凭记忆打完它！"
        }
        wordLabel.attributedText = text

        let pillW = max(150, CGFloat(max(unit.count, 4)) * (fontSize * 0.66) + 40)
        orbPill.path = CGPath(roundedRect: CGRect(x: -pillW / 2, y: -46, width: pillW, height: 92),
                              cornerWidth: 30, cornerHeight: 30, transform: nil)
    }

    override func onCorrect() {
        orbNode.removeAction(forKey: "pulse")
        orbNode.run(.sequence([.scale(to: 1.06, duration: 0.07), .scale(to: 1, duration: 0.09)]),
                    withKey: "pulse")
        if streak >= 3 {
            comboShout(streak: streak, at: orbPoint)
        }
    }

    override func onWrong() {
        shakeNode(orbNode)
        let normal = SKColor(red: 0.56, green: 0.58, blue: 0.86, alpha: 1)
        let flash = SKColor(red: 1, green: 0.35, blue: 0.3, alpha: 1)
        orbPill.strokeColor = flash
        run(.sequence([
            .repeat(.sequence([
                .wait(forDuration: 0.09),
                .run { [orbPill] in orbPill.strokeColor = normal },
                .wait(forDuration: 0.09),
                .run { [orbPill] in orbPill.strokeColor = flash },
            ]), count: 2),
            .run { [orbPill] in orbPill.strokeColor = normal },
        ]), withKey: "wrongFlash")
    }

    override func onUnitCompleted() {
        caughtCount += 1
        orbNode.isHidden = true
        // 水晶留在场上的星座里（最多 7 颗，之后循环点亮），连线随颗数生长
        let points = constellationPoints
        guard !points.isEmpty else { return }
        let slot = caughtCount <= points.count ? caughtCount - 1 : (caughtCount - 1) % points.count
        let point = points[slot]
        if !constellation.contains(point) {
            constellation.append(point)
        }
        let star = SKShapeNode(path: Self.starPath(radius: 7))
        star.fillColor = SKColor(red: 1, green: 0.85, blue: 0.45, alpha: 1)
        star.strokeColor = .clear
        star.name = "constellationStar"
        star.position = point
        star.setScale(0.3)
        addChild(star)
        let pop = SKAction.scale(to: 1, duration: 0.3)
        pop.timingMode = .easeOut
        star.run(pop)
        // 连线：把已点亮的星座点连成折线（点 < 2 时无线可连）
        if constellation.count >= 2 {
            let line = CGMutablePath()
            line.move(to: constellation[0])
            for p in constellation.dropFirst() { line.addLine(to: p) }
            constellationLine.path = line
        }
        if constellationLine.parent == nil {
            constellationLine.strokeColor = SKColor(red: 0.72, green: 0.76, blue: 1, alpha: 0.5)
            constellationLine.fillColor = .clear
            constellationLine.lineWidth = 1.5
            constellationLine.zPosition = -0.5
            constellationLine.name = "constellationLine"
            addChild(constellationLine)
        }
        burstStars(at: point, count: 6)
    }

    override func celebrationText() -> String { "✨ 星座点亮！" }

    /// 结算层徽标：点亮几颗记星是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "moon.stars.fill", text: "点亮 \(caughtCount) 颗星")
    }
}
