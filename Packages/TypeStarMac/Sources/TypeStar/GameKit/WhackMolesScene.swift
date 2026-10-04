import Foundation
import SpriteKit
import TypeStarCore

/// 「打地鼠」：地鼠举着当前词从草地洞口弹出，打对一键锤子敲一下，
/// 打完整词地鼠缩回洞里、本次词分从头顶飞向得分胶囊；打错锤子敲在旁边
/// 草地上溅起草屑、地鼠左右扭动嘲笑、词卡红环示警。
/// 软计时：停留过久地鼠先小幅下探预告，然后溜进洞里换个洞重弹**同一个词**
/// ——没有任何惩罚，只是把「在它溜走前打完」的原型张力还给打地鼠。
/// 布景：渐变晨空 + 贴纸云 + 双层草坡 + 带前唇的洞口。
final class WhackMolesScene: TypingGameScene {

    private var moleNode = SKNode()        // 锚点：洞口中心（弹跳/换洞定位）
    private var moleFigure = SKNode()      // 呼吸/挤压载体
    private var moleBody = SKShapeNode()
    private var wordCardContainer = SKNode()   // 词卡锚点（clamp/红环都按它定位）
    private var wordCard: SKShapeNode = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var hammerNode = SKNode()
    private var currentHoleIndex = 1

    private var bonkedCount = 0

    private var holePoints: [CGPoint] {
        [0.22, 0.5, 0.78].map { CGPoint(x: size.width * $0, y: groundTop - 46) }
    }

