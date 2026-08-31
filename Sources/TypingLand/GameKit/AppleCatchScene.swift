import Foundation
import SpriteKit
import TypingLandCore

/// 「接苹果」小游戏场景：
/// 当前词挂在树梢的苹果上，打对一键词变绿一分，打完整个词苹果落入篮子；
/// 打错苹果抖动变红。全部通关后彩带庆祝。
/// 纯形状绘制（圆/矩形/椭圆），无外部素材依赖。
final class AppleCatchScene: SKScene {

    // MARK: 节点

    private let caughtLabel = SKLabelNode(text: "0")
    private var appleLabel = SKLabelNode(text: "")
    private var appleBody = SKShapeNode()
    private var appleNode = SKNode()
    private var basketNode = SKNode()
    private var bannerNode: SKNode?

    // MARK: 状态

    private var currentUnitID: String = ""
    private var caughtCount = 0
    private var finished = false

    // 布局常量（按场景尺寸比例）
    private var basketPoint: CGPoint { CGPoint(x: size.width * 0.84, y: size.height * 0.16) }
    private var applePoint: CGPoint { CGPoint(x: size.width * 0.5, y: size.height * 0.66) }

    // MARK: 初始化

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = SKColor(red: 0.75, green: 0.89, blue: 0.98, alpha: 1)
        buildScenery()
        buildApple()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        layoutScenery()
        appleNode.position = applePoint
    }

    // MARK: 场景搭建

    private func buildScenery() {
        // 太阳
        let sun = SKShapeNode(circleOfRadius: 26)
        sun.fillColor = SKColor(red: 1.0, green: 0.85, blue: 0.3, alpha: 1)
        sun.strokeColor = .clear
        sun.position = CGPoint(x: 60, y: size.height - 60)
        sun.name = "sun"
        addChild(sun)

        // 云（缓慢漂移）
        for (i, cx) in [0.3, 0.62, 0.86].enumerated() {
            let cloud = makeCloud()
            cloud.position = CGPoint(x: size.width * cx, y: size.height * (0.86 - 0.06 * CGFloat(i)))
            cloud.name = "cloud\(i)"
            let drift = SKAction.sequence([
                .moveBy(x: 26, y: 0, duration: 6 + TimeInterval(i) * 2),
                .moveBy(x: -26, y: 0, duration: 6 + TimeInterval(i) * 2),
            ])
            cloud.run(.repeatForever(drift))
            addChild(cloud)
        }

        // 草地
        let grass = SKShapeNode(rectOf: CGSize(width: max(size.width, 800), height: 90), cornerRadius: 12)
        grass.fillColor = SKColor(red: 0.45, green: 0.73, blue: 0.36, alpha: 1)
        grass.strokeColor = .clear
        grass.name = "grass"
        addChild(grass)

        // 树（树干 + 三簇树冠）挂在树节点下，方便整体布局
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

        // 篮子（梯形近似：两个圆角矩形叠放）+ 计数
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

    private func layoutScenery() {
        childNode(withName: "sun")?.position = CGPoint(x: 60, y: size.height - 60)
        childNode(withName: "grass")?.position = CGPoint(x: size.width / 2, y: 30)
        basketNode.position = basketPoint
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

    // MARK: 苹果（当前词载体）

    private func buildApple() {
        appleBody = SKShapeNode(circleOfRadius: 40)
        appleBody.fillColor = SKColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
        appleBody.strokeColor = SKColor(red: 0.68, green: 0.14, blue: 0.12, alpha: 1)
        appleBody.lineWidth = 3
        appleNode.addChild(appleBody)

        // 叶子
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

        // 轻微浮动
        let bob = SKAction.sequence([
            .moveBy(x: 0, y: 7, duration: 1.4),
            .moveBy(x: 0, y: -7, duration: 1.4),
        ])
        appleNode.run(.repeatForever(bob), withKey: "bob")
    }

    // MARK: 对外接口（由练习场在按键事件里调用）

    /// 引擎事件分发
    func handle(result: KeyResult, engine: TypingEngine) {
        guard !finished else { return }
        switch result {
        case .correct:
            render(unit: engine.currentUnit, typed: engine.charIndex)
            pulse()
        case .wrong:
            shake()
        case .unitCompleted:
            caughtCount += 1
            dropIntoBasket()
            render(unit: engine.currentUnit, typed: engine.charIndex, delay: 0.35)
        case .sessionCompleted:
            caughtCount += 1
            dropIntoBasket(finalDrop: true)
            celebrate()
        }
    }

    /// 开局 / 重开：显示第一个单元
    func bootstrap(engine: TypingEngine) {
        finished = false
        caughtCount = 0
        caughtLabel.text = "0"
        bannerNode?.removeFromParent()
        bannerNode = nil
        render(unit: engine.currentUnit, typed: engine.charIndex, delay: 0)
    }

    // MARK: 渲染

    /// 把当前单元画到苹果上：前缀绿、下一字符琥珀、其余白
    private func render(unit: String?, typed: Int, delay: TimeInterval = 0) {
        let apply = { [weak self] in
            guard let self else { return }
            guard let unit, !unit.isEmpty else {
                self.appleNode.isHidden = true
                return
            }
            // 新单元：弹出动画
            if unit != self.currentUnitID {
                self.currentUnitID = unit
                self.appleNode.isHidden = false
                self.appleNode.setScale(0.2)
                self.appleNode.removeAction(forKey: "pop")
                let pop = SKAction.scale(to: 1.0, duration: 0.25)
                pop.timingMode = .easeInEaseOut
                self.appleNode.run(pop, withKey: "pop")
                self.appleBody.fillColor = SKColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
            }
            self.appleLabel.attributedText = Self.styled(unit: unit, typed: typed)
        }
        if delay > 0 {
            run(.wait(forDuration: delay)) { apply() }   // 等上一颗落篮
        } else {
            apply()
        }
    }

    private static func styled(unit: String, typed: Int) -> NSAttributedString {
        let fontSize = CGFloat(unit.count > 12 ? 20 : 28)
        let base = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: fontSize, weight: .bold)]
        let str = NSMutableAttributedString(string: unit, attributes: base)
        let green = SKColor(red: 0.35, green: 0.95, blue: 0.55, alpha: 1)
        let amber = SKColor(red: 1.0, green: 0.76, blue: 0.2, alpha: 1)
        let full = NSRange(location: 0, length: unit.count)
        str.addAttribute(.foregroundColor, value: SKColor.white, range: full)
        if typed > 0 {
            str.addAttribute(.foregroundColor, value: green,
                             range: NSRange(location: 0, length: min(typed, unit.count)))
        }
        if typed < unit.count {
            str.addAttribute(.foregroundColor, value: amber,
                             range: NSRange(location: typed, length: 1))
        }
        return str
    }

    // MARK: 动效

    private func pulse() {
        appleNode.removeAction(forKey: "pulse")
        let pulse = SKAction.sequence([
            .scale(to: 1.08, duration: 0.07),
            .scale(to: 1.0, duration: 0.09),
        ])
        appleNode.run(pulse, withKey: "pulse")
    }

    private func shake() {
        appleNode.removeAction(forKey: "shake")
        let shake = SKAction.sequence([
            .moveBy(x: -7, y: 0, duration: 0.04),
            .moveBy(x: 14, y: 0, duration: 0.08),
            .moveBy(x: -10, y: 0, duration: 0.06),
            .moveBy(x: 4, y: 0, duration: 0.04),
        ])
        appleNode.run(shake, withKey: "shake")
        // 红闪
        appleBody.fillColor = SKColor(red: 1.0, green: 0.1, blue: 0.08, alpha: 1)
        run(.wait(forDuration: 0.18)) { [weak self] in
            self?.appleBody.fillColor = SKColor(red: 0.89, green: 0.26, blue: 0.24, alpha: 1)
        }
    }

    private func dropIntoBasket(finalDrop: Bool = false) {
        // 复制一颗苹果做落篮动画，本体随即换下一词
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
        let shrink = SKAction.scale(to: 0.45, duration: 0.4)
        ghost.run(.group([move, shrink, .sequence([
            .wait(forDuration: 0.38),
            .removeFromParent(),
        ])]))
        run(.wait(forDuration: 0.38)) { [weak self] in
            guard let self else { return }
            self.caughtLabel.text = "\(self.caughtCount)"
            self.burst(at: self.basketPoint)
            if !finalDrop { self.appleNode.isHidden = true }   // 落篮期间藏起，render 延迟后重现
        }
    }

    /// 篮子处的小爆点
    private func burst(at point: CGPoint) {
        for i in 0..<10 {
            let spark = SKShapeNode(circleOfRadius: 4)
            spark.fillColor = [SKColor.yellow, SKColor.orange, SKColor.white][i % 3]
            spark.strokeColor = .clear
            spark.position = point
            spark.zPosition = 2
            addChild(spark)
            let angle = CGFloat(i) / 10 * .pi * 2
            let dest = CGPoint(x: point.x + cos(angle) * 44, y: point.y + sin(angle) * 44)
            spark.run(.sequence([
                .move(to: dest, duration: 0.35),
                .fadeAlpha(to: 0, duration: 0.2),
                .removeFromParent(),
            ]))
        }
    }

    private func celebrate() {
        finished = true
        appleNode.isHidden = true

        let banner = SKNode()
        let label = SKLabelNode(text: "🎉 全部接住！")
        label.fontName = "HelveticaNeue-Bold"
        label.fontSize = 34
        label.fontColor = SKColor(red: 0.16, green: 0.45, blue: 0.15, alpha: 1)
        label.position = CGPoint(x: size.width / 2, y: size.height * 0.62)
        banner.addChild(label)
        banner.zPosition = 5
        addChild(banner)
        bannerNode = banner
        banner.alpha = 0
        banner.run(.fadeAlpha(to: 1, duration: 0.3))

        // 彩带
        for _ in 0..<34 {
            let strip = SKShapeNode(rectOf: CGSize(width: 8, height: 16), cornerRadius: 3)
            strip.fillColor = [SKColor.systemRed, .systemBlue, .systemGreen, .systemOrange, .systemPurple].randomElement()!
            strip.strokeColor = .clear
            strip.position = CGPoint(x: CGFloat.random(in: 0...size.width),
                                     y: size.height + CGFloat.random(in: 10...120))
            strip.zPosition = 4
            addChild(strip)
            let fall = SKAction.sequence([
                .moveBy(x: CGFloat.random(in: -60...60), y: -size.height - 160,
                        duration: TimeInterval.random(in: 1.6...2.8)),
                .removeFromParent(),
            ])
            strip.run(.group([fall, .repeatForever(.rotate(byAngle: .pi * 2, duration: 1.1))]))
        }
    }
}
