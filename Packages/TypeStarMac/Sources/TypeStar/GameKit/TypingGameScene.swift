import Foundation
import SpriteKit
import TypeStarCore

/// 小游戏场景基类：固定「引擎事件 → 游戏表现」的模板流程，子类只写表现钩子。
///
/// 事件语义（由练习场调用 `handle(result:engine:)`）：
/// - `.correct`          → `renderUnit(进度+1)` + `onCorrect()`
/// - `.wrong`            → `onWrong()`
/// - `.unitCompleted`    → `onUnitCompleted()`（真身立即隐藏）+ 同步 `renderUnit(新词)`
/// - `.sessionCompleted` → `onUnitCompleted()` + `onSessionCompleted()` + 通用庆祝
///
/// 状态机是全同步的：任何角色可见性都在事件处理的当帧确定，绝不允许
/// 「延迟回调再补状态」——历史上 SKAction.wait / 墙钟 Task 两种延迟载体都在
/// 真机上翻过车（渲染循环停跳 / 主线程饥饿导致换词永不发生，地鼠消失）。
/// 出场节拍改由一次性替身（幽灵地鼠/落篮苹果/碎片/斩半身）承载，与状态无关。
class TypingGameScene: SKScene {

    /// 最后渲染的单元下标（用于检测换词）。绝不能用词文本判断——课程里
    /// 连续单元内容相同很常见（如 F·J 课的 fj,fj,ff…），按文本对比会把
    /// "新词"误判成"同一词"，藏下去的地鼠就再也不弹出（真机丢地鼠根因）
    var lastRenderedUnitIndex = -1
    /// 终局后不再响应事件
    var finished = false
    /// 当前正确连击数（handle 内同步维护；onWrong 清零）。
    /// 供子类做连击视觉升级（音效升调由练习场 ViewModel 负责，视觉在这里）
    private(set) var streak = 0

    /// 统一记分板（Typesy 公式族：连击倍率/技能点/个人纪录）。
    /// kind 在子类 init 里 configureScoreboard(kind:) 指定后才显示 HUD；
    /// 没调用的旧场景完全不受影响（scoreboard 为 nil 时一切为空操作）
    private(set) var scoreboard: GameScoreboard?

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = SKColor(red: 0.85, green: 0.90, blue: 0.92, alpha: 1)
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 当前绑定引擎（bootstrap/handle 时刷新）。多词同屏类场景（词云升空）
    /// 用它读后续单元做预告；普通场景无感
    private(set) var activeEngine: TypingEngine?

    // MARK: 模板流程

    final func handle(result: KeyResult, engine: TypingEngine) {
        guard !finished else { return }
        activeEngine = engine
        switch result {
        case .correct:
            streak += 1
            scoreboard?.registerKey()
            renderCurrent(engine)
            onCorrect()
        case .wrong:
            streak = 0
            scoreboard?.registerMiss()
            onWrong()
        case .unitCompleted:
            // 词分先入账再表演：onUnitCompleted / presentWordScore 都可能引用增量
            let wordDelta = scoreboard?.registerWord(length: engine.units[max(engine.unitIndex - 1, 0)].count) ?? 0
            onUnitCompleted()
            if wordDelta > 0 { presentWordScore(wordDelta) }
            renderCurrent(engine)
        case .sessionCompleted:
            // 收尾键与最后一词照常入账：引擎对最后一词直接返回 sessionCompleted
            // （不经过 .correct/.unitCompleted），不补记则每局的收尾键与末词
            // 永远丢失，局分系统性偏低且连击与练习场口径逐词漂移
            if engine.lastKeyWasCorrect ?? true {
                streak += 1
                scoreboard?.registerKey()
            } else {
                streak = 0
                scoreboard?.registerMiss()
            }
            let wordDelta = scoreboard?.registerWord(length: engine.units.last?.count ?? 0) ?? 0
            onUnitCompleted()
            if wordDelta > 0 { presentWordScore(wordDelta) }
            finished = true
            onSessionCompleted()
            finishScoreboard()
            celebrate(text: celebrationText())
        }
        if scoreboard != nil { renderScoreHud() }
    }

