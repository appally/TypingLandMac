import Foundation
import SpriteKit
import TypeStarCore

/// 「彗星列车」：小火车沿环形山道开，打对一键车头前进一步，车厢随行；
/// 打完整词到站收一颗星、挂一节新车厢；打错掉一节车厢。
/// 车头/车厢的位置都是 pathIdx 的确定性函数（事件当帧算好），SKAction 只做
/// 短距离滑行的过场，状态与动画彻底解耦。
final class CometTrainScene: TypingGameScene {

    private var trackNode = SKShapeNode()
    private var wordPill = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var wordNode = SKNode()
    private var headNode = SKNode()
    private var wagons: [SKNode] = []

    private var pathIdx = 0
    private var cargoCount = 0
    private var stationCount = 0
    /// 车厢与车头的间隔（路径格数）。格数决定每键位移的可见度：
    /// 44 格在 780 宽下步距约 30px+，比 60 格时"车在动"的感知强得多——
    /// 打字游戏里每一次击键都必须被眼睛确认
    private let cellCount = 44
    /// 每隔多少格一座旗杆车站（车头路过时旗子挥一下）
    private let stationEvery = 11
    /// 车厢与车头的间隔（路径格数）
    private let wagonSpacing = 5
    private let maxWagons = 5

    /// 环形山道：椭圆 + 谐波扰动的解析点阵，resize 时重算
    private var path: [CGPoint] = []

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .cometTrain)
        backgroundColor = SKColor(red: 0.90, green: 0.86, blue: 0.80, alpha: 1)
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "duskSky", opacity: 0.75)
        if let backdrop { addChild(backdrop) }
        buildScenery()
        buildTrain()
        rebuildPath()
        // didChangeSize 只在尺寸变化时触发；若宿主给的初始尺寸就等于设计稿，
        // 枕木和列车会停在 (0,0)——init 里先摆一遍兜底
        layoutScenery()
        placeAll(animated: false)
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -10 垫底）
    private var backdrop: SKSpriteNode?

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        GameArt.relayoutSky(in: self)
        rebuildPath()
        layoutScenery()
        placeAll(animated: false)
    }

    // MARK: 场景

    private func rebuildPath() {
        // 闭环山道：椭圆 + 三次谐波扰动，首尾相位连续，closeSubpath 不会出弦线
        path = (0..<cellCount).map { i in
            let theta = CGFloat(i) / CGFloat(cellCount) * 2 * .pi
            let rx = size.width / 2 - 70
            let ry = size.height * 0.30
            let x = size.width / 2 + cos(theta) * rx
            let y = size.height * 0.48 + sin(theta) * ry + sin(3 * theta) * ry * 0.10
            return CGPoint(x: x, y: y)
        }
        let cg = CGMutablePath()
        for (i, p) in path.enumerated() {
            if i == 0 { cg.move(to: p) } else { cg.addLine(to: p) }
        }
        cg.closeSubpath()
        trackNode.path = cg
    }

    private func buildScenery() {
        // 渐变晨空 + 光晕太阳 + 贴纸云（布景自铺，离屏快照与 App 内一致）
        GameArt.sky(in: size,
                    top: SKColor(red: 0.55, green: 0.80, blue: 0.95, alpha: 1),
                    bottom: SKColor(red: 0.95, green: 0.92, blue: 0.82, alpha: 1),
                    parent: self)
        let sun = GameArt.sunNode(radius: 24)
        sun.name = "sun"
        sun.zPosition = -18
        addChild(sun)
        for (i, cx) in [0.22, 0.60, 0.88].enumerated() {
            let cloud = GameArt.cloudNode(scale: 0.8 - CGFloat(i) * 0.12)
            cloud.name = "cloud\(i)"
            cloud.zPosition = -14
            let drift = SKAction.sequence([
                .moveBy(x: 18, y: 0, duration: 7 + TimeInterval(i) * 2),
                .moveBy(x: -18, y: 0, duration: 7 + TimeInterval(i) * 2),
            ])
            drift.timingMode = .easeInEaseOut
            cloud.run(.repeatForever(drift))
            addChild(cloud)
        }

        for i in 0..<3 {
            let hill = GameArt.hillNode(width: CGFloat.random(in: 150...210), height: CGFloat.random(in: 90...130),
                                        fill: i == 1
                                            ? SKColor(red: 0.68, green: 0.76, blue: 0.58, alpha: 1)
                                            : SKColor(red: 0.76, green: 0.82, blue: 0.64, alpha: 1))
            hill.zPosition = -2
            hill.name = "hill\(i)"
            addChild(hill)
        }

        trackNode = SKShapeNode(path: CGPath(rect: .zero, transform: nil))
        trackNode.fillColor = .clear
        trackNode.strokeColor = SKColor(red: 0.55, green: 0.47, blue: 0.36, alpha: 1)
        trackNode.lineWidth = 7
        trackNode.lineCap = .round
        trackNode.zPosition = -1
        trackNode.name = "track"
        addChild(trackNode)

        // 旗杆车站：让"到站"看得见（位置随 path 重排在 layoutScenery）
        for i in stride(from: 0, to: cellCount, by: stationEvery) {
            let post = SKNode()
            let pole = SKShapeNode(rectOf: CGSize(width: 4, height: 34), cornerRadius: 2)
            pole.fillColor = SKColor(red: 0.48, green: 0.40, blue: 0.30, alpha: 1)
            pole.strokeColor = .clear
            pole.position = CGPoint(x: 0, y: 17)
            post.addChild(pole)
            let flag = SKShapeNode(path: {
                let p = CGMutablePath()
                p.move(to: .zero)
                p.addLine(to: CGPoint(x: 18, y: 5))
                p.addLine(to: CGPoint(x: 0, y: 11))
                p.closeSubpath()
                return p
            }())
            flag.fillColor = SKColor(red: 0.85, green: 0.36, blue: 0.30, alpha: 1)
            flag.strokeColor = .clear
            flag.position = CGPoint(x: 2, y: 26)
            flag.name = "flag"
            post.addChild(flag)
            post.name = "station\(i)"
            post.zPosition = -0.5
            addChild(post)
        }

        // 枕木：装饰性短刻线，随 path 重铺
        trackNode.name = "track"
        for i in 0..<cellCount where i % 3 == 0 {
            let tie = SKShapeNode(rectOf: CGSize(width: 3, height: 18), cornerRadius: 1.5)
            tie.fillColor = SKColor(red: 0.48, green: 0.40, blue: 0.30, alpha: 0.7)
            tie.strokeColor = .clear
            tie.zRotation = 0.5
            tie.name = "tie\(i)"
            addChild(tie)
        }

        // 词挂在车头前方路轨上的云朵牌（奶油卡，全局统一词卡）；卡随字加高
        wordNode.name = "wordNode"
        wordPill = SKShapeNode(rectOf: CGSize(width: 170, height: 46), cornerRadius: 20)
        wordPill.fillColor = GameArt.cardFill
        wordPill.strokeColor = GameArt.cardBorder
        wordPill.lineWidth = 2
        wordNode.addChild(wordPill)
        wordLabel.verticalAlignmentMode = .center
        wordNode.addChild(wordLabel)
        addChild(wordNode)
    }

    private func layoutScenery() {
        childNode(withName: "sun")?.position = CGPoint(x: 62, y: size.height - 50)
        for (i, (cx, dy)) in [(0.2, -30.0), (0.55, -10.0), (0.85, -36.0)].enumerated() {
            childNode(withName: "hill\(i)")?.position = CGPoint(x: size.width * cx, y: 40 + dy)
        }
        for (i, cx) in [0.22, 0.60, 0.88].enumerated() {
            childNode(withName: "cloud\(i)")?.position =
                CGPoint(x: size.width * cx, y: size.height * (0.80 - 0.10 * CGFloat(i)))
        }
        for i in stride(from: 0, to: cellCount, by: 3) {
            childNode(withName: "tie\(i)")?.position = point(at: i)
        }
        for i in stride(from: 0, to: cellCount, by: stationEvery) {
            childNode(withName: "station\(i)")?.position = point(at: i)
        }
    }

    private func point(at idx: Int) -> CGPoint {
        guard !path.isEmpty else { return .zero }
        let n = path.count
        return path[((idx % n) + n) % n]
    }

    private func buildTrain() {
        headNode.name = "head"
        let body = SKShapeNode(rectOf: CGSize(width: 44, height: 30), cornerRadius: 8)
        body.fillColor = SKColor(red: 0.85, green: 0.36, blue: 0.30, alpha: 1)
        body.strokeColor = SKColor(red: 0.66, green: 0.25, blue: 0.2, alpha: 1)
        body.lineWidth = 3
        headNode.addChild(body)
        let chimney = SKShapeNode(rectOf: CGSize(width: 12, height: 16), cornerRadius: 4)
        chimney.fillColor = SKColor(red: 0.55, green: 0.30, blue: 0.24, alpha: 1)
        chimney.strokeColor = .clear
        chimney.position = CGPoint(x: -12, y: 20)
        headNode.addChild(chimney)
        let eye = SKShapeNode(circleOfRadius: 5)
        eye.fillColor = .white
        eye.strokeColor = SKColor(white: 0.2, alpha: 1)
        eye.lineWidth = 1.5
        eye.position = CGPoint(x: 12, y: 6)
        headNode.addChild(eye)
        let pupil = SKShapeNode(circleOfRadius: 2.4)
        pupil.fillColor = SKColor(white: 0.15, alpha: 1)
        pupil.strokeColor = .clear
        pupil.position = CGPoint(x: 13.5, y: 6)
        headNode.addChild(pupil)
        addChild(headNode)
    }

    private func makeWagon(starred: Bool) -> SKNode {
        let wagon = SKNode()
        let body = SKShapeNode(rectOf: CGSize(width: 34, height: 24), cornerRadius: 6)
        body.fillColor = SKColor(red: 0.42, green: 0.60, blue: 0.78, alpha: 1)
        body.strokeColor = SKColor(red: 0.30, green: 0.45, blue: 0.62, alpha: 1)
        body.lineWidth = 2.5
        wagon.addChild(body)
        if starred {
            let star = SKShapeNode(path: Self.starPath(radius: 9))
            star.fillColor = SKColor(red: 1, green: 0.82, blue: 0.3, alpha: 1)
            star.strokeColor = .clear
            star.position = CGPoint(x: 0, y: 20)
            wagon.addChild(star)
        }
        return wagon
    }

    // MARK: 状态 → 位置（确定性）

    private func placeAll(animated: Bool) {
        let headPoint = point(at: pathIdx)
        let look = point(at: pathIdx + 7)
        let apply: (SKNode, CGPoint) -> Void = { node, p in
            if animated {
                node.run(.move(to: p, duration: 0.12), withKey: "glide")
            } else {
                node.removeAction(forKey: "glide")
                node.position = p
            }
        }
        apply(headNode, headPoint)
        // 词牌压到顶缘会撞计分胶囊带（胶囊带距顶 ≈23–49pt），钳在带下：半高 23 的
        // 牌顶不进带底，读作「牌子举在路轨上方」而非顶进 HUD
        let wordPoint = CGPoint(x: look.x, y: min(look.y + 46, size.height - 70))
        apply(wordNode, wordPoint)
        for (i, wagon) in wagons.enumerated() {
            apply(wagon, point(at: pathIdx - (i + 1) * wagonSpacing))
        }
        // 车头朝向：按路径切线近似（前后两点差分），只转装饰
        let ahead = point(at: pathIdx + 1)
        headNode.zRotation = atan2(ahead.y - headPoint.y, ahead.x - headPoint.x)
    }

    // MARK: 表现钩子

    override func resetGame() {
        pathIdx = 0
        cargoCount = 0
        stationCount = 0
        for w in wagons { w.removeFromParent() }
        wagons.removeAll()
        placeAll(animated: false)
    }

    /// 封面姿势：列车本体特写——车头朝右、两节星车厢向左拖挂，横贯画面；
    /// 环道/枕木/站台/词牌全部退场，换一段同色直线轨（颜色配方照抄环道）。
    /// 与星豆迷宫的「环道+追逐」拉开：列车封面是「车」，迷宫封面是「跑道」
    /// （GameCoverSnapshot 离屏生成；车厢不进 cargoCount，避免污染局内状态）
    override func applyCoverPose() {
        childNode(withName: "track")?.isHidden = true
        for node in children where node.name?.hasPrefix("tie") == true
            || node.name?.hasPrefix("station") == true {
            node.isHidden = true
        }
        wordNode.isHidden = true

        let railY = size.height * 0.58
        // SpriteKit y 轴向上：轨顶 = railY + 3.5，车身中心 = 轨顶 + 半身高
        let railTop = railY + 3.5
        // 车队横贯：rotation 0 = 车头原生朝右（眼在前、烟囱在后），车厢向左拖挂；
        // 每节车身底缘贴轨（车头 44×30×1.85、车厢 34×24×1.75，心距 76 留 6pt 挂钩缝）
        headNode.setScale(1.85)
        headNode.zRotation = 0
        headNode.position = CGPoint(x: size.width * 0.62, y: railTop + 28)
        for (i, starred) in [true, true].enumerated() {
            let wagon = makeWagon(starred: starred)
            wagon.setScale(1.75)
            wagon.zRotation = 0
            wagon.position = CGPoint(x: size.width * 0.62 - CGFloat(i + 1) * 76,
                                     y: railTop + 21)
            addChild(wagon)
            wagons.append(wagon)
        }
        // 直线轨：轨条 + 斜枕木
        let rail = SKShapeNode(rectOf: CGSize(width: size.width * 0.74, height: 7), cornerRadius: 3.5)
        rail.fillColor = SKColor(red: 0.55, green: 0.47, blue: 0.36, alpha: 1)
        rail.strokeColor = .clear
        rail.position = CGPoint(x: size.width * 0.5, y: railY)
        rail.zPosition = -1
        addChild(rail)
        for i in 0..<9 {
            let tie = SKShapeNode(rectOf: CGSize(width: 3, height: 18), cornerRadius: 1.5)
            tie.fillColor = SKColor(red: 0.48, green: 0.40, blue: 0.30, alpha: 0.7)
            tie.strokeColor = .clear
            tie.zRotation = 0.5
            tie.position = CGPoint(x: size.width * 0.14 + CGFloat(i) * size.width * 0.09,
                                   y: railY - 12)
            tie.zPosition = -1
            addChild(tie)
        }
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew { removeAction(forKey: "wrongFlash") }
        // 字母是主角：字号给足，例句级长词才收缩防溢出云朵牌
        let fontSize: CGFloat = unit.count > 14 ? 19 : (unit.count > 8 ? 24 : 30)
        let pillW = max(120, CGFloat(unit.count) * (fontSize * 0.64) + 26)
        wordPill.path = CGPath(roundedRect: CGRect(x: -pillW / 2, y: -23, width: pillW, height: 46),
                               cornerWidth: 20, cornerHeight: 20, transform: nil)
        wordLabel.attributedText = styled(unit: unit, typed: typed, fontSize: fontSize)
    }

    override func onCorrect() {
        pathIdx += 1
        placeAll(animated: true)
        // "哐切"弹跳：每次推进都让车身点头一下，节奏感落在身体里
        headNode.removeAction(forKey: "chug")
        headNode.run(.sequence([
            .scaleX(to: 1.06, y: 0.92, duration: 0.06),
            .scaleX(to: 1, y: 1, duration: 0.08),
        ]), withKey: "chug")
        // 车头路过的车站旗子挥两下（纯装饰）
        let passed = pathIdx - (pathIdx % stationEvery)
        if let flag = childNode(withName: "station\(passed)")?.childNode(withName: "flag") {
            flag.removeAction(forKey: "wave")
            flag.run(.repeat(.sequence([
                .scaleX(to: 0.55, duration: 0.1),
                .scaleX(to: 1, duration: 0.1),
            ]), count: 2), withKey: "wave")
        }
        // 烟囱吹个小烟圈（纯装饰）
        let puff = SKShapeNode(circleOfRadius: 6)
        puff.fillColor = SKColor(white: 1, alpha: 0.8)
        puff.strokeColor = .clear
        puff.position = headNode.position
        puff.zPosition = -1
        addChild(puff)
        puff.run(.sequence([
            .group([.scale(to: 1.8, duration: 0.4), .fadeAlpha(to: 0, duration: 0.4),
                    .moveBy(x: -10, y: 26, duration: 0.4)]),
            .removeFromParent(),
        ]))
        if streak >= 3 {
            comboShout(streak: streak, at: headNode.position)
        }
    }

    /// 得分飘字从车头位置起飞（列车沿线走，默认屏中央锚点会断开因果）
    override var wordScoreAnchor: CGPoint { headNode.position }

    override func onWrong() {
        shakeNode(headNode)
        if !wagons.isEmpty {
            let lost = wagons.removeLast()
            lost.run(.sequence([.fadeAlpha(to: 0, duration: 0.25), .removeFromParent()]))
            cargoCount = max(0, cargoCount - 1)
        }
    }

    override func onUnitCompleted() {
        cargoCount = min(cargoCount + 1, maxWagons)
        stationCount += 1
        rewardText("⭐ +1", at: CGPoint(x: wordNode.position.x, y: wordNode.position.y + 44), fontSize: 20)
        // 车尾挂新车厢（有上限，多出的化为纯星光）
        if wagons.count < maxWagons {
            let wagon = makeWagon(starred: true)
            wagon.position = point(at: pathIdx - (wagons.count + 1) * wagonSpacing)
            wagon.setScale(0.3)
            addChild(wagon)
            wagon.run(.scale(to: 1, duration: 0.25))
            wagons.append(wagon)
        }
        burstStars(at: wordNode.position, count: 8)
        placeAll(animated: false)
    }

    override func celebrationText() -> String { "🚂 列车到站！" }

    /// 结算层徽标：到站几次是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "flag.checkered", text: "到站 \(stationCount) 次")
    }
}
