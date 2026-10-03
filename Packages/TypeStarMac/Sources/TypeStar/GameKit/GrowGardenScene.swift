import Foundation
import SpriteKit
import TypeStarCore

/// 「育星花园」：安静的养成局。当前词挂在木牌上，打对一键浇水、幼苗长一分，
/// 打完整词在花坛里**种下一朵留在场上的真花**——打完一整课，孩子收获
/// 一片自己的花园（会话内积累是这个游戏的核心奖励，开花动画只是余韵）。
/// 打错幼苗抖动蔫一下。没有失败惩罚——这局的价值在"我种出来的东西"。
final class GrowGardenScene: TypingGameScene {

    private var wordCard: SKShapeNode = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var signNode = SKNode()
    private var stemNode = SKNode()
    private var stemBody = SKShapeNode()
    private var leafLeft = SKShapeNode()
    private var leafRight = SKShapeNode()
    private var sunNode = SKNode()
    private var wateringCan = SKNode()
    /// 已种下的花（留在场景里，一局一花园）
    private var plantedFlowers: [SKNode] = []

    private var bloomCount = 0
    private var backdrop: SKSpriteNode?
    /// 花坛容量跟随本课词数：一课的花全部留在畦里，不再循环覆盖。
    /// 引擎未接入的 init 排景期按 8 格兜底；循环替换仅作超长课的保险
    private var bedCapacity: Int { max(8, activeEngine?.units.count ?? 8) }
    /// 花坛株距：从几何约束反推——畦的可画区 = 盆右缘(+10 间隙)到窗口右缘(-24 安全
    /// 边距)，扣除围边左右各 10pt 外扩与首格偏移的余量；上限 92pt，词多的课自动收紧
    private var bedSpacing: CGFloat {
        min(92, (size.width - 24 - (plantPoint.x + 86)) / CGFloat(bedCapacity))
    }
    /// 花随密度缩小（满尺寸花头直径约 46pt），密畦的花不互相糊脸
    private var bedFlowerScale: CGFloat { min(1, max(0.45, bedSpacing / 46)) }
    /// 浇水壶是否在台上：连打时据此决定「滑回壶嘴位」还是「从停车位入场」
    private var canOnStage = false
    /// 花瓣配色池：每次种植随机取色，花园不会像复印出来的
    private let petalPalettes: [(SKColor, SKColor)] = [
        (SKColor(red: 0.95, green: 0.62, blue: 0.72, alpha: 1), SKColor(red: 0.98, green: 0.82, blue: 0.44, alpha: 1)),
        (SKColor(red: 0.66, green: 0.78, blue: 0.95, alpha: 1), SKColor(red: 1, green: 1, blue: 1, alpha: 1)),
        (SKColor(red: 0.98, green: 0.80, blue: 0.45, alpha: 1), SKColor(red: 0.95, green: 0.55, blue: 0.40, alpha: 1)),
        (SKColor(red: 0.82, green: 0.68, blue: 0.92, alpha: 1), SKColor(red: 1, green: 0.95, blue: 0.75, alpha: 1)),
    ]

