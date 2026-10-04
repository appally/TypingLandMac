import Foundation
import SpriteKit
import TypeStarCore

/// 「键位记忆」：Typesy key-memory（Simon）模型移植——新词先在**键盘条**上
/// 逐个闪现键帽（不显示词文），然后凭位置记忆逐键复述。复述进度用星轨点亮；
/// 打错整条阻尼摇晃 + 期望键帽闪红。词完成按 Typesy 耗时公式给表现分。
///
/// 与「星光记忆」的分工：星光记忆是**词形**记忆（先看词文再蒙面补全），
/// 键位记忆是**键位**记忆（看键帽闪烁的位置，不看词文）——后者练的是
/// 「字母在键盘的哪里」，正是新学键位阶段的空缺品类。
///
/// 视觉语言（v2「星座键盘 · 记忆星轨」）：
///   1. 经典 Simon 闪现协议：每颗键「点亮 → 保持 → 熄灭」，任意时刻至多一颗键
///      发光——旧实现只点亮不熄灭，闪到后段整排常亮，顺序信息只能靠听；
///   2. 键帽 = 全 App「实体键帽」语言的 SpriteKit 版：底座唇边 + 受光面 +
///      顶部高光 + f/j 触觉凸点，暗态是安静的实体键而不是半透明贴片；
///   3. 键盘条坐在一块深蓝玻璃托盘上，夜空底上把键盘「承」住；
///   4. 复述进度 = 星轨：五角星 + 星座连线，已打金星点亮（pop）、当前待打
///      呼吸光环、未打暗星——点阵从「进度条」升级为本局的主角装置；
///   5. 阶段胶囊：「看好了…」（动画点）/「该你了！」——闪现与复述的切换
///      从此有明确的状态宣告，首次游玩不再需要猜规则（首词附一句玩法提示）；
///   6. 反馈动效：闪现带光晕环扩散；打错整条键盘阻尼摇晃（旧版 26 颗键同幅
///      抖动像筛糠）+ 当前星抖红；词完成星爆 + 金色奖励飘字（金 = 奖励语义）。
final class KeyMemoryScene: TypingGameScene {

    /// 键盘条三行布局（紧凑 QWERTY，含整词里最常见的 26 字母）
    private static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    /// 键帽尺寸与行距（字母就是这局的主角，键帽给足尺寸）
    private let capSize: CGFloat = 32
    private let capGap: CGFloat = 2.5
    private let rowSpacing: CGFloat = 37

    // MARK: 场景装置（托盘 / 星轨 / 阶段胶囊）

    /// 键盘条容器：托盘 + 全部键帽。打错的「整条阻尼摇晃」摇的是它——
    /// 旧版对 26 颗键帽各自 shake，同幅同相像筛糠；容器级摇晃一次到位
    private let strip = SKNode()
    /// 键帽表：字母 → 键帽（闪现/复述都查它）
    private var caps: [Character: MemoryKeyCap] = [:]

    /// 星轨容器（复述进度）：星星 + 连线 + 当前环
    private let trailContainer = SKNode()
    private var trailStars: [SKNode] = []
    private var trailGlowRing: SKShapeNode?
    private var linksNode: SKShapeNode?
    /// 星轨已点亮的星数（renderUnit 递增检测：只在「新点亮」那颗上放 pop 动画）
    private var lastFilledCount = 0

    /// 阶段胶囊（看好了…/该你了！）
    private var statusCard: SKShapeNode?
    private var statusLabel: SKLabelNode?
    /// 「看好了」的三个动画点（repeatForever 纯表现，不碰状态机）
    private var statusDots: [SKShapeNode] = []
    private var statusContainer = SKNode()

