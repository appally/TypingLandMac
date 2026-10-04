import Foundation
import SpriteKit
import TypeStarCore

/// 「星豆迷宫」：星仓鼠沿环形跑道前进，打对一键走一格、吃掉路上的星豆
/// （小豆 +5 分、大星豆 +25 分并计 5 颗星豆）；星云怪的步速与**词进度**同源——
/// 当前词每推进一个四分位怪追 1 格、打错再追 1 格，完词被星尘冲击推退 3 格
/// （停手时世界静止：无计时器纪律，磨蹭的压力由「这一词打多久」承担）；
/// 距离 6 格内进入预警（怪变热色 + 脉冲 + 威胁弧段把危险直接染在轨道上）；
/// 追上时被挠痒痒——怪被击退到远端重整，仓鼠掉一颗已收星豆（不判负）。
/// 大星豆开启「反吃」窗口：直到当前词打完，怪变蓝掉头逃，此时被追上改为
/// 反吃——怪重置 + 奖 20 分（吃豆人语法，窗口 = 词长，不引入任何计时器）。
/// 一局最后两个词是金色词（词卡描金、分数 ×2）——终局有一段看得见的冲刺；
/// 连错 3 次在词卡下浮出下一颗键帽提示（打对即收）；吃满一圈触发绕场庆典。
/// playerIdx / ghostIdx 是唯一状态，事件当帧更新；位置全是指定格点的
/// 确定性函数，SKAction 只做 0.1 秒的滑行过场，repeatForever 只挂装饰层。
final class StarMazeScene: TypingGameScene {

    private var mazeNode = SKShapeNode()
    private var hamsterNode = SKNode()
    /// 表演层载体：呼吸/翻转等动画挂这层，锚点（定位/朝向）留给状态机
    private var hamsterFigure = SKNode()
    private var ghostNode = SKNode()
    private var ghostFigure = SKNode()
    /// 幽灵身体（威胁预警要改色）
    private var ghostBlob: SKShapeNode?
    private var wordPill = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var pelletNodes: [SKNode] = []

    private var playerIdx = 0
    private var ghostIdx = 0
    private var pelletCount = 0
    private var eaten: Set<Int> = []
    /// 当前词已推进的四分位数（0–3）：怪的步速 = 词进度，不再数正确键
    private var lastQuarter = 0
    /// 反吃窗口 = 大星豆被吃掉时的词序号；窗口内 activeEngine.unitIndex 相等
    private var powerWordIndex: Int?
    /// 连续打错计数（≥3 触发键帽提示；打对归零）
    private var wrongStreak = 0
    /// 当前词是否金色词（一局最后两词，分数 ×2；换词当帧由 renderUnit 判定）
    private var wordIsGold = false
    /// 金色词的长度（完词时算 ×2 加成用；存值避开 sessionCompleted 流里
    /// engine.unitIndex 口径不确定的问题）
    private var goldWordLength: Int?
    private let cellCount = 36
    /// 吃满一圈的绕场加成（走统一记分板，飘字讲清「吃豆 → 涨分」的因果）
    private static let lapBonus = 30
    /// 幽灵预警距离（格）：进入后变热色 + 脉冲
    private static let ghostAlertGap = 6
    /// 星豆进分数：小豆 +5、大星豆 +25——「馋」要有分数回报（大星豆计 5 颗星豆）
    private static let pelletScore = 5
    private static let bigPelletScore = 25
    /// 反吃奖励：怪重置 + 20 分（吃豆人「能量豆反杀」的记忆点）
    private static let reverseEatScore = 20
    /// 连错多少次后浮现键帽提示
    private static let keyHintAfterWrong = 3
    private var backdrop: SKSpriteNode?