    /// 开局 / 重开。owner = 本局所有者（档案 UUID 串）：结算入账与纪录基线
    /// 都按它归属；nil 回退当前档案（诊断流）
    final func bootstrap(engine: TypingEngine, owner: String? = nil) {
        finished = false
        lastRenderedUnitIndex = -1
        streak = 0
        activeEngine = engine
        // 清掉上一局残留的表演动作，避免旧引擎状态覆盖新一局显示
        removeAllActions()
        // removeAllActions 只作用于场景自身，管不到子节点：通关横幅只做淡入、
        // 不会自行退场，重开时必须显式移除，否则一直遮挡新一局
        childNode(withName: "celebrationBanner")?.removeFromParent()
        resetGame()
        renderCurrent(engine)
        scoreboard?.resetForSession(ownerScope: owner)
        renderScoreHud()
    }

    // MARK: 统一记分（Typesy 公式族，见 GameScoreKit）

    /// 启用统一记分：子类 init 里调用。调用后基类在事件流里自动计分，
    /// 并在 `scoreHudCenter` 绘制「得分胶囊 + 连击计数胶囊」（默认顶部中央，
    /// 右上角归各场景自己的计数胶囊、左上角归太阳/护盾等场景元素）
    func configureScoreboard(kind: GameKind) {
        scoreboard = GameScoreboard(kind: kind)
        buildScoreHud()
        renderScoreHud()
    }

    /// 场景额外表现分入口（词堆高度加成、Simon 耗时公式等）
    func scoreBonus(_ points: Int) {
        scoreboard?.bonus(points)
        renderScoreHud()
    }

    // MARK: 封面姿势（星乐场瓦片专用，GameCoverSnapshot 离屏生成时调用）

    /// init 之后、封面渲染之前摆的「封面定格照」：显出主角、藏掉空词牌、
    /// 把招牌道具摆到有叙事感的位置。只在封面快照管线里被调用（不 bootstrap、
    /// 不进游戏循环），不影响真实对局。默认空实现；各场景在同文件里覆盖。
    func applyCoverPose() {}

    // MARK: 词完成得分反馈

    /// 词完成得分飘字的起飞点：子类覆盖为角色头顶（默认场景中央偏上）。
    /// 调用时机在 onUnitCompleted 之后、renderUnit 换词之前——角色还没换位，
    /// 「刚被打完的词」所在位置此刻仍然有效
    var wordScoreAnchor: CGPoint { CGPoint(x: size.width / 2, y: size.height * 0.55) }

    /// 词完成得分反馈：+N 从角色头顶飞向得分胶囊。打完一个词分数一次跳几百，
    /// 此前屏上没有任何数字呈现，孩子无法把「敲词」和「涨分」连成因果
    func presentWordScore(_ delta: Int) {
        guard scoreboard != nil else { return }
        flyScoreText("+\(delta)", from: wordScoreAnchor, to: scoreHudCenter)
    }

    /// 得分飘字飞行：原地弹出 → 加速飞向得分胶囊、尾段淡出。HUD 的脉冲恰在
    /// 入账当帧触发，视线飞到时落点正好在跳数
    func flyScoreText(_ string: String, from: CGPoint, to: CGPoint) {
        let label = Self.floatingLabel(string, fontSize: 15,
                                       color: SKColor(red: 0.93, green: 0.47, blue: 0.08, alpha: 1),
                                       strokeWidth: -2.4)
        label.zPosition = 30
        label.position = from
        label.setScale(0.5)
        addChild(label)
        let pop = SKAction.scale(to: 1.1, duration: 0.12)
        pop.timingMode = .easeOut
        let fly = SKAction.move(to: to, duration: 0.45)
        fly.timingMode = .easeIn
        label.run(.sequence([
            pop,
            .group([fly, .sequence([.wait(forDuration: 0.18), .fadeAlpha(to: 0, duration: 0.27)])]),
            .removeFromParent(),
        ]))
    }

    /// 得分 HUD 锚点(默认顶部中央)。顶部中央是唯一常驻的记分表达（连击与
    /// 成绩计数已退役：连击靠每 5 次的喝彩播报，场景招牌数字进结算层徽标）；
    /// 左右角留给护盾等资源胶囊或太阳等场景元素。词云升空这类内容穿中轴的
    /// 场景在子类改锚让位
    var scoreHudCenter: CGPoint { CGPoint(x: size.width / 2, y: size.height - 34) }

    /// 上一次渲染进 HUD 的分数(只在分数变化时脉冲,打错不该伪装成加分)
    private var lastHudScore = 0