    /// 本词复述开始时刻（耗时公式用）。取净活跃时钟（activeElapsed，暂停不计时），
    /// 与「离开时计时已暂停」的承诺一致——旧版用墙钟，失焦 30 秒回来后
    /// 速度加成被暂停时间稀释
    private var wordStartedAt: TimeInterval?
    /// 净活跃时长：场景暂停时 update 不被调用，累计帧 dt 即剔除暂停的时钟。
    /// 单帧钳 0.1s，防断点续跑/调试停顿的大 dt 一次性灌入
    private var activeElapsed: TimeInterval = 0
    private var lastFrameTime: TimeInterval = 0

    override func update(_ currentTime: TimeInterval) {
        if lastFrameTime > 0 {
            activeElapsed += min(currentTime - lastFrameTime, 0.1)
        }
        lastFrameTime = currentTime
    }
    /// 当前词已打对的前缀长度（renderUnit 刷新，onCorrect 取「刚打对的那个」）
    private var lastTypedCount = 0
    /// 闪现中（首个输入到达即取消余下闪现——孩子抢跑就让他跑）
    private var flashing = false
    private var streakCount = 0
    /// 当前词字符序列（过滤到键盘条上有的字母）
    private var currentSequence: [Character] = []

    // MARK: 调色（夜空底上的实体键帽 · 星座金绿红三语义）

