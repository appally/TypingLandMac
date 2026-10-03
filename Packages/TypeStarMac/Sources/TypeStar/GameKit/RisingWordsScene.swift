import Foundation
import SpriteKit
import TypeStarCore

/// 「词云升空」：Typesy rising-words 模型移植——一摞词块持续上浮，
/// 最底（当前）词亮出，其余是后续词的**预告**。打对当前词的字符逐格点亮，
/// 整词完成时该块「摘星」爆裂、整摞回落一格，摘得越快加成越高。
/// 到顶不判负：栈爬到硬上限即悬停（词卡呼吸转红 + 水面警戒带脉动），等孩子打完。
/// 预告词卡上方一圈新鲜度气泡：随拖延逐颗飘散，把「摘得越快越值钱」画出来。
///
/// 这是本项目第一个**多词同屏**场景：后续词从 `activeEngine.units` 读出，
/// 首字母桶（FirstLetterIndex）把当前期望键映射到同首字母的预告词——
/// 「下一个要打的键，恰好也是它的开头」做同色提示，是无成本的教学联想。
final class RisingWordsScene: TypingGameScene {

    /// 词块几何：当前词卡 210×44，预告卡缩为 210×36。当前词与首张预告之间留
    /// 足呼吸缝（连击喝彩在缝里弹出），预告再往上逐档压缩——栈顶收敛，整摞的
    /// 爬升量可控且每张卡之间都有净空（视口高 272pt，旧版等距 54 的 4 连摞高
    /// 248pt，上浮 24pt 预告词就出界；卡同高时压缩间距会让描边互相叠压）
    private let blockW: CGFloat = 210
    private let blockH: CGFloat = 44
    private var blockSpacing: CGFloat { blockH + 10 }
    private var previewH: CGFloat { 36 }
    private var slotGaps: [CGFloat] { [blockSpacing, 46, 42, 36] }

    /// 上浮速度（pt/s）。基础 16，词摞越空越快（Typesy：speedPerRound 递增）
    private var riseSpeed: CGFloat = 16

    /// 词块栈：index 0 = 当前（底部），1..3 = 预告词
    private struct Block {
        let node: SKNode
        let card: SKShapeNode
        let label: SKLabelNode
        var text: String
    }
    private var blocks: [Block] = []
    /// 整摞的连续位移（pt，向上累计）；块的逻辑槽位 = index，实际 y = 槽位y + offset
    private var stackOffset: CGFloat = 0
    /// 当前词登场以来词堆的爬升量（pt）——摘词速度加成的依据：
    /// 爬得越少 = 打得越快。换词时归零，场景暂停（结算/失焦）时冻结
    private var wordRise: CGFloat = 0
    private var lastTime: TimeInterval = 0
    private var rising = false
    /// 摘词计数
    private var pickedCount = 0
    /// 首字母桶（预告词教学提示）
    private var letterIndex = FirstLetterIndex()
    /// 栈的爬升上限：最顶词块顶边距场景顶部固定留 12pt，到顶硬停悬停。
    /// 旧实现「到顶后 0.25 倍速永远爬」没有终点：一是预告词稳态必然出界，
    /// 二是悬停没有「到位」的时刻，警示色阈值只能挂在任意刻度上
    private var stackRiseCap: CGFloat {
        let topIsPreview = blocks.count > 1
        let topExtent = slotY(max(blocks.count - 1, 0))
            + (topIsPreview ? previewH / 2 : blockH / 2)
        return max(0, size.height - 12 - topExtent)
    }

