import Foundation
import SpriteKit
import TypeStarCore

/// 「键位记忆」：Typesy key-memory（Simon）模型移植——新词先在**键盘条**上
/// 逐个闪现键帽（不显示词文），然后凭位置记忆逐键复述。复述进度用字位点亮；
/// 打错整条抖动 + 期望键帽闪红。词完成按 Typesy 耗时公式给表现分。
///
/// 与「星光记忆」的分工：星光记忆是**词形**记忆（先看词文再蒙面补全），
/// 键位记忆是**键位**记忆（看键帽闪烁的位置，不看词文）——后者练的是
/// 「字母在键盘的哪里」，正是新学键位阶段的空缺品类。
final class KeyMemoryScene: TypingGameScene {

    /// 键盘条三行布局（紧凑 QWERTY，含整词里最常见的 26 字母）
    private static let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    /// 键帽尺寸与行距（字母就是这局的主角，键帽给足尺寸）
    private let capSize: CGFloat = 30
    private let rowSpacing: CGFloat = 34

    /// 键帽表：字母 → 键帽节点（闪现/复述都查它）
    private var caps: [Character: SKShapeNode] = [:]
    /// 字位点（复述进度）：一串圆点，打对一个亮一颗
    private var dots: [SKShapeNode] = []
    private var dotsContainer = SKNode()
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

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = SKColor(red: 0.13, green: 0.15, blue: 0.28, alpha: 1)
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "constellationSky", opacity: 0.5)
        if let backdrop { addChild(backdrop) }
        GameArt.starField(in: size, count: 18, parent: self, seed: 11)
        buildKeyboardStrip()
        buildDots()
        configureScoreboard(kind: .keyMemory)
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -10 垫底）
    private var backdrop: SKSpriteNode?

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        layoutKeyboardStrip()
        layoutDots()
    }

    // MARK: 场景搭建

    private func buildKeyboardStrip() {
        for (rowIdx, row) in Self.rows.enumerated() {
            for (colIdx, ch) in row.enumerated() {
                let cap = SKShapeNode(rectOf: CGSize(width: capSize - 3, height: capSize - 3),
                                      cornerRadius: 6)
                cap.fillColor = SKColor(white: 1, alpha: 0.92)
                cap.strokeColor = SKColor(red: 0.45, green: 0.50, blue: 0.62, alpha: 1)
                cap.lineWidth = 1.5
                cap.alpha = 0.55
                cap.name = "cap_\(ch)"
                let glyph = SKLabelNode(text: String(ch).uppercased())
                glyph.fontName = GameArt.roundedFontName
                glyph.fontSize = 15
                glyph.fontColor = SKColor(red: 0.30, green: 0.34, blue: 0.46, alpha: 1)
                glyph.verticalAlignmentMode = .center
                glyph.horizontalAlignmentMode = .center
                cap.addChild(glyph)
                caps[ch] = cap
                addChild(cap)
            }
        }
        layoutKeyboardStrip()
    }

    /// 键盘条锚点（整体居中，位于场景下半）
    private var stripCenter: CGPoint {
        CGPoint(x: size.width * 0.5, y: size.height * 0.36)
    }

    private func layoutKeyboardStrip() {
        let center = stripCenter
        for (rowIdx, row) in Self.rows.enumerated() {
            let rowWidth = CGFloat(row.count) * capSize
            let rowY = center.y - CGFloat(rowIdx) * rowSpacing
            for (colIdx, ch) in row.enumerated() {
                let x = center.x - rowWidth / 2 + CGFloat(colIdx) * capSize + capSize / 2
                caps[ch]?.position = CGPoint(x: x, y: rowY)
            }
        }
    }

    private func buildDots() {
        addChild(dotsContainer)
        layoutDots()
    }

    private func layoutDots() {
        dotsContainer.position = CGPoint(x: size.width * 0.5, y: size.height * 0.68)
    }

    // MARK: 闪现序列（纯表现：SKAction 链，任何输入可随时打断）

    /// 新词的闪现序列：Typesy 间隔公式 interval = 1000ms × 0.9^round，
    /// 我们的场景更小（360 高），取 450ms 起步、每轮 ×0.92，下限 220ms
    private func flashSequence() {
        flashing = true
        let round = activeEngine?.unitIndex ?? 0
        let interval = max(0.22, 0.45 * pow(0.92, Double(max(round, 0))))
        var steps: [SKAction] = []
        var step = 0
        for ch in currentSequence {
            guard let cap = caps[ch] else { continue }
            // SKAction 闭包延后执行：捕获当轮序号，不能用循环变量终值
            let stepIndex = step
            step += 1
            steps.append(.run { [weak self] in
                guard let self, self.flashing else { return }
                self.lightCap(cap, color: SKColor(red: 1.0, green: 0.82, blue: 0.25, alpha: 1))
                self.pulseCap(cap)
                // Simon 的听觉-位置编码：键帽亮起必有声，词 = 一段旋律，
                // 复述时孩子的击键音正好逐音对回这段旋律
                SoundEngine.shared.play(.keyFlash(step: stepIndex))
            })
            steps.append(.wait(forDuration: interval))
        }
        steps.append(.run { [weak self] in self?.flashing = false })
        run(.sequence(steps), withKey: "flashSeq")
    }

    private func lightCap(_ cap: SKShapeNode, color: SKColor) {
        cap.fillColor = color
        cap.alpha = 1
    }

    private func pulseCap(_ cap: SKShapeNode) {
        cap.removeAction(forKey: "capPulse")
        cap.setScale(1.0)
        cap.run(.sequence([.scale(to: 1.28, duration: 0.08), .scale(to: 1.0, duration: 0.10)]),
                withKey: "capPulse")
    }

    /// 键帽回落到暗态
    private func dimAllCaps() {
        for cap in caps.values {
            cap.fillColor = SKColor(white: 1, alpha: 0.92)
            cap.alpha = 0.55
        }
    }

    /// 重建字位点（词长变化时）
    private func rebuildDots(count: Int, filled: Int) {
        dots.forEach { $0.removeFromParent() }
        dots.removeAll()
        let dotGap: CGFloat = 26
        for i in 0..<count {
            let dot = SKShapeNode(circleOfRadius: 6)
            dot.fillColor = i < filled
                ? SKColor(red: 0.30, green: 0.80, blue: 0.45, alpha: 1)
                : SKColor(white: 1, alpha: 0.35)
            dot.strokeColor = .clear
            dot.position = CGPoint(x: CGFloat(i - count / 2) * dotGap, y: 0)
            dotsContainer.addChild(dot)
            dots.append(dot)
        }
    }

    // MARK: 表现钩子

    override func resetGame() {
        flashing = false
        removeAction(forKey: "flashSeq")
        dimAllCaps()
        streakCount = 0
        dots.forEach { $0.removeFromParent() }
        dots.removeAll()
        currentSequence = []
        wordStartedAt = nil
        activeElapsed = 0
        lastFrameTime = 0
    }

    /// 封面姿势：四颗键帽点亮（金 = 闪现中，跨排更「序列」）+ 进度点阵过半——
    /// Simon 序列记忆的一瞬（GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        for ch in ["f", "j", "d", "k"] {
            if let cap = caps[Character(ch)] {
                lightCap(cap, color: SKColor(red: 1.0, green: 0.82, blue: 0.25, alpha: 1))
            }
        }
        rebuildDots(count: 5, filled: 3)
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        lastTypedCount = typed
        if isNew {
            // 序列 = 词里的字母（键盘条上有的才算数；不足 2 个时全量亮词兜底）
            let letters = unit.lowercased().filter { caps[$0] != nil }
            currentSequence = letters.count >= 2 ? Array(letters) : Array(unit.lowercased())
            rebuildDots(count: currentSequence.count, filled: 0)
            wordStartedAt = activeElapsed
            dimAllCaps()
            flashSequence()
        } else if flashing {
            // 首个输入到达：打断闪现，进入复述（孩子抢跑就让他跑）
            flashing = false
            removeAction(forKey: "flashSeq")
            dimAllCaps()
        }
        // 复述进度：打对几个亮几颗
        if !flashing {
            rebuildDots(count: currentSequence.count, filled: typed)
        }
    }

    override func onCorrect() {
        // 亮刚打对的那个键帽（绿色一闪；renderUnit 已把 typed 计数刷新）
        let idx = lastTypedCount - 1
        guard idx >= 0, idx < currentSequence.count else { return }
        if let cap = caps[currentSequence[idx]] {
            lightCap(cap, color: SKColor(red: 0.35, green: 0.80, blue: 0.45, alpha: 1))
            pulseCap(cap)
        }
        if streak >= 3 {
            // 连击喝彩挂在序列点阵上方（这局没有单一角色，点阵是视觉中心）
            comboShout(streak: streak, at: dotsContainer.position)
        }
    }

    override func onWrong() {
        // 期望键帽闪红 + 整条抖动
        if let expected = activeEngine?.expected?.lowercased().first, let cap = caps[expected] {
            lightCap(cap, color: SKColor(red: 1.0, green: 0.35, blue: 0.28, alpha: 1))
            pulseCap(cap)
            let dim: SKAction = .run { [weak cap] in
                cap?.fillColor = SKColor(white: 1, alpha: 0.92)
                cap?.alpha = 0.55
            }
            cap.run(.sequence([SKAction.wait(forDuration: 0.25), dim]))
        }
        caps.values.forEach { shakeNode($0, amplitude: 2) }
        flash(SKColor(red: 1, green: 0.3, blue: 0.25, alpha: 1), peak: 0.08, duration: 0.14)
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
        rewardText("记住了！+\(bonus)",
                   at: CGPoint(x: size.width / 2, y: size.height * 0.68 + 34),
                   color: SKColor(red: 0.70, green: 0.55, blue: 0.95, alpha: 1),
                   fontSize: 20)
        burstStars(at: stripCenter, count: 10)
    }

    override func celebrationText() -> String { "🧠 键位全记住！" }

    /// 结算层徽标：记串几条是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "brain", text: "记住 \(streakCount) 组")
    }
}
