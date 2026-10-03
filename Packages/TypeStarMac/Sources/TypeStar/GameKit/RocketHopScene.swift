import Foundation
import SpriteKit
import TypeStarCore

/// 「火箭跳跳」v2：世界滚动版。
///
/// v1 的火箭在一根固定竖线上滑动，世界纹丝不动——「升空」只体现在左侧
/// 高度计上，是块会动的记分板。v2 把方向倒过来：**火箭钉在屏上不动，
/// 世界随爬升下移**——地面带着发射台沉出屏底、云层向下掠过、天色从浅蓝
/// 一路压深到太空靛蓝、星星与月亮在高空浮现。打字 = 上升，从仪表读数
/// 变成一段看得到的旅程。
///
/// 结构（与基类的同步纪律同源，见 TypingGameScene 头注）：
/// - 状态只有 `climb`（累计爬升，单位 = 键），事件当帧推进，绝不依赖延迟
///   回调改状态；
/// - 世界各层是「视差载体」：renderWorld 只按 `displayedOffset`（glide
///   customAction 逐帧插值的纯表现量）摆载体位置；云的横向漂移、星的
///   闪烁挂在子节点动作上，与载体的纵向定位分层，互不覆盖；
/// - 星环是飞行路径上的真实关卡：爬升越过环的高度阈值即「穿环」（状态
///   当帧判定），爆星/喝彩/穿门音延一拍对齐 glide，让「穿」落在画面上。
///   v1 的替身小火箭退役——真身自己穿环，结算徽标讲的就是眼前发生的事。
///
/// 总爬升预算按课程长度折算（Σ词长 + 2×词数）：不管一局长短，都恰好是
/// 一次「地面 → 卡门线」的完整旅程。打错掉一格但落地不判负——这局练的
/// 是节奏，不给孩子「坠毁」的挫败。
final class RocketHopScene: TypingGameScene {

    // MARK: 旅程设计常量

    /// 星环关卡：爬升进度的三个关卡点（穿环 = 里程碑喝彩 + 穿门音）。
    /// 环挂在火箭的飞行路径上（同一竖列），世界下移时环从屏幕上方迎面
    /// 而来、穿过钉住的火箭、落向屏底——「穿」是几何上真实发生的
    private static let ringFractions: [CGFloat] = [0.30, 0.55, 0.80]
    private static let ringShouts = ["穿过云层！", "冲上高空！", "越过卡门线，进入太空！"]

    /// 天色分层（爬升进度 → 天空色）：浅蓝 → 高空蓝 → 暮色靛蓝 → 太空深夜。
    /// 水彩底图随进度淡出让位给纯色天，星星从 0.45 起浮现
    private static let skyStops: [(CGFloat, SKColor)] = [
        (0.00, SKColor(red: 0.72, green: 0.86, blue: 0.96, alpha: 1)),
        (0.30, SKColor(red: 0.60, green: 0.79, blue: 0.95, alpha: 1)),
        (0.55, SKColor(red: 0.45, green: 0.64, blue: 0.92, alpha: 1)),
        (0.80, SKColor(red: 0.28, green: 0.33, blue: 0.62, alpha: 1)),
        (1.00, SKColor(red: 0.15, green: 0.17, blue: 0.38, alpha: 1)),
    ]

    // MARK: 节点

    private var rocketNode = SKNode()
    /// 待机浮动层：火箭本体的上下漂浮挂在这层（位置由 rocketPoint 钉住，
    /// 浮动不能与钉位抢同一个节点）
    private var rocketBob = SKNode()
    private var flameNode = SKShapeNode()
    /// 火焰容器：yScale 由进度同步驱动（飞得高 = 推力大），
    /// 内层 flameNode 自己做待机闪烁——两层缩放互不覆盖
    private var flameHolder = SKNode()
    private var wordPill = SKShapeNode()
    private var wordLabel = SKLabelNode()
    private var meterBack = SKShapeNode()
    private var meterFill = SKShapeNode()
    /// 高度计上的星环刻度：三道环在计上的位置各钉一枚小星，
    /// 「还差一枚星到下一环」成为可数的期待
    private var meterTicks: [SKShapeNode] = []
    private var backdrop: SKSpriteNode?
    /// 天色层：全屏纯色精灵。不能用 scene.backgroundColor——离屏 SKRenderer
    /// （封面/快照管线）不画它，黑底会从半透明水彩底下透出来把天搅成灰。
    /// 与其他场景的 GameArt.sky 同一个道理：天要自己画
    private var skyNode = SKSpriteNode(color: .white, size: CGSize(width: 1, height: 1))
    private var groundNode = SKShapeNode()
    private var groundCarrier = SKNode()
    private var padNode = SKNode()
    private var pines: [SKNode] = []
    private var moonNode = SKNode()
    private var starHolder: SKNode?
    private var ringNodes: [SKShapeNode] = []
    /// 视差云：载体管纵向滚动定位（renderWorld 摆），云本体在子节点做
    /// 横向漂移动画；wrap 让云从屏底回顶循环
    private var clouds: [(holder: SKNode, xFrac: CGFloat, baseYFrac: CGFloat, parallax: CGFloat)] = []