    /// 幼苗最大高度：词全长对应的高度上限，打字进度按比例换算
    private let maxStemHeight: CGFloat = 96
    private var plantPoint: CGPoint { CGPoint(x: size.width * 0.46, y: size.height * 0.30) }
    /// 花坛：地面上的种植畦（格子中心点）。首格从盆右缘推导（+76 = 间隙10 +
    /// 围边外扩10 + 半株距安全量），株距公式保证围边右端距窗口右缘 ≥24pt
    private var bedPoints: [CGPoint] {
        let y = size.height * 0.16
        let first = plantPoint.x + 76 + bedSpacing / 2
        return (0..<bedCapacity).map { CGPoint(x: first + CGFloat($0) * bedSpacing, y: y) }
    }

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .growGarden)
        backgroundColor = SKColor(red: 0.87, green: 0.93, blue: 0.85, alpha: 1)
        // 水彩天空底图（生成素材）垫底，缺素材时退回程序化渐变
        backdrop = GameBackdrop.sprite(named: "gardenSky", opacity: 0.85)
        if let backdrop {
            addChild(backdrop)
        } else {
            GameArt.sky(in: size,
                        top: SKColor(red: 0.72, green: 0.85, blue: 0.92, alpha: 1),
                        bottom: SKColor(red: 0.95, green: 0.96, blue: 0.88, alpha: 1),
                        parent: self)
        }
        buildScenery()
        buildPlant()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        GameArt.relayoutSky(in: self)
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        layoutScenery()
        signNode.position = CGPoint(x: plantPoint.x, y: plantPoint.y + 128)
        stemNode.position = plantPoint
        relayoutFlowerBed()
    }

    // MARK: 场景

    private func buildScenery() {
        sunNode = GameArt.sunNode(radius: 26)
        sunNode.name = "sun"
        sunNode.zPosition = -16
        addChild(sunNode)

        for (i, _) in [0.28, 0.68].enumerated() {
            let cloud = GameArt.cloudNode(scale: 0.8 - CGFloat(i) * 0.12)
            cloud.name = "cloud\(i)"
            cloud.zPosition = -14
            let drift = SKAction.sequence([
                .moveBy(x: 22, y: 0, duration: 7 + TimeInterval(i) * 2),
                .moveBy(x: -22, y: 0, duration: 7 + TimeInterval(i) * 2),
            ])
            drift.timingMode = .easeInEaseOut
            cloud.run(.repeatForever(drift))
            addChild(cloud)
        }

        let ground = SKShapeNode(rectOf: CGSize(width: max(size.width, 800), height: 96), cornerRadius: 10)
        ground.fillColor = SKColor(red: 0.62, green: 0.76, blue: 0.50, alpha: 1)
        ground.strokeColor = .clear
        ground.name = "ground"
        addChild(ground)
        // 草尖亮边
        let grassRim = SKShapeNode(rectOf: CGSize(width: max(size.width, 800) - 12, height: 6), cornerRadius: 3)
        grassRim.fillColor = SKColor(red: 0.74, green: 0.86, blue: 0.58, alpha: 1)
        grassRim.strokeColor = .clear
        grassRim.name = "grassRim"
        addChild(grassRim)

        // 花坛：一畦真正的土壤（不透明暖棕），种下的花有归属地
        let bedBorder = SKShapeNode(rectOf: CGSize(width: 8, height: 44), cornerRadius: 20)
        bedBorder.fillColor = SKColor(red: 0.55, green: 0.41, blue: 0.28, alpha: 0.95)
        bedBorder.strokeColor = SKColor(red: 0.42, green: 0.31, blue: 0.20, alpha: 1)
        bedBorder.lineWidth = 3
        bedBorder.name = "bedBorder"
        addChild(bedBorder)

        // 花盆：贴纸风陶盆（描边 + 盆沿 + 盆口露一圈土）
        let pot = GameArt.stickerRect(size: CGSize(width: 96, height: 64), corner: 12,
                                      fill: SKColor(red: 0.78, green: 0.55, blue: 0.38, alpha: 1))
        pot.name = "pot"
        addChild(pot)
        let potBand = SKShapeNode(rectOf: CGSize(width: 88, height: 5), cornerRadius: 2.5)
        potBand.fillColor = GameArt.shade(SKColor(red: 0.78, green: 0.55, blue: 0.38, alpha: 1), 0.85)
        potBand.strokeColor = .clear
        potBand.name = "potBand"
        addChild(potBand)
        let rim = SKShapeNode(rectOf: CGSize(width: 112, height: 16), cornerRadius: 8)
        rim.fillColor = SKColor(red: 0.68, green: 0.46, blue: 0.31, alpha: 1)
        rim.strokeColor = GameArt.outline(SKColor(red: 0.68, green: 0.46, blue: 0.31, alpha: 1))
        rim.lineWidth = 2.5
        // 盆沿压住盆口（盆体中心在 y-20、高 64，顶缘 y+12；沿条中心 y+18 正好搭在口上）
        rim.position = CGPoint(x: plantPoint.x, y: plantPoint.y + 18)
        rim.name = "potRim"
        addChild(rim)
        // 盆口的一线深色土壤（幼苗从土里长出来的落点）
        let soil = SKShapeNode(ellipseOf: CGSize(width: 96, height: 10))
        soil.fillColor = SKColor(red: 0.36, green: 0.25, blue: 0.16, alpha: 1)
        soil.strokeColor = .clear
        soil.name = "soil"
        addChild(soil)

        layoutScenery()
    }

    private func layoutScenery() {
        childNode(withName: "sun")?.position = CGPoint(x: 62, y: size.height - 58)
        childNode(withName: "ground")?.position = CGPoint(x: size.width / 2, y: 32)
        childNode(withName: "grassRim")?.position = CGPoint(x: size.width / 2, y: 77)
        childNode(withName: "pot")?.position = CGPoint(x: plantPoint.x, y: plantPoint.y - 20)
        childNode(withName: "potBand")?.position = CGPoint(x: plantPoint.x, y: plantPoint.y - 26)
        childNode(withName: "potRim")?.position = CGPoint(x: plantPoint.x, y: plantPoint.y + 18)
        childNode(withName: "soil")?.position = CGPoint(x: plantPoint.x, y: plantPoint.y + 16)
        relayoutFlowerBed()
        for (i, cx) in [0.28, 0.68].enumerated() {
            childNode(withName: "cloud\(i)")?.position =
                CGPoint(x: size.width * cx, y: size.height * (0.84 - 0.07 * CGFloat(i)))
        }
    }

    /// 花坛围边与已种的花按当前尺寸排位（resize 安全）
    private func relayoutFlowerBed() {
        let points = bedPoints
        guard let first = points.first, let last = points.last else { return }
        if let border = childNode(withName: "bedBorder") as? SKShapeNode {
            let innerW = CGFloat(bedCapacity) * bedSpacing
            // 围边比格子区左右各外扩 10pt（bedPoints 首格公式已把这 10pt 算进间隙）
            let rect = CGRect(x: -innerW / 2 - 10, y: -22, width: innerW + 20, height: 44)
            border.path = CGPath(roundedRect: rect, cornerWidth: 20, cornerHeight: 20, transform: nil)
            border.position = CGPoint(x: (first.x + last.x) / 2, y: first.y - 6)
        }
        for (flower, point) in zip(plantedFlowers, points) {
            flower.position = point
        }
    }

    private func buildPlant() {
        // 幼苗：茎一次性建到最大高度，path 从 y=0 起（锚在盆口），生长走 yScale 缓动。
        // 旧方案逐键重建 path，高度瞬跳——"长了一分"没有生长的动感
        stemNode.name = "stem"
        stemBody = SKShapeNode()
        stemBody.fillColor = SKColor(red: 0.44, green: 0.70, blue: 0.38, alpha: 1)
        stemBody.strokeColor = GameArt.outline(stemBody.fillColor)
        stemBody.lineWidth = 2.5
        stemBody.path = CGPath(roundedRect: CGRect(x: -5, y: 0, width: 10, height: maxStemHeight),
                               cornerWidth: 5, cornerHeight: 5, transform: nil)
        stemNode.addChild(stemBody)

        leafLeft = SKShapeNode(ellipseOf: CGSize(width: 32, height: 14))
        leafLeft.fillColor = SKColor(red: 0.50, green: 0.76, blue: 0.42, alpha: 1)
        leafLeft.strokeColor = GameArt.outline(leafLeft.fillColor)
        leafLeft.lineWidth = 2
        leafLeft.position = CGPoint(x: -18, y: 46)
        leafLeft.zRotation = 0.5
        stemNode.addChild(leafLeft)

        leafRight = SKShapeNode(ellipseOf: CGSize(width: 32, height: 14))
        leafRight.fillColor = SKColor(red: 0.50, green: 0.76, blue: 0.42, alpha: 1)
        leafRight.strokeColor = GameArt.outline(leafRight.fillColor)
        leafRight.lineWidth = 2
        leafRight.position = CGPoint(x: 18, y: 62)
        leafRight.zRotation = -0.5
        stemNode.addChild(leafRight)

        stemNode.position = plantPoint
        stemNode.zPosition = 1
        stemNode.isHidden = true
        addChild(stemNode)

        // 木牌：奶油词卡钉在两只木脚上（词卡全局统一表达，木脚保留"花圃标牌"叙事）
        signNode.name = "sign"
        for dx in [-56.0, 56.0] {
            let leg = GameArt.stickerRect(size: CGSize(width: 8, height: 26), corner: 4,
                                          fill: SKColor(red: 0.55, green: 0.40, blue: 0.25, alpha: 1))
            leg.position = CGPoint(x: dx, y: -24)
            signNode.addChild(leg)
        }
        let (container, card, label) = GameArt.makeWordCard()
        wordCard = card
        wordLabel = label
        container.zPosition = 1
        signNode.addChild(container)
        addChild(signNode)

        // 浇水壶：默认藏起，onCorrect 时飞入倾斜倒水（纯装饰，动画时钟承载）。
        // 壶身 + 壶嘴 + 提梁三件套，倒水时水从壶嘴出来
        wateringCan.name = "wateringCan"
        let canFill = SKColor(red: 0.52, green: 0.70, blue: 0.76, alpha: 1)
        let canBody = GameArt.stickerRect(size: CGSize(width: 32, height: 24), corner: 8, fill: canFill)
        wateringCan.addChild(canBody)
        let spout = GameArt.stickerRect(size: CGSize(width: 24, height: 7), corner: 3.5,
                                        fill: GameArt.shade(canFill, 0.88))
        spout.position = CGPoint(x: -24, y: -4)
        spout.zRotation = 0.4
        wateringCan.addChild(spout)
        let handle = SKShapeNode(path: {
            let p = CGMutablePath()
            p.addArc(center: .zero, radius: 11, startAngle: .pi * 0.15, endAngle: .pi * 0.85, clockwise: false)
            return p
        }())
        handle.strokeColor = GameArt.shade(canFill, 0.75)
        handle.lineWidth = 3.5
        handle.fillColor = .clear
        handle.position = CGPoint(x: 2, y: 10)
        wateringCan.addChild(handle)
        let glint = SKShapeNode(rectOf: CGSize(width: 14, height: 4), cornerRadius: 2)
        glint.fillColor = SKColor(white: 1, alpha: 0.4)
        glint.strokeColor = .clear
        glint.position = CGPoint(x: 6, y: 4)
        wateringCan.addChild(glint)
        wateringCan.zPosition = 2
        wateringCan.isHidden = true
        addChild(wateringCan)
    }

    // MARK: 表现钩子

    override func resetGame() {
        bloomCount = 0
        stemNode.isHidden = true
        // 新一局从空花园开始（结算后再来一局时同样清畦）
        for flower in plantedFlowers { flower.removeFromParent() }
        plantedFlowers.removeAll()
        // 浇水壶连同上一局的倒水动作一并收场，别让新局开场还悬着半把壶
        wateringCan.removeAction(forKey: "pour")
        wateringCan.isHidden = true
        canOnStage = false
        // 本课词数决定花坛容量（bootstrap 此时已接好引擎）：容量变了畦要重排
        relayoutFlowerBed()
    }

    /// 封面姿势：盆里一株开花的苗 + 畦上三朵开好的花——「打词浇灌、收获花园」。
    /// 木牌、词卡与长花坛框全部让位（空框不入画）；苗顶加花头才读作「开花」
    /// （GameCoverSnapshot 离屏生成；不进 plantedFlowers，避免污染局内状态）
    override func applyCoverPose() {
        stemNode.isHidden = false
        growStem(to: 1.0, animated: false)
        let bloom = makeFlowerHead()
        bloom.position = CGPoint(x: 0, y: maxStemHeight - 2)
        stemNode.addChild(bloom)
        signNode.isHidden = true
        childNode(withName: "bedBorder")?.isHidden = true
        for point in bedPoints.prefix(3) {
            let flower = makeFlower()
            flower.position = point
            flower.zPosition = 0.5
            flower.setScale(1.1)
            addChild(flower)
        }
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            removeAction(forKey: "wrongFlash")
            stemBody.fillColor = SKColor(red: 0.44, green: 0.70, blue: 0.38, alpha: 1)
            stemNode.isHidden = false
            stemNode.setScale(1)
            // 新种子破土：幼苗从盆里弹出来一下
            stemNode.removeAction(forKey: "sprout")
            let sprout = SKAction.sequence([
                .scale(to: 1.08, duration: 0.14),
                .scale(to: 1.0, duration: 0.12),
            ])
            stemNode.run(sprout, withKey: "sprout")
        }
        // 生长 = 打字进度 × 上限：同词内逐键缓动追赶（看得到"长了一分"），
        // 新词入场/墙钟对账刷新则当帧落位；叶子过半程才展开
        let ratio = unit.isEmpty ? 0 : CGFloat(typed) / CGFloat(unit.count)
        growStem(to: ratio, animated: !isNew)

        // 字母是主角：字号给足，例句级长词才收缩防溢出木牌
        let fontSize: CGFloat = unit.count > 14 ? 20 : (unit.count > 8 ? 26 : 32)
        GameArt.layoutWordCard(wordCard, label: wordLabel,
                               unit: unit, typed: typed, fontSize: fontSize,
                               height: 46, minWidth: 140)
    }

    /// 幼苗长到目标进度的唯一入口：茎 yScale 缓动（锚在盆口），叶位与茎顶同拍跟上，
    /// 过半程叶片用过冲展开。同词连打时 removeAction 后从当前值续跑，天然平滑
    private func growStem(to ratio: CGFloat, animated: Bool) {
        let scale = max(14 / maxStemHeight, min(1, ratio))
        let height = maxStemHeight * scale
        stemBody.removeAction(forKey: "grow")
        leafLeft.removeAction(forKey: "growLeaf")
        leafRight.removeAction(forKey: "growLeaf")
        if animated {
            let grow = SKAction.scaleY(to: scale, duration: 0.18)
            grow.timingMode = .easeOut
            stemBody.run(grow, withKey: "grow")
            let leafLMove = SKAction.move(to: CGPoint(x: -16, y: height * 0.55), duration: 0.18)
            let leafRMove = SKAction.move(to: CGPoint(x: 16, y: height * 0.72), duration: 0.18)
            leafLMove.timingMode = .easeOut
            leafRMove.timingMode = .easeOut
            leafLeft.run(leafLMove, withKey: "growLeaf")
            leafRight.run(leafRMove, withKey: "growLeaf")
        } else {
            stemBody.yScale = scale
            leafLeft.position = CGPoint(x: -16, y: height * 0.55)
            leafRight.position = CGPoint(x: 16, y: height * 0.72)
        }
        let leavesOut = ratio >= 0.5
        if leavesOut, leafLeft.xScale < 0.99 {
            // 展开用过冲（与 popIn 同手感），只动 x 不压扁叶形
            for leaf in [leafLeft, leafRight] {
                leaf.removeAction(forKey: "unfold")
                leaf.run(.sequence([
                    .scaleX(to: 1.12, duration: 0.16),
                    .scaleX(to: 1.0, duration: 0.12),
                ]), withKey: "unfold")
            }
        } else if !leavesOut {
            leafLeft.removeAction(forKey: "unfold")
            leafRight.removeAction(forKey: "unfold")
            leafLeft.xScale = 0.2
            leafRight.xScale = 0.2
        }
    }

    override func onCorrect() {
        // 浇水壶从盆上方倾斜倒水——水从壶嘴来，不是凭空掉下。
        // 壶嘴位压低到词卡下面，别让壶飞进牌子里。
        // 连打平滑：壶在台上时不再瞬移重播，从当前位置 0.07s 滑回壶嘴位继续倒；
        // 打字连贯时壶一直在场只是反复倾倒，停手后才完整收尾（归位 + 藏起）
        let spout = CGPoint(x: plantPoint.x - 34, y: plantPoint.y + 74)
        let park = CGPoint(x: spout.x + 46, y: spout.y + 30)
        let wasOnStage = canOnStage
        canOnStage = true
        if !wasOnStage { wateringCan.position = park }
        wateringCan.isHidden = false
        wateringCan.removeAction(forKey: "pour")
        let glide: TimeInterval = wasOnStage ? 0.07 : 0.18
        let tilt = SKAction.sequence([
            .group([
                .move(to: spout, duration: glide),
                .rotate(toAngle: -0.7, duration: glide),
            ]),
            .run { [weak self] in self?.pourDrops(from: spout) },
            .wait(forDuration: 0.22),
            .group([
                .move(to: park, duration: 0.15),
                .rotate(toAngle: 0, duration: 0.15),
            ]),
            .run { [weak self] in
                self?.wateringCan.isHidden = true
                self?.canOnStage = false
            },
        ])
        wateringCan.run(tilt, withKey: "pour")
        if streak >= 3 {
            comboShout(streak: streak, at: CGPoint(x: plantPoint.x, y: plantPoint.y + 30))
        }
    }

    /// 一小串水滴（三滴错落，落进盆口）+ 一声轻水响（土壤喝到水的陪伴音）
    private func pourDrops(from spout: CGPoint) {
        SoundEngine.shared.play(.waterPour)
        for (i, dx) in [0.0, 8.0, -6.0].enumerated() {
            let drop = SKShapeNode(path: {
                let p = CGMutablePath()
                p.addArc(center: CGPoint(x: 0, y: -2.4), radius: 3.6, startAngle: 0, endAngle: .pi * 2, clockwise: false)
                p.addArc(center: CGPoint(x: 0, y: 2.6), radius: 2.1, startAngle: 0, endAngle: .pi * 2, clockwise: false)
                return p
            }())
            drop.fillColor = SKColor(red: 0.44, green: 0.72, blue: 0.96, alpha: 0.92)
            drop.strokeColor = .clear
            drop.position = CGPoint(x: spout.x + dx, y: spout.y - CGFloat(i) * 7)
            drop.zPosition = 1.5
            addChild(drop)
            let fall = SKAction.move(to: CGPoint(x: spout.x + 8 + dx * 0.4, y: plantPoint.y + 20),
                                     duration: 0.26 + TimeInterval(i) * 0.05)
            fall.timingMode = .easeIn
            drop.run(.sequence([
                .wait(forDuration: TimeInterval(i) * 0.07),
                .group([fall, .fadeAlpha(to: 0.6, duration: 0.2)]),
                .removeFromParent(),
            ]))
        }
    }

    override func onWrong() {
        // 词间空档（苗已收进土里）打错：摇花盆把反馈拉回场景侧，别只响在键盘上
        if stemNode.isHidden {
            for name in ["pot", "potBand", "potRim", "soil"] {
                if let node = childNode(withName: name) {
                    shakeNode(node, amplitude: 4)
                }
            }
            return
        }
        shakeNode(stemNode, amplitude: 5)
        // 蔫一下：变黄绿 + 短暂垂头（转一点角度），然后回正
        let healthy = SKColor(red: 0.44, green: 0.70, blue: 0.38, alpha: 1)
        let wilted = SKColor(red: 0.66, green: 0.64, blue: 0.36, alpha: 1)
        stemBody.fillColor = wilted
        stemNode.removeAction(forKey: "droop")
        let droop = SKAction.sequence([
            .rotate(byAngle: -0.08, duration: 0.1),
            .rotate(byAngle: 0.08, duration: 0.14),
        ])
        stemNode.run(droop, withKey: "droop")
        run(.sequence([
            .wait(forDuration: 0.25),
            .run { [stemBody] in stemBody.fillColor = healthy },
        ]), withKey: "wrongFlash")
    }

    override func onUnitCompleted() {
        bloomCount += 1
        stemNode.isHidden = true
        // 一条单向叙事：苗在盆里开出第一朵花 → 整株缩小飞进花坛 → 落地安家。
        // 状态苗按同步规则当帧退场，节拍由一次性替身承载（与幽灵地鼠/落篮苹果同模式）
        let slot = (bloomCount - 1) % bedCapacity
        let destination = bedPoints[slot]
        let flyer = makeFlyer()
        flyer.position = plantPoint
        flyer.zPosition = 3
        addChild(flyer)

        // 第一拍：顶端开出第一朵花（弹出 + 轻微上顶）。花头位置在茎顶下方 12pt——
        // 再往上会顶进词牌下缘，盖住孩子正要读的下一个词
        let head = flyer.childNode(withName: "flyerHead") ?? SKNode()
        head.run(.sequence([
            .group([.scale(to: 1.12, duration: 0.16), .moveBy(x: 0, y: 3, duration: 0.16)]),
            .scale(to: 1.0, duration: 0.1),
        ]), withKey: "flyerBloom")

        // 第二拍：稍顿 → 向花坛方向跃起 → 弧线落向槽位，途中缩到畦里花的尺度
        flyer.run(.sequence([
            .wait(forDuration: 0.12),
            .moveBy(x: 26, y: 6, duration: 0.16),
            .group([
                .move(to: destination, duration: 0.3),
                .scale(to: bedFlowerScale * 1.3, duration: 0.3),
            ]),
        ]), withKey: "flyerArc\(bloomCount)")

        // 落地时刻才换下被循环占位的旧花，不当着孩子的面凭空消失
        let arrival: SKNode? = plantedFlowers.indices.contains(slot) ? plantedFlowers[slot] : nil
        let flower = makeFlower()
        flower.isHidden = true
        flower.position = destination
        // 必须高于地面（z 0）又低于角色（z 1+），否则真花被草地盖住看不见
        flower.zPosition = 0.5
        flower.setScale(bedFlowerScale)
        if plantedFlowers.indices.contains(slot) {
            plantedFlowers[slot] = flower
        } else {
            plantedFlowers.append(flower)
        }
        addChild(flower)

        // 第三拍（落地）：替身淡出、真花现身 + 星光 + "+1 🌸"（奖励跟着战利品走）。
        // 与起飞拍同拍长（0.58s）：花要快点安家，孩子已经在打下一个词了
        run(.sequence([
            .wait(forDuration: 0.58),
            .run { [weak self] in
                guard let self else { return }
                arrival?.removeFromParent()
                flyer.run(.sequence([.fadeAlpha(to: 0, duration: 0.1), .removeFromParent()]))
                flower.isHidden = false
                flower.setScale(self.bedFlowerScale * 0.4)
                let settle = SKAction.scale(to: self.bedFlowerScale, duration: 0.28)
                settle.timingMode = .easeOut
                flower.run(settle)
                self.burstStars(at: CGPoint(x: destination.x, y: destination.y + 24), count: 6)
                self.rewardText("+1 🌸", at: CGPoint(x: destination.x, y: destination.y + 52), fontSize: 20)
            },
        ]), withKey: "flowerLanding\(bloomCount)")
    }

    /// 词分飘字等花落进畦再从花上起飞——孩子先看见"花安家"，再看见"涨分"
    override func presentWordScore(_ delta: Int) {
        guard scoreboard != nil else { return }
        let slot = (bloomCount - 1) % bedCapacity
        let point = bedPoints[slot]
        run(.wait(forDuration: 0.6)) { [weak self] in
            guard let self else { return }
            self.flyScoreText("+\(delta)", from: CGPoint(x: point.x, y: point.y + 52),
                              to: self.scoreHudCenter)
        }
    }

    // MARK: 花坛（会话内积累）

    /// 花头（5 瓣环形 + 花心，原点在花心）：畦里真花与飞行替身共用同一套造型，
    /// 不再各画各的（旧十字幽灵与真花不同构，看起来像个加号）
    private func makeFlowerHead() -> SKNode {
        let head = SKNode()
        let palette = petalPalettes.randomElement()!
        for i in 0..<5 {
            let angle = CGFloat(i) / 5 * 2 * .pi
            let petal = SKShapeNode(ellipseOf: CGSize(width: 14, height: 10))
            petal.fillColor = palette.0
            petal.strokeColor = GameArt.outline(palette.0)
            petal.lineWidth = 1.5
            petal.position = CGPoint(x: cos(angle) * 9, y: sin(angle) * 9)
            petal.zRotation = angle
            head.addChild(petal)
        }
        let core = SKShapeNode(circleOfRadius: 5.5)
        core.fillColor = palette.1
        core.strokeColor = GameArt.outline(palette.1)
        core.lineWidth = 1.5
        head.addChild(core)
        return head
    }

    /// 一朵真花：茎 + 叶 + 随机配色花头（程序化矢量，与全局画风一致）
    private func makeFlower() -> SKNode {
        let flower = SKNode()
        let stem = SKShapeNode(rectOf: CGSize(width: 4.5, height: 26), cornerRadius: 2)
        stem.fillColor = SKColor(red: 0.44, green: 0.66, blue: 0.38, alpha: 1)
        stem.strokeColor = .clear
        stem.position = CGPoint(x: 0, y: -6)
        flower.addChild(stem)
        let leaf = SKShapeNode(ellipseOf: CGSize(width: 11, height: 5))
        leaf.fillColor = SKColor(red: 0.50, green: 0.74, blue: 0.42, alpha: 1)
        leaf.strokeColor = .clear
        leaf.position = CGPoint(x: -5, y: -8)
        leaf.zRotation = 0.5
        flower.addChild(leaf)
        let head = makeFlowerHead()
        head.position = CGPoint(x: 0, y: 12)
        flower.addChild(head)
        return flower
    }

    /// 飞行替身：与练习苗同规格的整株（满高茎 + 双叶），顶端预置一朵待绽的花头。
    /// 状态苗退场当帧替身在原地顶上，视觉无缝
    private func makeFlyer() -> SKNode {
        let plant = SKNode()
        let stem = SKShapeNode(rectOf: CGSize(width: 10, height: maxStemHeight), cornerRadius: 5)
        stem.fillColor = stemBody.fillColor
        stem.strokeColor = stemBody.strokeColor
        stem.lineWidth = stemBody.lineWidth
        stem.position = CGPoint(x: 0, y: maxStemHeight / 2)
        plant.addChild(stem)
        let leafL = SKShapeNode(ellipseOf: CGSize(width: 32, height: 14))
        leafL.fillColor = leafLeft.fillColor
        leafL.strokeColor = GameArt.outline(leafL.fillColor)
        leafL.lineWidth = 2
        leafL.position = CGPoint(x: -16, y: maxStemHeight * 0.55)
        leafL.zRotation = 0.5
        plant.addChild(leafL)
        let leafR = SKShapeNode(ellipseOf: CGSize(width: 32, height: 14))
        leafR.fillColor = leafRight.fillColor
        leafR.strokeColor = GameArt.outline(leafR.fillColor)
        leafR.lineWidth = 2
        leafR.position = CGPoint(x: 16, y: maxStemHeight * 0.72)
        leafR.zRotation = -0.5
        plant.addChild(leafR)
        let head = makeFlowerHead()
        head.name = "flyerHead"
        // 茎顶下方 12pt：满高茎的茎顶离词牌下缘只剩 13pt，花头再高就会盖住词面
        head.position = CGPoint(x: 0, y: maxStemHeight - 12)
        head.setScale(0.2)
        plant.addChild(head)
        return plant
    }

    /// 结算文案与事实一致：花坛容量=本课词数，打满一课才配得上"开满"
    override func celebrationText() -> String {
        bloomCount >= bedCapacity ? "🌻 花园开满啦！" : "🌻 收获 \(bloomCount) 朵花！"
    }

    /// 结算层徽标：种下几朵花是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "leaf.fill", text: "开出 \(bloomCount) 朵花")
    }

    /// 得分 HUD 让出中轴：词牌才是这局的主角（0.46w 主轴），得分+连击移到左上象限，
    /// 词牌正上方留白。太阳退居角落，淡晕被胶囊（z 21）压住无碍
    override var scoreHudCenter: CGPoint {
        CGPoint(x: max(96, size.width * 0.22), y: size.height - 34)
    }

    /// 连击喝彩换花园语系：倍率到档的 ×2/×3 播报必须保留（角标只承担计数，
    /// 倍率语义在这里讲清），但"火力全开"的战斗腔换成浇水养花的比喻
    override func comboShoutText(for streak: Int) -> String {
        switch streak {
        case 20: return "连浇 20 次！阳光加倍 ×2"
        case 50: return "连浇 50 次！雨露充足 ×3"
        default:
            let messages = ["浇得真勤！", "水灵灵！", "苗苗开心！", "阳光满满！", "长势喜人！"]
            return "×\(streak) " + messages[min(streak / 5 - 1, messages.count - 1)]
        }
    }
}