    private func buildScoreHud() {
        guard scoreboard != nil else { return }
        // 辅助信息降调：字母（词卡）才是画面主体，记分胶囊小一号、细一圈、
        // 颜色退灰——扫一眼能找到，但不与词面抢视线
        // 贴纸投影垫在胶囊下：浅底场景里 HUD 与词卡同一套「浮起来」的厚度
        let shadow = SKShapeNode(rectOf: CGSize(width: 104, height: 22), cornerRadius: 11)
        shadow.fillColor = SKColor(white: 0.05, alpha: 0.20)
        shadow.strokeColor = .clear
        shadow.zPosition = 20.9
        shadow.name = "scoreHudShadow"
        shadow.isHidden = true
        addChild(shadow)

        let pill = SKShapeNode(rectOf: CGSize(width: 104, height: 22), cornerRadius: 11)
        pill.fillColor = GameArt.cardFill
        pill.strokeColor = SKColor(red: 0.95, green: 0.72, blue: 0.45, alpha: 0.9)
        pill.lineWidth = 1.5
        pill.zPosition = 21
        pill.name = "scoreHudPill"
        pill.isHidden = true
        addChild(pill)

        let text = SKLabelNode(text: "得分 0")
        text.fontName = GameArt.cjkRoundedFontName
        text.fontSize = 12
        text.fontColor = SKColor(red: 0.40, green: 0.44, blue: 0.60, alpha: 1)
        text.verticalAlignmentMode = .center
        text.horizontalAlignmentMode = .center
        text.zPosition = 21.1
        text.name = "scoreHudText"
        text.isHidden = true
        addChild(text)

        layoutScoreHud()
    }

    private func layoutScoreHud() {
        let center = scoreHudCenter
        childNode(withName: "scoreHudShadow")?.position = CGPoint(x: center.x, y: center.y - 2)
        childNode(withName: "scoreHudPill")?.position = center
        childNode(withName: "scoreHudText")?.position = center
    }

    /// 刷新 HUD 文案与可见性(每键一次,几个子节点重定位+改文案,开销可忽略)。
    /// 连击不再常驻显示：每 5 连击的 comboShout 喝彩带 ×N 播报，倍率到档
    /// (20/50)由它讲清——常驻胶囊与播报双通道报同一个数，删前者
    private func renderScoreHud() {
        guard let board = scoreboard else { return }
        layoutScoreHud()
        let hasScore = board.score > 0
        childNode(withName: "scoreHudShadow")?.isHidden = !hasScore
        childNode(withName: "scoreHudPill")?.isHidden = !hasScore
        if let text = childNode(withName: "scoreHudText") as? SKLabelNode {
            text.isHidden = !hasScore
            text.text = "得分 \(board.score)"
        }
        if board.score != lastHudScore {
            lastHudScore = board.score
            squashPulse(childNode(withName: "scoreHudPill") ?? SKNode(), amount: 0.2, withKey: "scoreHudPulse")
        }
        // 倍率的常驻视觉身份：×2/×3 激活期间描边转金加粗。倍率此前只有
        // 到档那一瞬的 comboShout 飘字，孩子感受不到「我现在处于高倍率」；
        // 这条 HUD 全游戏共享，所有场景一起受益
        if let pill = childNode(withName: "scoreHudPill") as? SKShapeNode {
            let gold = board.multiplier > 1
            pill.strokeColor = gold
                ? SKColor(red: 1.0, green: 0.78, blue: 0.22, alpha: 1)
                : SKColor(red: 0.95, green: 0.72, blue: 0.45, alpha: 0.9)
            pill.lineWidth = gold ? 2.2 : 1.5
        }
    }