    // MARK: 状态（事件当帧推进）

    /// 累计爬升（单位 = 键）：本局唯一的状态量
    private var climb: CGFloat = 0
    /// 本局总爬升预算 = Σ词长 + 2×词数（resetGame 按当前课程折算）
    private var journeyTotal: CGFloat = 90
    /// 三道星环的通过标记（状态当帧判定，表演延一拍）
    private var ringsPassed = [false, false, false]
    /// 当前词是否黄金词（renderUnit 换词时判定，onUnitCompleted 时兑现）
    private var goldenWord = false
    /// 终局冲刺前的最高爬升——徽标成绩按打字实绩算，冲刺补满不算
    private var achievedProgress: CGFloat = 0
    /// 世界滚动量的逐帧插值（纯表现量，glideWorld 的 customAction 驱动）
    private var displayedOffset: CGFloat = 0
    /// 高度计几何（layoutWorld 按视口算出，renderWorld 读）。
    /// 不能走 SKShapeNode.userData——它默认是 nil，可选链赋值会静默失效
    private var meterFillMax: CGFloat = 170
    private var meterBottom: CGFloat = 48
    /// init(size:) 期间 didChangeSize 就会触发（比 buildScenery 早），
    /// 布局/渲染必须等世界节点全部建好才能下标访问各数组
    private var worldBuilt = false

    private var progress: CGFloat { journeyTotal > 0 ? min(climb / journeyTotal, 1) : 0 }
    /// 世界总滚动距离（屏高的两倍）：视差层按各自系数分摊这段位移
    private var travel: CGFloat { size.height * 2 }
    private var worldOffsetTarget: CGFloat { progress * travel }
    /// 火箭钉位：屏上不动，升空感全部交给世界滚动。y 压到 0.42h——
    /// 鼻尖（+56pt）必须让出词牌下缘（0.72h−24），窄视口也只有 2pt 余量
    private var rocketPoint: CGPoint { CGPoint(x: size.width * 0.30, y: size.height * 0.42) }
    /// 词牌骑在火箭正上方（同一竖列）：键盘 → 词 → 火箭的视线收成一个
    /// 紧三角；y 固定不动——打字场景里词跳来跳去是灾难
    private var wordPoint: CGPoint { CGPoint(x: size.width * 0.30, y: size.height * 0.72) }

