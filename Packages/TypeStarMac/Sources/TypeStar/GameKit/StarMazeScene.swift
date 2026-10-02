import Foundation
import SpriteKit
import TypeStarCore

/// 「星豆迷宫」：星仓鼠沿环形跑道前进，打对一键走一格、吃掉路上的星豆
/// （大星豆一颗顶 5 颗）；打错一次，贪吃的星云怪就朝仓鼠逼近一格，
/// 距离 6 格内进入预警（变热色 + 脉冲）；追上时被挠痒痒——星云怪被击退到
/// 远端重整，仓鼠掉一颗已收星豆（不判负）；吃满一圈触发绕场庆典并重铺星豆。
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
    /// 正确键计数（奇偶驱动星云怪跟随——追逐与孩子的打字节奏同源，
    /// 不引入任何定时器，保持同步状态机纪律）
    private var correctStreak = 0
    private let cellCount = 36
    /// 吃满一圈的绕场加成（走统一记分板，飘字讲清「吃豆 → 涨分」的因果）
    private static let lapBonus = 30
    /// 幽灵预警距离（格）：进入后变热色 + 脉冲
    private static let ghostAlertGap = 6
    private var backdrop: SKSpriteNode?

    /// 环形迷宫道：圆角矩形跑道的均匀采样
    private var cells: [CGPoint] = []

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .starMaze)
        backgroundColor = SKColor(red: 0.14, green: 0.12, blue: 0.24, alpha: 1)
        backdrop = GameBackdrop.sprite(named: "nightSky", opacity: 0.45)
        if let backdrop { addChild(backdrop) }
        buildScenery()
        buildActors()
        rebuildCells()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        rebuildCells()
        layoutScenery()
        placeAll(animated: false)
        refreshPellets()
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

        // 沿跑道按弧长均分采样 cellCount 个格点（解析式，不数值步进）
        let spacing = trackLength(rect: rect, corner: corner) / CGFloat(cellCount)
        cells = (0..<cellCount).map { i in
            pointOnTrack(rect: rect, corner: corner, at: (CGFloat(i) + 0.5) * spacing)
        }

        // 星豆撒在格点上
        for node in pelletNodes { node.removeFromParent() }
        pelletNodes.removeAll()
        for (i, cell) in cells.enumerated() {
            let pellet = SKNode()
            let big = i % 9 == 0
            let dot = SKShapeNode(path: Self.starPath(radius: big ? 10 : 5.5))
            dot.fillColor = big ? SKColor(red: 1, green: 0.82, blue: 0.3, alpha: 1)
                                : SKColor(red: 1, green: 0.93, blue: 0.6, alpha: 0.9)
            dot.strokeColor = .clear
            pellet.addChild(dot)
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
        mazeNode = SKShapeNode(path: CGPath(rect: .zero, transform: nil))
        mazeNode.fillColor = .clear
        mazeNode.strokeColor = SKColor(red: 0.45, green: 0.48, blue: 0.85, alpha: 0.9)
        mazeNode.lineWidth = 10
        mazeNode.lineCap = .round
        mazeNode.name = "mazeTrack"
        addChild(mazeNode)

        // 词卡放跑道正中央（字母是主角）；卡随字加高
        wordPill = SKShapeNode(rectOf: CGSize(width: 200, height: 46), cornerRadius: 20)
        wordPill.fillColor = GameArt.cardFill
        wordPill.strokeColor = GameArt.cardBorder
        wordPill.lineWidth = 2.5
        wordPill.name = "mazeWordPill"
        addChild(wordPill)
        wordLabel.name = "mazeWordLabel"
        wordLabel.verticalAlignmentMode = .center   // 默认 baseline 会让字在胶囊里偏上
        addChild(wordLabel)

        layoutScenery()
    }

    private func layoutScenery() {
        // 词卡放环形跑道正中央：旧位 (0.88h) 与基类记分板（h-34，zPosition 21）
        // 在 272 高视口下完全重叠，词被「得分」胶囊整个压住，打字进度不可读。
        // 跑道内部（0.34h 是跑道矩形的纵向圆心）约占场景 40% 面积且全程闲置，
        // 词卡搬进来既解除遮挡，也把视线锚回奖励发生的游戏区
        childNode(withName: "mazeWordPill")?.position = CGPoint(x: size.width / 2, y: size.height * 0.34)
        childNode(withName: "mazeWordLabel")?.position = CGPoint(x: size.width / 2, y: size.height * 0.34)
    }

    private func buildActors() {
        // 仓鼠：锚点管定位/朝向翻转/被抓旋转，五官都挂表演层（静息呼吸不与状态打架）
        hamsterNode.name = "hamster"
        hamsterNode.zPosition = 1   // 压过星豆（0.5），豆子不能再画在仓鼠身上
        let fur = SKColor(red: 0.98, green: 0.80, blue: 0.45, alpha: 1)
        let body = SKShapeNode(circleOfRadius: 15)
        body.fillColor = fur
        body.strokeColor = GameArt.outline(fur)
        body.lineWidth = 2.5
        hamsterFigure.addChild(body)
        for dx in [-9.0, 9.0] {
            let ear = SKShapeNode(circleOfRadius: 5)
            ear.fillColor = fur
            ear.strokeColor = GameArt.outline(fur)
            ear.lineWidth = 2
            ear.position = CGPoint(x: dx, y: 14)
            hamsterFigure.addChild(ear)
            let inner = SKShapeNode(circleOfRadius: 2.2)
            inner.fillColor = SKColor(red: 0.95, green: 0.70, blue: 0.65, alpha: 1)
            inner.strokeColor = .clear
            inner.position = CGPoint(x: dx, y: 14)
            hamsterFigure.addChild(inner)
        }
        // 两只圆眼 + 高光 + 腮红 + 小门牙（正面朝向，翻转时脸跟着走）
        for dx in [-6.0, 6.0] {
            let eye = SKShapeNode(circleOfRadius: 3.4)
            eye.fillColor = SKColor(white: 0.2, alpha: 1)
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: 3)
            hamsterFigure.addChild(eye)
            let glint = SKShapeNode(circleOfRadius: 1.1)
            glint.fillColor = .white
            glint.strokeColor = .clear
            glint.position = CGPoint(x: dx + 1.1, y: 4.2)
            hamsterFigure.addChild(glint)
        }
        for dx in [-11.0, 11.0] {
            let blush = SKShapeNode(ellipseOf: CGSize(width: 6, height: 3.6))
            blush.fillColor = SKColor(red: 0.98, green: 0.60, blue: 0.55, alpha: 0.6)
            blush.strokeColor = .clear
            blush.position = CGPoint(x: dx, y: -3)
            hamsterFigure.addChild(blush)
        }
        let nose = SKShapeNode(circleOfRadius: 1.6)
        nose.fillColor = SKColor(red: 0.85, green: 0.55, blue: 0.45, alpha: 1)
        nose.strokeColor = .clear
        nose.position = CGPoint(x: 0, y: -1)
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
        let blob = SKShapeNode(path: {
            let p = CGMutablePath()
            p.addArc(center: .zero, radius: 14, startAngle: 0, endAngle: .pi, clockwise: false)
            p.addLine(to: CGPoint(x: -14, y: -10))
            let scallops: [(CGFloat, CGFloat)] = [(-14.0, 0), (-7.0, 0), (0, 0), (7.0, 0)]
            for (cx, _) in scallops {
                p.addArc(center: CGPoint(x: cx + 3.5, y: -10.5), radius: 3.5,
                         startAngle: .pi, endAngle: 0, clockwise: true)
            }
            p.closeSubpath()
            return p
        }())
        blob.fillColor = Self.ghostCalmColor
        blob.strokeColor = GameArt.outline(Self.ghostCalmColor)
        blob.lineWidth = 2
        ghostBlob = blob
        ghostFigure.addChild(blob)
        for dx in [-6.0, 6.0] {
            let gEye = SKShapeNode(circleOfRadius: 3)
            gEye.fillColor = .white
            gEye.strokeColor = .clear
            gEye.position = CGPoint(x: dx, y: 3)
            ghostFigure.addChild(gEye)
            let pupil = SKShapeNode(circleOfRadius: 1.4)
            pupil.fillColor = SKColor(white: 0.15, alpha: 1)
            pupil.strokeColor = .clear
            pupil.position = CGPoint(x: dx + 1, y: 3)
            ghostFigure.addChild(pupil)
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

    /// 幽灵体色：平静（雾紫）/ 预警（热粉）两档，预警档由 refreshGhostThreat 切换
    private static let ghostCalmColor = SKColor(red: 0.62, green: 0.55, blue: 0.95, alpha: 0.95)
    private static let ghostHotColor = SKColor(red: 0.95, green: 0.52, blue: 0.60, alpha: 0.97)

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
    }

    private func refreshPellets() {
        for (i, node) in pelletNodes.enumerated() {
            node.isHidden = eaten.contains(i)
        }
    }

    // MARK: 表现钩子

    override func resetGame() {
        playerIdx = 0
        ghostIdx = cellCount / 2
        pelletCount = 0
        correctStreak = 0
        eaten.removeAll()
        placeAll(animated: false)
        refreshPellets()
        refreshGhostThreat()
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew { removeAction(forKey: "wrongFlash") }
        // 字母是主角：字号给足，例句级长词才收缩防溢出词卡
        let fontSize: CGFloat = unit.count > 14 ? 19 : (unit.count > 8 ? 24 : 30)
        let pillW = max(130, CGFloat(unit.count) * (fontSize * 0.64) + 28)
        wordPill.path = CGPath(roundedRect: CGRect(x: -pillW / 2, y: -23, width: pillW, height: 46),
                               cornerWidth: 20, cornerHeight: 20, transform: nil)
        wordLabel.attributedText = styled(unit: unit, typed: typed, fontSize: fontSize)
    }

    override func onCorrect() {
        let previous = point(at: playerIdx)
        playerIdx += 1
        correctStreak += 1
        // 星云怪跟着打字节奏走：每 2 个正确键追 1 格。它"活着"，
        // 但步速只有玩家一半——正常发挥甩开它，磨蹭才会被追近
        if correctStreak % 2 == 0 {
            ghostIdx = (ghostIdx + 1) % cellCount
        }
        let cell = ((playerIdx % cellCount) + cellCount) % cellCount
        if !eaten.contains(cell) {
            eaten.insert(cell)
            // 大星豆（每 9 格一颗）一颗顶 5：「发光的大 = 更值钱」是孩子从
            // 所有游戏习得的通用语法，同值会打破它并让大星豆沦为纯装饰
            let big = cell % 9 == 0
            pelletCount += big ? 5 : 1
            pelletPop(at: point(at: cell), big: big)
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
        checkGhostCatch()
    }

    /// 星云怪逼近一格（打错时）
    private func advanceGhost() {
        ghostIdx = (ghostIdx + 1) % cellCount
    }

    /// 追上判定：没收一颗星豆、怪被击退到远端重整（不判负）。
    /// 状态当帧落定：真身直接落到远端格点，被抓点只留纯装饰的替身演出——
    /// 旧版只改 ghostIdx 不重摆位置，孩子看到的是「被抓了但幽灵还贴在那」
    private func checkGhostCatch() {
        let gap = ((playerIdx - ghostIdx) % cellCount + cellCount) % cellCount
        guard gap <= 1 else {
            refreshGhostThreat()
            return
        }
        ghostIdx = (playerIdx + cellCount / 2) % cellCount
        pelletCount = max(0, pelletCount - 1)
        // 仓鼠被挠痒痒：晃一圈（体感是「痒」不是「痛」，与不判负的惩罚力度对齐）
        hamsterNode.run(.sequence([
            .rotate(toAngle: .pi, duration: 0.1),
            .rotate(toAngle: 0, duration: 0.12),
        ]))
        // 灰白眩晕星 + 专属音效 + 数字交代：金色星爆是奖励语义，抓捕时刻用它在
        // 演惩罚；旧版此处没有任何声音与文字，孩子读不出「星豆为什么 -1」
        burstStars(at: hamsterNode.position, count: 8, spread: 40, colors: [
            SKColor(white: 0.80, alpha: 1),
            SKColor(white: 0.92, alpha: 1),
            SKColor(red: 0.62, green: 0.55, blue: 0.95, alpha: 1),
        ])
        SoundEngine.shared.play(.ghostCatch)
        rewardText("被挠痒痒！星豆 -1", at: CGPoint(x: hamsterNode.position.x, y: hamsterNode.position.y + 42),
                   color: SKColor(red: 0.76, green: 0.72, blue: 0.85, alpha: 1), fontSize: 15)
        placeAll(animated: false)
        popIn(ghostNode, from: 0.4, withKey: "ghostPop")
        refreshGhostThreat()
    }

    /// 幽灵威胁预警：距仓鼠 ≤6 格时变热色 + 脉冲。没有距离提示时，幽灵离
    /// 1 格和离 18 格长得一模一样，孩子第一次被抓读不出因果。装饰性动画
    /// 挂表演层，状态仍在事件当帧落定
    private func refreshGhostThreat() {
        let gap = ((playerIdx - ghostIdx) % cellCount + cellCount) % cellCount
        let alert = gap <= Self.ghostAlertGap
        let body = alert ? Self.ghostHotColor : Self.ghostCalmColor
        ghostBlob?.fillColor = body
        ghostBlob?.strokeColor = GameArt.outline(body)
        if alert {
            guard ghostFigure.action(forKey: "threat") == nil else { return }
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
    }

    /// 吃豆替身：原地弹大淡出，补上「豆子被吞掉」的那一拍（真身由
    /// refreshPellets 当帧隐藏，不能等动画）。击键音符由 ViewModel 统一播，
    /// 这里不再叠 pop 音，避免两音同帧打架
    private func pelletPop(at p: CGPoint, big: Bool) {
        let dot = SKShapeNode(path: Self.starPath(radius: big ? 10 : 5.5))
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
        guard big else { return }
        rewardText("大星豆 +5", at: CGPoint(x: p.x, y: p.y + 28),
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
        // 完词奖励：怪被"星尘冲击"推退 3 格——打得好就能把它甩远。
        // 得分入账与「+N」飘字由基类统一承担（wordScoreAnchor 从仓鼠起飞），
        // 这里不再叠「⭐ +1」：星豆计数没变，飘字却在教孩子「完词得星豆」
        ghostIdx = (ghostIdx - 3 + cellCount * 2) % cellCount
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