    /// 终局：刷新纪录 + 破纪录庆祝飘字（分数胶囊留在屏上陪结算横幅）。
    /// 结算同时上报档案账本（累计 SP/局数/破纪录，见 GameScoreboard.settlementSink）
    private func finishScoreboard() {
        guard let board = scoreboard else { return }
        let isRecord = board.finishSession()
        GameScoreboard.settlementSink?(board.kind, board.score,
                                       board.skillPoints + (isRecord ? board.recordBonus : 0),
                                       isRecord, board.ownerScope)
        renderScoreHud()
        guard isRecord else { return }
        // 延迟 0.6s 再播：同一 runloop 里结算号角（长音效独占 longPlayer）刚起音，
        // 立刻播 levelUp 会被 longPlayer.stop() 整条顶掉。延迟走主队列而非
        // SKAction——结算层弹出会暂停场景，SKAction 计时会跟着冻结
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            SoundEngine.shared.play(.levelUp)
        }
        // 0.38h：真实视口高 272pt 时庆祝横幅顶在 0.62h−37≈132，0.48h 的新纪录
        // 飘字下半截会被横幅盖住（诊断截图实测）。上移到横幅上方的空档
        rewardText("新纪录 \(board.score)！技能点 +\(board.skillPoints + board.recordBonus)",
                   at: CGPoint(x: size.width / 2, y: size.height * 0.38),
                   color: SKColor(red: 1.0, green: 0.45, blue: 0.30, alpha: 1),
                   fontSize: 20)
        burstStars(at: CGPoint(x: size.width / 2, y: size.height * 0.38), count: 12)
    }

    /// 同步把引擎当前状态刷到场景。调用时机：开局、每次按键事件。
    /// 注意闭包内重读引擎状态，不能用事件时刻的快照（同帧可能已推进）。
    final func renderCurrent(_ engine: TypingEngine) {
        guard let unit = engine.currentUnit, !unit.isEmpty else { return }
        let typed = engine.charIndex
        // 换词判断按单元下标：连续单元内容相同（fj,fj,…）也必须视为新词，
        // 否则词完成后藏下的角色永不重新出现
        let isNew = engine.unitIndex != lastRenderedUnitIndex
        lastRenderedUnitIndex = engine.unitIndex
        renderUnit(unit, typed: typed, isNew: isNew)
    }

    // MARK: 子类钩子（表现层）

    /// 重置游戏状态（开局/再来一局）
    func resetGame() {}

    /// 展示当前单元：`typed` 为已打对的前缀长度；`isNew` 表示换了新词（做入场动画）
    func renderUnit(_ unit: String, typed: Int, isNew: Bool) {}

    func onCorrect() {}
    func onWrong() {}
    func onUnitCompleted() {}
    func onSessionCompleted() {}

    /// 结算横幅文案：子类覆盖提供主题化的通关语。
    /// 注意：不要在 onSessionCompleted 里再手动调 celebrate()——模板会统一调，
    /// 双方都调会叠出两层横幅两层彩带（四游戏实测翻过车）。
    func celebrationText() -> String { "🎉 全部完成！" }

    /// 场景招牌统计（结算层徽标行）：本玩法独有的成绩，如星雀局的穿门数。
    /// 结算层只展示速度/准确率/用时三项，专属数据不挂出来就随场景一起消失，
    /// 玩法的身份感也随之丢失。nil = 该场景无招牌统计
    var sessionBadge: (icon: String, text: String)? { nil }

    // MARK: 共用工具 —— 文字与词卡

    /// 当前词富文本（浅底词卡配色）：已打叶绿、下一字符亮橙、其余雾灰。
    /// 旧方案按「暗底白字」调色，词卡改奶油底后暗底配色会看不见
    func styled(unit: String, typed: Int, fontSize: CGFloat) -> NSAttributedString {
        Self.styledText(unit: unit, typed: typed, fontSize: fontSize)
    }

    /// 浅底配色的静态版（GameArt 布词卡用；实例版 styled 转发到这里）。
    /// 三档字色的层级：已打叶绿(最深) > 下一字符亮橙 > 待打雾蓝灰。
    /// 待打灰曾是 0.58 系——在奶油底上只剩 2.4:1，词是孩子的阅读锚点，
    /// 压到 0.38 系蓝灰(≈4.9:1)才够读，且仍与绿/橙保持「未完成」的退后感
    static func styledText(unit: String, typed: Int, fontSize: CGFloat) -> NSAttributedString {
        let base = [NSAttributedString.Key.font: GameArt.latinFont(fontSize)]
        let str = NSMutableAttributedString(string: unit, attributes: base)
        str.addAttribute(.foregroundColor, value: SKColor(red: 0.38, green: 0.44, blue: 0.54, alpha: 1),
                         range: NSRange(location: 0, length: unit.count))
        if typed > 0 {
            str.addAttribute(.foregroundColor, value: SKColor(red: 0.10, green: 0.62, blue: 0.35, alpha: 1),
                             range: NSRange(location: 0, length: min(typed, unit.count)))
        }
        if typed < unit.count {
            str.addAttribute(.foregroundColor, value: SKColor(red: 0.93, green: 0.50, blue: 0.05, alpha: 1),
                             range: NSRange(location: typed, length: 1))
        }
        return str
    }

    /// 贴纸字工厂：暖色字 + 奶油描边（与通关横幅同一套工艺）。
    /// 飘字/喝彩/提示这类短促文字常从白云和奶油词卡前飞过——纯橙字压在
    /// 白底上对比度不足 2:1，一圈奶油描边把它「托」出来，白云上也读得清
    static func floatingLabel(_ string: String, fontSize: CGFloat, color: SKColor,
                              stroke: SKColor = SKColor(red: 1.0, green: 0.97, blue: 0.90, alpha: 1),
                              strokeWidth: CGFloat = -3.0) -> SKLabelNode {
        let label = SKLabelNode()
        label.verticalAlignmentMode = .center
        label.attributedText = NSAttributedString(string: string, attributes: [
            .font: GameArt.cjkFont(fontSize),
            .foregroundColor: color,
            .strokeWidth: strokeWidth,
            .strokeColor: stroke,
        ])
        return label
    }

    /// 摇晃节点（打错反馈）。四段位移净和必须为 0，否则节点每次打错永久漂移
    func shakeNode(_ node: SKNode, amplitude: CGFloat = 8) {
        node.removeAction(forKey: "shake")
        let shake = SKAction.sequence([
            .moveBy(x: -amplitude * 0.7, y: 0, duration: 0.04),
            .moveBy(x: amplitude * 1.5, y: 0, duration: 0.08),
            .moveBy(x: -amplitude, y: 0, duration: 0.06),
            .moveBy(x: amplitude * 0.2, y: 0, duration: 0.04),
        ])
        node.run(shake, withKey: "shake")
    }

    // MARK: 共用工具 —— 动效手感

    /// 弹性入场：过冲回弹（孩子视线对「从无到有」的东西天然敏感，
    /// 过冲让新词出现的那一下更有弹性玩具的手感）
    func popIn(_ node: SKNode, from scale: CGFloat = 0.3, withKey key: String = "popIn") {
        node.removeAction(forKey: key)
        node.setScale(scale)
        let overshoot = SKAction.scale(to: 1.09, duration: 0.18)
        overshoot.timingMode = .easeOut
        let settle = SKAction.scale(to: 1.0, duration: 0.13)
        settle.timingMode = .easeInEaseOut
        node.run(.sequence([overshoot, settle]), withKey: key)
    }

    /// 挤压脉冲：「压扁→回弹」的打对反馈。
    /// 峰值是**绝对** 1±amount、回弹固定落回 1.0——不能用「当前缩放」做相对基准：
    /// 连打时上一轮脉冲还没归位，基准会越读越大（1.0→1.14→1.25→…实测复利到 1.8 倍）。
    /// 前提：脉冲只打在 rest scale == 1.0 的载体节点上（各游戏的充气/成长缩放
    /// 都挂在锚点或另一层，不与脉冲同节点——气球就是这样分层的）
    func squashPulse(_ node: SKNode, amount: CGFloat = 0.10, withKey key: String = "pulse") {
        node.removeAction(forKey: key)
        let seq = SKAction.sequence([
            .group([.scaleX(to: 1 + amount, duration: 0.06),
                    .scaleY(to: 1 - amount * 0.7, duration: 0.06)]),
            .group([.scaleX(to: 1, duration: 0.10),
                    .scaleY(to: 1, duration: 0.10)]),
        ])
        seq.timingMode = .easeInEaseOut
        node.run(seq, withKey: key)
    }

    /// 奖励飘字（"+1"「漂亮！」）：上浮 + 先弹后淡。含中文走圆体-简
    /// （cjkRoundedFontName），与记分板/词卡同一套圆体气质，不再飘字一个字体家族
    func rewardText(_ string: String, at point: CGPoint,
                    color: SKColor = SKColor(red: 0.96, green: 0.52, blue: 0.08, alpha: 1),
                    fontSize: CGFloat = 18) {
        let label = Self.floatingLabel(string, fontSize: fontSize, color: color)
        label.zPosition = 30
        label.position = point
        addChild(label)
        let pop = SKAction.scale(to: 1.15, duration: 0.10)
        pop.timingMode = .easeOut
        label.run(.sequence([
            .group([.moveBy(x: 0, y: 34, duration: 0.55), pop,
                    .fadeAlpha(to: 0.0, duration: 0.55)]),
            .removeFromParent(),
        ]))
    }

    /// 连击喝彩文案（世界观语系钩子）：默认战斗向，安静养成局（花园等）可覆盖成
    /// 自己的比喻。倍率到档（15/35）的播报必须带 ×2/×3 字样——角标只承担计数，
    /// 倍率的语义由这里在到档那一刻讲清楚。阈值取自 GameScoreboard 阶梯唯一出处
    func comboShoutText(for streak: Int) -> String {
        switch streak {
        case GameScoreboard.comboTier2: return "火力翻倍！×2"
        case GameScoreboard.comboTier3: return "火力全开！×3"
        default:
            // 每档一句：5/10/…各不重复，末句之后停留直到 ×3 档触发播报
            let messages = ["太棒了！", "真厉害！", "超棒！", "状态极佳！", "风驰电掣！",
                            "势不可挡！", "键步如飞！", "星光闪耀！", "无人能敌！"]
            return "×\(streak) " + messages[min(streak / 5 - 1, messages.count - 1)]
        }
    }

    /// 连击喝彩：每 5 连击在角色头顶弹出小徽章（视觉与音效里程碑同拍）。
    /// 音效里程碑由 ViewModel 每 10 连击播放；视觉每 5 连击给一次，节奏更密
    func comboShout(streak: Int, at point: CGPoint) {
        guard streak > 0, streak % 5 == 0 else { return }
        let text = comboShoutText(for: streak)
        let label = Self.floatingLabel(text, fontSize: 18,
                                       color: SKColor(red: 0.94, green: 0.40, blue: 0.24, alpha: 1),
                                       strokeWidth: -3.5)
        label.zPosition = 31
        label.position = CGPoint(x: point.x, y: point.y + 52)
        label.setScale(0.4)
        addChild(label)
        let pop = SKAction.sequence([
            .scale(to: 1.15, duration: 0.12),
            .scale(to: 1.0, duration: 0.10),
            .wait(forDuration: 0.45),
            .group([.moveBy(x: 0, y: 16, duration: 0.3),
                    .fadeAlpha(to: 0, duration: 0.25)]),
            .removeFromParent(),
        ])
        label.run(pop, withKey: "comboShout")
        burstStars(at: CGPoint(x: point.x, y: point.y + 52), count: 5, spread: 30)
    }

    /// 全屏轻震（重击/击破的物理感）。位移序列净和为 0，结束强制回零，
    /// 不然任何一轮中断（bootstrap removeAllActions）都会让镜头永久歪掉
    func screenShake(intensity: CGFloat = 6, withKey key: String = "screenShake") {
        removeAction(forKey: key)
        position = .zero
        let seq = SKAction.sequence([
            .moveBy(x: -intensity, y: intensity * 0.4, duration: 0.045),
            .moveBy(x: intensity * 1.6, y: -intensity * 0.5, duration: 0.055),
            .moveBy(x: -intensity * 0.9, y: -intensity * 0.3, duration: 0.05),
            .moveBy(x: intensity * 0.3, y: intensity * 0.4, duration: 0.045),
            .run { [weak self] in self?.position = .zero },
        ])
        run(seq, withKey: key)
    }

    /// 全屏一闪（击杀白闪 / 出错红晕）。覆盖层自行退场，不碰任何状态
    func flash(_ color: SKColor, peak: CGFloat, duration: TimeInterval) {
        let rect = SKShapeNode(rectOf: CGSize(width: size.width, height: size.height))
        rect.fillColor = color
        rect.strokeColor = .clear
        rect.zPosition = 40
        rect.position = CGPoint(x: size.width / 2, y: size.height / 2)
        rect.alpha = peak
        addChild(rect)
        rect.run(.sequence([.fadeAlpha(to: 0, duration: duration), .removeFromParent()]))
    }

    /// 小星星爆点（升级版：先弹后散、大小错落，比素圆点更有"得星"的语义）。
    /// colors 缺省为金橙白奖励盘；惩罚性时刻（被抓/眩晕）传灰白系自定义盘，
    /// 别让奖励语义的星爆去演惩罚
    func burstStars(at point: CGPoint, count: Int = 10, spread: CGFloat = 46,
                    colors: [SKColor]? = nil) {
        let palette = colors ?? [SKColor(red: 1.0, green: 0.82, blue: 0.25, alpha: 1),
                                 SKColor(red: 1.0, green: 0.62, blue: 0.18, alpha: 1),
                                 SKColor(white: 1, alpha: 0.95)]
        for i in 0..<count {
            let size = CGFloat.random(in: 4.5...8)
            let spark = SKShapeNode(path: Self.starPath(radius: size))
            spark.fillColor = palette[i % palette.count]
            spark.strokeColor = .clear
            spark.position = point
            spark.zRotation = CGFloat.random(in: 0...(.pi))
            spark.zPosition = 29
            spark.setScale(0.3)
            addChild(spark)
            let angle = CGFloat(i) / CGFloat(count) * .pi * 2 + CGFloat.random(in: -0.25...0.25)
            let dist = spread * CGFloat.random(in: 0.75...1.25)
            let dest = CGPoint(x: point.x + cos(angle) * dist, y: point.y + sin(angle) * dist)
            spark.run(.sequence([
                .group([
                    .move(to: dest, duration: 0.32),
                    .scale(to: 1.0, duration: 0.16),
                    .rotate(byAngle: 1.5, duration: 0.32),
                ]),
                .group([.moveBy(x: 0, y: -14, duration: 0.22),
                        .fadeAlpha(to: 0, duration: 0.22)]),
                .removeFromParent(),
            ]))
        }
    }

    /// 五角星路径（内半径 0.45 的标准星形）
    static func starPath(radius: CGFloat) -> CGPath {
        let p = CGMutablePath()
        for i in 0..<5 {
            let out = CGFloat(i) / 5 * .pi * 2 - .pi / 2
            let inner = out + .pi / 5
            let outPoint = CGPoint(x: cos(out) * radius, y: sin(out) * radius)
            let inPoint = CGPoint(x: cos(inner) * radius * 0.45, y: sin(inner) * radius * 0.45)
            if i == 0 { p.move(to: outPoint) } else { p.addLine(to: outPoint) }
            p.addLine(to: inPoint)
        }
        p.closeSubpath()
        return p
    }

    /// 带标签的资源胶囊（护盾这类孩子要盯着的机制数字）。成绩类计数已退役
    /// （招牌数字进结算层 sessionBadge），这是 makeScorePill 仅存的用途，
    /// 两个太空局使用。辅助降调：小一号（94×22 / 12pt）、描边细一圈
    func makeScorePill(label: String, fill: SKColor, border: SKColor, textColor: SKColor)
        -> (pill: SKShapeNode, text: SKLabelNode) {
        let pill = SKShapeNode(rectOf: CGSize(width: 94, height: 22), cornerRadius: 11)
        pill.fillColor = fill
        pill.strokeColor = border
        pill.lineWidth = 1.5
        pill.zPosition = 21
        let text = SKLabelNode(text: "\(label) 0")
        text.fontName = GameArt.cjkRoundedFontName
        text.fontSize = 12
        text.fontColor = textColor
        text.verticalAlignmentMode = .center
        text.horizontalAlignmentMode = .center
        text.zPosition = 21.1
        return (pill, text)
    }

    /// 通用通关庆祝：横幅 + 彩带 + 星星雨（横幅奶油卡 + 描边字，配 kid 主题）
    func celebrate(text: String = "🎉 全部完成！") {
        let banner = SKNode()
        banner.name = "celebrationBanner"   // bootstrap 时按名移除
        banner.zPosition = 25

        // 文字先配好再量宽：卡比文字宽一截，给「蹦出来」的气势留空间
        let label = SKLabelNode()
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        let str = NSMutableAttributedString(string: text, attributes: [
            .font: GameArt.cjkFont(32),
            .foregroundColor: SKColor(red: 0.95, green: 0.45, blue: 0.12, alpha: 1),
        ])
        str.addAttribute(.strokeWidth, value: -4.0, range: NSRange(location: 0, length: str.length))
        str.addAttribute(.strokeColor,
                         value: SKColor(red: 1.0, green: 0.97, blue: 0.90, alpha: 1),
                         range: NSRange(location: 0, length: str.length))
        label.attributedText = str
        let measured = label.frame.width
        let cardW = max(280, measured + 96)
        let card = SKShapeNode(rectOf: CGSize(width: cardW, height: 74), cornerRadius: 37)
        card.fillColor = GameArt.cardFill
        card.strokeColor = SKColor(red: 0.95, green: 0.62, blue: 0.25, alpha: 1)
        card.lineWidth = 3
        banner.addChild(card)
        let cardShadow = SKShapeNode(rectOf: CGSize(width: cardW, height: 74), cornerRadius: 37)
        cardShadow.fillColor = SKColor(white: 0.1, alpha: 0.15)
        cardShadow.strokeColor = .clear
        cardShadow.position = CGPoint(x: 0, y: -4)
        cardShadow.zPosition = -1
        banner.addChild(cardShadow)
        banner.addChild(label)

        // 两侧各一颗跳动的星星（通关 = 得星的语义锚点）
        for (dx, delay) in [(-cardW / 2 - 26.0, 0.0), (cardW / 2 + 26.0, 0.12)] {
            let star = SKShapeNode(path: Self.starPath(radius: 17))
            star.fillColor = SKColor(red: 1.0, green: 0.80, blue: 0.25, alpha: 1)
            star.strokeColor = SKColor(red: 0.95, green: 0.62, blue: 0.18, alpha: 1)
            star.lineWidth = 2
            star.position = CGPoint(x: dx, y: 4)
            banner.addChild(star)
            let hop = SKAction.sequence([
                .moveBy(x: 0, y: 10, duration: 0.22),
                .moveBy(x: 0, y: -10, duration: 0.22),
                .wait(forDuration: 0.5),
            ])
            star.run(.sequence([.wait(forDuration: delay), .repeatForever(hop)]))
        }

        banner.position = CGPoint(x: size.width / 2, y: size.height * 0.62)
        banner.alpha = 0
        banner.setScale(0.5)
        addChild(banner)
        // 弹跳入场：纯淡入太静态，孩子视线需要被明确抓一下
        banner.run(.group([
            .fadeAlpha(to: 1, duration: 0.2),
            .sequence([
                .scale(to: 1.12, duration: 0.22),
                .scale(to: 1.0, duration: 0.12),
            ]),
        ]))

        // 彩带雨：矩形 + 圆点混合，摆动下落（纯直落像下雨，摆动才像庆祝）
        let palette = [SKColor(red: 0.98, green: 0.42, blue: 0.38, alpha: 1),
                       SKColor(red: 1.0, green: 0.72, blue: 0.20, alpha: 1),
                       SKColor(red: 0.35, green: 0.72, blue: 0.98, alpha: 1),
                       SKColor(red: 0.45, green: 0.80, blue: 0.45, alpha: 1),
                       SKColor(red: 0.75, green: 0.50, blue: 0.95, alpha: 1)]
        for i in 0..<36 {
            let strip: SKShapeNode
            if i % 4 == 3 {
                strip = SKShapeNode(circleOfRadius: CGFloat.random(in: 3.5...5.5))
            } else {
                strip = SKShapeNode(rectOf: CGSize(width: 9, height: 15), cornerRadius: 3)
            }
            strip.fillColor = palette[i % palette.count]
            strip.strokeColor = .clear
            strip.position = CGPoint(x: CGFloat.random(in: 0...size.width),
                                     y: size.height + CGFloat.random(in: 10...140))
            strip.zRotation = CGFloat.random(in: 0...(.pi))
            strip.zPosition = 24
            addChild(strip)
            let fall = SKAction.sequence([
                .moveBy(x: CGFloat.random(in: -70...70), y: -size.height - 180,
                        duration: TimeInterval.random(in: 1.8...3.0)),
                .removeFromParent(),
            ])
            strip.run(.group([
                fall,
                .repeatForever(.rotate(byAngle: .pi * 2, duration: TimeInterval.random(in: 0.8...1.4))),
            ]))
        }

        // 横幅落定时在两侧各迸一发星星（ celebration 情绪的最后一拍）
        run(.sequence([
            .wait(forDuration: 0.25),
            .run { [weak self] in
                guard let self, self.size.width > 1 else { return }
                self.burstStars(at: CGPoint(x: self.size.width * 0.28, y: self.size.height * 0.62), count: 7)
                self.burstStars(at: CGPoint(x: self.size.width * 0.72, y: self.size.height * 0.62), count: 7)
            },
        ]))
    }
}