    /// 词分飘字起飞点：从刚打完的词（词牌处）飞向得分胶囊
    override var wordScoreAnchor: CGPoint { wordPoint }

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .rocketHop)
        backgroundColor = Self.skyStops[0].1
        backdrop = GameBackdrop.sprite(named: "rocketSky", opacity: 0.9)
        if let backdrop { addChild(backdrop) }
        buildStars()
        buildScenery()
        buildRocket()
        layoutWorld()
        renderWorld()
        worldBuilt = true
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        guard worldBuilt, size.width > 1, size.height > 1 else { return }
        layoutWorld()
        renderWorld()
    }

    // MARK: 场景搭建

    private func buildScenery() {
        // 天色层垫底（−20，在水彩底图 −10 之下）：覆盖渲染由 renderWorld 驱动
        skyNode.zPosition = -20
        addChild(skyNode)

        // 地面组（发射台 + 松树随行）：整体挂 groundCarrier，随爬升沉出屏底
        groundNode = SKShapeNode(rectOf: CGSize(width: 800, height: 64), cornerRadius: 8)
        groundNode.fillColor = SKColor(red: 0.58, green: 0.72, blue: 0.55, alpha: 1)
        groundNode.strokeColor = .clear
        groundNode.name = "ground"
        groundCarrier.addChild(groundNode)

        // 发射台：0 高度时火箭悬在正上方，起跑线有了着落
        let slab = SKShapeNode(rectOf: CGSize(width: 66, height: 12), cornerRadius: 4)
        slab.fillColor = SKColor(red: 0.80, green: 0.82, blue: 0.87, alpha: 1)
        slab.strokeColor = SKColor(red: 0.55, green: 0.60, blue: 0.70, alpha: 1)
        slab.lineWidth = 2.5
        slab.position = CGPoint(x: 0, y: 60)
        padNode.addChild(slab)
        for dx in [-24.0, 24.0] {
            let foot = SKShapeNode(rectOf: CGSize(width: 10, height: 8), cornerRadius: 2)
            foot.fillColor = SKColor(red: 0.66, green: 0.69, blue: 0.76, alpha: 1)
            foot.strokeColor = .clear
            foot.position = CGPoint(x: dx, y: 52)
            padNode.addChild(foot)
        }
        groundCarrier.addChild(padNode)

        for _ in 0..<2 { pines.append(Self.pineNode()) }
        pines.forEach { groundCarrier.addChild($0) }
        groundCarrier.zPosition = -4
        addChild(groundCarrier)

        // 视差云：近云快、远云慢，各自从屏底回顶循环
        let configs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            // (xFrac, baseYFrac, scale, parallax)
            (0.16, 0.34, 0.85, 0.60), (0.68, 0.62, 0.70, 0.60),
            (0.45, 0.18, 0.50, 0.35), (0.85, 0.84, 0.45, 0.35),
        ]
        for (i, c) in configs.enumerated() {
            let holder = SKNode()
            holder.zPosition = -14
            let cloud = GameArt.cloudNode(scale: c.2)
            let drift = SKAction.sequence([
                .moveBy(x: -30, y: 0, duration: 8 + TimeInterval(i) * 2),
                .moveBy(x: 30, y: 0, duration: 8 + TimeInterval(i) * 2),
            ])
            drift.timingMode = .easeInEaseOut
            cloud.run(.repeatForever(drift))
            holder.addChild(cloud)
            addChild(holder)
            clouds.append((holder, c.0, c.1, c.3))
        }

        // 月亮：高空才现身的老朋友（alpha 由进度驱动，构建时隐藏）
        moonNode = Self.moonNode()
        moonNode.zPosition = -15
        moonNode.alpha = 0
        addChild(moonNode)

        // 星环 ×3：飞行路径上的关卡（金环，穿过时晃动 + 爆星）
        for i in 0..<Self.ringFractions.count {
            let ring = SKShapeNode(ellipseOf: CGSize(width: 28, height: 88))
            ring.strokeColor = SKColor(red: 1, green: 0.82, blue: 0.3, alpha: 0.85)
            ring.fillColor = .clear
            ring.lineWidth = 5
            ring.zPosition = 2
            ring.name = "ring\(i)"
            ringNodes.append(ring)
            addChild(ring)
        }

        // 高度计：底板 + 状态填充条 + 星环刻度（几何随视口在 layoutWorld 里定）
        meterBack = SKShapeNode(rectOf: CGSize(width: 22, height: 200), cornerRadius: 11)
        meterBack.fillColor = SKColor(white: 1, alpha: 0.75)
        meterBack.strokeColor = SKColor(red: 0.45, green: 0.60, blue: 0.75, alpha: 1)
        meterBack.lineWidth = 2
        meterBack.zPosition = 3
        meterBack.name = "meterBack"
        addChild(meterBack)
        meterFill = SKShapeNode(rectOf: CGSize(width: 14, height: 10), cornerRadius: 7)
        meterFill.fillColor = SKColor(red: 0.98, green: 0.55, blue: 0.25, alpha: 1)
        meterFill.strokeColor = .clear
        meterFill.zPosition = 3
        meterFill.name = "meterFill"
        addChild(meterFill)
        for _ in Self.ringFractions {
            let tick = SKShapeNode(path: Self.starPath(radius: 5))
            tick.fillColor = SKColor(red: 1, green: 0.82, blue: 0.3, alpha: 1)
            tick.strokeColor = SKColor(red: 0.85, green: 0.62, blue: 0.15, alpha: 1)
            tick.lineWidth = 1
            tick.zPosition = 3.1
            meterTicks.append(tick)
            addChild(tick)
        }

        // 词挂在前方云牌上（奶油卡，全局统一词卡）；卡随字加高
        wordPill = SKShapeNode(rectOf: CGSize(width: 200, height: 48), cornerRadius: 22)
        wordPill.fillColor = GameArt.cardFill
        wordPill.strokeColor = GameArt.cardBorder
        wordPill.lineWidth = 2.5
        wordPill.zPosition = 10
        wordPill.name = "wordPillNode"
        addChild(wordPill)
        wordLabel.name = "wordLabelNode"
        wordLabel.zPosition = 10
        addChild(wordLabel)
    }

    /// 松树（原点在树根）：贴纸风三角冠 + 树干
    private static func pineNode() -> SKNode {
        let pine = SKNode()
        let trunk = SKShapeNode(rectOf: CGSize(width: 7, height: 14), cornerRadius: 2)
        trunk.fillColor = SKColor(red: 0.62, green: 0.46, blue: 0.32, alpha: 1)
        trunk.strokeColor = .clear
        trunk.position = CGPoint(x: 0, y: 7)
        pine.addChild(trunk)
        for (dy, w, h) in [(12.0, 34.0, 24.0), (28.0, 24.0, 20.0)] {
            let crown = SKShapeNode(path: {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: -w / 2, y: dy))
                p.addLine(to: CGPoint(x: 0, y: dy + h))
                p.addLine(to: CGPoint(x: w / 2, y: dy))
                p.closeSubpath()
                return p
            }())
            crown.fillColor = SKColor(red: 0.36, green: 0.62, blue: 0.42, alpha: 1)
            crown.strokeColor = SKColor(red: 0.24, green: 0.46, blue: 0.30, alpha: 1)
            crown.lineWidth = 2
            pine.addChild(crown)
        }
        return pine
    }

    /// 月亮：柔光晕 + 亮核 + 两枚环形山。光晕必须用径向渐变精灵——
    /// 低透明度实心圆在深空近黑背景上是一块灰盘子，不是辉光
    private static func moonNode() -> SKNode {
        let moon = SKNode()
        let glow = SKSpriteNode(texture: Self.glowTexture())
        glow.size = CGSize(width: 150, height: 150)
        moon.addChild(glow)
        let core = SKShapeNode(circleOfRadius: 24)
        core.fillColor = SKColor(red: 0.98, green: 0.96, blue: 0.88, alpha: 1)
        core.strokeColor = .clear
        moon.addChild(core)
        for (dx, dy, r) in [(-8, 6, 4.5), (7, -5, 3.2)] {
            let crater = SKShapeNode(circleOfRadius: r)
            crater.fillColor = SKColor(red: 0.88, green: 0.85, blue: 0.75, alpha: 1)
            crater.strokeColor = .clear
            crater.position = CGPoint(x: dx, y: dy)
            moon.addChild(crater)
        }
        return moon
    }

    /// 径向渐变辉光纹理（暖白 → 透明，128px 光栅化缓存）
    private static var glowTextureCache: SKTexture?
    private static func glowTexture() -> SKTexture {
        if let hit = glowTextureCache { return hit }
        let size = 128
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: 4 * size, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        let texture: SKTexture
        if let ctx {
            let center = CGPoint(x: size / 2, y: size / 2)
            let colors = [CGColor(red: 1, green: 0.97, blue: 0.85, alpha: 0.30),
                          CGColor(red: 1, green: 0.97, blue: 0.85, alpha: 0)] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     colors: colors, locations: [0, 1]) {
                ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: CGFloat(size) / 2, options: [])
            }
            texture = SKTexture(cgImage: ctx.makeImage()!)
        } else {
            texture = SKTexture()
        }
        glowTextureCache = texture
        return texture
    }

    private func buildStars() {
        starHolder?.removeFromParent()
        // 星空要**竖向无缝循环**：内容必须比屏高一屏（两倍屏高生成），
        // 载体按屏高为周期滚动（[-h, 0)），任何时刻都恰好铺满全屏——
        // 若按单屏生成，滚动到半程会有一段「天上没有星」的真空。
        // GameArt.starField 的星星自带 repeatForever 闪烁（挂在子节点上），
        // 载体 alpha 由 renderWorld 按进度驱动，两层互不覆盖
        starHolder = GameArt.starField(in: CGSize(width: size.width, height: size.height * 2),
                                       count: 26, parent: self, seed: 11)
        starHolder?.zPosition = -16
    }

    /// 几何布局：一切依赖视口尺寸的定位都在这里（init 与 didChangeSize 共用）。
    /// 只摆位置，不碰状态
    private func layoutWorld() {
        let w = size.width, h = size.height
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        // 天色块放大 4pt 防白边
        skyNode.scale(to: CGSize(width: w + 4, height: h + 4))
        skyNode.position = CGPoint(x: w / 2, y: h / 2)

        rocketNode.position = rocketPoint
        childNode(withName: "wordPillNode")?.position = wordPoint
        childNode(withName: "wordLabelNode")?.position = wordPoint

        // 地面组：地面矩形重铺（视口宽度会变）、发射台对齐火箭列
        let groundW = max(w, 800)
        groundNode.path = CGPath(roundedRect: CGRect(x: -groundW / 2, y: -32, width: groundW, height: 64),
                                 cornerWidth: 8, cornerHeight: 8, transform: nil)
        groundNode.position = CGPoint(x: w / 2, y: 22)
        padNode.position = CGPoint(x: w * 0.30, y: 0)
        pines[0].position = CGPoint(x: w * 0.13, y: 54)
        pines[1].position = CGPoint(x: w * 0.50, y: 54)

        // 月亮挂右上高空
        moonNode.position = CGPoint(x: w * 0.76, y: h * 0.82)

        // 星星重建（随机布局按视口尺寸生成，resize 后重铺才铺得满）
        buildStars()

        // 高度计：轨道高度随视口收缩（矮视口不溢出），底部固定
        let backH = min(220, h - 72)
        meterBack.path = CGPath(roundedRect: CGRect(x: -11, y: -backH / 2, width: 22, height: backH),
                                cornerWidth: 11, cornerHeight: 11, transform: nil)
        meterBack.position = CGPoint(x: 40, y: 44 + backH / 2)
        let fillMax = backH - 24
        meterFillMax = fillMax
        meterBottom = 48
        for (i, f) in Self.ringFractions.enumerated() {
            meterTicks[i].position = CGPoint(x: 40, y: meterBottom + fillMax * f)
        }
    }

    // MARK: 世界渲染（每帧可重入，只做表现）

    /// 世界摆位：天色、视差层、星环、高度计、火焰全部由 displayedOffset /
    /// progress 派生。customAction 每帧调它，resize 后也调它
    private func renderWorld() {
        let w = size.width, h = size.height
        let p = progress

        // 天色分层 + 水彩底图淡出（云层之上天渐深，星星接手）
        skyNode.color = skyColor(at: p)
        backdrop?.alpha = 0.9 * (1 - smoothstep(0.35, 0.7, p))

        // 视差层：地面沉底最快，云分远近，星月几乎不动。
        // 云在冲进太空时淡出——平流层之上不该还飘着积云
        groundCarrier.position = CGPoint(x: 0, y: -displayedOffset * 0.6)
        let cloudAlpha = 1 - smoothstep(0.82, 0.96, p)
        for c in clouds {
            let raw = c.baseYFrac * h - displayedOffset * c.parallax
            c.holder.position = CGPoint(x: c.xFrac * w, y: wrapY(raw, -110, h + 110))
            c.holder.alpha = cloudAlpha
        }
        // 星空载体按屏高为周期滚动（内容生成时就有两屏高，见 buildStars）
        starHolder?.position = CGPoint(x: 0, y: wrapY(-displayedOffset * 0.15, -h, 0))
        starHolder?.alpha = smoothstep(0.45, 0.8, p)
        moonNode.alpha = smoothstep(0.68, 0.92, p)

        // 星环：挂在飞行路径上（世界坐标随爬升下移），越过阈值的瞬间
        // 恰好扫过钉住的火箭——「穿环」在画面上真实发生
        for (i, f) in Self.ringFractions.enumerated() {
            ringNodes[i].position = CGPoint(x: rocketPoint.x,
                                            y: rocketPoint.y + (f * travel - displayedOffset))
        }

        // 高度计与火焰按状态进度走（仪表即时落定，不等 glide 追上）
        let fillH = max(10, meterFillMax * p)
        meterFill.path = CGPath(roundedRect: CGRect(x: -7, y: 0, width: 14, height: fillH),
                                cornerWidth: 7, cornerHeight: 7, transform: nil)
        meterFill.position = CGPoint(x: 40, y: meterBottom)
        flameHolder.yScale = 0.7 + 0.9 * p
    }

    /// 世界滑动：displayedOffset 向目标值插值（easeOut）。状态已在事件当帧
    /// 落定，这里只追表现——与 v1 的 glideRocket 同思路，只是动的对象
    /// 从火箭换成了整个世界
    private func glideWorld(duration: TimeInterval = 0.18) {
        removeAction(forKey: "worldGlide")
        let from = displayedOffset
        let to = worldOffsetTarget
        guard abs(to - from) > 0.25 else {
            displayedOffset = to
            renderWorld()
            return
        }
        run(.customAction(withDuration: duration) { [weak self] _, t in
            guard let self else { return }
            let eased = 1 - (1 - t) * (1 - t)
            self.displayedOffset = from + (to - from) * eased
            self.renderWorld()
        }, withKey: "worldGlide")
    }

    /// 爬升推进（唯一的状态入口）：进位当帧落定，穿环判定当帧完成，
    /// 表演由 ringPassBeat 延一拍对齐画面
    private func advanceClimb(by delta: CGFloat) {
        climb = max(0, min(climb + delta, journeyTotal))
        for (i, threshold) in Self.ringFractions.enumerated() {
            guard !ringsPassed[i], climb >= threshold * journeyTotal else { continue }
            ringsPassed[i] = true
            ringPassBeat(index: i)
        }
        glideWorld()
        renderWorld()
    }

    /// 穿环的一拍：环晃动、星尘迸开、里程碑喝彩、穿门音、镜头轻震。
    /// 延 0.12s 等 glide 把世界滑到位，让「穿」的瞬间落在画面上
    /// （纯表演，可延迟——状态已当帧记完）
    private func ringPassBeat(index: Int) {
        run(.sequence([
            .wait(forDuration: 0.12),
            .run { [weak self] in
                guard let self else { return }
                let ring = self.ringNodes[index]
                ring.removeAction(forKey: "wobble")
                ring.run(.sequence([
                    .rotate(toAngle: 0.07, duration: 0.07),
                    .rotate(toAngle: -0.05, duration: 0.08),
                    .rotate(toAngle: 0, duration: 0.06),
                ]), withKey: "wobble")
                let at = CGPoint(x: self.rocketPoint.x, y: self.rocketPoint.y + 30)
                self.burstStars(at: at, count: 9)
                // 喝彩锚在火箭右侧空档（x+130）：词牌骑在火箭正上方，
                // 靠内锚点会叠到词卡下缘上
                self.rewardText(Self.ringShouts[index],
                                at: CGPoint(x: self.rocketPoint.x + 130, y: self.rocketPoint.y + 30),
                                fontSize: 19)
                self.screenShake(intensity: 4)
                SoundEngine.shared.play(.gatePass)
            },
        ]), withKey: "ringBeat\(index)")
    }

    // MARK: 小工具

    private func skyColor(at p: CGFloat) -> SKColor {
        let stops = Self.skyStops
        if p <= stops[0].0 { return stops[0].1 }
        for i in 1..<stops.count where p <= stops[i].0 {
            let t = (p - stops[i - 1].0) / (stops[i].0 - stops[i - 1].0)
            return Self.lerp(stops[i - 1].1, stops[i].1, t)
        }
        return stops[stops.count - 1].1
    }

    private static func lerp(_ a: SKColor, _ b: SKColor, _ t: CGFloat) -> SKColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return SKColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t,
                       blue: b1 + (b2 - b1) * t, alpha: 1)
    }

    private func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
        guard a != b else { return x < a ? 0 : 1 }
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// 纵向循环：超出下界回顶（云/星永远 replenish，天空不会走空）
    private func wrapY(_ y: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        let range = hi - lo
        var v = (y - lo).truncatingRemainder(dividingBy: range)
        if v < 0 { v += range }
        return lo + v
    }

    /// 连击倍率 → 喷口火焰色：×1 橙焰、×2 蓝焰、×3 紫焰。
    /// 「连击越高火箭越猛」的因果线画在火焰上，倍率不再是纯数字
    private func flameColor(for multiplier: Int) -> SKColor {
        switch multiplier {
        case 3...: return SKColor(red: 0.78, green: 0.55, blue: 1.0, alpha: 1)
        case 2: return SKColor(red: 0.45, green: 0.78, blue: 1.0, alpha: 1)
        default: return SKColor(red: 1, green: 0.72, blue: 0.2, alpha: 1)
        }
    }

    /// 结算徽标的飞行高度文案：进度 → 米数（满程 = 10 万米卡门线）
    private func metersText(_ p: CGFloat) -> String {
        let meters = Int(p * 100_000)
        guard meters >= 10_000 else { return "\(meters) 米" }
        let wan = Double(meters) / 10_000
        let s = wan >= 9.95 ? "10" : String(format: "%.1f", wan)
        return "\(s) 万米"
    }

    // MARK: 火箭

    private func buildRocket() {
        rocketNode.name = "rocket"
        rocketNode.zPosition = 6
        let body = SKShapeNode(rectOf: CGSize(width: 28, height: 76), cornerRadius: 14)
        body.fillColor = SKColor(red: 0.94, green: 0.95, blue: 0.98, alpha: 1)
        body.strokeColor = SKColor(red: 0.55, green: 0.60, blue: 0.70, alpha: 1)
        body.lineWidth = 3
        rocketBob.addChild(body)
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
        rocketBob.addChild(nose)
        let window = SKShapeNode(circleOfRadius: 7)
        window.fillColor = SKColor(red: 0.55, green: 0.80, blue: 0.95, alpha: 1)
        window.strokeColor = SKColor(red: 0.45, green: 0.50, blue: 0.60, alpha: 1)
        window.lineWidth = 2.5
        window.position = CGPoint(x: 0, y: 14)
        rocketBob.addChild(window)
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
            rocketBob.addChild(fin)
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
        flameNode.fillColor = flameColor(for: 1)
        flameNode.strokeColor = .clear
        flameNode.position = CGPoint(x: 0, y: -32)
        flameHolder.addChild(flameNode)
        rocketBob.addChild(flameHolder)
        // 待机小火苗（装饰）
        flameNode.run(.repeatForever(.sequence([
            .scaleY(to: 0.6, duration: 0.18),
            .scaleY(to: 1, duration: 0.18),
        ])))
        // 待机浮动：纯装饰挂 rocketBob 层，与 rocketNode 的钉位互不覆盖
        let bob = SKAction.sequence([
            .moveBy(x: 0, y: 3, duration: 1.4),
            .moveBy(x: 0, y: -3, duration: 1.4),
        ])
        bob.timingMode = .easeInEaseOut
        rocketBob.run(.repeatForever(bob))
        rocketNode.addChild(rocketBob)
        addChild(rocketNode)
    }

    // MARK: 表现钩子

    override func resetGame() {
        // 总爬升预算按当前课程折算：Σ词长（每键 +1）+ 2×词数（每词 +2）。
        // bootstrap 里 activeEngine 已就位；无引擎时回退典型局长
        let units = activeEngine?.units ?? []
        let budget = units.reduce(0) { $0 + $1.count } + units.count * 2
        journeyTotal = budget > 0 ? CGFloat(budget) : 90
        climb = 0
        achievedProgress = 0
        displayedOffset = 0
        ringsPassed = Array(repeating: false, count: Self.ringFractions.count)
        goldenWord = false
        flameNode.fillColor = flameColor(for: 1)
        removeAction(forKey: "worldGlide")
        renderWorld()
    }

    /// 封面姿势：爬升到 52%——第二道星环正套住火箭上半身（穿环瞬间定格）。
    /// 环与词牌的几何窗口算过：进度 0.30~0.50 / 0.55~0.75 时环心会落在词牌
    /// 背后，读成「词牌的提手」——0.52 避开。首尾两环在 2.25:1 画框外只露
    /// 一截弧线，读成裁切事故——封面只留套住火箭的这一道
    /// （GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        let unit = "launch"
        let fontSize: CGFloat = 30
        let pillW = max(130, CGFloat(unit.count) * (fontSize * 0.64) + 28)
        wordPill.path = CGPath(roundedRect: CGRect(x: -pillW / 2, y: -24, width: pillW, height: 48),
                               cornerWidth: 22, cornerHeight: 22, transform: nil)
        wordPill.setScale(1)
        wordLabel.setScale(1)
        wordLabel.attributedText = styled(unit: unit, typed: 3, fontSize: fontSize)
        climb = journeyTotal * 0.52
        displayedOffset = progress * travel
        ringsPassed = [true, false, false]
        renderWorld()
        for (i, ring) in ringNodes.enumerated() where i != 1 {
            ring.isHidden = true
        }
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew { removeAction(forKey: "wrongFlash") }
        // 字母是主角：字号给足，例句级长词才收缩防溢出云牌
        let fontSize: CGFloat = unit.count > 14 ? 19 : (unit.count > 8 ? 24 : 30)
        let pillW = max(130, CGFloat(unit.count) * (fontSize * 0.64) + 28)
        wordPill.path = CGPath(roundedRect: CGRect(x: -pillW / 2, y: -24, width: pillW, height: 48),
                               cornerWidth: 22, cornerHeight: 22, transform: nil)
        wordLabel.attributedText = styled(unit: unit, typed: typed, fontSize: fontSize)
        guard isNew else { return }
        // 黄金词：每第 4 个词（下标 2 起）镀金——纯奖励方差，输入语义不变。
        // 完成时多爬一格（见 onUnitCompleted）
        let unitIndex = activeEngine?.unitIndex ?? 0
        goldenWord = unitIndex > 0 && unitIndex % 4 == 2
        wordPill.strokeColor = goldenWord
            ? SKColor(red: 1.0, green: 0.72, blue: 0.22, alpha: 1)
            : GameArt.cardBorder
        // 新词弹性入场：过冲回弹让「换词」也有玩具手感（基类现成动效）
        popIn(wordPill, from: 0.6, withKey: "pillPop")
        popIn(wordLabel, from: 0.6, withKey: "labelPop")
        if goldenWord { burstStars(at: wordPoint, count: 6, spread: 36) }
    }

    override func onCorrect() {
        // 火焰随倍率换色（×2 蓝 / ×3 紫），连击状态画在喷口上
        flameNode.fillColor = flameColor(for: GameScoreboard.multiplier(forCombo: streak))
        flameNode.removeAction(forKey: "burst")
        flameNode.run(.sequence([.scale(to: 1.6, duration: 0.08), .scale(to: 1, duration: 0.12)]),
                      withKey: "burst")
        // 临门一脚：差 1 键到倍率档时预告，把 ×2/×3 从「事后播报」变成追逐目标
        if streak == GameScoreboard.comboTier2 - 1 {
            rewardText("再对 1 键，火力翻倍！",
                       at: CGPoint(x: rocketPoint.x + 130, y: rocketPoint.y + 30), fontSize: 17)
        } else if streak == GameScoreboard.comboTier3 - 1 {
            rewardText("再对 1 键，火力全开 ×3！",
                       at: CGPoint(x: rocketPoint.x + 130, y: rocketPoint.y + 30), fontSize: 17)
        }
        advanceClimb(by: 1)
        if streak >= 3 {
            // 锚在火箭右下方：词牌骑在正上方、鼻尖贴着卡底，中间塞不下喝彩
            comboShout(streak: streak, at: CGPoint(x: rocketPoint.x + 70, y: rocketPoint.y - 58))
        }
    }

    override func onWrong() {
        advanceClimb(by: -1)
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
        // 词奖励 +2 格；黄金词再多 +1 格（renderUnit 换词时立的 flag 在此兑现）
        var bonus: CGFloat = 2
        if goldenWord {
            bonus += 1
            goldenWord = false
            rewardText("超级词 +1 格！", at: CGPoint(x: wordPoint.x + 96, y: wordPoint.y), fontSize: 18)
            burstStars(at: wordPoint, count: 10, spread: 52)
        }
        advanceClimb(by: bonus)
    }

    override func onSessionCompleted() {
        // 终局冲刺：爬升一口气补满——庆祝横幅弹起时，火箭正冲进星空。
        // 剩余未穿的环随世界滑落静默记过（不再逐环喝彩，避免与横幅抢戏）
        achievedProgress = progress
        climb = journeyTotal
        ringsPassed = Array(repeating: true, count: Self.ringFractions.count)
        glideWorld(duration: 0.9)
        renderWorld()
        burstStars(at: CGPoint(x: rocketPoint.x, y: rocketPoint.y + 40), count: 14, spread: 72)
        flameNode.removeAction(forKey: "burst")
        flameNode.run(.sequence([.scale(to: 2.2, duration: 0.25), .scale(to: 1, duration: 0.4)]),
                      withKey: "burst")
    }

    override func celebrationText() -> String { "🚀 冲上云霄！" }

    /// 结算层徽标：飞到多高是本局的招牌成绩（按终局冲刺前的打字实绩折算，
    /// 满程 = 10 万米卡门线）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "gauge", text: "飞到 \(metersText(achievedProgress)) 高空")
    }
}
