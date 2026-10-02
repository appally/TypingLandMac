import Foundation
import SpriteKit
import TypeStarCore

/// 「词云升空」：Typesy rising-words 模型移植——一摞词块持续上浮，
/// 最底（当前）词亮出，其余是后续词的**预告**。打对当前词的字符逐格点亮，
/// 整词完成时该块「摘星」爆裂、整摞回落一格，摘得越快加成越高。
/// 到顶不判负：词块在顶部琥珀色悬停示警，等孩子打完。
///
/// 这是本项目第一个**多词同屏**场景：后续词从 `activeEngine.units` 读出，
/// 首字母桶（FirstLetterIndex）把当前期望键映射到同首字母的预告词——
/// 「下一个要打的键，恰好也是它的开头」做同色提示，是无成本的教学联想。
final class RisingWordsScene: TypingGameScene {

    /// 词块几何：宽 210 高 44，纵向间距 54（4px 呼吸缝）
    private let blockW: CGFloat = 210
    private let blockH: CGFloat = 44
    private var blockSpacing: CGFloat { blockH + 10 }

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
    /// 危险区高度（顶部琥珀示警带）
    private var dangerTop: CGFloat { size.height - 96 }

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
        let band = SKShapeNode(rectOf: CGSize(width: size.width, height: 40))
        band.fillColor = SKColor(red: 1.0, green: 0.72, blue: 0.25, alpha: 0.10)
        band.strokeColor = SKColor(red: 1.0, green: 0.72, blue: 0.25, alpha: 0.45)
        band.lineWidth = 2
        band.zPosition = -1
        band.name = "dangerBand"
        addChild(band)
        layoutDangerBand()
    }

    /// 警示带随尺寸重铺(SKShapeNode 的 path 定宽,只挪 position 不够)
    private func layoutDangerBand() {
        guard let band = childNode(withName: "dangerBand") as? SKShapeNode else { return }
        band.path = CGPath(rect: CGRect(x: -size.width / 2, y: -20, width: size.width, height: 40),
                           transform: nil)
        band.position = CGPoint(x: size.width / 2, y: size.height - 20)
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
        64 + CGFloat(index) * blockSpacing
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
    }

    /// 当前词块字号：字母是主角，给足字号；词长超出块宽才逐档收缩
    private func currentFontSize(for text: String) -> CGFloat {
        text.count > 14 ? 17 : (text.count > 8 ? 22 : 26)
    }

    /// 词块卡片：当前词奶油底大卡，预告词半透明星云底小卡
    private func makeBlockCard(active: Bool) -> (SKShapeNode, SKLabelNode) {
        let card = SKShapeNode(rectOf: CGSize(width: blockW, height: blockH), cornerRadius: 12)
        card.fillColor = active ? GameArt.cardFill
                               : SKColor(red: 0.30, green: 0.36, blue: 0.58, alpha: 0.42)
        card.strokeColor = active ? SKColor(red: 0.95, green: 0.62, blue: 0.25, alpha: 1)
                                  : SKColor(red: 0.55, green: 0.65, blue: 0.90, alpha: 0.5)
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
            // 预告词：整体雾灰（辅助信息降调）；若首字母 == 当前期望键则亮橙（首字母桶的教学联想）
            let hot = letterIndex.indices(matching: activeEngine?.expected).contains(index - 1)
            let str = NSMutableAttributedString(
                string: block.text,
                attributes: [.font: GameArt.latinFont(15),
                             .foregroundColor: SKColor(white: 0.85, alpha: 0.55)])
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

        // 当前块贴近危险带时上浮减速悬停（琥珀示警，不判负、不逃词）
        let currentTop = slotY(0) + stackOffset + blockH / 2
        let nearDanger = currentTop > dangerTop - blockSpacing
        let speed = nearDanger ? riseSpeed * 0.25 : riseSpeed
        stackOffset += speed * CGFloat(dt)
        wordRise += speed * CGFloat(dt)

        // 悬停态给当前块示警色 + 轻微呼吸
        if let current = blocks.first {
            let inDanger = currentTop > dangerTop
            current.card.strokeColor = inDanger
                ? SKColor(red: 1.0, green: 0.45, blue: 0.25, alpha: 1)
                : SKColor(red: 0.95, green: 0.62, blue: 0.25, alpha: 1)
        }
        for (i, block) in blocks.enumerated() {
            block.node.position = CGPoint(x: size.width * 0.5, y: slotY(i) + stackOffset)
        }
    }

    // MARK: 表现钩子

    override func resetGame() {
        rising = true
        stackOffset = 0
        riseSpeed = 16
        pickedCount = 0
        wordRise = 0
        lastTime = 0
        blocks.forEach { $0.node.removeFromParent() }
        blocks.removeAll()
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
