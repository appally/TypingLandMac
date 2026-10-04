import Foundation
import SpriteKit
import TypeStarCore

/// 「星雀振翅」：Typesy clumsy-bird 模型移植——**击键即扑翼**。
/// 每打对当前词的一个字符，星雀获得一次向上的扑翼冲量（速度直接置为上抛，
/// 与 clumsy-bird 的 y-72 tween + 重力清零等价）；打错不扣血，惩罚就是
/// 「这一下没有升力」；不打则重力持续累积下坠。风门（星环）横向掠过，
/// 穿过时在环心带内加穿门数。落地/顶棚不判负——弹起继续飞（无失败设计）。
///
/// 这是本项目第一个连续物理场景：位移由 `update(_:)` 的速度积分产生，
/// 事件只改变速度，不再确定性摆放。基类「状态当帧落定」的纪律保持不变：
/// 冲量、弹起、穿门计数都在事件/物理步内同步结算，动画全是替身。
final class StarFlapScene: TypingGameScene {

    // MARK: 物理参数（clumsy-bird 数值体系的 pt/s 换算）

    /// 重力加速度（pt/s²，负值向下）
    private let gravity: CGFloat = -430
    /// 一次扑翼获得的上抛速度
    private let flapVelocity: CGFloat = 250
    /// 星雀固定横坐标（世界向左滚动，雀不动）
    private var birdX: CGFloat { size.width * 0.26 }

    private var birdNode = SKNode()
    private var wingNode = SKShapeNode()
    private var wordCardContainer = SKNode()
    private var wordCard = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")