    private enum Palette {
        static let flashFace = SKColor(red: 1.0, green: 0.83, blue: 0.30, alpha: 1)      // 闪现金
        static let flashEdge = SKColor(red: 0.85, green: 0.63, blue: 0.18, alpha: 1)
        static let flashBase = SKColor(red: 0.72, green: 0.52, blue: 0.12, alpha: 1)
        static let flashGlyph = SKColor(red: 0.36, green: 0.26, blue: 0.02, alpha: 1)
        static let okFace = SKColor(red: 0.30, green: 0.80, blue: 0.47, alpha: 1)        // 命中绿
        static let okEdge = SKColor(red: 0.16, green: 0.58, blue: 0.33, alpha: 1)
        static let okBase = SKColor(red: 0.12, green: 0.46, blue: 0.26, alpha: 1)
        static let okGlyph = SKColor(red: 0.03, green: 0.31, blue: 0.15, alpha: 1)
        static let badFace = SKColor(red: 1.0, green: 0.38, blue: 0.34, alpha: 1)        // 失误红
        static let badEdge = SKColor(red: 0.78, green: 0.24, blue: 0.20, alpha: 1)
        static let badBase = SKColor(red: 0.62, green: 0.18, blue: 0.15, alpha: 1)
        static let badGlyph = SKColor(red: 0.31, green: 0.06, blue: 0.04, alpha: 1)
        static let idleFace = SKColor(red: 0.97, green: 0.975, blue: 0.99, alpha: 0.95)  // 冷瓷静默
        static let idleEdge = SKColor(red: 0.54, green: 0.58, blue: 0.70, alpha: 0.75)
        static let idleBase = SKColor(red: 0.66, green: 0.70, blue: 0.80, alpha: 0.9)
        static let idleGlyph = SKColor(red: 0.23, green: 0.26, blue: 0.37, alpha: 1)
        static let starGold = SKColor(red: 1.0, green: 0.80, blue: 0.30, alpha: 1)       // 星轨金星
        static let starGoldEdge = SKColor(red: 0.85, green: 0.62, blue: 0.18, alpha: 1)
        static let starDim = SKColor(red: 0.14, green: 0.17, blue: 0.32, alpha: 0.9)     // 未点亮的暗星
        static let starDimEdge = SKColor(white: 1, alpha: 0.32)
    }

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = SKColor(red: 0.11, green: 0.12, blue: 0.24, alpha: 1)
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "constellationSky", opacity: 0.5)
        if let backdrop { addChild(backdrop) }
        GameArt.starField(in: size, count: 26, parent: self, seed: 11)
        buildKeyboardStrip()
        buildTrail()
        buildStatusPill()
        configureScoreboard(kind: .keyMemory)
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -19 垫底）
    private var backdrop: SKSpriteNode?

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        strip.position = stripCenter
        trailContainer.position = trailCenter
        statusContainer.position = statusCenter
    }

    // MARK: 场景搭建

    /// 单颗键帽：底座（唇边侧壁）+ 受光面 + 顶部高光 + 字符 + f/j 触觉凸点。
    /// 与主练习场 KeyCapView 同一套物理语言的 SpriteKit 版——光从上方来，
    /// 立体感来自侧壁与高光，不靠色彩浓度
    private final class MemoryKeyCap: SKNode {
        let base: SKShapeNode
        let face: SKShapeNode
        let glyph: SKLabelNode
        private let sheen: SKShapeNode
        private let bump: SKShapeNode?

        init(letter: Character, capSize: CGFloat, isHomeBump: Bool) {
            let side = capSize - 3
            base = SKShapeNode(rectOf: CGSize(width: side, height: side), cornerRadius: 7)
            face = SKShapeNode(rectOf: CGSize(width: side, height: side), cornerRadius: 7)
            sheen = SKShapeNode(ellipseOf: CGSize(width: side * 0.55, height: side * 0.13))
            glyph = SKLabelNode(text: String(letter).uppercased())
            glyph.fontName = GameArt.roundedFontName
            glyph.fontSize = capSize * 0.44
            glyph.verticalAlignmentMode = .center
            glyph.horizontalAlignmentMode = .center
            bump = isHomeBump ? SKShapeNode(rectOf: CGSize(width: side * 0.28, height: 2.6), cornerRadius: 1.3) : nil
            super.init()
            base.position = CGPoint(x: 0, y: -1.8)   // 唇边侧壁向屏幕下方探出
            base.zPosition = 0
            face.zPosition = 1
            sheen.position = CGPoint(x: 0, y: side * 0.30)
            sheen.zPosition = 2
            glyph.zPosition = 3
            addChild(base)
            addChild(face)
            addChild(sheen)
            addChild(glyph)
            if let bump {
                bump.position = CGPoint(x: 0, y: -side * 0.22)
                bump.zPosition = 2
                addChild(bump)
            }
            setIdle()
        }

        required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

        /// 静默态：冷瓷实体键
        func setIdle() {
            setFace(Palette.idleFace, edge: Palette.idleEdge, base: Palette.idleBase, glyph: Palette.idleGlyph)
            // 高光只是「光从上方来」的一笔，浓度压低——亮色键面上过重会像贴纸反光
            sheen.fillColor = SKColor(white: 1, alpha: 0.30)
            bump?.fillColor = SKColor(red: 0.66, green: 0.66, blue: 0.60, alpha: 0.55)
        }

        func setFace(_ faceColor: SKColor, edge: SKColor, base baseColor: SKColor, glyph glyphColor: SKColor) {
            face.fillColor = faceColor
            face.strokeColor = edge
            face.lineWidth = 1
            base.fillColor = baseColor
            base.strokeColor = .clear
            glyph.fontColor = glyphColor
            alpha = 1
        }

        /// 光晕环：点亮时从键帽向外扩散的一圈涟漪（纯表现，自行退场）
        func spawnHalo(color: SKColor, capSize: CGFloat) {
            let ring = SKShapeNode(circleOfRadius: capSize * 0.52)
            ring.strokeColor = color
            ring.fillColor = .clear
            ring.lineWidth = 2.5
            ring.alpha = 0.9
            ring.zPosition = 4
            ring.setScale(0.7)
            addChild(ring)
            ring.run(.sequence([
                .group([.scale(to: 1.5, duration: 0.30), .fadeAlpha(to: 0, duration: 0.30)]),
                .removeFromParent(),
            ]))
        }
    }

    private func buildKeyboardStrip() {
        strip.zPosition = 2

        // 托盘：深蓝玻璃板把键盘条「承」在夜空上（锚定视觉 + 提升键帽对比）
        let widestRow = CGFloat(Self.rows.map(\.count).max() ?? 10)
        let trayWidth = widestRow * capSize + (widestRow - 1) * capGap + 36
        let trayHeight = CGFloat(Self.rows.count - 1) * rowSpacing + capSize + 30
        let tray = SKShapeNode(rectOf: CGSize(width: trayWidth, height: trayHeight), cornerRadius: 18)
        tray.fillColor = SKColor(red: 0.075, green: 0.09, blue: 0.20, alpha: 0.52)
        tray.strokeColor = SKColor(white: 1, alpha: 0.10)
        tray.lineWidth = 1
        // 行堆叠以顶行为原点（0 / -rowSpacing / -2·rowSpacing），托盘对准中行
        tray.position = CGPoint(x: 0, y: -rowSpacing)
        tray.zPosition = 0
        strip.addChild(tray)

        for (rowIdx, row) in Self.rows.enumerated() {
            let rowWidth = CGFloat(row.count) * capSize + CGFloat(row.count - 1) * capGap
            let rowY = -CGFloat(rowIdx) * rowSpacing
            for (colIdx, ch) in row.enumerated() {
                let cap = MemoryKeyCap(letter: ch, capSize: capSize,
                                       isHomeBump: ch == "f" || ch == "j")
                let x = -rowWidth / 2 + CGFloat(colIdx) * (capSize + capGap) + capSize / 2
                cap.position = CGPoint(x: x, y: rowY)
                cap.zPosition = 2
                caps[ch] = cap
                strip.addChild(cap)
            }
        }
        addChild(strip)
        strip.position = stripCenter
    }

    /// 键盘条锚点：顶行原点（整体居中，位于场景下三分之一）
    private var stripCenter: CGPoint {
        CGPoint(x: size.width * 0.5, y: size.height * 0.335 + rowSpacing)
    }

    // MARK: 星轨（复述进度）

    private func buildTrail() {
        trailContainer.zPosition = 5
        addChild(trailContainer)
        trailContainer.position = trailCenter
    }

    private var trailCenter: CGPoint { CGPoint(x: size.width * 0.5, y: size.height * 0.60) }

    /// 重建星轨（词长变化时）：连线一次画整条，星星常驻——之后每键只改状态，
    /// 不再「删除重建」（旧版 rebuildDots 每键重画，进度点亮毫无过渡动画）
    private func rebuildTrail(count: Int) {
        trailStars.forEach { $0.removeFromParent() }
        trailStars.removeAll()
        linksNode?.removeFromParent()
        trailGlowRing?.removeFromParent()
        trailGlowRing = nil
        lastFilledCount = 0
        guard count > 0 else { return }

        let starGap: CGFloat = 34
        // 星座连线：一条细线把所有星位串起来（星轨的「星座」身份）
        let path = CGMutablePath()
        let total = CGFloat(count - 1) * starGap
        for i in 0..<count {
            let x = CGFloat(i) * starGap - total / 2
            if i == 0 { path.move(to: CGPoint(x: x, y: 0)) } else { path.addLine(to: CGPoint(x: x, y: 0)) }
        }
        let links = SKShapeNode(path: path)
        links.strokeColor = SKColor(white: 1, alpha: 0.16)
        links.lineWidth = 1
        links.zPosition = 0
        linksNode = links
        trailContainer.addChild(links)

        for i in 0..<count {
            let star = SKNode()
            let starShape = SKShapeNode(path: Self.starPath(radius: 7.5))
            starShape.zPosition = 1
            star.addChild(starShape)
            star.position = CGPoint(x: CGFloat(i) * starGap - total / 2, y: 0)
            trailContainer.addChild(star)
            trailStars.append(star)
            setTrailStar(star, filled: false)
        }
        // 当前待打星的呼吸光环（挂在 trailContainer，随 updateTrail 移位）
        let ring = SKShapeNode(circleOfRadius: 12.5)
        ring.strokeColor = SKColor(white: 1, alpha: 0.85)
        ring.fillColor = .clear
        ring.lineWidth = 1.8
        ring.zPosition = 2
        ring.isHidden = true
        trailGlowRing = ring
        trailContainer.addChild(ring)
        let breathe = SKAction.sequence([
            .group([.scale(to: 1.18, duration: 0.65), .fadeAlpha(to: 0.45, duration: 0.65)]),
            .group([.scale(to: 1.0, duration: 0.65), .fadeAlpha(to: 0.85, duration: 0.65)]),
        ])
        ring.run(.repeatForever(breathe), withKey: "ringBreathe")
    }

    /// 单星状态：未打 = 暗星空心；已打 = 金星 + 底光晕
    private func setTrailStar(_ star: SKNode, filled: Bool) {
        guard let shape = star.children.first as? SKShapeNode else { return }
        if filled {
            shape.fillColor = Palette.starGold
            shape.strokeColor = Palette.starGoldEdge
            shape.lineWidth = 1.5
            if star.children.count == 1 {
                let glow = SKShapeNode(circleOfRadius: 12)
                glow.fillColor = Palette.starGold.withAlphaComponent(0.16)
                glow.strokeColor = .clear
                glow.zPosition = 0
                star.insertChild(glow, at: 0)
            }
        } else {
            shape.fillColor = Palette.starDim
            shape.strokeColor = Palette.starDimEdge
            shape.lineWidth = 1.2
            star.children.first(where: { $0 !== shape })?.removeFromParent()
        }
    }

    /// 星轨整体状态刷新（同步，不依赖延迟回调）：
    /// `filled` = 已打对数；watching = 闪现中（当前环隐藏——此时是「看」，不是「打」）
    private func updateTrail(filled: Int, watching: Bool) {
        for (i, star) in trailStars.enumerated() {
            let isFilled = i < filled
            setTrailStar(star, filled: isFilled)
            if isFilled && i >= lastFilledCount {
                // 刚点亮的那颗：金星 pop（过冲回弹）
                star.removeAction(forKey: "starPop")
                star.setScale(0.4)
                let overshoot = SKAction.scale(to: 1.25, duration: 0.14)
                overshoot.timingMode = .easeOut
                star.run(.sequence([overshoot, .scale(to: 1.0, duration: 0.12)]), withKey: "starPop")
            }
        }
        lastFilledCount = filled
        guard let ring = trailGlowRing else { return }
        if !watching, filled < trailStars.count {
            ring.isHidden = false
            ring.position = trailStars[filled].position
        } else {
            ring.isHidden = true
        }
    }

    // MARK: 阶段胶囊（看好了…/该你了！）

    private func buildStatusPill() {
        statusContainer.zPosition = 20
        statusContainer.position = statusCenter
        addChild(statusContainer)

        let card = SKShapeNode(rectOf: CGSize(width: 10, height: 26), cornerRadius: 13)
        card.fillColor = GameArt.cardFill
        card.strokeColor = SKColor(red: 0.90, green: 0.79, blue: 0.56, alpha: 1)
        card.lineWidth = 1.2
        card.zPosition = 0
        statusCard = card
        statusContainer.addChild(card)

        let label = SKLabelNode()
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.zPosition = 1
        statusLabel = label
        statusContainer.addChild(label)

        // 「看好了」尾随的三个动画点（纯表现：错峰呼吸）
        for i in 0..<3 {
            let dot = SKShapeNode(circleOfRadius: 2)
            dot.fillColor = SKColor(red: 0.85, green: 0.63, blue: 0.18, alpha: 1)
            dot.strokeColor = .clear
            dot.zPosition = 1
            dot.alpha = 0.25
            statusDots.append(dot)
            statusContainer.addChild(dot)
            let blink = SKAction.sequence([
                .wait(forDuration: TimeInterval(i) * 0.18),
                .fadeAlpha(to: 1, duration: 0.22),
                .fadeAlpha(to: 0.25, duration: 0.30),
                .wait(forDuration: 0.36),
            ])
            dot.run(.repeatForever(blink), withKey: "dotBlink_\(i)")
        }
        statusContainer.isHidden = true
    }

    private var statusCenter: CGPoint { CGPoint(x: size.width * 0.5, y: size.height * 0.80) }

    /// 阶段宣告。首词附一句玩法提示（新玩家第一次面对闪键盘就知道规则）
    private func showStatus(_ phase: Phase) {
        guard let card = statusCard, let label = statusLabel else { return }
        statusContainer.isHidden = false
        let text: String
        let edge: SKColor
        switch phase {
        case .watching(let firstWord):
            text = firstWord ? "先记住亮起的键，再凭记忆打出来" : "看好了"
            edge = SKColor(red: 0.90, green: 0.79, blue: 0.56, alpha: 1)
        case .repeating(let firstWord):
            text = firstWord ? "该你了！凭记忆打出来" : "该你了！"
            edge = SKColor(red: 0.30, green: 0.72, blue: 0.44, alpha: 1)
        }
        let attributed = NSAttributedString(string: text, attributes: [
            .font: GameArt.cjkFont(13),
            .foregroundColor: SKColor(red: 0.29, green: 0.27, blue: 0.22, alpha: 1),
        ])
        label.attributedText = attributed
        // 卡宽按文案实测估（CJK ≈ 字号、拉丁 ≈ 0.6 字号），不再是定宽
        let textWidth = text.reduce(CGFloat(0)) { $0 + ($1.asciiValue != nil ? 8 : 13.5) }
        let dotsSpace: CGFloat = text == "看好了" ? 26 : 0
        let width = textWidth + dotsSpace + 30
        let rect = CGRect(x: -width / 2, y: -13, width: width, height: 26)
        card.path = CGPath(roundedRect: rect, cornerWidth: 13, cornerHeight: 13, transform: nil)
        card.strokeColor = edge
        // 动画点排在文案尾部（只有「看好了」短句才显示；首词提示句空间不够）
        let dotsOn = text == "看好了"
        let dotsStart = textWidth / 2 + 9
        for (i, dot) in statusDots.enumerated() {
            dot.isHidden = !dotsOn
            dot.position = CGPoint(x: dotsStart + CGFloat(i) * 8, y: 0)
        }
        // 状态切换的弹跳宣告
        statusContainer.removeAction(forKey: "statusPop")
        statusContainer.setScale(0.85)
        let pop = SKAction.scale(to: 1.06, duration: 0.12)
        pop.timingMode = .easeOut
        statusContainer.run(.sequence([pop, .scale(to: 1.0, duration: 0.10)]), withKey: "statusPop")
    }

    private func hideStatus() {
        statusContainer.isHidden = true
    }

    /// 阶段机（纯表现层的两态；引擎状态始终同步驱动，这里只决定文案）
    private enum Phase {
        case watching(firstWord: Bool)
        case repeating(firstWord: Bool)
    }

    /// 当前是否首词（unitIndex 0 = 本局第一个词，玩法提示只在它身上出现）
    private var isFirstWord: Bool { (activeEngine?.unitIndex ?? 0) == 0 }

    // MARK: 闪现序列（纯表现：SKAction 链，任何输入可随时打断）

    /// 新词的闪现序列：Typesy 间隔公式 interval = 1000ms × 0.9^round，
    /// 我们的场景更小（360 高），取 460ms 起步、每轮 ×0.92，下限 240ms。
    /// 经典 Simon 协议：点亮 → 保持 62% → 熄灭 → 停 38%——任意时刻至多一颗键
    /// 发光，顺序信息在视觉上真正可读（旧实现只亮不灭，闪到后段整排常亮）
    private func flashSequence() {
        flashing = true
        showStatus(.watching(firstWord: isFirstWord))
        let round = activeEngine?.unitIndex ?? 0
        let interval = max(0.24, 0.46 * pow(0.92, Double(max(round, 0))))
        var steps: [SKAction] = []
        var step = 0
        for ch in currentSequence {
            guard let cap = caps[ch] else { continue }
            // SKAction 闭包延后执行：捕获当轮序号，不能用循环变量终值
            let stepIndex = step
            step += 1
            steps.append(.run { [weak self] in
                guard let self, self.flashing else { return }
                cap.setFace(Palette.flashFace, edge: Palette.flashEdge,
                            base: Palette.flashBase, glyph: Palette.flashGlyph)
                cap.spawnHalo(color: Palette.flashFace, capSize: self.capSize)
                self.pulseCap(cap)
                // Simon 的听觉-位置编码：键帽亮起必有声，词 = 一段旋律，
                // 复述时孩子的击键音正好逐音对回这段旋律
                SoundEngine.shared.play(.keyFlash(step: stepIndex))
            })
            steps.append(.wait(forDuration: interval * 0.62))
            steps.append(.run { cap.setIdle() })
            steps.append(.wait(forDuration: interval * 0.38))
        }
        steps.append(.run { [weak self] in
            guard let self else { return }
            self.flashing = false
            self.beginRepeatPhase()
        })
        run(.sequence(steps), withKey: "flashSeq")
    }

    /// 闪现结束（自然播完或首击打断）→ 复述阶段：状态宣告 + 当前星亮环
    private func beginRepeatPhase() {
        showStatus(.repeating(firstWord: isFirstWord))
        updateTrail(filled: lastTypedCount, watching: false)
    }

    private func pulseCap(_ cap: MemoryKeyCap) {
        cap.removeAction(forKey: "capPulse")
        cap.setScale(1.0)
        cap.run(.sequence([.scale(to: 1.30, duration: 0.08), .scale(to: 1.0, duration: 0.12)]),
                withKey: "capPulse")
    }

    /// 键帽全体回落静默态
    private func dimAllCaps() {
        caps.values.forEach { $0.setIdle() }
    }

    // MARK: 表现钩子

    override func resetGame() {
        flashing = false
        removeAction(forKey: "flashSeq")
        dimAllCaps()
        streakCount = 0
        trailStars.forEach { $0.removeFromParent() }
        trailStars.removeAll()
        linksNode?.removeFromParent()
        linksNode = nil
        trailGlowRing?.removeFromParent()
        trailGlowRing = nil
        lastFilledCount = 0
        hideStatus()
        currentSequence = []
        wordStartedAt = nil
        activeElapsed = 0
        lastFrameTime = 0
    }

    /// 封面姿势：闪现刚掠过的一瞬——f 全亮金、d 半辉、k 余辉渐弱（序列的
    /// 「拖尾」讲清玩法）+ 星轨过半 + 「看好了」胶囊（GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        for (ch, fade) in [("f", CGFloat(1.0)), ("d", 0.78), ("k", 0.5)] {
            if let cap = caps[Character(ch)] {
                cap.setFace(Palette.flashFace, edge: Palette.flashEdge,
                            base: Palette.flashBase, glyph: Palette.flashGlyph)
                cap.alpha = fade
            }
        }
        rebuildTrail(count: 5)
        updateTrail(filled: 3, watching: false)
        showStatus(.watching(firstWord: false))
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        lastTypedCount = typed
        if isNew {
            // 序列 = 词里的字母（键盘条上有的才算数；不足 2 个时全量亮词兜底）
            let letters = unit.lowercased().filter { caps[$0] != nil }
            currentSequence = letters.count >= 2 ? Array(letters) : Array(unit.lowercased())
            rebuildTrail(count: currentSequence.count)
            wordStartedAt = activeElapsed
            dimAllCaps()
            flashSequence()
        } else if flashing {
            // 首个输入到达：打断闪现，进入复述（孩子抢跑就让他跑）
            flashing = false
            removeAction(forKey: "flashSeq")
            dimAllCaps()
            beginRepeatPhase()
        }
        // 复述进度：打对几颗星亮几颗（新点亮的那颗带 pop 动画）
        if !flashing {
            updateTrail(filled: typed, watching: false)
        }
    }

    override func onCorrect() {
        // 亮刚打对的那个键帽（绿一闪 + 光晕涟漪；renderUnit 已把计数刷新）
        let idx = lastTypedCount - 1
        guard idx >= 0, idx < currentSequence.count else { return }
        if let cap = caps[currentSequence[idx]] {
            cap.setFace(Palette.okFace, edge: Palette.okEdge,
                        base: Palette.okBase, glyph: Palette.okGlyph)
            cap.spawnHalo(color: Palette.okFace, capSize: capSize)
            pulseCap(cap)
        }
        if streak >= 3 {
            // 连击喝彩挂在星轨上方（这局没有单一角色，星轨是视觉中心）
            comboShout(streak: streak, at: trailCenter)
        }
    }

    override func onWrong() {
        // 期望键帽闪红 + 整条键盘阻尼摇晃 + 当前星抖红 + 夜空红晕
        if let expected = activeEngine?.expected?.lowercased().first, let cap = caps[expected] {
            cap.setFace(Palette.badFace, edge: Palette.badEdge,
                        base: Palette.badBase, glyph: Palette.badGlyph)
            cap.spawnHalo(color: Palette.badFace, capSize: capSize)
            pulseCap(cap)
            cap.run(.sequence([.wait(forDuration: 0.28), .run { cap.setIdle() }]))
        }
        shakeNode(strip, amplitude: 5)
        if lastTypedCount < trailStars.count {
            // 失误红星：叠一颗会自灭的星影，不碰星星本体——延迟回暗若直接改
            // 本体填色，0.3s 内孩子打对了会被过期回调覆盖成暗星（状态竞态）
            let star = trailStars[lastTypedCount]
            let ghost = SKShapeNode(path: Self.starPath(radius: 9))
            ghost.fillColor = Palette.badFace
            ghost.strokeColor = .clear
            ghost.zPosition = 3
            ghost.position = star.position
            trailContainer.addChild(ghost)
            ghost.run(.sequence([
                .wait(forDuration: 0.22),
                .group([.scale(to: 1.3, duration: 0.18), .fadeAlpha(to: 0, duration: 0.18)]),
                .removeFromParent(),
            ]))
        }
        flash(SKColor(red: 1, green: 0.3, blue: 0.25, alpha: 1), peak: 0.10, duration: 0.16)
    }

    override func onUnitCompleted() {
        streakCount += 1
        // Typesy 计分公式（key-memory）：1000×(len−1)³/√t。
        /// 量级按本场景的记分体系缩放：10×(len−1)² + 200/t（秒），快速复述有肉眼可见的加成
        let elapsed = wordStartedAt.map { max(activeElapsed - $0, 0.1) } ?? 1
        let len = currentSequence.count
        let speedBonus = Int(200 / max(elapsed, 1))
        let bonus = 10 * max(len - 1, 1) * max(len - 1, 1) + speedBonus
        scoreBonus(bonus)
        // 奖励语义只用金：星轨处金星爆点 + 金色飘字（旧紫色与奖励色纪律冲突）。
        // 飘字锚在星轨上（上浮 34 后顶到 250），再高会撞进「看好了」胶囊（y≈288）
        rewardText("记住了！+\(bonus)",
                   at: trailCenter,
                   color: Palette.starGold,
                   fontSize: 20)
        burstStars(at: trailCenter, count: 12)
    }

    override func celebrationText() -> String { "🧠 键位全记住！" }

    /// 结算层徽标：记串几条是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "brain", text: "记住 \(streakCount) 组")
    }
}