    /// 环形迷宫道：圆角矩形跑道的均匀采样
    private var cells: [CGPoint] = []
    private var trackRect: CGRect = .zero
    private var trackCorner: CGFloat = 0
    private var cellSpacing: CGFloat = 0
    /// 威胁弧段：怪→仓鼠之间的轨道段预警染色（危险的范围与方向画在跑道上）
    private var alertArc = SKShapeNode()
    /// 跑道三层：轨基（下移深色，出厚度）/ 主轨 / 顶缘亮线（光从上来的高光）。
    /// 单根等宽描边是「示意图」，三层才读得出「一条可以跑的道」
    private var trackBase = SKShapeNode()
    private var trackShine = SKShapeNode()
    /// 星豆计数胶囊（左上角资源位，makeScorePill 仅存用途之一）
    private var pelletChip: (pill: SKShapeNode, text: SKLabelNode)?
    /// 怪瞳孔（看向仓鼠）与其静息位：威胁方向读得出来
    private var ghostPupils: [SKShapeNode] = []
    private var ghostPupilBase: [CGPoint] = []
    /// 上一次渲染的已打前缀长度（== typed-1 时触发字母小跳）
    private var lastTypedCount = 0
    /// 连击火焰条（词卡正下方）：离下一倍率档的进度，×2 后转热色
    private var comboBarBg = SKShapeNode()
    private var comboBarFill = SKShapeNode()
    /// 键帽提示（连错 3 次浮现，打对即收）
    private var keyHint: SKNode?

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .starMaze)
        backgroundColor = SKColor(red: 0.14, green: 0.12, blue: 0.24, alpha: 1)
        backdrop = GameBackdrop.sprite(named: "nightSky", opacity: 0.45)
        if let backdrop { addChild(backdrop) }
        buildAtmosphere()
        buildScenery()
        buildActors()
        rebuildCells()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        rebuildStarfield()
        layoutAtmosphere()
        rebuildCells()
        layoutScenery()
        placeAll(animated: false)
        refreshPellets()
        refreshGhostThreat()
    }

    // MARK: 氛围层

    /// 夜空的「活着」三件套：星云光斑给颜色深浅、程序化星空给闪烁、
    /// 低频流星给偶发的惊喜。nightSky 水彩只提供纹理，压到 0.45 后
    /// 画面发闷——三层氛围叠上去夜空才有纵深（全部垫在内容之下、纯装饰）
    private func buildAtmosphere() {
        let nebulaA = GameArt.glowSprite(diameter: 430,
                                         color: SKColor(red: 0.36, green: 0.44, blue: 0.98, alpha: 1))
        nebulaA.name = "nebulaA"
        nebulaA.alpha = 0.10
        nebulaA.zPosition = -18
        addChild(nebulaA)
        let nebulaB = GameArt.glowSprite(diameter: 520,
                                         color: SKColor(red: 0.56, green: 0.36, blue: 0.94, alpha: 1))
        nebulaB.name = "nebulaB"
        nebulaB.alpha = 0.09
        nebulaB.zPosition = -18
        addChild(nebulaB)
        rebuildStarfield()
        buildMeteor()
        layoutAtmosphere()
    }

    /// 程序化星空：种子固定，同尺寸下布局稳定（resize 重建，边缘不缺星）
    private func rebuildStarfield() {
        childNode(withName: "starfield")?.removeFromParent()
        GameArt.starField(in: size, count: 48, parent: self, seed: 11, sparkles: 7)
        childNode(withName: "starfield")?.zPosition = -17
    }

    /// 流星：亮头 + 拖尾光痕，从右上向左下划过（repeatForever 挂装饰层，
    /// 与状态机无关；resize 后按新视口重算轨迹）
    private func buildMeteor() {
        let meteor = SKNode()
        meteor.name = "meteor"
        let trail = SKShapeNode(rectOf: CGSize(width: 30, height: 2.2), cornerRadius: 1.1)
        trail.fillColor = SKColor(red: 0.85, green: 0.92, blue: 1.0, alpha: 0.7)
        trail.strokeColor = .clear
        trail.position = CGPoint(x: -17, y: 0)   // 亮头在原点，拖尾向运动反方向延伸
        meteor.addChild(trail)
        let head = SKShapeNode(circleOfRadius: 1.6)
        head.fillColor = SKColor(white: 1, alpha: 0.95)
        head.strokeColor = .clear
        meteor.addChild(head)
        meteor.zPosition = -16
        addChild(meteor)
        runMeteorLoop()
    }

    private func runMeteorLoop() {
        guard let meteor = childNode(withName: "meteor") else { return }
        meteor.removeAction(forKey: "meteorLoop")
        let dx = -size.width * 0.42
        let dy = -size.height * 0.5
        meteor.zRotation = atan2(dy, dx)
        let start = CGPoint(x: size.width * 0.88, y: size.height * 0.98)
        meteor.position = start
        // 头尾两段淡入淡出夹住匀速段：凭空出现/消失的流星会穿帮
        let cycle = SKAction.sequence([
            .run { [weak meteor] in meteor?.alpha = 0 },
            .group([
                .move(by: CGVector(dx: dx, dy: dy), duration: 1.5),
                .sequence([.fadeAlpha(to: 0.85, duration: 0.25),
                           .wait(forDuration: 0.7),
                           .fadeAlpha(to: 0, duration: 0.55)]),
            ]),
        ])
        meteor.run(.repeatForever(.sequence([.wait(forDuration: 5.5), cycle])), withKey: "meteorLoop")
    }

    private func layoutAtmosphere() {
        childNode(withName: "nebulaA")?.position = CGPoint(x: size.width * 0.22, y: size.height * 0.10)
        childNode(withName: "nebulaB")?.position = CGPoint(x: size.width * 0.82, y: size.height * 0.88)
        runMeteorLoop()
    }

    // MARK: 场景

    private func rebuildCells() {
        // 跑道外接场景，留出上下词牌与计分空间
        let w = size.width * 0.78
        let h = size.height * 0.58
        let rect = CGRect(x: size.width / 2 - w / 2, y: size.height * 0.34 - h / 2, width: w, height: h)
        let corner: CGFloat = min(w, h) / 2
        let track = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        mazeNode.path = track
        trackBase.path = track
        trackShine.path = track
        trackRect = rect
        trackCorner = corner

        // 沿跑道按弧长均分采样 cellCount 个格点（解析式，不数值步进）
        let spacing = trackLength(rect: rect, corner: corner) / CGFloat(cellCount)
        cellSpacing = spacing
        cells = (0..<cellCount).map { i in
            pointOnTrack(rect: rect, corner: corner, at: (CGFloat(i) + 0.5) * spacing)
        }

        // 星豆撒在格点上：亮豆 + 底下常驻的暗色凹槽——吃掉后凹槽留痕，
        // 「这一圈还剩多少」一眼可读，不必数屏上的星豆。大星豆带金色光晕
        // 与慢速自转，「发光的大 = 更值钱」的孩子语法要一眼成立
        for node in pelletNodes { node.removeFromParent() }
        pelletNodes.removeAll()
        for (i, cell) in cells.enumerated() {
            let pellet = SKNode()
            let socket = SKShapeNode(circleOfRadius: 3)
            // 凹槽是吃掉后的痕迹：比轨道深两档的「空穴」，亮轨上才读得出
            socket.fillColor = SKColor(red: 0.20, green: 0.18, blue: 0.40, alpha: 0.85)
            socket.strokeColor = .clear
            pellet.addChild(socket)
            let big = i % 9 == 0
            if big {
                let halo = GameArt.glowSprite(diameter: 40,
                                              color: SKColor(red: 1, green: 0.82, blue: 0.30, alpha: 1))
                halo.name = "pelletHalo"
                halo.alpha = 0.42
                pellet.addChild(halo)
            }
            let dot = SKShapeNode(path: Self.starPath(radius: big ? 11 : 6))
            dot.fillColor = big ? SKColor(red: 1, green: 0.82, blue: 0.3, alpha: 1)
                                : SKColor(red: 1, green: 0.93, blue: 0.6, alpha: 0.9)
            dot.strokeColor = .clear
            dot.name = "pelletDot"
            pellet.addChild(dot)
            if big {
                dot.run(.repeatForever(.rotate(byAngle: .pi * 2, duration: 7)), withKey: "spin")
            }
            pellet.position = cell
            pellet.zPosition = 0.5
            addChild(pellet)
            pelletNodes.append(pellet)
            // 错拍闪烁：核心收集物要比背景星点更「馋人」（纯装饰，挂动画时钟）
            let dim = SKAction.fadeAlpha(to: 0.55, duration: 0.9)
            dim.timingMode = .easeInEaseOut
            let bright = SKAction.fadeAlpha(to: 1, duration: 0.9)
            bright.timingMode = .easeInEaseOut
            pellet.run(.sequence([
                .wait(forDuration: Double(i) * 0.13),
                .repeatForever(.sequence([dim, bright])),
            ]), withKey: "twinkle")
        }
    }

    /// 圆角矩形跑道周长
    private func trackLength(rect: CGRect, corner: CGFloat) -> CGFloat {
        2 * (rect.width - 2 * corner) + 2 * (rect.height - 2 * corner) + 2 * .pi * corner
    }

    /// 圆角矩形跑道上的弧长取点（从上边中点顺时针一整圈）。
    /// 八段直线/圆弧各自携带长度，按累计弧长定位，格点间距均匀。
    private func pointOnTrack(rect: CGRect, corner: CGFloat, at dist: CGFloat) -> CGPoint {
        let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        let midX = rect.midX
        let cxR = maxX - corner, cxL = minX + corner
        let cyT = maxY - corner, cyB = minY + corner
        let halfW = rect.width / 2 - corner
        let midH = rect.height - 2 * corner
        let arc = .pi * corner / 2

        let segments: [(CGFloat, (CGFloat) -> CGPoint)] = [
            (halfW, { f in CGPoint(x: midX + f * halfW, y: maxY) }),
            (arc, { f in let a = .pi / 2 * (1 - f)
                     return CGPoint(x: cxR + cos(a) * corner, y: cyT + sin(a) * corner) }),
            (midH, { f in CGPoint(x: maxX, y: cyT - f * midH) }),
            (arc, { f in let a = -.pi / 2 * f
                     return CGPoint(x: cxR + cos(a) * corner, y: cyB + sin(a) * corner) }),
            (halfW * 2, { f in CGPoint(x: cxR - f * halfW * 2, y: minY) }),
            (arc, { f in let a = .pi + .pi / 2 * f
                     return CGPoint(x: cxL + cos(a) * corner, y: cyB + sin(a) * corner) }),
            (midH, { f in CGPoint(x: minX, y: cyB + f * midH) }),
            (arc, { f in let a = .pi - .pi / 2 * f
                     return CGPoint(x: cxL + cos(a) * corner, y: cyT + sin(a) * corner) }),
            (halfW, { f in CGPoint(x: cxL + f * halfW, y: maxY) }),
        ]
        var target = max(0, dist)
        for (len, point) in segments {
            if target <= len, len > 0 { return point(target / len) }
            target -= len
        }
        return CGPoint(x: midX, y: maxY)
    }

    private func buildScenery() {
        // 轨基：比主轨宽、整体下沉——跑道「骑」在一道深色路基上的厚度感
        trackBase = SKShapeNode(path: CGPath(rect: .zero, transform: nil))
        trackBase.fillColor = .clear
        trackBase.strokeColor = SKColor(red: 0.29, green: 0.31, blue: 0.60, alpha: 1)
        trackBase.lineWidth = 14
        trackBase.lineCap = .round
        trackBase.zPosition = -0.02
        trackBase.position = CGPoint(x: 0, y: -3)
        trackBase.name = "trackBase"
        addChild(trackBase)

        mazeNode = SKShapeNode(path: CGPath(rect: .zero, transform: nil))
        mazeNode.fillColor = .clear
        mazeNode.strokeColor = SKColor(red: 0.45, green: 0.48, blue: 0.85, alpha: 0.9)
        mazeNode.lineWidth = 10
        mazeNode.lineCap = .round
        mazeNode.glowWidth = 1.2
        mazeNode.name = "mazeTrack"
        addChild(mazeNode)

        // 顶缘亮线：贴着主轨上缘的一丝高光——「光从上方来」是整幅画面
        // 统一的光照假设，轨道有了受光面才从线条变成体
        trackShine = SKShapeNode(path: CGPath(rect: .zero, transform: nil))
        trackShine.fillColor = .clear
        trackShine.strokeColor = SKColor(red: 0.67, green: 0.70, blue: 0.98, alpha: 0.55)
        trackShine.lineWidth = 2.6
        trackShine.lineCap = .round
        trackShine.zPosition = 0.02
        trackShine.position = CGPoint(x: 0, y: 2.6)
        trackShine.name = "trackShine"
        addChild(trackShine)

        // 威胁弧段：预警时把怪→仓鼠的轨道段染热色（路径在 refreshGhostThreat 重建）
        alertArc = SKShapeNode(path: CGMutablePath())
        alertArc.fillColor = .clear
        alertArc.strokeColor = Self.ghostHotColor
        alertArc.lineWidth = 13
        alertArc.lineCap = .round
        alertArc.glowWidth = 4
        alertArc.zPosition = 0.35
        alertArc.isHidden = true
        alertArc.name = "alertArc"
        addChild(alertArc)

        // 星豆计数进局内 HUD：招牌收集物不再只在结算层出现（左上角资源位）。
        // 图标用自绘矢量星（与场上豆子同形），emoji 星的彩色质感与全场景
        // 的贴纸矢量风不同族
        pelletChip = makeScorePill(label: "", fill: GameArt.cardFill,
                                   border: SKColor(red: 0.95, green: 0.72, blue: 0.45, alpha: 0.9),
                                   textColor: SKColor(red: 0.44, green: 0.47, blue: 0.64, alpha: 1))
        if let chip = pelletChip {
            let starIcon = SKShapeNode(path: Self.starPath(radius: 7.5))
            starIcon.fillColor = SKColor(red: 1, green: 0.82, blue: 0.30, alpha: 1)
            starIcon.strokeColor = SKColor(red: 0.85, green: 0.62, blue: 0.15, alpha: 1)
            starIcon.lineWidth = 1.2
            starIcon.zPosition = 21.05
            starIcon.name = "pelletIcon"
            starIcon.position = CGPoint(x: -28, y: 0)
            chip.pill.addChild(starIcon)
            addChild(chip.pill)
            addChild(chip.text)
        }

        // 词卡放跑道正中央（字母是主角）；卡随字加高。贴纸投影托住卡的
        // 厚度——投影跟卡同路径（layoutWordPill 里同步），暗底上压出
        // 「卡浮在跑道上空」的一层影
        wordPill = SKShapeNode(rectOf: CGSize(width: 200, height: 46), cornerRadius: 20)
        wordPill.fillColor = GameArt.cardFill
        wordPill.strokeColor = GameArt.cardBorder
        wordPill.lineWidth = 2.5
        wordPill.name = "mazeWordPill"
        let pillShadow = SKShapeNode(rectOf: CGSize(width: 10, height: 10), cornerRadius: 5)
        pillShadow.name = "wordPillShadow"
        pillShadow.fillColor = SKColor(white: 0.02, alpha: 0.35)
        pillShadow.strokeColor = .clear
        pillShadow.zPosition = -0.1
        pillShadow.position = CGPoint(x: 0, y: -3.5)
        wordPill.addChild(pillShadow)
        addChild(wordPill)
        wordLabel.name = "mazeWordLabel"
        wordLabel.verticalAlignmentMode = .center   // 默认 baseline 会让字在胶囊里偏上
        addChild(wordLabel)

        // 连击火焰条：跑道正中央的词卡下面一条细弧——「离下一档火力多远」
        // 常驻可读（倍率播报只在到档瞬间响一次，进度要有个家）。
        // 暗底上 0.14 白只剩一道划痕，提到 0.20 并加宽，让「空槽」本身可读
        comboBarBg = SKShapeNode(rectOf: CGSize(width: 140, height: 6), cornerRadius: 3)
        comboBarBg.fillColor = SKColor(white: 1, alpha: 0.20)
        comboBarBg.strokeColor = .clear
        comboBarBg.name = "comboBarBg"
        comboBarBg.zPosition = 2
        addChild(comboBarBg)
        comboBarFill = SKShapeNode()
        comboBarFill.fillColor = SKColor(red: 0.98, green: 0.62, blue: 0.20, alpha: 0.9)
        comboBarFill.strokeColor = .clear
        comboBarFill.glowWidth = 1.2
        comboBarFill.name = "comboBarFill"
        comboBarFill.zPosition = 2.1
        addChild(comboBarFill)

        layoutScenery()
    }

    private func layoutScenery() {
        // 词卡放环形跑道正中央：旧位 (0.88h) 与基类记分板（h-34，zPosition 21）
        // 在 272 高视口下完全重叠，词被「得分」胶囊整个压住，打字进度不可读。
        // 跑道内部（0.34h 是跑道矩形的纵向圆心）约占场景 40% 面积且全程闲置，
        // 词卡搬进来既解除遮挡，也把视线锚回奖励发生的游戏区
        childNode(withName: "mazeWordPill")?.position = CGPoint(x: size.width / 2, y: size.height * 0.34)
        childNode(withName: "mazeWordLabel")?.position = CGPoint(x: size.width / 2, y: size.height * 0.34)
        // 连击条贴在词卡正下方；键帽提示再往下一档（仅连错后出现）
        let comboY = size.height * 0.34 - 31
        comboBarBg.position = CGPoint(x: size.width / 2, y: comboY)
        comboBarFill.position = CGPoint(x: size.width / 2, y: comboY)
        keyHint?.position = CGPoint(x: size.width / 2, y: comboY - 23)
        // 星豆胶囊：左上角资源位，与顶部中央记分胶囊同高；文字让位给
        // 左侧的矢量星标（buildScenery 里挂进胶囊）右移一字
        if let chip = pelletChip {
            let p = CGPoint(x: 58, y: size.height - 34)
            chip.pill.position = p
            chip.text.position = CGPoint(x: p.x + 10, y: p.y)
        }
    }

    private func buildActors() {
        // 仓鼠：锚点管定位/朝向翻转/被抓旋转，五官都挂表演层（静息呼吸不与状态打架）
        hamsterNode.name = "hamster"
        hamsterNode.zPosition = 1   // 压过星豆（0.5），豆子不能再画在仓鼠身上
        // 暖光晕垫在身后：暗夜背景 + 紫轨上，主角要有一圈「被照亮」的
        // 轮廓光才压得住场面（挂 hamsterNode 内 z=-1，翻转/旋转跟着走）
        let hamsterHalo = GameArt.glowSprite(diameter: 64,
                                             color: SKColor(red: 1.0, green: 0.85, blue: 0.5, alpha: 1))
        hamsterHalo.alpha = 0.30
        hamsterHalo.zPosition = -1
        hamsterNode.addChild(hamsterHalo)
        let fur = SKColor(red: 0.98, green: 0.80, blue: 0.45, alpha: 1)
        let body = SKShapeNode(circleOfRadius: 18)
        body.fillColor = fur
        body.strokeColor = GameArt.outline(fur)
        body.lineWidth = 3
        hamsterFigure.addChild(body)
        for dx in [-10.5, 10.5] {
            let ear = SKShapeNode(circleOfRadius: 6)
            ear.fillColor = fur
            ear.strokeColor = GameArt.outline(fur)
            ear.lineWidth = 2.4
            ear.position = CGPoint(x: dx, y: 16.5)
            hamsterFigure.addChild(ear)
            let inner = SKShapeNode(circleOfRadius: 2.6)
            inner.fillColor = SKColor(red: 0.95, green: 0.70, blue: 0.65, alpha: 1)
            inner.strokeColor = .clear
            inner.position = CGPoint(x: dx, y: 16.5)
            hamsterFigure.addChild(inner)
        }
        // 两只圆眼 + 高光 + 腮红 + 小门牙（正面朝向，翻转时脸跟着走）
        for dx in [-7.0, 7.0] {
            let eye = SKShapeNode(circleOfRadius: 4)
            eye.fillColor = SKColor(white: 0.2, alpha: 1)
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: 3.5)
            hamsterFigure.addChild(eye)
            let glint = SKShapeNode(circleOfRadius: 1.3)
            glint.fillColor = .white
            glint.strokeColor = .clear
            glint.position = CGPoint(x: dx + 1.3, y: 5)
            hamsterFigure.addChild(glint)
        }
        for dx in [-13.0, 13.0] {
            let blush = SKShapeNode(ellipseOf: CGSize(width: 7, height: 4.2))
            blush.fillColor = SKColor(red: 0.98, green: 0.60, blue: 0.55, alpha: 0.6)
            blush.strokeColor = .clear
            blush.position = CGPoint(x: dx, y: -3.5)
            hamsterFigure.addChild(blush)
        }
        let nose = SKShapeNode(circleOfRadius: 1.9)
        nose.fillColor = SKColor(red: 0.85, green: 0.55, blue: 0.45, alpha: 1)
        nose.strokeColor = .clear
        nose.position = CGPoint(x: 0, y: -1.2)
        hamsterFigure.addChild(nose)
        hamsterNode.addChild(hamsterFigure)
        addChild(hamsterNode)
        // 静息呼吸：夜间场景按键之间完全静止会显得「死」，呼吸是最低成本的生命感
        let breathe = SKAction.sequence([
            .group([.scaleX(to: 0.97, duration: 0.8), .scaleY(to: 1.05, duration: 0.8)]),
            .group([.scaleX(to: 1.0, duration: 0.8), .scaleY(to: 1.0, duration: 0.8)]),
        ])
        breathe.timingMode = .easeInEaseOut
        hamsterFigure.run(.repeatForever(breathe), withKey: "idle")

        // 星云怪：经典"裙摆"幽灵剪影（圆顶 + 波浪下摆），比光板圆有辨识度
        ghostNode.name = "ghost"
        ghostNode.zPosition = 1
        let ghostHalo = GameArt.glowSprite(diameter: 58,
                                           color: SKColor(red: 0.62, green: 0.55, blue: 1.0, alpha: 1))
        ghostHalo.alpha = 0.30
        ghostHalo.zPosition = -1
        ghostNode.addChild(ghostHalo)
        let blob = SKShapeNode(path: {
            let p = CGMutablePath()
            p.addArc(center: .zero, radius: 16, startAngle: 0, endAngle: .pi, clockwise: false)
            p.addLine(to: CGPoint(x: -16, y: -11.5))
            let scallops: [(CGFloat, CGFloat)] = [(-16.0, 0), (-8.0, 0), (0, 0), (8.0, 0)]
            for (cx, _) in scallops {
                p.addArc(center: CGPoint(x: cx + 4, y: -12), radius: 4,
                         startAngle: .pi, endAngle: 0, clockwise: true)
            }
            p.closeSubpath()
            return p
        }())
        blob.fillColor = Self.ghostCalmColor
        blob.strokeColor = Self.ghostOutline
        blob.lineWidth = 2.4
        blob.glowWidth = 2
        ghostBlob = blob
        ghostFigure.addChild(blob)
        for dx in [-6.5, 6.5] {
            let gEye = SKShapeNode(circleOfRadius: 3.4)
            gEye.fillColor = .white
            gEye.strokeColor = .clear
            gEye.position = CGPoint(x: dx, y: 3)
            ghostFigure.addChild(gEye)
            let pupil = SKShapeNode(circleOfRadius: 1.6)
            pupil.fillColor = SKColor(white: 0.15, alpha: 1)
            pupil.strokeColor = .clear
            pupil.position = CGPoint(x: dx + 1.1, y: 3)
            ghostFigure.addChild(pupil)
            ghostPupils.append(pupil)
            ghostPupilBase.append(pupil.position)
        }
        ghostNode.addChild(ghostFigure)
        addChild(ghostNode)
        // 幽灵悬浮（威胁脉冲挂同一表演层，缩放与位移可叠加）
        let hover = SKAction.sequence([
            .moveBy(x: 0, y: 3, duration: 1.1),
            .moveBy(x: 0, y: -3, duration: 1.1),
        ])
        hover.timingMode = .easeInEaseOut
        ghostFigure.run(.repeatForever(hover), withKey: "idle")
    }

    /// 幽灵体色：平静（亮雾紫）/ 预警（热粉）两档，预警档由 refreshGhostThreat 切换。
    /// 静息态提亮 + 亮描边 + 泛光：暗夜背景和紫轨上，旧版雾紫怪几乎隐身
    private static let ghostCalmColor = SKColor(red: 0.70, green: 0.62, blue: 1.0, alpha: 0.97)
    private static let ghostHotColor = SKColor(red: 0.95, green: 0.52, blue: 0.60, alpha: 0.97)
    /// 反吃窗口内的「可猎」蓝（吃豆人语法：能量豆后的惊慌蓝幽灵）
    private static let ghostPowerColor = SKColor(red: 0.35, green: 0.62, blue: 0.98, alpha: 0.97)
    /// 亮描边：暗底上深色描边不可见，改用奶油白
    private static let ghostOutline = SKColor(red: 0.93, green: 0.91, blue: 1.0, alpha: 0.9)

    private func point(at idx: Int) -> CGPoint {
        guard !cells.isEmpty else { return .zero }
        let n = cells.count
        return cells[((idx % n) + n) % n]
    }

    private func placeAll(animated: Bool) {
        let apply: (SKNode, CGPoint) -> Void = { node, p in
            if animated {
                node.run(.move(to: p, duration: 0.1), withKey: "step")
            } else {
                node.removeAction(forKey: "step")
                node.position = p
            }
        }
        apply(hamsterNode, point(at: playerIdx))
        apply(ghostNode, point(at: ghostIdx))
        updateGhostGaze()
    }

    /// 怪瞳孔看向仓鼠：环形跑道上「谁追谁」靠它定向（纯装饰，状态仍是 idx）
    private func updateGhostGaze() {
        guard !ghostPupils.isEmpty else { return }
        let h = point(at: playerIdx), g = point(at: ghostIdx)
        let vx = h.x - g.x, vy = h.y - g.y
        let len = max(((vx * vx + vy * vy).squareRoot()), 1)
        let ox = vx / len * 1.4, oy = vy / len * 1.4
        for (i, pupil) in ghostPupils.enumerated() {
            let base = ghostPupilBase[i]
            pupil.position = CGPoint(x: base.x + ox, y: base.y + oy)
        }
    }

    private func refreshPellets() {
        // 只藏亮豆/光晕、留凹槽：吃过的格子有痕迹，一圈进度一眼可读
        for (i, node) in pelletNodes.enumerated() {
            let isEaten = eaten.contains(i)
            node.childNode(withName: "pelletDot")?.isHidden = isEaten
            node.childNode(withName: "pelletHalo")?.isHidden = isEaten
        }
    }

    /// 星豆计数胶囊刷新 + 入账脉冲（图标是常驻矢量星，这里只刷数字）
    private func renderPelletChip() {
        guard let chip = pelletChip else { return }
        chip.text.text = "\(pelletCount)"
        squashPulse(chip.pill, amount: 0.12, withKey: "pelletChipPulse")
    }

    /// 连击火焰条：填充比例 = 离下一倍率档的进度（阈值取自 GameScoreboard
    /// 阶梯唯一出处）；×2 档后转热色，打错即清空——「别打错」有个看得见的仪表
    private func updateComboBar() {
        let t2 = CGFloat(GameScoreboard.comboTier2)
        let t3 = CGFloat(GameScoreboard.comboTier3)
        let s = CGFloat(streak)
        let progress: CGFloat
        let hot: Bool
        if s >= t3 {
            progress = 1; hot = true
        } else if s >= t2 {
            progress = (s - t2) / (t3 - t2); hot = true
        } else {
            progress = s / t2; hot = false
        }
        guard progress > 0.03 else {
            comboBarFill.path = nil
            return
        }
        let w = 140 * progress
        comboBarFill.path = CGPath(roundedRect: CGRect(x: -70, y: -3, width: w, height: 6),
                                   cornerWidth: 3, cornerHeight: 3, transform: nil)
        comboBarFill.fillColor = hot
            ? SKColor(red: 1.0, green: 0.45, blue: 0.15, alpha: 0.95)
            : SKColor(red: 0.98, green: 0.62, blue: 0.20, alpha: 0.9)
    }

    /// 键帽提示：词卡下方一颗放大的键帽 + 「下一个键」小字。
    /// 连错 3 次浮现（事件源触发，无计时器），打对/换词即收
    private func makeKeyHint() -> SKNode {
        let group = SKNode()
        group.name = "keyHint"
        group.zPosition = 3
        let cap = SKShapeNode(rectOf: CGSize(width: 30, height: 30), cornerRadius: 7)
        cap.fillColor = GameArt.cardFill
        cap.strokeColor = GameArt.cardBorder
        cap.lineWidth = 2
        cap.name = "keyHintCap"
        group.addChild(cap)
        let letter = SKLabelNode(text: "")
        letter.fontName = GameArt.roundedFontName
        letter.fontSize = 17
        letter.fontColor = SKColor(red: 0.93, green: 0.50, blue: 0.05, alpha: 1)
        letter.verticalAlignmentMode = .center
        letter.horizontalAlignmentMode = .center
        letter.name = "keyHintLetter"
        group.addChild(letter)
        let caption = SKLabelNode(text: "下一个键")
        caption.fontName = GameArt.cjkFont(11).fontName   // 圆体-简，全游戏中文同一族
        caption.fontSize = 11
        caption.fontColor = SKColor(red: 0.62, green: 0.60, blue: 0.78, alpha: 1)
        caption.verticalAlignmentMode = .center
        caption.position = CGPoint(x: 44, y: 0)
        group.addChild(caption)
        return group
    }

    private func showKeyHint(expected: Character) {
        if keyHint == nil {
            keyHint = makeKeyHint()
            if let hint = keyHint { addChild(hint) }
            layoutScenery()
        }
        guard let hint = keyHint else { return }
        hint.isHidden = false
        (hint.childNode(withName: "keyHintLetter") as? SKLabelNode)?.text = expected.uppercased()
        popIn(hint, from: 0.6, withKey: "keyHintPop")
    }

    private func hideKeyHint() {
        keyHint?.isHidden = true
    }

    // MARK: 表现钩子

    override func resetGame() {
        playerIdx = 0
        ghostIdx = cellCount / 2
        pelletCount = 0
        lastQuarter = 0
        powerWordIndex = nil
        wrongStreak = 0
        wordIsGold = false
        goldWordLength = nil
        lastTypedCount = 0
        eaten.removeAll()
        placeAll(animated: false)
        refreshPellets()
        renderPelletChip()
        hideKeyHint()
        updateComboBar()
        refreshGhostThreat()
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            removeAction(forKey: "wrongFlash")
            lastTypedCount = 0
            wrongStreak = 0
            hideKeyHint()
            // 金色词：一局最后两个词——词卡描金 + 分数 ×2，终局有看得见的冲刺
            wordIsGold = isSessionEnding
            if wordIsGold {
                goldWordLength = unit.count
                if let engine = activeEngine,
                   engine.unitIndex == max(engine.units.count - 2, 0) {
                    rewardText("金色词 分数 ×2！", at: CGPoint(x: size.width / 2, y: size.height * 0.34 + 46),
                               color: SKColor(red: 0.98, green: 0.74, blue: 0.16, alpha: 1), fontSize: 17)
                }
            }
            // 换词 = 反吃窗口按词序自动开合，威胁表现当帧跟上
            refreshGhostThreat()
            // 换词入场：词卡轻压弹回 + 文字小弹，把「新的一词」从静止画面里
            // 标出来（rest scale 均为 1，脉冲可安全叠加）
            squashPulse(wordPill, amount: 0.08, withKey: "wordPillPulse")
            popIn(wordLabel, from: 0.82, withKey: "wordLabelPop")
        }
        // 字母是主角：字号给足，例句级长词才收缩防溢出词卡
        let fontSize: CGFloat = unit.count > 14 ? 19 : (unit.count > 8 ? 24 : 30)
        // 恰好多打对一个键：刚打对的字母做小跳，与仓鼠的步伐同拍——
        // 词卡进度和场上主角的因果在时间轴上焊在一起
        if typed == lastTypedCount + 1 {
            hopLetter(in: unit, at: typed - 1, fontSize: fontSize)
        }
        lastTypedCount = typed
        layoutWordPill(width: max(130, CGFloat(unit.count) * (fontSize * 0.64) + 28))
        if wordIsGold {
            wordPill.strokeColor = SKColor(red: 0.95, green: 0.72, blue: 0.25, alpha: 1)
            wordPill.lineWidth = 3
            wordPill.glowWidth = 3
        } else {
            wordPill.strokeColor = GameArt.cardBorder
            wordPill.lineWidth = 2.5
            wordPill.glowWidth = 0
        }
        wordLabel.attributedText = styled(unit: unit, typed: typed, fontSize: fontSize)
    }

    /// 词卡布局：主卡与投影子节点同路径（投影挂在卡内 y-3.5，随卡同步变化）
    private func layoutWordPill(width pillW: CGFloat) {
        let path = CGPath(roundedRect: CGRect(x: -pillW / 2, y: -23, width: pillW, height: 46),
                          cornerWidth: 20, cornerHeight: 20, transform: nil)
        wordPill.path = path
        (wordPill.childNode(withName: "wordPillShadow") as? SKShapeNode)?.path = path
    }

    /// 是否处于一局的终局段（最后两词）
    private var isSessionEnding: Bool {
        guard let engine = activeEngine, engine.units.count >= 3 else { return false }
        return engine.unitIndex >= engine.units.count - 2
    }

    /// 刚打对的字母原位起跳淡出（替身演出，真身已在 styled 里点亮成绿）
    private func hopLetter(in unit: String, at index: Int, fontSize: CGFloat) {
        let ns = unit as NSString
        guard index >= 0, index < ns.length else { return }
        let font = GameArt.latinFont(fontSize)
        let ch = ns.substring(with: NSRange(location: index, length: 1))
        let prefixW = ns.substring(to: index).size(withAttributes: [.font: font]).width
        let chW = ch.size(withAttributes: [.font: font]).width
        let totalW = ns.size(withAttributes: [.font: font]).width
        let hop = SKLabelNode(text: ch)
        hop.fontName = GameArt.roundedFontName
        hop.fontSize = fontSize
        hop.fontColor = SKColor(red: 0.10, green: 0.62, blue: 0.35, alpha: 1)
        hop.verticalAlignmentMode = .center
        hop.zPosition = 2
        hop.position = CGPoint(x: wordLabel.position.x - totalW / 2 + prefixW + chW / 2,
                               y: wordLabel.position.y)
        addChild(hop)
        hop.run(.sequence([
            .group([.moveBy(x: 0, y: 9, duration: 0.16),
                    .scale(to: 1.25, duration: 0.16)]),
            .group([.moveBy(x: 0, y: 3, duration: 0.12),
                    .fadeAlpha(to: 0, duration: 0.12)]),
            .removeFromParent(),
        ]))
    }

    /// 封面姿势：放大的星仓鼠在顶边、星云怪守对面（开局站位）+ 词卡——
    /// 「沿跑道吃豆、别被追上」的起跑线；双主角放大后不再被跑道吞掉；
    /// 计数胶囊/连击条/按键提示等 HUD 让位
    /// （GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        playerIdx = 0
        ghostIdx = (playerIdx + cellCount / 2) % cellCount
        placeAll(animated: false)
        hamsterNode.setScale(1.4)
        ghostNode.setScale(1.4)
        pelletChip?.pill.isHidden = true
        pelletChip?.text.isHidden = true
        comboBarBg.isHidden = true
        comboBarFill.isHidden = true
        keyHint?.isHidden = true
        let unit = "maze"
        let fontSize: CGFloat = 30
        layoutWordPill(width: max(130, CGFloat(unit.count) * (fontSize * 0.64) + 28))
        wordLabel.attributedText = styled(unit: unit, typed: 2, fontSize: fontSize)
    }

    override func onCorrect() {
        let previous = point(at: playerIdx)
        playerIdx += 1
        wrongStreak = 0
        hideKeyHint()
        // 星云怪的步速与词进度同源：当前词每推进一个四分位走 1 格（反吃窗口内
        // 掉头逃）。词中步步紧逼、完词一口气推退 3 格——「磨蹭」的压力由
        // 这一词打多久承担，停手时世界静止（无计时器纪律），节奏源依旧是击键
        if let engine = activeEngine, let unit = engine.currentUnit, !unit.isEmpty {
            let quarters = min(3, engine.charIndex * 4 / unit.count)
            let dir: Int = isPowered ? -1 : 1
            while lastQuarter < quarters {
                lastQuarter += 1
                ghostIdx = (ghostIdx + dir + cellCount * 2) % cellCount
            }
        }
        let cell = ((playerIdx % cellCount) + cellCount) % cellCount
        if !eaten.contains(cell) {
            eaten.insert(cell)
            // 大星豆（每 9 格一颗）一颗顶 5：「发光的大 = 更值钱」是孩子从
            // 所有游戏习得的通用语法，同值会打破它并让大星豆沦为纯装饰。
            // 星豆同时进分数：场景身份收集物必须有经济回报，否则「馋」会被
            // 记分板教成「没用」（旧版星豆只进结算徽标，吃满一圈约 3000 分里占 0）
            let big = cell % 9 == 0
            pelletCount += big ? 5 : 1
            scoreBonus(big ? Self.bigPelletScore : Self.pelletScore)
            // 大星豆开启「反吃」窗口：直到本词打完，怪变蓝可被反吃。
            // 窗口 = 词长，与打字节奏同源，不需要任何计时器
            if big {
                powerWordIndex = activeEngine?.unitIndex
                refreshGhostThreat()
            }
            pelletPop(at: point(at: cell), big: big)
            renderPelletChip()
        }
        // 吃完一整圈：小庆典 + 星豆重铺（状态当帧落定）
        if eaten.count == cellCount {
            eaten.removeAll()
            celebrateLap()
        }
        refreshPellets()
        placeAll(animated: true)
        // 仓鼠朝向移动方向（面向左时水平翻转）
        let now = point(at: playerIdx)
        let facingLeft = now.x < previous.x
        let targetScale: CGFloat = facingLeft ? -1 : 1
        if hamsterNode.xScale != targetScale {
            hamsterNode.xScale = targetScale
        }
        if streak >= 3 {
            comboShout(streak: streak, at: hamsterNode.position)
        }
        updateComboBar()
        checkGhostCatch()
    }

    /// 得分飘字从仓鼠位置起飞（仓鼠满场跑，默认屏中央锚点会断开因果）
    override var wordScoreAnchor: CGPoint { hamsterNode.position }

    /// 顶边跑道格点的喝彩会顶到计分胶囊底缘（272 高视口恰好相切），整体下让 10pt
    override func comboShout(streak: Int, at point: CGPoint) {
        super.comboShout(streak: streak, at: CGPoint(x: point.x, y: point.y - 10))
    }

    override func onWrong() {
        shakeNode(hamsterNode)
        advanceGhost()
        placeAll(animated: true)
        wrongStreak += 1
        updateComboBar()
        // 连错 3 次：词卡下方浮出下一颗键帽提示（事件源触发，无计时器；
        // 打对即收）——卡住的孩子有救生索，键帽画法与键位记忆同族
        if wrongStreak >= Self.keyHintAfterWrong, let expected = activeEngine?.expected {
            showKeyHint(expected: expected)
        }
        checkGhostCatch()
    }

    /// 星云怪逼近一格（打错时）
    private func advanceGhost() {
        ghostIdx = (ghostIdx + 1) % cellCount
    }

    /// 追上判定：反吃窗口内改为「反吃」（怪重置 + 奖励）；否则没收一颗星豆、
    /// 怪被击退到远端重整（不判负）。状态当帧落定：真身直接落到远端格点，
    /// 被抓点只留纯装饰的替身演出——旧版只改 ghostIdx 不重摆位置，孩子看到的
    /// 是「被抓了但幽灵还贴在那」
    private func checkGhostCatch() {
        let gap = ((playerIdx - ghostIdx) % cellCount + cellCount) % cellCount
        guard gap <= 1 else {
            refreshGhostThreat()
            return
        }
        if isPowered {
            reverseEatGhost()
            return
        }
        ghostIdx = (playerIdx + cellCount / 2) % cellCount
        pelletCount = max(0, pelletCount - 1)
        // 仓鼠被挠痒痒：晃一圈（体感是「痒」不是「痛」，与不判负的惩罚力度对齐）
        hamsterNode.run(.sequence([
            .rotate(toAngle: .pi, duration: 0.1),
            .rotate(toAngle: 0, duration: 0.12),
        ]))
        // 灰白眩晕星 + 专属音效 + 屏幕轻震与一瞬红晕：被抓是全场最强负反馈时刻，
        // 演出强度要配得上它（基类现成工具，此前一直没用）
        burstStars(at: hamsterNode.position, count: 8, spread: 40, colors: [
            SKColor(white: 0.80, alpha: 1),
            SKColor(white: 0.92, alpha: 1),
            Self.ghostCalmColor,
        ])
        SoundEngine.shared.play(.ghostCatch)
        screenShake(intensity: 5, withKey: "ghostCatchShake")
        flash(SKColor(red: 0.95, green: 0.45, blue: 0.5, alpha: 1), peak: 0.10, duration: 0.3)
        rewardText("被挠痒痒！星豆 -1", at: CGPoint(x: hamsterNode.position.x, y: hamsterNode.position.y + 42),
                   color: SKColor(red: 0.76, green: 0.72, blue: 0.85, alpha: 1), fontSize: 15)
        placeAll(animated: false)
        popIn(ghostNode, from: 0.4, withKey: "ghostPop")
        renderPelletChip()
        refreshGhostThreat()
    }

    /// 反吃：吃豆人「能量豆反杀」的记忆点——窗口内被追上不罚反奖。
    /// 怪被吞掉重置到远端，仓鼠白得 20 分和 2 颗星豆
    private func reverseEatGhost() {
        ghostIdx = (playerIdx + cellCount / 2) % cellCount
        pelletCount += 2
        scoreBonus(Self.reverseEatScore)
        burstStars(at: ghostNode.position, count: 12, spread: 44, colors: [
            Self.ghostPowerColor,
            SKColor(white: 1, alpha: 0.95),
            SKColor(red: 1, green: 0.82, blue: 0.3, alpha: 1),
        ])
        SoundEngine.shared.play(.comboMilestone)
        rewardText("反吃！+\(Self.reverseEatScore)", at: CGPoint(x: ghostNode.position.x, y: ghostNode.position.y + 40),
                   color: SKColor(red: 0.55, green: 0.80, blue: 1.0, alpha: 1), fontSize: 18)
        placeAll(animated: false)
        popIn(ghostNode, from: 0.4, withKey: "ghostPop")
        renderPelletChip()
        refreshGhostThreat()
    }

    /// 反吃窗口是否开启：大星豆被吃掉的那个词还没打完
    private var isPowered: Bool {
        guard let idx = powerWordIndex else { return false }
        return activeEngine?.unitIndex == idx
    }

    /// 幽灵威胁预警：距仓鼠 ≤6 格时变热色 + 脉冲 + 威胁弧段染色。没有距离提示时，
    /// 幽灵离 1 格和离 18 格长得一模一样，孩子第一次被抓读不出因果。反吃窗口内
    /// 整体让位给「可猎蓝」：不脉冲、弧段熄灭——猎物换了角色。装饰性动画
    /// 挂表演层，状态仍在事件当帧落定
    private func refreshGhostThreat() {
        let powered = isPowered
        let gap = ((playerIdx - ghostIdx) % cellCount + cellCount) % cellCount
        let alert = !powered && gap <= Self.ghostAlertGap
        let body = powered ? Self.ghostPowerColor
                           : (alert ? Self.ghostHotColor : Self.ghostCalmColor)
        ghostBlob?.fillColor = body
        ghostBlob?.strokeColor = Self.ghostOutline
        if alert {
            guard ghostFigure.action(forKey: "threat") == nil else {
                rebuildAlertArc(gap: gap)
                return
            }
            let pulse = SKAction.sequence([
                .scale(to: 1.12, duration: 0.32),
                .scale(to: 1.0, duration: 0.32),
            ])
            pulse.timingMode = .easeInEaseOut
            ghostFigure.run(.repeatForever(pulse), withKey: "threat")
        } else {
            ghostFigure.removeAction(forKey: "threat")
            ghostFigure.setScale(1)
        }
        if powered {
            alertArc.isHidden = true
        } else {
            rebuildAlertArc(gap: gap)
        }
    }

    /// 威胁弧段：把怪→仓鼠的顺时针轨道段染热色——「危险在哪一段、朝哪边来」
    /// 直接画在跑道上，比单纯给怪变色多一个方向维度。细采样近似平滑弧线，
    /// 跨越周长接缝时另起子路径
    private func rebuildAlertArc(gap: Int) {
        guard gap > 0, gap <= Self.ghostAlertGap, !cells.isEmpty, trackRect.width > 0 else {
            alertArc.isHidden = true
            return
        }
        let perimeter = trackLength(rect: trackRect, corner: trackCorner)
        let start = (CGFloat(ghostIdx) + 0.5) * cellSpacing
        let end = start + CGFloat(gap) * cellSpacing
        let step: CGFloat = 7
        let cg = CGMutablePath()
        var first = true
        var lastPoint: CGPoint?
        var d = start
        while d < end {
            let p = pointOnLoop(at: d, perimeter: perimeter)
            if let prev = lastPoint, hypot(p.x - prev.x, p.y - prev.y) > cellSpacing * 2 {
                first = true
            }
            if first { cg.move(to: p); first = false } else { cg.addLine(to: p) }
            lastPoint = p
            d += step
        }
        alertArc.path = cg
        alertArc.isHidden = false
    }

    /// 弧长取点（自动按周长取模，支持越界距离）
    private func pointOnLoop(at dist: CGFloat, perimeter: CGFloat) -> CGPoint {
        var d = dist.truncatingRemainder(dividingBy: perimeter)
        if d < 0 { d += perimeter }
        return pointOnTrack(rect: trackRect, corner: trackCorner, at: d)
    }

    /// 吃豆替身：原地弹大淡出，补上「豆子被吞掉」的那一拍（真身由
    /// refreshPellets 当帧隐藏，不能等动画）。击键音符由 ViewModel 统一播，
    /// 这里不再叠 pop 音，避免两音同帧打架
    private func pelletPop(at p: CGPoint, big: Bool) {
        let dot = SKShapeNode(path: Self.starPath(radius: big ? 11 : 6))
        dot.fillColor = big ? SKColor(red: 1, green: 0.82, blue: 0.3, alpha: 1)
                            : SKColor(red: 1, green: 0.93, blue: 0.6, alpha: 0.9)
        dot.strokeColor = .clear
        dot.position = p
        dot.zPosition = 0.6
        dot.setScale(0.5)
        addChild(dot)
        dot.run(.sequence([
            .group([.scale(to: big ? 2.0 : 1.3, duration: 0.16),
                    .fadeAlpha(to: 0, duration: 0.16)]),
            .removeFromParent(),
        ]))
        // 分数飘字跟着豆子走：把「吃豆 → 涨分」讲在事发位置（小豆轻、大豆重）
        guard big else {
            rewardText("+\(Self.pelletScore)", at: CGPoint(x: p.x, y: p.y + 16),
                       color: SKColor(red: 0.98, green: 0.84, blue: 0.4, alpha: 1), fontSize: 12)
            return
        }
        rewardText("大星豆 +\(Self.bigPelletScore)", at: CGPoint(x: p.x, y: p.y + 28),
                   color: SKColor(red: 0.98, green: 0.74, blue: 0.16, alpha: 1), fontSize: 17)
        burstStars(at: p, count: 7, spread: 32)
    }

    /// 吃满一圈小庆典：号角 + 星星 + 「绕场 +30」飞向得分胶囊（把吃豆和涨分
    /// 连成因果），重铺的豆子错拍弹入。结算横幅/彩带是终局专属，这里只做轻量三拍
    private func celebrateLap() {
        SoundEngine.shared.play(.lapComplete)
        scoreBonus(Self.lapBonus)
        let center = CGPoint(x: size.width / 2, y: size.height * 0.34)
        flyScoreText("绕场 +\(Self.lapBonus)", from: center, to: scoreHudCenter)
        burstStars(at: center, count: 14)
        for (i, node) in pelletNodes.enumerated() {
            node.setScale(0.01)
            let grow = SKAction.scale(to: 1, duration: 0.18)
            grow.timingMode = .easeOut
            node.run(.sequence([.wait(forDuration: Double(i) * 0.025), grow]), withKey: "relap")
        }
    }

    override func onUnitCompleted() {
        // 完词奖励：怪被"星尘冲击"推退 3 格——打得好就能把它甩远；
        // 词进度四分位归零，下一词的追逐从新起点重新爬。
        // 得分入账与「+N」飘字由基类统一承担（wordScoreAnchor 从仓鼠起飞），
        // 这里不再叠「⭐ +1」：星豆计数没变，飘字却在教孩子「完词得星豆」
        ghostIdx = (ghostIdx - 3 + cellCount * 2) % cellCount
        lastQuarter = 0
        // 金色词 ×2：基类已入账词分（10×词长 + 10×连击），这里补上等额加成，
        // 飘字把「这是双倍」讲在事发位置
        if let len = goldWordLength {
            let echo = 10 * max(len, 1) + 10 * (scoreboard?.combo ?? 0)
            scoreBonus(echo)
            rewardText("金色加成 +\(echo)", at: CGPoint(x: hamsterNode.position.x, y: hamsterNode.position.y + 56),
                       color: SKColor(red: 0.98, green: 0.74, blue: 0.16, alpha: 1), fontSize: 16)
            goldWordLength = nil
        }
        wordIsGold = false
        burstStars(at: hamsterNode.position, count: 9)
        placeAll(animated: true)
        refreshGhostThreat()
    }

    override func celebrationText() -> String { "🐹 星豆大丰收！" }

    /// 结算层徽标：收了几颗星豆是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "star.fill", text: "吃到 \(pelletCount) 颗星豆")
    }
}