    /// 草地顶缘的 y（洞口、山丘、小花都相对它锚定，resize 全跟着走）
    private var groundTop: CGFloat { size.height * 0.52 }

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .whackMoles)
        // 天空 = 场景底色兜底（布景自铺渐变，离屏快照与 App 内一致）
        backgroundColor = SKColor(red: 0.78, green: 0.91, blue: 0.99, alpha: 1)
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "meadowSky", opacity: 0.8)
        if let backdrop { addChild(backdrop) }
        buildScenery()
        buildMole()
        buildHammer()
        // 布景锚点不依赖 didChangeSize 才首次就位：若视口尺寸恰好等于 init 尺寸，
        // didChangeSize 不触发，花/云/山会留在 (0,0)。resize 后再跑一次也无妨
        //（buildHoles 按名重建，幂等）
        layoutScenery()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -10 垫底）
    private var backdrop: SKSpriteNode?

    override func didChangeSize(_ oldSize: CGSize) {
        // 渐变天空在 init 里按 780×360 设计稿铺死：视口更宽时右侧露出
        // 一条底色竖带（离屏快照实测接缝正好落在 x=780），resize 必须重铺
        GameArt.relayoutSky(in: self)
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        layoutScenery()
        moleNode.position = holePoints[currentHoleIndex]
        // 窗口宽度变化会改变洞位与胶囊带的相对关系，词卡跟着重钳
        if wordCard.path != nil { clampWordCard() }
    }

    // MARK: 场景

    private func buildScenery() {
        GameArt.sky(in: size,
                    top: SKColor(red: 0.52, green: 0.80, blue: 0.96, alpha: 1),
                    bottom: SKColor(red: 0.88, green: 0.96, blue: 1.0, alpha: 1),
                    parent: self)

        let sun = GameArt.sunNode(radius: 24)
        sun.name = "sun"
        sun.zPosition = -18
        addChild(sun)

        for (i, cx) in [0.28, 0.62, 0.86].enumerated() {
            let cloud = GameArt.cloudNode(scale: 0.85 - CGFloat(i) * 0.14)
            cloud.name = "cloud\(i)"
            cloud.zPosition = -14
            let drift = SKAction.sequence([
                .moveBy(x: 20, y: 0, duration: 7 + TimeInterval(i) * 2),
                .moveBy(x: -20, y: 0, duration: 7 + TimeInterval(i) * 2),
            ])
            drift.timingMode = .easeInEaseOut
            cloud.run(.repeatForever(drift))
            addChild(cloud)
        }

        // 远处淡雾山 + 主草坡 + 亮边草尖（三层推出纵深）
        let farHill = GameArt.hillNode(width: size.width * 1.5, height: 240,
                                       fill: SKColor(red: 0.76, green: 0.89, blue: 0.68, alpha: 1))
        farHill.name = "farHill"
        farHill.zPosition = -12
        addChild(farHill)
        layoutGround()
        let rim = SKShapeNode(rectOf: CGSize(width: max(size.width * 1.2, 800) - 12, height: 6), cornerRadius: 3)
        rim.fillColor = SKColor(red: 0.72, green: 0.90, blue: 0.53, alpha: 1)
        rim.strokeColor = .clear
        rim.name = "grassRim"
        rim.zPosition = -9
        addChild(rim)

        // 草坡上的小花
        for (i, (fx, fy, color)) in [(0.12, 0.34, SKColor(red: 0.99, green: 0.80, blue: 0.30, alpha: 1)),
                                     (0.88, 0.38, SKColor(red: 0.98, green: 0.55, blue: 0.62, alpha: 1)),
                                     (0.36, 0.52, SKColor(red: 0.85, green: 0.70, blue: 0.98, alpha: 1))]
            .enumerated() {
            let flower = SKNode()
            flower.name = "flower\(i)"
            flower.zPosition = -8
            for p in 0..<5 {
                let petal = SKShapeNode(circleOfRadius: 4)
                petal.fillColor = color
                petal.strokeColor = .clear
                let a = CGFloat(p) / 5 * .pi * 2
                petal.position = CGPoint(x: cos(a) * 4.5, y: sin(a) * 4.5)
                flower.addChild(petal)
            }
            let center = SKShapeNode(circleOfRadius: 2.8)
            center.fillColor = SKColor(white: 1, alpha: 0.95)
            center.strokeColor = .clear
            flower.addChild(center)
            flower.setScale(1.1)
            addChild(flower)
        }

        buildHoles()
    }

    /// 草地：全宽 + 底部锚定（中心在 0.26h、高 0.52h → 恰好铺满下沿到 0.52h），
    /// 放大 20% 防边缘露缝。旧实现用一块"天空色板"节点挂在上 42%，但场景是
    /// .resizeFill（实际尺寸 ≠ 780×360 设计稿），didChangeSize 只补位置不补尺寸，
    /// 结果渲染成悬在场景中部的漂浮大板——固定按视口比例重建
    private func layoutGround() {
        childNode(withName: "ground")?.removeFromParent()
        let ground = SKShapeNode(rectOf: CGSize(width: max(size.width * 1.2, 800),
                                                height: size.height * 0.52))
        ground.fillColor = SKColor(red: 0.62, green: 0.83, blue: 0.47, alpha: 1)
        ground.strokeColor = .clear
        ground.name = "ground"
        ground.zPosition = -10
        ground.position = CGPoint(x: size.width / 2, y: size.height * 0.26)
        addChild(ground)
    }

    private func buildHoles() {
        enumerateChildNodes(withName: "//hole*") { node, _ in node.removeFromParent() }
        let soilDark = SKColor(red: 0.30, green: 0.20, blue: 0.11, alpha: 1)
        let soilRim = SKColor(red: 0.48, green: 0.34, blue: 0.19, alpha: 1)
        for (i, point) in holePoints.enumerated() {
            // 洞后唇（深色椭圆 + 描边圈）
            let hole = SKShapeNode(ellipseOf: CGSize(width: 116, height: 36))
            hole.fillColor = soilDark
            hole.strokeColor = soilRim
            hole.lineWidth = 4
            hole.position = point
            hole.zPosition = 2
            hole.name = "holeBack\(i)"
            addChild(hole)
            // 洞前唇（下弧盖在地鼠脚上，"钻进洞"的关键错觉）。
            // CG 角度 π→2π 逆时针经过 3π/2=(0,-1)，本身就是下半圆盘，无需再翻转
            let lip = SKShapeNode(path: {
                let p = CGMutablePath()
                let w: CGFloat = 58, h: CGFloat = 18
                p.addArc(center: .zero, radius: 1, startAngle: .pi, endAngle: .pi * 2, clockwise: false)
                p.closeSubpath()
                var t = CGAffineTransform(scaleX: w, y: h)
                return p.copy(using: &t)!
            }())
            lip.fillColor = soilRim
            lip.strokeColor = .clear
            lip.position = CGPoint(x: point.x, y: point.y - 1)
            lip.zPosition = 4
            lip.name = "holeLip\(i)"
            addChild(lip)
        }
    }

    private func buildMole() {
        let fur = SKColor(red: 0.66, green: 0.47, blue: 0.30, alpha: 1)
        // 注意：body 不设 zPosition——显式 z 会把身体抬到五官之上（同为 0 时按
        // 添加顺序画，脸在身体之后添加天然盖在身上）
        moleBody = SKShapeNode(ellipseOf: CGSize(width: 86, height: 98))
        moleBody.fillColor = fur
        moleBody.strokeColor = GameArt.outline(fur)
        moleBody.lineWidth = 3
        moleFigure.addChild(moleBody)
        // 肚皮浅斑
        let belly = SKShapeNode(ellipseOf: CGSize(width: 52, height: 56))
        belly.fillColor = SKColor(red: 0.93, green: 0.83, blue: 0.70, alpha: 1)
        belly.strokeColor = .clear
        belly.position = CGPoint(x: 0, y: -22)
        moleFigure.addChild(belly)
        // 小耳朵
        for dx in [-26.0, 26.0] {
            let ear = SKShapeNode(circleOfRadius: 8)
            ear.fillColor = fur
            ear.strokeColor = GameArt.outline(fur)
            ear.lineWidth = 2.5
            ear.position = CGPoint(x: dx, y: 44)
            moleFigure.addChild(ear)
            let inner = SKShapeNode(circleOfRadius: 3.6)
            inner.fillColor = SKColor(red: 0.90, green: 0.66, blue: 0.62, alpha: 1)
            inner.strokeColor = .clear
            inner.position = CGPoint(x: dx, y: 44)
            moleFigure.addChild(inner)
        }
        // 眼睛 + 高光
        for dx in [-15.0, 15.0] {
            let eye = SKShapeNode(circleOfRadius: 5)
            eye.fillColor = SKColor(red: 0.16, green: 0.11, blue: 0.07, alpha: 1)
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: 22)
            moleFigure.addChild(eye)
            let glint = SKShapeNode(circleOfRadius: 1.7)
            glint.fillColor = .white
            glint.strokeColor = .clear
            glint.position = CGPoint(x: dx + 1.7, y: 23.6)
            moleFigure.addChild(glint)
        }
        // 腮红
        for dx in [-26.0, 26.0] {
            let blush = SKShapeNode(ellipseOf: CGSize(width: 10, height: 6))
            blush.fillColor = SKColor(red: 0.98, green: 0.60, blue: 0.55, alpha: 0.6)
            blush.strokeColor = .clear
            blush.position = CGPoint(x: dx, y: 12)
            moleFigure.addChild(blush)
        }
        // 鼻吻 + 鼻孔
        let snout = SKShapeNode(ellipseOf: CGSize(width: 26, height: 19))
        snout.fillColor = SKColor(red: 0.93, green: 0.72, blue: 0.58, alpha: 1)
        snout.strokeColor = GameArt.outline(SKColor(red: 0.93, green: 0.72, blue: 0.58, alpha: 1))
        snout.lineWidth = 2
        snout.position = CGPoint(x: 0, y: 2)
        moleFigure.addChild(snout)
        for dx in [-5.0, 5.0] {
            let nostril = SKShapeNode(circleOfRadius: 1.7)
            nostril.fillColor = SKColor(red: 0.35, green: 0.20, blue: 0.12, alpha: 1)
            nostril.strokeColor = .clear
            nostril.position = CGPoint(x: dx, y: 6)
            moleFigure.addChild(nostril)
        }
        // 微笑
        let smile = SKShapeNode(path: {
            let p = CGMutablePath()
            p.addArc(center: .zero, radius: 7, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
            return p
        }())
        smile.strokeColor = SKColor(red: 0.35, green: 0.20, blue: 0.12, alpha: 1)
        smile.lineWidth = 2.2
        smile.position = CGPoint(x: 0, y: -8)
        moleFigure.addChild(smile)
        // 胡须
        for (dx, dy, rot) in [(-24.0, 2.0, 0.16), (24.0, 2.0, -0.16), (-23.0, -4.0, -0.12), (23.0, -4.0, 0.12)] {
            let whisker = SKShapeNode(rectOf: CGSize(width: 17, height: 2), cornerRadius: 1)
            whisker.fillColor = SKColor(white: 0.97, alpha: 0.85)
            whisker.strokeColor = .clear
            whisker.zRotation = rot
            whisker.position = CGPoint(x: dx, y: dy)
            moleFigure.addChild(whisker)
        }
        // 扒着洞沿的两只小爪（正好落在唇沿上，读作扒在洞边）
        for dx in [-22.0, 22.0] {
            let paw = SKShapeNode(ellipseOf: CGSize(width: 15, height: 11))
            paw.fillColor = SKColor(red: 0.93, green: 0.72, blue: 0.58, alpha: 1)
            paw.strokeColor = GameArt.outline(SKColor(red: 0.93, green: 0.72, blue: 0.58, alpha: 1))
            paw.lineWidth = 2
            paw.position = CGPoint(x: dx, y: -25)
            moleFigure.addChild(paw)
        }
        moleNode.addChild(moleFigure)
        // 身体最低点恰好齐洞唇下缘：唇（洞口中心 -1..-19）盖住身体最底一段，
        // 「从洞里钻出来」才成立（不抬 30pt 的话身体会悬在唇下面的草地上）
        moleFigure.position.y = 30

        // 词卡（奶油底）举过头顶。y=110 时卡底恰好贴头顶（popIn 过冲也不蹭耳朵）；
        // 横向安全带由 renderUnit 的 clamp 保证（卡顶与顶部胶囊带只有几 pt 垂直间隙，
        // 左右两洞弹长词时必须钳出胶囊带）
        let (container, card, label) = GameArt.makeWordCard()
        wordCardContainer = container
        wordCard = card
        wordLabel = label
        container.position = CGPoint(x: 0, y: 110)
        container.zPosition = 6
        moleNode.addChild(container)

        moleNode.position = holePoints[currentHoleIndex]
        moleNode.zPosition = 3
        moleNode.isHidden = true
        addChild(moleNode)

        // 待机呼吸（挂在 figure 上，别和弹跳的 scale 动作抢 node）
        let breath = SKAction.sequence([
            .scaleY(to: 0.97, duration: 0.7),
            .scaleY(to: 1.0, duration: 0.7),
        ])
        breath.timingMode = .easeInEaseOut
        moleFigure.run(.repeatForever(breath), withKey: "breath")
    }

    private func buildHammer() {
        let handle = GameArt.stickerRect(size: CGSize(width: 11, height: 60), corner: 5,
                                         fill: SKColor(red: 0.80, green: 0.58, blue: 0.32, alpha: 1))
        hammerNode.addChild(handle)
        let head = GameArt.stickerRect(size: CGSize(width: 50, height: 28), corner: 9,
                                       fill: SKColor(red: 0.72, green: 0.72, blue: 0.76, alpha: 1))
        head.position = CGPoint(x: 0, y: 36)
        hammerNode.addChild(head)
        // 锤头撞面（深一圈，读作金属端面）
        let face = SKShapeNode(rectOf: CGSize(width: 12, height: 24), cornerRadius: 4)
        face.fillColor = GameArt.shade(head.fillColor, 0.82)
        face.strokeColor = .clear
        face.position = CGPoint(x: -20, y: 36)
        hammerNode.addChild(face)
        // 高光
        let glint = SKShapeNode(rectOf: CGSize(width: 26, height: 5), cornerRadius: 2.5)
        glint.fillColor = SKColor(white: 1, alpha: 0.5)
        glint.strokeColor = .clear
        glint.position = CGPoint(x: 4, y: 44)
        hammerNode.addChild(glint)
        hammerNode.zPosition = 8
        hammerNode.isHidden = true
        addChild(hammerNode)
    }

    /// 布景里依赖场景尺寸的锚点统一在这里摆（resize 安全）。
    /// 地面/洞口按当前尺寸重建——init 时还是 780×360 设计稿尺寸，
    /// .resizeFill 改到真实视口后不重建的话草地会按旧尺寸悬在半空
    private func layoutScenery() {
        layoutGround()
        childNode(withName: "sun")?.position = CGPoint(x: 64, y: size.height - 52)
        childNode(withName: "farHill")?.position = CGPoint(x: size.width * 0.5, y: groundTop - 145)
        childNode(withName: "grassRim")?.position = CGPoint(x: size.width / 2, y: groundTop - 3)
        for (i, cx) in [0.28, 0.62, 0.86].enumerated() {
            childNode(withName: "cloud\(i)")?.position =
                CGPoint(x: size.width * cx, y: size.height * (0.80 - 0.10 * CGFloat(i)))
        }
        for (i, (fx, fy, _)) in [(0.12, 22.0, 0), (0.88, 40.0, 0), (0.36, 60.0, 0)].enumerated() {
            childNode(withName: "flower\(i)")?.position = CGPoint(x: size.width * fx, y: groundTop + fy)
        }
        buildHoles()
    }

    // MARK: 表现钩子

    #if DEBUG
    /// 竞态压力测试探针：主体是否处于"该出现却消失"的状态
    var moleHiddenForTest: Bool { moleNode.isHidden }
    var moleAlphaForTest: CGFloat { moleNode.alpha }
    var moleScaleForTest: CGFloat { moleNode.xScale }
    /// 节点动作推进探针（离屏渲染器验证用）
    func runNodeWaitProbe(_ done: @escaping () -> Void) {
        probeDone = done
        moleNode.run(.sequence([
            .wait(forDuration: 0.2),
            .run { [weak self] in self?.probeDone?() },
        ]), withKey: "probe")
    }
    private var probeDone: (() -> Void)?
    #endif

    override func resetGame() {
        bonkedCount = 0
        moleNode.isHidden = true
        moleNode.removeAction(forKey: "sinkCycle")
    }

    /// 封面姿势：中央洞地鼠放大探头 + 锤子悬在半挥位——「看准就敲」的
    /// 下一拍凝固在封面上；词牌让位给主角（GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        currentHoleIndex = 1
        moleNode.position = holePoints[currentHoleIndex]
        moleNode.isHidden = false
        moleNode.alpha = 1
        moleNode.setScale(1.15)
        hammerNode.isHidden = false
        hammerNode.position = CGPoint(x: moleNode.position.x + 22, y: moleNode.position.y + 118)
        hammerNode.zRotation = 0.9
        wordCardContainer.isHidden = true
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 缩回表演由替身完成（见 onUnitCompleted），真身没有残留动画需要取消
            // 出场节拍：新洞先冒土（预告），地鼠隔一拍再弹——「缩回 → 空场一瞬 →
            // 新洞弹出」的呼吸感。终态当帧确定（isHidden=false、动画收敛到可见），
            // 仍是全同步状态机；打对若抢在节拍内到达由 onCorrect 快进现身
            let next = (0..<holePoints.count).filter { $0 != currentHoleIndex }.randomElement() ?? 0
            currentHoleIndex = next
            moleNode.position = holePoints[next]
            moleNode.isHidden = false
            moleNode.alpha = 0
            moleNode.setScale(0.3)
            dirtPuff(at: CGPoint(x: moleNode.position.x, y: moleNode.position.y - 6))
            let overshoot = SKAction.scale(to: 1.09, duration: 0.18)
            overshoot.timingMode = .easeOut
            let settle = SKAction.scale(to: 1.0, duration: 0.13)
            settle.timingMode = .easeInEaseOut
            moleNode.run(.sequence([
                .wait(forDuration: 0.2),
                .group([.fadeAlpha(to: 1.0, duration: 0.18),
                        .sequence([overshoot, settle])]),
            ]), withKey: "rise")
            startSinkCycle(wordLength: unit.count)
        }
        // 字母是主角：字号给足（例句级长词才收缩），卡高随字放大
        let fontSize: CGFloat = unit.count > 10 ? 22 : 32
        GameArt.layoutWordCard(wordCard, label: wordLabel,
                               unit: unit, typed: typed, fontSize: fontSize,
                               height: 46, minWidth: 150)
        clampWordCard()
    }

    /// 词卡横向 clamp：顶部只剩中央得分胶囊，卡顶与其只有几 pt 擦边（胶囊
    /// z 更高压在上面，不构成遮挡），这里只钳屏边——长词在左右两洞弹出不
    /// 至于被裁
    private func clampWordCard() {
        let half = wordCard.frame.width / 2
        let margin: CGFloat = 12 /* 屏边间隙 */
        let safe = margin + half
        let holeX = moleNode.position.x
        if holeX < safe {
            wordCardContainer.position.x = safe - holeX
        } else if holeX > size.width - safe {
            wordCardContainer.position.x = (size.width - safe) - holeX
        } else {
            wordCardContainer.position.x = 0
        }
    }

    // MARK: 软计时 —— 「它会溜走」

    /// 地鼠停留过久开始下探预告、最后溜进洞里换个洞重弹**同一个词**：
    /// 不打断、不扣分，词面与已打进度原样保留（词卡跟着地鼠走），慢孩子
    /// 只是多追一次。张力来自「在它溜走前打完」，压力上限被宽限时长锁死
    private enum MoleEscape {
        /// 安静宽限：基准 + 每字符加成，封顶 11s——超长单元（例句）也要有溜走压力
        static func grace(wordLength: Int) -> TimeInterval {
            min(4.5 + 0.7 * Double(max(wordLength, 1)), 11)
        }
        /// 预告下探组数（每组 ≈0.6s，三组 ≈2s 的「要溜了」窗口）
        static let warnDips = 3
    }

    /// 溜走循环挂在 moleNode 上自转（repeatForever）：宽限 → 三次下探 → 缩回 →
    /// 换洞带土重弹。事件到达时由 onUnitCompleted / renderUnit(new) 移除并绝对
    /// 复位（alpha/scale/position 全部当帧重设），循环本身只承担演出，不承载状态
    private func startSinkCycle(wordLength: Int) {
        moleNode.removeAction(forKey: "sinkCycle")
        let dip = SKAction.sequence([
            .group([.moveBy(x: 0, y: -7, duration: 0.32),
                    .scaleY(to: 0.93, duration: 0.32)]),
            .group([.moveBy(x: 0, y: 7, duration: 0.26),
                    .scaleY(to: 1.0, duration: 0.26)]),
        ])
        dip.timingMode = .easeInEaseOut
        let warn = SKAction.sequence([dip, dip, dip])
        let duck = SKAction.group([
            .moveBy(x: 0, y: -42, duration: 0.26),
            .scaleY(to: 0.4, duration: 0.26),
            .fadeAlpha(to: 0, duration: 0.24),
        ])
        duck.timingMode = .easeIn
        let repop = SKAction.run { [weak self] in
            guard let self, !self.moleNode.isHidden else { return }   // 词已被打完：循环随之作废
            let next = (0..<self.holePoints.count).filter { $0 != self.currentHoleIndex }.randomElement() ?? 0
            self.currentHoleIndex = next
            self.moleNode.position = self.holePoints[next]
            // 换洞必须重新钳制词卡：溜到左右两洞时卡会探进顶部胶囊带
            //（renderUnit 里的钳制只覆盖「打键驱动」的换洞路径）
            self.clampWordCard()
            self.dirtPuff(at: CGPoint(x: self.moleNode.position.x, y: self.moleNode.position.y - 6))
        }
        let rise = SKAction.group([
            .fadeAlpha(to: 1, duration: 0.18),
            .sequence([.scale(to: 1.08, duration: 0.15),
                       .scale(to: 1.0, duration: 0.12)]),
        ])
        let cycle = SKAction.sequence([
            .wait(forDuration: MoleEscape.grace(wordLength: wordLength)),
            warn, duck, repop, rise,
        ])
        moleNode.run(.repeatForever(cycle), withKey: "sinkCycle")
    }

    /// 出洞扬尘：新洞口先冒一撮土，孩子的视线跟着土走，不用满场找词
    private func dirtPuff(at point: CGPoint) {
        for dx in [-20.0, 0, 20.0] {
            let d = SKShapeNode(circleOfRadius: CGFloat.random(in: 4...7))
            d.fillColor = SKColor(red: 0.52, green: 0.38, blue: 0.22, alpha: 0.8)
            d.strokeColor = .clear
            d.position = CGPoint(x: point.x + dx, y: point.y)
            d.zPosition = 1.5
            addChild(d)
            d.run(.sequence([
                .group([.moveBy(x: dx * 1.2, y: CGFloat.random(in: 8...18), duration: 0.3),
                        .fadeAlpha(to: 0, duration: 0.3)]),
                .removeFromParent(),
            ]))
        }
    }

    /// 得分飘字从刚被打完的地鼠头顶起飞（基类在 onUnitCompleted 之后调用，
    /// 此刻真身还没换洞）
    override var wordScoreAnchor: CGPoint {
        CGPoint(x: moleNode.position.x, y: moleNode.position.y + 92)
    }

    override func celebrationText() -> String { "🔨 身手不凡！" }

    /// 结算层徽标：敲中数是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "hammer.fill", text: "敲中 \(bonkedCount) 只地鼠")
    }

    override func onCorrect() {
        // 出场节拍内就打对了（跨词接得极快时会发生）：跳过等待立即现身，
        // 别让锤子砸在看不见的地鼠上
        if moleNode.alpha < 0.25, moleNode.action(forKey: "rise") != nil {
            moleNode.removeAction(forKey: "rise")
            moleNode.alpha = 1
            popIn(moleNode, from: 0.55, withKey: "rise")
        }
        // 锤子落到地鼠头顶敲一下，地鼠被压扁一点，迸两颗小星
        hammerNode.isHidden = false
        hammerNode.position = CGPoint(x: moleNode.position.x + 26, y: moleNode.position.y + 128)
        hammerNode.zRotation = 0.9
        // 加 key 让新一轮敲击取代上一轮：否则连打时旧动画的终点 isHidden=true
        // 会在新一轮挥锤中途把锤子藏掉（同类竞态的轻量版）
        hammerNode.removeAction(forKey: "bonk")
        let bonk = SKAction.sequence([
            .group([.moveBy(x: -26, y: -50, duration: 0.08),
                    .rotate(toAngle: 0.1, duration: 0.08)]),
            .run { [weak self] in
                guard let self else { return }
                self.burstStars(at: CGPoint(x: self.moleNode.position.x,
                                            y: self.moleNode.position.y + 58),
                                count: 4, spread: 26)
            },
            .wait(forDuration: 0.06),
            .moveBy(x: 0, y: 50, duration: 0.12),
            .run { [hammerNode] in hammerNode.isHidden = true },
        ])
        hammerNode.run(bonk, withKey: "bonk")

        squashPulse(moleFigure, amount: 0.14)
        if streak >= 3 {
            comboShout(streak: streak, at: CGPoint(x: moleNode.position.x, y: moleNode.position.y + 30))
        }
    }

    override func onWrong() {
        shakeNode(moleNode, amplitude: 10)
        hammerWhiff()
        cardErrorFlash()
    }

    /// 打错的「敲空」：锤子砸在地鼠旁边的草地上，溅起两粒草屑——错误也要
    /// 发生在游戏世界里（此前只有键帽红闪 + 地鼠摇晃，词面与场景都无感）。
    /// 与 onCorrect 的敲击共用同一动作键：打错的挥锤取代进行中的敲击，
    /// 避免两组 moveBy 叠加把锤子甩出残影
    private func hammerWhiff() {
        hammerNode.isHidden = false
        hammerNode.position = CGPoint(x: moleNode.position.x + 44, y: moleNode.position.y + 118)
        hammerNode.zRotation = 0.9
        hammerNode.removeAction(forKey: "bonk")
        let whiff = SKAction.sequence([
            .group([.moveBy(x: -18, y: -74, duration: 0.09),
                    .rotate(toAngle: 0.35, duration: 0.09)]),
            .run { [weak self] in self?.whiffDust() },
            .wait(forDuration: 0.05),
            .moveBy(x: 0, y: 74, duration: 0.12),
            .run { [hammerNode] in hammerNode.isHidden = true },
        ])
        hammerNode.run(whiff, withKey: "bonk")
    }

    /// 敲空溅草屑（比出洞扬尘更小更绿：草屑而非泥土）
    private func whiffDust() {
        let at = CGPoint(x: moleNode.position.x + 26, y: moleNode.position.y - 8)
        for dx in [-8.0, 8.0] {
            let d = SKShapeNode(circleOfRadius: CGFloat.random(in: 2.5...4))
            d.fillColor = SKColor(red: 0.62, green: 0.74, blue: 0.44, alpha: 0.9)
            d.strokeColor = .clear
            d.position = CGPoint(x: at.x + dx, y: at.y)
            d.zPosition = 1.5
            addChild(d)
            d.run(.sequence([
                .group([.moveBy(x: dx * 1.6, y: CGFloat.random(in: 9...15), duration: 0.25),
                        .fadeAlpha(to: 0, duration: 0.25)]),
                .removeFromParent(),
            ]))
        }
    }

    /// 词卡红环示警：打错的视觉锚回到「当前词」上（键帽红闪在键盘层，
    /// 场景内的词面此前对错误无感）。环跟随词卡锚点，自动退场不碰状态
    private func cardErrorFlash() {
        let ring = SKShapeNode(rectOf: CGSize(width: wordCard.frame.width + 10,
                                              height: wordCard.frame.height + 10),
                               cornerRadius: 20)
        ring.fillColor = .clear
        ring.strokeColor = SKColor(red: 0.88, green: 0.30, blue: 0.24, alpha: 0.9)
        ring.lineWidth = 3
        ring.position = wordCardContainer.position
        ring.zPosition = 7
        moleNode.addChild(ring)
        ring.run(.sequence([
            .fadeAlpha(to: 0, duration: 0.3),
            .removeFromParent(),
        ]))
    }

    override func onUnitCompleted() {
        bonkedCount += 1
        burstStars(at: CGPoint(x: moleNode.position.x, y: moleNode.position.y + 60), count: 10)
        // 溜走循环随真身一起退场：藏起的节点上 repeatForever 照跑，必须显式停掉
        //（词分飞行由基类 presentWordScore 接管，"+1" 飘字退役）
        moleNode.removeAction(forKey: "sinkCycle")
        // 缩回表演交给一次性替身，真身立即隐藏。旧实现把 isHidden=true 挂在缩回
        // 动画的终点回调里，与延迟 0.35s 的新词弹出赛跑——真机上发生过终点回调
        // 晚于弹出执行（渲染冻结恢复/掉帧/事件排队等时序交错），把刚弹出的地鼠
        // 永久藏掉（表现为"该出地鼠了但洞是空的"）。真身可见性不再依赖任何动画
        // 终态后，这类竞态整类消除（接苹果/打气球/武士刀本就是此模式）
        duckAwayGhost()
        moleNode.isHidden = true
    }

    /// 替身地鼠在原地演完缩回再自删；与真身状态完全无关
    private func duckAwayGhost() {
        guard let ghost = moleNode.copy() as? SKNode else { return }
        ghost.zPosition = moleNode.zPosition
        addChild(ghost)
        let sink = SKAction.group([
            .scaleX(to: 1.12, duration: 0.2),
            .scaleY(to: 0.35, duration: 0.2),
            .moveBy(x: 0, y: -34, duration: 0.2),
            .fadeAlpha(to: 0, duration: 0.22),
        ])
        ghost.run(.sequence([sink, .removeFromParent()]))
        dirtPuff(at: CGPoint(x: moleNode.position.x, y: moleNode.position.y - 6))
    }
}