    /// 垂直速度（pt/s）。唯一连续状态，只在 update 的积分与事件冲量处改变
    private var velY: CGFloat = 0
    /// 俯仰角（速度映射的平滑值）。与摇晃分开记账：两者曾同写 zRotation，
    /// SKAction 的 rotate 会被俯仰 lerp 每帧拉回，歪头反馈被吃掉一半
    private var pitch: CGFloat = 0
    /// 打错摇晃的阻尼弹簧（角偏移/角速度），叠加在俯仰之上
    private var wobbleAngle: CGFloat = 0
    private var wobbleVel: CGFloat = 0
    /// 上一物理帧时刻（算 dt 用）
    private var lastTime: TimeInterval = 0
    /// 飞行中（bootstrap 后、sessionCompleted 前）；物理循环只认它
    private var flying = false
    /// 穿门数
    private var ringCount = 0
    /// 在场风门（替身化：只做判定与滚动，无生命周期回调）
    private var gates: [(node: SKNode, gapY: CGFloat, counted: Bool)] = []
    /// 视差云（speed = 相对风门滚动的比例）。两门之间世界不再静止
    private var clouds: [(node: SKNode, speed: CGFloat)] = []
    /// 云地板/顶棚的装饰云（替身）：随世界滚动 + 出左缘从右缘回场。
    /// 云条本身均匀无特征，近景的滚动错觉全靠这几朵云——此前星门在滚、
    /// 脚下云纹丝不动，「飞行」在最近的表面层断档
    private var floorPuffs: [SKNode] = []
    private var ceilingPuffs: [SKNode] = []
    /// 装饰云滚动速度（占风门滚动比例）：地板是最近的表面，滚得最快
    private let floorPuffSpeed: CGFloat = 0.85
    private let ceilingPuffSpeed: CGFloat = 0.45
    /// 本局是否已弹过首门教学提示（每局一次，重启重弹）
    private var gateHintShown = false
    /// 下一道风门出现倒计时（秒）
    private var nextGateIn: TimeInterval = 1.2
    /// 风门生成间隔（每道 ×0.97 递减，Typesy 波次公式；起步 2.4s，下限 0.9s）
    private var gateInterval: TimeInterval = 2.4

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = SKColor(red: 0.55, green: 0.78, blue: 0.94, alpha: 1)
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "canyonSky", opacity: 0.7)
        if let backdrop { addChild(backdrop) }
        GameArt.sky(in: size, top: SKColor(red: 0.42, green: 0.68, blue: 0.92, alpha: 1),
                    bottom: SKColor(red: 0.86, green: 0.94, blue: 0.98, alpha: 1),
                    parent: self)
        GameArt.starField(in: size, count: 14, parent: self, seed: 7)
        buildClouds()
        buildCloudFloor()
        buildBird()
        buildWordCard()
        configureScoreboard(kind: .starFlap)
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -10 垫底）
    private var backdrop: SKSpriteNode?

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        GameArt.relayoutSky(in: self)
        layoutWordCard()
        birdNode.position.x = birdX
        // 云地板按宽度铺，缩放后重铺；视差云靠环绕滚动自适应，无需重排
        buildCloudFloor()
        layoutGates(oldWidth: oldSize.width)
    }

    // MARK: 场景搭建

    private func buildBird() {
        // 身体：圆润的星雀（奶油底 + 橙喙 + 贴纸描边，与 GameArt 语义一致）
        let body = SKShapeNode(path: TypingGameScene.starPath(radius: 17))
        body.fillColor = SKColor(red: 1.0, green: 0.85, blue: 0.35, alpha: 1)
        body.strokeColor = SKColor(red: 0.92, green: 0.62, blue: 0.18, alpha: 1)
        body.lineWidth = 2.5
        birdNode.addChild(body)
        // 眼睛
        let eye = SKShapeNode(circleOfRadius: 4)
        eye.fillColor = .white
        eye.strokeColor = SKColor(white: 0.2, alpha: 0.6)
        eye.lineWidth = 1.5
        eye.position = CGPoint(x: 8, y: 6)
        birdNode.addChild(eye)
        let pupil = SKShapeNode(circleOfRadius: 1.8)
        pupil.fillColor = SKColor(white: 0.15, alpha: 1)
        pupil.strokeColor = .clear
        pupil.position = CGPoint(x: 9.5, y: 6)
        birdNode.addChild(pupil)
        // 喙
        let beak = SKShapeNode(path: {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 14, y: 0))
            p.addLine(to: CGPoint(x: 26, y: -3))
            p.addLine(to: CGPoint(x: 14, y: -6))
            p.closeSubpath()
            return p
        }())
        beak.fillColor = SKColor(red: 0.98, green: 0.55, blue: 0.20, alpha: 1)
        beak.strokeColor = .clear
        birdNode.addChild(beak)
        // 翅膀（扑翼时快速上下拍一下）
        wingNode = SKShapeNode(ellipseOf: CGSize(width: 20, height: 10))
        wingNode.fillColor = SKColor(red: 1.0, green: 0.72, blue: 0.28, alpha: 1)
        wingNode.strokeColor = SKColor(red: 0.92, green: 0.62, blue: 0.18, alpha: 1)
        wingNode.lineWidth = 2
        wingNode.position = CGPoint(x: -6, y: 2)
        birdNode.addChild(wingNode)
        // 尾羽
        let tail = SKShapeNode(rectOf: CGSize(width: 12, height: 5), cornerRadius: 2.5)
        tail.fillColor = SKColor(red: 0.95, green: 0.62, blue: 0.20, alpha: 1)
        tail.strokeColor = .clear
        tail.position = CGPoint(x: -17, y: 0)
        birdNode.addChild(tail)
        // 表情层：腮红 + 额头高光。纯金黄身体飞过白云时糊成一团暖色，
        // 一粒白高光找回体积感，腮红给孩子「活的」亲切感（云朵同款 glint 工艺）
        let blush = SKShapeNode(circleOfRadius: 2.2)
        blush.fillColor = SKColor(red: 0.99, green: 0.55, blue: 0.42, alpha: 0.65)
        blush.strokeColor = .clear
        blush.position = CGPoint(x: 6, y: -0.5)
        birdNode.addChild(blush)
        let glint = SKShapeNode(ellipseOf: CGSize(width: 7, height: 3.5))
        glint.fillColor = SKColor(white: 1, alpha: 0.85)
        glint.strokeColor = .clear
        glint.position = CGPoint(x: -3, y: 10)
        glint.zRotation = -0.5
        birdNode.addChild(glint)

        birdNode.position = CGPoint(x: birdX, y: size.height * 0.5)
        birdNode.zPosition = 5
        addChild(birdNode)
    }

    private func buildWordCard() {
        let (container, card, label) = GameArt.makeWordCard()
        wordCardContainer = container
        wordCard = card
        wordLabel = label
        // 词卡压在风门之上（风门 zPosition 3）：当前词是孩子最重要的阅读锚点，
        // 滚动的门从它身后过，不遮字
        wordCardContainer.zPosition = 6
        addChild(wordCardContainer)
        layoutWordCard()
    }

    private func layoutWordCard() {
        wordCardContainer.position = CGPoint(x: size.width / 2, y: size.height - 86)
    }

    // MARK: 云层与云地板

    /// 两层视差云：风门间隔的空窗期里世界也在动，「飞行」错觉不再断档。
    /// 远层慢而淡、近层快而实，全是替身——滚出左缘就从右缘回场
    private func buildClouds() {
        let layers: [(y: CGFloat, scale: CGFloat, speed: CGFloat, count: Int, alpha: CGFloat)] = [
            (0.80, 0.85, 0.30, 3, 0.65),   // 远层
            (0.52, 1.15, 0.55, 2, 0.95),   // 近层
        ]
        for layer in layers {
            for i in 0..<layer.count {
                let cloud = GameArt.cloudNode(scale: layer.scale)
                cloud.alpha = layer.alpha
                cloud.zPosition = 1
                let spread = size.width / CGFloat(layer.count)
                cloud.position = CGPoint(
                    x: spread * (CGFloat(i) + 0.5) + CGFloat.random(in: -30...30),
                    y: size.height * layer.y + CGFloat.random(in: -16...16))
                addChild(cloud)
                clouds.append((cloud, layer.speed))
            }
        }
    }

    /// 云地板/云顶棚：把两个不可见的弹跳面变成看得见的云——下坠到底
    /// 「落在云上弹一下」有落点可读，撞顶也不再是撞空气。
    /// zPosition 4：风门(3)从云后过、星雀(5)在云前飞
    private func buildCloudFloor() {
        childNode(withName: "cloudFloor")?.removeFromParent()
        childNode(withName: "cloudCeiling")?.removeFromParent()
        floorPuffs.removeAll()
        ceilingPuffs.removeAll()
        guard size.width > 1 else { return }

        let floorClouds = SKNode()
        floorClouds.name = "cloudFloor"
        floorClouds.zPosition = 4
        let band = SKShapeNode(rectOf: CGSize(width: size.width + 120, height: 66), cornerRadius: 33)
        // 暖白云条：纯白 0.95 在水彩天空下读作「一条硬白杠」，收进词卡的
        // 奶油色系（同 cardFill 色相）让整屏暖色词汇统一
        band.fillColor = SKColor(red: 1.0, green: 0.985, blue: 0.95, alpha: 0.96)
        band.strokeColor = SKColor(red: 0.72, green: 0.80, blue: 0.88, alpha: 1)
        band.lineWidth = 2.5
        band.position = CGPoint(x: size.width / 2, y: 6)
        floorClouds.addChild(band)
        for i in 0..<4 {
            let puff = GameArt.cloudNode(scale: 0.8)
            puff.position = CGPoint(x: size.width * (0.14 + 0.24 * CGFloat(i)), y: 36)
            floorClouds.addChild(puff)
            floorPuffs.append(puff)
        }
        addChild(floorClouds)

        let ceilingClouds = SKNode()
        ceilingClouds.name = "cloudCeiling"
        ceilingClouds.zPosition = 4
        for fraction in [0.16, 0.5, 0.84] {
            let puff = GameArt.cloudNode(scale: 0.7)
            puff.alpha = 0.9
            puff.position = CGPoint(x: size.width * fraction + CGFloat.random(in: -20...20),
                                    y: size.height - 16)
            ceilingClouds.addChild(puff)
            ceilingPuffs.append(puff)
        }
        addChild(ceilingClouds)
    }

    // MARK: 风门

    /// 造一道风门：上下两簇星点 + 中间的环心带（替身，无碰撞体）
    private func spawnGate() {
        // 头几帧场景可能还没到设计尺寸（如离屏渲染先 update 后布局），
        // 上下界按比例取并夹住顺序，绝不构造倒挂区间
        let inset = min(96, size.height * 0.28)
        let range = inset...max(inset + 1, size.height - inset)
        // 节奏对齐生成：八成门开在星雀当前高度 ±48pt 内——跟着节奏打字就能
        // 穿门，「漏门」明确归因于停手/断节奏（奖励映射到打字稳定性而非运气，
        // 随机高度孩子既够不着也读不懂）；两成全随机保留意外感。
        // 高度永远夹在屏内，绝不出现「够不着」的门
        let gapY: CGFloat
        if Double.random(in: 0..<1) < 0.8 {
            gapY = min(max(birdNode.position.y + CGFloat.random(in: -48...48),
                           range.lowerBound), range.upperBound)
        } else {
            gapY = CGFloat.random(in: range)
        }
        let node = SKNode()
        node.name = "gate"
        // 环心带：一道发光的「星门」——底层径向光晕、暖色胶囊、内核再亮一档
        // （叠出门洞的纵深）、双层描边（细实线定形 + 宽淡线发光），呼吸脉动照旧。
        // 旧版只是一张 0.28 透明度的胶囊，压在深色岩壁上成了灰蓝的「空占位框」，
        // 门户感全靠想象；发光体的空气感必须靠衰减光晕，纯色圆做不到
        let glow = GameArt.glowSprite(diameter: 150,
                                      color: SKColor(red: 1.0, green: 0.87, blue: 0.48, alpha: 0.5))
        glow.size = CGSize(width: 150, height: 190)  // 拉成椭圆包住门洞
        glow.alpha = 0.8
        node.addChild(glow)
        let band = SKShapeNode(rectOf: CGSize(width: 64, height: 110), cornerRadius: 32)
        band.fillColor = SKColor(red: 1.0, green: 0.96, blue: 0.80, alpha: 0.30)
        band.strokeColor = SKColor(red: 1.0, green: 0.80, blue: 0.34, alpha: 0.95)
        band.lineWidth = 3
        // 内核：小一号胶囊叠出「中心更亮」，门洞不再是一张平纸
        let core = SKShapeNode(rectOf: CGSize(width: 44, height: 88), cornerRadius: 22)
        core.fillColor = SKColor(red: 1.0, green: 0.97, blue: 0.86, alpha: 0.34)
        core.strokeColor = .clear
        band.addChild(core)
        // 外圈光边：宽而淡的同色描边包住细实线，边缘也在「发光」
        let halo = SKShapeNode(rectOf: CGSize(width: 64, height: 110), cornerRadius: 32)
        halo.fillColor = .clear
        halo.strokeColor = SKColor(red: 1.0, green: 0.82, blue: 0.38, alpha: 0.28)
        halo.lineWidth = 8
        band.addChild(halo)
        // 门心三粒错峰闪烁的小星：门是「活」的，不是画上去的框
        for (dx, dy, delay) in [(-10.0, 20.0, 0.0), (9.0, -4.0, 0.5), (-5.0, -26.0, 1.0)] {
            let spark = SKShapeNode(path: TypingGameScene.starPath(radius: 4.5))
            spark.fillColor = SKColor(white: 1, alpha: 0.95)
            spark.strokeColor = .clear
            spark.position = CGPoint(x: dx, y: dy)
            spark.run(.repeatForever(.sequence([
                .wait(forDuration: delay),
                .fadeAlpha(to: 0.15, duration: 0.7),
                .fadeAlpha(to: 0.95, duration: 0.7),
            ])))
            band.addChild(spark)
        }
        band.alpha = 0.75
        band.run(.repeatForever(.sequence([
            .fadeAlpha(to: 1, duration: 0.85),
            .fadeAlpha(to: 0.75, duration: 0.85),
        ])))
        node.addChild(band)
        // 带上下各一串小星（视觉把「门」撑出来），轻微浮动避免呆板
        for dy: CGFloat in [-77.0, 77.0] {
            let deco = SKShapeNode(path: TypingGameScene.starPath(radius: 8))
            deco.fillColor = SKColor(red: 1.0, green: 0.82, blue: 0.35, alpha: 0.9)
            deco.strokeColor = .clear
            deco.position = CGPoint(x: 0, y: dy)
            let bob = dy < 0 ? 0.8 : 0.65
            deco.run(.repeatForever(.sequence([
                .moveBy(x: 0, y: 4, duration: bob),
                .moveBy(x: 0, y: -4, duration: bob),
            ])))
            node.addChild(deco)
        }
        // 首道门的一次性教学提示：门是什么、穿了有什么（此后不再打扰）。
        // 挂在门的背屏侧：低半屏的门提示在上，高半屏的在下，都不出屏
        if !gateHintShown {
            gateHintShown = true
            let hint = TypingGameScene.floatingLabel("穿过星门 +20", fontSize: 14,
                                                     color: SKColor(red: 0.88, green: 0.52, blue: 0.12, alpha: 1),
                                                     strokeWidth: -2.5)
            hint.position = CGPoint(x: 0, y: gapY < size.height * 0.5 ? 100 : -100)
            node.addChild(hint)
            hint.run(.sequence([.wait(forDuration: 2.4),
                                .fadeAlpha(to: 0, duration: 0.5),
                                .removeFromParent()]))
        }
        node.position = CGPoint(x: size.width + 60, y: gapY)
        node.zPosition = 3
        addChild(node)
        gates.append((node, gapY: gapY, counted: false))
    }

    /// 尺寸变化时重排屏外门：屏外队列按「与右缘的相对距离」等比平移，
    /// 不再把所有门 snap 到同一点（会叠成一摞）；原本在屏内、被缩窗挤出
    /// 门外的门保持原位，继续向左滚自然入场
    private func layoutGates(oldWidth: CGFloat) {
        guard oldWidth > 1 else { return }
        for gate in gates {
            let x = gate.node.position.x
            if x > oldWidth, x > size.width {
                gate.node.position.x = size.width + (x - oldWidth)
            }
        }
    }

    // MARK: 物理循环

    override func update(_ currentTime: TimeInterval) {
        super.update(currentTime)
        guard flying, !finished, size.height > 160 else { return }
        // 首帧只记时间不积分（dt 无基线）
        if lastTime == 0 { lastTime = currentTime; return }
        // dt 夹到 1/30：切走再回来的一帧长 dt 会把雀瞬移出屏
        let dt = min(currentTime - lastTime, 1.0 / 30.0)
        lastTime = currentTime

        velY += gravity * CGFloat(dt)
        var y = birdNode.position.y + velY * CGFloat(dt)

        // 地板/顶棚：弹起，不判负（下坠到底 = 落在云上弹一下）
        let floor: CGFloat = 46, ceiling = size.height - 58
        if y <= floor {
            y = floor
            velY = 150            // 弹起：永远有下一口气
            puffAt(CGPoint(x: birdX - 14, y: floor + 10), color: SKColor(white: 1, alpha: 0.8))
        } else if y >= ceiling {
            y = ceiling
            velY = -60
            // 顶棚反馈与地板对称。撞顶的是「打得太快」的好表现，只给云絮、
            // 不给惩罚性的声音（此前地板弹起有 puff、顶棚静默，快≈被撞头）
            puffAt(CGPoint(x: birdX - 14, y: ceiling - 12), color: SKColor(white: 1, alpha: 0.8))
        }
        birdNode.position = CGPoint(x: birdX, y: y)
        // 姿态：速度映射俯仰角（上抛抬头、下坠俯冲），扑翼的「手感」来源；
        // 摇晃是独立阻尼弹簧，结果叠加在俯仰上
        let targetPitch = max(-0.7, min(0.9, velY / 380))
        pitch += (targetPitch - pitch) * min(1, CGFloat(dt) * 10)
        wobbleVel += (-wobbleAngle * 160 - wobbleVel * 8) * CGFloat(dt)
        wobbleAngle += wobbleVel * CGFloat(dt)
        birdNode.zRotation = pitch + wobbleAngle

        // 风门滚动与穿门判定
        let scroll = 118 * CGFloat(dt)
        for i in gates.indices {
            gates[i].node.position.x -= scroll
            let gx = gates[i].node.position.x
            if !gates[i].counted, gx < birdX {
                gates[i].counted = true
                if abs(birdNode.position.y - gates[i].gapY) < 62 {
                    ringCount += 1
                    scoreBonus(20)
                    // 穿门是本场景的签名时刻，反馈必须齐：专属音效 + 门边 +20
                    // 飘字 + 星星迸发。此前只有星星爆点——最亮的一幕最安静，
                    // 而「穿风门」的 whoosh 反而挂在了词完成事件上（语义错位）
                    SoundEngine.shared.play(.gatePass)
                    rewardText("+20", at: CGPoint(x: gates[i].node.position.x + 48,
                                                  y: gates[i].node.position.y), fontSize: 18)
                    burstStars(at: gates[i].node.position, count: 8, spread: 34)
                    portalRipple(at: gates[i].node.position)
                    gates[i].node.run(.sequence([
                        .group([.scale(to: 1.25, duration: 0.12), .fadeAlpha(to: 0.35, duration: 0.2)]),
                        .removeFromParent(),
                    ]))
                }
            }
        }
        gates.removeAll { $0.node.position.x < -80 }

        // 视差云滚动：远层慢、近层快，滚出左缘从右缘回场
        for cloud in clouds {
            cloud.node.position.x -= scroll * cloud.speed
            if cloud.node.position.x < -90 { cloud.node.position.x = size.width + 90 }
        }

        // 云地板/顶棚装饰云跟进：同速平移车距不变，wrap 只是位置回绕。
        // 地板最近滚得最快，顶棚远一档——三层视差(门1.0/云0.3-0.55/地板0.85)
        let floorPeriod = size.width + 120
        for puff in floorPuffs {
            puff.position.x -= scroll * floorPuffSpeed
            if puff.position.x < -110 { puff.position.x += floorPeriod }
        }
        let ceilingPeriod = size.width + 180
        for puff in ceilingPuffs {
            puff.position.x -= scroll * ceilingPuffSpeed
            if puff.position.x < -90 { puff.position.x += ceilingPeriod }
        }

        nextGateIn -= dt
        if nextGateIn <= 0 {
            spawnGate()
            nextGateIn = gateInterval
            gateInterval = max(0.9, gateInterval * 0.97)
        }
    }

    /// 扑翼的尾流粒子（替身）
    private func puffAt(_ point: CGPoint, color: SKColor) {
        for _ in 0..<3 {
            let puff = SKShapeNode(circleOfRadius: CGFloat.random(in: 3...6))
            puff.fillColor = color
            puff.strokeColor = .clear
            puff.position = point
            puff.zPosition = 2
            addChild(puff)
            puff.run(.sequence([
                .group([.moveBy(x: CGFloat.random(in: (-30)...(-10)), y: CGFloat.random(in: -8...14), duration: 0.4),
                        .fadeAlpha(to: 0, duration: 0.4)]),
                .removeFromParent(),
            ]))
        }
    }

    /// 穿门余韵：一道金环从门心荡开。门本体 scale+fade 退场太快，「通过」的
    /// 空间感还没成形就没了——金环接棒把门洞放大消散，穿过的一下更「空灵」
    private func portalRipple(at point: CGPoint) {
        let ring = SKShapeNode(circleOfRadius: 26)
        ring.fillColor = .clear
        ring.strokeColor = SKColor(red: 1.0, green: 0.84, blue: 0.40, alpha: 0.9)
        ring.lineWidth = 3.5
        ring.position = point
        ring.zPosition = 3
        addChild(ring)
        let expand = SKAction.scale(to: 2.3, duration: 0.38)
        expand.timingMode = .easeOut
        ring.run(.sequence([
            .group([expand, .fadeAlpha(to: 0, duration: 0.38)]),
            .removeFromParent(),
        ]))
    }

    // MARK: 表现钩子

    override func resetGame() {
        flying = true
        velY = 120
        ringCount = 0
        lastTime = 0
        nextGateIn = 1.2
        gateHintShown = false
        gates.forEach { $0.node.removeFromParent() }
        gates.removeAll()
        birdNode.position = CGPoint(x: birdX, y: size.height * 0.5)
        pitch = 0
        wobbleAngle = 0
        wobbleVel = 0
        birdNode.zRotation = 0
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        // 字母是主角：字号给足，例句级长词才收缩防溢出卡片
        let fontSize: CGFloat = unit.count > 14 ? 19 : (unit.count > 8 ? 24 : 30)
        GameArt.layoutWordCard(wordCard, label: wordLabel,
                               unit: unit, typed: typed, fontSize: fontSize,
                               height: 44, minWidth: 92)
        if isNew { popIn(wordCardContainer) }
    }

    /// 封面姿势：放大的星雀仰头朝门飞、一道放大的星门在右前方——
    /// 「跟着节奏穿过星门」。词牌、顶棚让位，视差云推到两缘把飞行走廊清空
    /// （GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        birdNode.setScale(1.5)
        birdNode.position = CGPoint(x: size.width * 0.30, y: size.height * 0.44)
        birdNode.zRotation = 0.35
        let gate = makeCoverGate(gapY: size.height * 0.52, x: size.width * 0.62)
        gate.setScale(1.15)
        addChild(gate)
        wordCardContainer.isHidden = true
        childNode(withName: "cloudCeiling")?.isHidden = true
        for (i, entry) in clouds.enumerated() {
            entry.node.position.x = i.isMultiple(of: 2) ? size.width * 0.08 : size.width * 0.92
        }
    }

    /// 封面专用静态星门（spawnGate 的确定性版）：固定高度、无教学提示、
    /// 不进 gates 队列——封面没有游戏循环，只取门的形。造型与 spawnGate
    /// 同构（光晕 + 内核 + 光边），封面和实战看到的是同一道门
    private func makeCoverGate(gapY: CGFloat, x: CGFloat) -> SKNode {
        let node = SKNode()
        node.name = "gate"
        let glow = GameArt.glowSprite(diameter: 150,
                                      color: SKColor(red: 1.0, green: 0.87, blue: 0.48, alpha: 0.5))
        glow.size = CGSize(width: 150, height: 190)  // 拉成椭圆包住门洞
        node.addChild(glow)
        let band = SKShapeNode(rectOf: CGSize(width: 64, height: 110), cornerRadius: 32)
        band.fillColor = SKColor(red: 1.0, green: 0.96, blue: 0.80, alpha: 0.30)
        band.strokeColor = SKColor(red: 1.0, green: 0.80, blue: 0.34, alpha: 0.95)
        band.lineWidth = 3
        let core = SKShapeNode(rectOf: CGSize(width: 44, height: 88), cornerRadius: 22)
        core.fillColor = SKColor(red: 1.0, green: 0.97, blue: 0.86, alpha: 0.34)
        core.strokeColor = .clear
        band.addChild(core)
        let halo = SKShapeNode(rectOf: CGSize(width: 64, height: 110), cornerRadius: 32)
        halo.fillColor = .clear
        halo.strokeColor = SKColor(red: 1.0, green: 0.82, blue: 0.38, alpha: 0.28)
        halo.lineWidth = 8
        band.addChild(halo)
        band.alpha = 0.9
        node.addChild(band)
        for dy: CGFloat in [-77.0, 77.0] {
            let deco = SKShapeNode(path: TypingGameScene.starPath(radius: 8))
            deco.fillColor = SKColor(red: 1.0, green: 0.82, blue: 0.35, alpha: 0.9)
            deco.strokeColor = .clear
            deco.position = CGPoint(x: 0, y: dy)
            node.addChild(deco)
        }
        node.position = CGPoint(x: x, y: gapY)
        node.zPosition = 3
        return node
    }

    override func onCorrect() {
        // 击键=扑翼：速度直接置上抛（clumsy-bird 重力清零 + 固定冲量的合一体）
        velY = flapVelocity
        // 翅膀拍一下 + 身体挤压
        wingNode.removeAction(forKey: "flap")
        wingNode.run(.sequence([
            .rotate(toAngle: -0.9, duration: 0.06),
            .rotate(toAngle: 0.35, duration: 0.10),
        ]), withKey: "flap")
        squashPulse(birdNode, amount: 0.12, withKey: "birdPulse")
        puffAt(CGPoint(x: birdX - 20, y: birdNode.position.y), color: SKColor(white: 1, alpha: 0.7))
        // 连击喝彩（内部自带 %5==0 门控，5/10/15…各一次；倍率到档的 ×2/×3
        // 播报也在这里承担）。雀贴顶时文字会被上缘裁掉，先把锚点收进屏内
        //（comboShout 内部还要上移 52pt）
        comboShout(streak: streak, at: CGPoint(x: birdNode.position.x,
                                               y: min(birdNode.position.y, size.height - 118)))
    }

    /// 得分飘字从星雀位置起飞（鸟在左 1/4 处，默认屏中央锚点会断开因果）
    override var wordScoreAnchor: CGPoint { birdNode.position }

    override func onWrong() {
        // 打错：不罚物理，只给「漏拍」的视觉——弹簧摇晃一下 + 红闪。
        // 冲量取值按 ω=√160 折算，峰值约 0.25rad（约 14°），一拍半内衰减归零
        wobbleVel += 3.5
        flash(SKColor(red: 1, green: 0.3, blue: 0.25, alpha: 1), peak: 0.10, duration: 0.16)
    }

    /// 词分飘字带出「词成」语义：数字因果与词完成的庆祝合并成一条信息。
    /// 此前 +词成! 与 +N 在同帧同区域叠两组飘字，反馈预算超支
    override func presentWordScore(_ delta: Int) {
        flyScoreText("打完一词 +\(delta)", from: wordScoreAnchor, to: scoreHudCenter)
    }

    override func onUnitCompleted() {
        // 打完整个词：一阵顺风（额外升力）。庆祝交给「+N 词成!」飘字与星星，
        // 不再另发一组文字
        velY += 90
        burstStars(at: birdNode.position, count: 8)
    }

    override func onSessionCompleted() {
        flying = false
    }

    /// 结算层徽标：穿门数随场景一起消失太可惜——这是星雀局的招牌成绩
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "bird.fill", text: "穿过 \(ringCount) 座星门")
    }

    override func celebrationText() -> String { "🐦 星雀凯旋！" }
}