    // 悬停示警的按帧驱动状态（绝对值，不用 SKAction）：呼吸挂词卡、脉动挂
    // 警戒带，与挂在包裹节点上的 popIn/squash/shake 分层，互不抢缩放
    private var hoverAge: TimeInterval = 0
    /// 当前是否悬停在爬升上限（update 每帧刷新，表现钩子读它）
    private var hoveringNow = false

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = SKColor(red: 0.10, green: 0.12, blue: 0.24, alpha: 1)
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "deepSeaSky", opacity: 0.5)
        if let backdrop { addChild(backdrop) }
        GameArt.starField(in: size, count: 26, parent: self, seed: 21)
        buildDangerBand()
        configureScoreboard(kind: .risingWords)
    }

    /// 词块栈沿中轴上浮，顶部中央的得分 HUD 会常态压住预告词——
    /// 记分板整体让位到左上，中轴完全留给词块
    override var scoreHudCenter: CGPoint { CGPoint(x: 150, y: size.height - 34) }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -10 垫底）
    private var backdrop: SKSpriteNode?

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        // scaleMode = .resizeFill:场景实际尺寸 = 视图尺寸(init 的 780×360 只是
        // 初始值,游戏区固定高 272),一切按 init 尺寸布局的装饰必须在这里重排
        relayoutBlocks()
        layoutDangerBand()
        reseedStarfield()
    }

    // MARK: 场景搭建

    private func buildDangerBand() {
        let band = SKShapeNode()
        band.fillColor = SKColor(red: 1.0, green: 0.72, blue: 0.25, alpha: 0.12)
        band.strokeColor = SKColor(red: 1.0, green: 0.72, blue: 0.25, alpha: 0.5)
        band.lineWidth = 2
        band.zPosition = -1
        band.name = "dangerBand"
        addChild(band)
        layoutDangerBand()
    }

    /// 警示带画成水面：下缘一道缓幅正弦波，波浪以上是琥珀浅滩——词是气泡、
    /// 浮出水面就逃走的隐喻，比一条直线警戒带可读。悬停示警时整带脉动（update）。
    /// 随尺寸重铺（SKShapeNode 的 path 定宽，只挪 position 不够）
    private func layoutDangerBand() {
        guard let band = childNode(withName: "dangerBand") as? SKShapeNode else { return }
        let depth: CGFloat = 26          // 波浪中线距场景顶部
        let amplitude: CGFloat = 5
        let wavelength: CGFloat = 96
        let w = size.width
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: 0, y: -depth))
        var x: CGFloat = 0
        while x < w {
            x = min(x + 12, w)
            let y = -depth + amplitude * sin(x / wavelength * 2 * .pi)
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: w, y: 0))
        path.closeSubpath()
        band.path = path
        band.position = CGPoint(x: 0, y: size.height)
    }

    /// 星星按 init 尺寸散布,resize 后顶部一截会落在屏外;同 seed 重散,
    /// 布局确定性不变(不会每次 resize 跳成另一片星空)
    private func reseedStarfield() {
        guard size.width > 1, size.height > 1 else { return }
        childNode(withName: "starfield")?.removeFromParent()
        GameArt.starField(in: size, count: 26, parent: self, seed: 21)
    }

    // MARK: 词块栈

    /// 槽位逻辑 y（index 0 贴底，向上排）；实际渲染 y = 槽位 y + stackOffset
    private func slotY(_ index: Int) -> CGFloat {
        64 + slotGaps.prefix(max(0, index)).reduce(CGFloat(0), +)
    }

    /// 用引擎的当前词 + 后续词重建可见栈（换词/重开时）
    private func rebuildStack(current: String, typed: Int) {
        blocks.forEach { $0.node.removeFromParent() }
        blocks.removeAll()
        // 预告词先去重再取 3 个（Typesy onUpdateWord 的 do-while 去重语义）：
        // 旧写法先 prefix(3) 再去重，重复词会白吃槽位（duck,duck,mint 只
        // 预告得出 2 个词）；同屏词唯一（current 先占位）的语义不变
        var upcoming: [String] = []
        if let engine = activeEngine {
            var seen: Set<String> = [current]
            for unit in engine.units.dropFirst(engine.unitIndex + 1) {
                guard upcoming.count < 3 else { break }
                if seen.insert(unit).inserted { upcoming.append(unit) }
            }
        }
        let texts = [current] + upcoming

        for (i, text) in texts.enumerated() {
            let node = SKNode()
            node.name = "wordBlock\(i)"
            let (card, label) = makeBlockCard(active: i == 0)
            node.addChild(card)
            card.addChild(label)
            node.position = CGPoint(x: size.width * 0.5, y: slotY(i) + stackOffset)
            node.zPosition = 5
            addChild(node)
            blocks.append(Block(node: node, card: card, label: label, text: text))
            renderBlockText(index: i, typed: i == 0 ? typed : 0)
        }
        // 首字母桶重建（只索引预告词——当前词首字母提示由打字进度自然承担）
        letterIndex.rebuild(words: Array(texts.dropFirst()))
        applyLetterHints(expected: activeEngine?.expected)
        if let first = blocks.first { popIn(first.node) }
        // 新词开新仪表：悬停态与新鲜度全部归位，气泡环挂当前词卡
        hoverAge = 0
        hoveringNow = false
        staleHintShown = false
        if let first = blocks.first { buildFreshnessRing(on: first.node) }
    }

    /// 当前词块字号：字母是主角，给足字号；词长超出块宽才逐档收缩
    private func currentFontSize(for text: String) -> CGFloat {
        text.count > 14 ? 17 : (text.count > 8 ? 22 : 26)
    }

    /// 词块卡片：当前词奶油底大卡，预告词半透明星云底小卡。
    /// 预告词承担教学功能（首字母联想提示），底与字都要保住可读的下限——
    /// 旧配色（底 0.42 / 字 0.55 透明度）在深海底图上几乎读不出
    private func makeBlockCard(active: Bool) -> (SKShapeNode, SKLabelNode) {
        let card = SKShapeNode(rectOf: CGSize(width: blockW, height: active ? blockH : previewH),
                               cornerRadius: 12)
        card.fillColor = active ? GameArt.cardFill
                               : SKColor(red: 0.36, green: 0.44, blue: 0.66, alpha: 0.58)
        card.strokeColor = active ? SKColor(red: 0.95, green: 0.62, blue: 0.25, alpha: 1)
                                  : SKColor(red: 0.62, green: 0.72, blue: 0.95, alpha: 0.7)
        card.lineWidth = 2
        let label = SKLabelNode(text: "")
        label.fontName = GameArt.roundedFontName
        label.fontSize = active ? 26 : 15
        label.fontColor = SKColor(white: 0.16, alpha: 0.85)
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        return (card, label)
    }

    /// 渲染一块的文字：当前词走打字进度配色，预告词做首字母提示
    private func renderBlockText(index: Int, typed: Int) {
        guard index < blocks.count else { return }
        let block = blocks[index]
        if index == 0 {
            block.label.attributedText = TypingGameScene.styledText(
                unit: block.text, typed: typed, fontSize: currentFontSize(for: block.text))
        } else {
            // 预告词：整体雾灰（辅助信息降调但不失读）；若首字母 == 当前期望键则亮橙（首字母桶的教学联想）
            let hot = letterIndex.indices(matching: activeEngine?.expected).contains(index - 1)
            let str = NSMutableAttributedString(
                string: block.text,
                attributes: [.font: GameArt.latinFont(15),
                             .foregroundColor: SKColor(white: 0.94, alpha: 0.85)])
            if hot, !block.text.isEmpty {
                str.addAttribute(.foregroundColor,
                                 value: SKColor(red: 1.0, green: 0.62, blue: 0.15, alpha: 1),
                                 range: NSRange(location: 0, length: 1))
            }
            block.label.attributedText = str
        }
    }

    /// 期望键变化 → 重刷预告词提示色
    private func applyLetterHints(expected: Character?) {
        guard blocks.count > 1 else { return }
        for i in 1..<blocks.count { renderBlockText(index: i, typed: 0) }
    }

    /// 尺寸变化后按槽位重排（保留 offset）
    private func relayoutBlocks() {
        for (i, block) in blocks.enumerated() {
            block.node.position = CGPoint(x: size.width * 0.5, y: slotY(i) + stackOffset)
        }
    }

    // MARK: 上浮循环

    override func update(_ currentTime: TimeInterval) {
        super.update(currentTime)
        guard rising, !finished, !blocks.isEmpty else { return }
        if lastTime == 0 { lastTime = currentTime; return }
        let dt = min(currentTime - lastTime, 1.0 / 30.0)
        lastTime = currentTime

        // 末段减速滑入，到爬升上限硬停——悬停示警，不判负、不逃词
        let cap = stackRiseCap
        let toCap = max(0, cap - stackOffset)
        let decelZone = min(24, cap * 0.5)
        let speed = toCap <= decelZone ? riseSpeed * 0.3 : riseSpeed
        let step = min(speed * CGFloat(dt), toCap)
        stackOffset += step
        wordRise += step

        // 悬停后按全速「虚拟爬升」继续累计 wordRise：摘词加成惩罚拖延的语义
        // 不因硬停失效——拖着不打，加成照常衰减到保底（仪表：新鲜度气泡）
        hoveringNow = stackOffset >= cap - 0.5
        if hoveringNow { wordRise += riseSpeed * CGFloat(dt) }

        for (i, block) in blocks.enumerated() {
            block.node.position = CGPoint(x: size.width * 0.5, y: slotY(i) + stackOffset)
        }

        // 悬停示警：当前块描边转红 + 词卡呼吸 + 水面警戒带脉动，全部按帧写
        // 绝对值——无需动作键管理，换词重建栈后状态自然归零
        if let current = blocks.first {
            current.card.strokeColor = hoveringNow
                ? SKColor(red: 1.0, green: 0.45, blue: 0.25, alpha: 1)
                : SKColor(red: 0.95, green: 0.62, blue: 0.25, alpha: 1)
        }
        if hoveringNow { hoverAge += dt } else { hoverAge = 0 }
        let wave = sin(CGFloat(hoverAge) * 4.6)
        blocks.first?.card.setScale(1 + (hoveringNow ? 0.03 * wave : 0))
        childNode(withName: "dangerBand")?.alpha = hoveringNow ? 0.7 + 0.3 * wave : 1

        refreshFreshness()
        maybeShoutStale()
    }

    // MARK: 新鲜度气泡（摘词加成的可见仪表）

    /// 8 颗小气泡沿当前词卡上缘排成一道弧。摘词加成按「本词期间词堆爬升量」
    /// 反向计价（拖得越久加成越少），但公式藏在结算里孩子看不见——现在气泡
    /// 随拖延逐颗飘散，「打得快 = 值钱」从入账规则变成看得见的倒计时
    private var freshBubbles: [SKShapeNode] = []
    private let freshBubbleCount = 8
    /// 上次点亮的气泡数（只在数目变化时动手）
    private var litBubbles = 8
    /// 悬停拖延的求救提示，每词最多弹一次
    private var staleHintShown = false

    /// 新鲜度 0..1：与 onUnitCompleted 的加成公式同源（同一个 wordRise 按词长
    /// 归一）——仪表与入账读同一状态，永不漂移
    private var freshness: CGFloat {
        guard let text = blocks.first?.text else { return 1 }
        let chars = max(CGFloat(text.count), 1)
        let slotsPerChar = (wordRise / chars) / blockSpacing
        return min(1, max(0, 1 - slotsPerChar))
    }

    private func buildFreshnessRing(on node: SKNode) {
        freshBubbles.forEach { $0.removeFromParent() }
        freshBubbles.removeAll()
        let rx = blockW / 2 + 13
        let ry = blockH / 2 + 13
        for i in 0..<freshBubbleCount {
            // π→0：上半圆从左到右排布，奇偶错落两种大小更像一串气泡
            let angle = .pi * (1 - (freshBubbleCount > 1 ? CGFloat(i) / CGFloat(freshBubbleCount - 1) : 0.5))
            let bubble = SKShapeNode(circleOfRadius: i % 2 == 0 ? 4 : 3)
            bubble.fillColor = SKColor(red: 0.62, green: 0.86, blue: 0.99, alpha: 0.95)
            bubble.strokeColor = .clear
            bubble.zPosition = 6
            bubble.position = CGPoint(x: cos(angle) * rx, y: sin(angle) * ry)
            node.addChild(bubble)
            freshBubbles.append(bubble)
        }
        litBubbles = freshBubbleCount
    }

    /// 新鲜度下降跨过气泡刻度时让它飘散（缩小 + 淡出；单词内新鲜度单调下降，
    /// 只需处理熄灭方向，重新点亮发生在换词重建之后）
    private func refreshFreshness() {
        guard !freshBubbles.isEmpty else { return }
        let lit = Int((freshness * CGFloat(freshBubbleCount)).rounded(.up))
        guard lit < litBubbles else { return }
        for i in lit..<min(litBubbles, freshBubbles.count) {
            freshBubbles[i].run(.group([.scale(to: 0.3, duration: 0.22),
                                        .fadeAlpha(to: 0, duration: 0.22)]))
        }
        litBubbles = lit
    }

    /// 拖到新鲜度见底时救一次场：把「气泡跑光 = 加成没了」的因果讲破
    private func maybeShoutStale() {
        guard !staleHintShown, hoveringNow, freshness < 0.25, let block = blocks.first else { return }
        staleHintShown = true
        rewardText("气泡快跑光啦！",
                   at: CGPoint(x: block.node.position.x, y: block.node.position.y + 64),
                   color: SKColor(red: 0.55, green: 0.80, blue: 0.95, alpha: 1),
                   fontSize: 15)
    }

    // MARK: 表现钩子

    override func resetGame() {
        rising = true
        stackOffset = 0
        riseSpeed = 16
        pickedCount = 0
        wordRise = 0
        lastTime = 0
        hoverAge = 0
        hoveringNow = false
        staleHintShown = false
        blocks.forEach { $0.node.removeFromParent() }
        blocks.removeAll()
        // 气泡是首块的子节点，随父节点一起移除；数组引用必须自己清
        freshBubbles.removeAll()
    }

    /// 封面姿势：手搭三层词块栈（当前词打到一半 + 两张预告），块放大并给
    /// 一点错位微倾——「一摞词」读成搭积木而不是表单；顶部琥珀警戒带保留，
    /// 塔逼近的紧张感一眼可读（GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        let texts = ["cloud", "mist", "star"]
        let xOffsets: [CGFloat] = [0, 16, -14]
        let tilts: [CGFloat] = [0, 0.035, -0.03]
        for (i, text) in texts.enumerated() {
            let node = SKNode()
            node.name = "coverBlock\(i)"
            let (card, label) = makeBlockCard(active: i == 0)
            node.addChild(card)
            card.addChild(label)
            node.position = CGPoint(x: size.width * 0.5 + xOffsets[i], y: slotY(i) + stackOffset)
            node.zRotation = tilts[i]
            node.setScale(1.12)
            node.zPosition = 5
            addChild(node)
            if i == 0 {
                label.attributedText = TypingGameScene.styledText(
                    unit: text, typed: 3, fontSize: currentFontSize(for: text))
            } else {
                label.attributedText = NSMutableAttributedString(
                    string: text,
                    attributes: [.font: GameArt.latinFont(15),
                                 .foregroundColor: SKColor(white: 0.94, alpha: 0.85)])
            }
        }
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 新词入栈：整摞先回落一格（Typesy「接住 → 词堆 +67px 回落」的镜像），
            // 再重建栈——回落用动作补间，状态（stackOffset）当帧扣减，二者不抢
            stackOffset = max(0, stackOffset - blockSpacing)
            wordRise = 0
            rebuildStack(current: unit, typed: typed)
            relayoutBlocks()
            // 回落的补间余韵：整体向下轻轻一沉
            blocks.forEach { block in
                block.node.run(.sequence([
                    .moveBy(x: 0, y: -6, duration: 0.07),
                    .moveBy(x: 0, y: 6, duration: 0.10),
                ]))
            }
        } else if blocks.first != nil {
            renderBlockText(index: 0, typed: typed)
            applyLetterHints(expected: activeEngine?.expected)
        }
    }

    override func onCorrect() {
        guard let block = blocks.first else { return }
        squashPulse(block.node, amount: 0.08, withKey: "blockPulse")
        // 连击喝彩挂当前词卡上方（含 20/50 连击的倍率播报）——本场景此前
        // 没接 comboShout，倍率到档全然无感
        comboShout(streak: streak, at: block.node.position)
    }

    override func onWrong() {
        guard let block = blocks.first else { return }
        shakeNode(block.node, amplitude: 7)
        flash(SKColor(red: 1, green: 0.3, blue: 0.25, alpha: 1), peak: 0.08, duration: 0.14)
    }

    override func onUnitCompleted() {
        guard let block = blocks.first else { return }
        pickedCount += 1

        // 摘词加成奖励「快」而不是「拖」。旧公式（Typesy 2y−15 的格数版）按
        // 「块心离底高度」计价——风险溢价以 Typesy 原版的失败状态为前提，本场景
        // 移植时明确「到顶不判负」，留着溢价就变成：故意拖时间让词堆升高 = 零
        // 风险拿高分，与打字教学的目标正好相反。现在按「本词期间词堆爬升量」
        // 反向计价，并按词长归一（长词不占便宜）；riseSpeed 越快越难拿满，
        // 难度曲线自带补偿。底价 12，满加成 28（单词 12~40 分）
        let chars = max(block.text.count, 1)
        let slotsPerChar = (wordRise / CGFloat(chars)) / blockSpacing
        let speedBonus = max(0, 28 - Int((slotsPerChar * 28).rounded(.up)))
        let bonus = 12 + speedBonus
        scoreBonus(bonus)
        rewardText("+\(bonus)", at: CGPoint(x: block.node.position.x,
                                            y: block.node.position.y + 40),
                   color: SKColor(red: 0.45, green: 0.85, blue: 0.55, alpha: 1),
                   fontSize: 22)
        burstStars(at: block.node.position, count: 10, spread: 40)
        // 摘走动画：替身放大淡出（真身马上会被 rebuildStack 重建）
        let ghost = block.node.copy() as! SKNode
        addChild(ghost)
        ghost.run(.sequence([
            .group([.scale(to: 1.18, duration: 0.16), .fadeAlpha(to: 0, duration: 0.22)]),
            .removeFromParent(),
        ]))
        // 词摞越空上浮越快（难度自适应：留给下一摞的反应时间缩短）
        riseSpeed = min(riseSpeed + 1.5, 40)
    }

    override func onSessionCompleted() {
        rising = false
    }

    /// 结算层徽标：摘了几颗词是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "book.fill", text: "摘到 \(pickedCount) 个词")
    }

    override func celebrationText() -> String { "🚀 词云摘星！" }
}
