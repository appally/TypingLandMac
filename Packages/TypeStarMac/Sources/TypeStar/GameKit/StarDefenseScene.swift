import Foundation
import SpriteKit
import TypeStarCore

/// 「星舰防线」：ZType 逆向移植（docs/ztype-analysis-and-integration-plan.md）——
/// 敌舰携词从上方逼近底部防线，词长即舰体（短词快舰、长词慢舰，ZType 的
/// mine/destroyer/oppressor 在课纲词长上自然映射）；打对键炮台发弹击退，
/// 打错舰身猛冲；完成单词舰体碎裂。撞线不判负：扣 1 格护盾并把舰撞回，
/// 护盾耗尽后力场拦停（舰在线上悬停），完成单词回充——把原版的「死亡」
/// 翻译成本项目的「护盾资源管理」，恐惧感来自演出，不来自判负。
///
/// ZType 三条灵魂的落点：
/// - 自由目标选择：引擎按单元顺序推进，本场景以「当前舰 + 后续 2 舰同屏」
///   模拟多目标压力，首字母桶（FirstLetterIndex）做「下一键就是它的开头」
///   的同色教学提示（与词云升空同法）；
/// - 词长即血量：baseSpeed(for:) 按词长分档，难度藏在内容里；
/// - 低惩罚错误模型：打错不重置单词进度，只猛冲一格 + 断连击。
///
/// 深度优化：DDA 动态难度——滚动最近 8 键的正确率调速（0.8~1.3），
/// 替代 ZType 无差别的 ×1.05/波；波次坡度（×1.12/波）压缩进有限局。
/// 星尘冲击（EMP 的无失败翻译）：护盾 ≤2 时完成单词，冲击波把全队推回。
///
/// 状态机与全场景同律：progress（0=入场, 1=触线）是唯一推进状态，事件帧与
/// update 帧内即时落定；节点位置每帧由 progress 推导，弹道、碎裂、涟漪、
/// 航道滑移全是替身动画，绝不反向决定状态。因此位置型的摇晃必须打在舰体
/// 子节点（body）上，不能打 node——node 的 position 每帧都被状态重建。
final class StarDefenseScene: TypingGameScene {

    // MARK: 布局几何

    /// 防线高度（炮台基座、舰体触线的同一水平基准）
    private var lineY: CGFloat { 64 }
    /// 入场高度（顶部 HUD 胶囊之下）
    private var spawnY: CGFloat { size.height - 86 }
    /// 触线行程（progress 1 - 0 的屏幕距离）
    private var travel: CGFloat { max(spawnY - lineY, 60) }
    /// 三条航道（当前舰与后续舰按槽位分道，换槽时滑移）
    private let laneRatios: [CGFloat] = [0.28, 0.5, 0.72]
    private let fleetSize = 3
    /// 后续舰的漂移上限：未轮到打的舰不许抢跑触线（不公平的扣盾）
    private let holdProgress: CGFloat = 0.5

    // MARK: 舰队

    private struct Ship {
        let unitIndex: Int
        let text: String
        let node: SKNode
        let body: SKShapeNode
        let keyLabel: SKLabelNode
        let card: SKShapeNode
        let label: SKLabelNode
        let ring: SKShapeNode
        /// 推进状态（0 = 入场，1 = 触线）——唯一被事件/推进循环改写的量
        var progress: CGFloat
        /// 展示层航道 x（换槽位时向目标道滑移，纯表现）
        var x: CGFloat
        let baseSpeed: CGFloat
    }
    private var ships: [Ship] = []
    /// 首字母桶（后续舰的教学提示）
    private var letterIndex = FirstLetterIndex()

    // MARK: 护盾 / 波次 / DDA

    private let maxShields = 5
    private var shields = 5
    private var kills = 0
    private var completedInWave = 0
    private let waveLength = 4

    /// DDA 滚动窗：最近 8 键正误
    private var recentKeys: [Bool] = []
    private func noteKey(_ correct: Bool) {
        recentKeys.append(correct)
        if recentKeys.count > 8 {
            recentKeys.removeFirst(recentKeys.count - 8)
        }
    }

    // MARK: 节拍

    private var defending = false
    private var lastFrameTime: TimeInterval = 0

    // MARK: 场景节点

    private var shieldLabel = SKLabelNode(text: "护盾 5")
    private var turret = SKNode()
    private var barrel = SKShapeNode()

    private var lineColor: SKColor {
        shields == 0
            ? SKColor(red: 1.0, green: 0.42, blue: 0.30, alpha: 1)
            : SKColor(red: 1.0, green: 0.78, blue: 0.30, alpha: 1)
    }

    /// 当前波次（unitIndex = 已完成词数）
    private var currentWave: Int { (activeEngine.map { $0.unitIndex / waveLength } ?? 0) + 1 }
    /// 波次坡度：第 1/2/3 波 ×1.0/×1.12/×1.24（封顶）
    private var waveFactor: CGFloat { 1 + 0.12 * CGFloat(min(currentWave - 1, 2)) }
    /// DDA 因子：近 8 键全对 1.3（加速施压），全错 0.8（喘息）；窗口未满 1.0
    private var ddaFactor: CGFloat {
        guard recentKeys.count >= 4 else { return 1.0 }
        let hits = recentKeys.filter { $0 }.count
        return 0.8 + 0.5 * CGFloat(hits) / CGFloat(recentKeys.count)
    }

    // MARK: 构建

    override init(size: CGSize) {
        super.init(size: size)
        backgroundColor = SKColor(red: 0.055, green: 0.07, blue: 0.16, alpha: 1)
        // 水彩氛围底图（生成素材）垫底；缺失时退回程序化底色
        backdrop = GameBackdrop.sprite(named: "nebulaSky", opacity: 0.5)
        if let backdrop { addChild(backdrop) }
        GameArt.starField(in: size, count: 30, parent: self, seed: 33)
        buildScenery()
        buildTurret()
        configureScoreboard(kind: .starDefense)
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -10 垫底）
    private var backdrop: SKSpriteNode?

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        guard size.width > 1, size.height > 1 else { return }
        layoutScenery()
        layoutTurret()
        reseedStarfield()
        // 规则提示行也随尺寸重排：诊断管线的 SKRenderer.update 预热会把
        // .resizeFill 场景尺寸瞬时归零，bootstrap 在零尺寸窗口里执行时
        // showHint 的居中 x 会算成 0——所有节点都必须能从 didChangeSize 自愈
        childNode(withName: "howHint")?.position = CGPoint(x: size.width / 2, y: 16)
        // 舰体按 progress 重定位；航道 x 直接落位（resize 不做滑移动画）
        for i in ships.indices {
            ships[i].x = size.width * laneRatios[i]
            ships[i].node.position = CGPoint(x: ships[i].x,
                                             y: shipY(for: ships[i].progress))
        }
        aimTurret()
    }

    private func reseedStarfield() {
        childNode(withName: "starfield")?.removeFromParent()
        GameArt.starField(in: size, count: 30, parent: self, seed: 33)
    }

    // MARK: 场景搭建

    private func buildScenery() {
        // 深空薄雾：两团超淡椭圆星云，给纯黑夜空一点纵深（纯装饰）
        let nebulaA = SKShapeNode(ellipseOf: CGSize(width: 340, height: 150))
        nebulaA.fillColor = SKColor(red: 0.42, green: 0.36, blue: 0.85, alpha: 0.07)
        nebulaA.strokeColor = .clear
        nebulaA.name = "nebulaA"
        nebulaA.zPosition = -10
        addChild(nebulaA)
        let nebulaB = SKShapeNode(ellipseOf: CGSize(width: 280, height: 130))
        nebulaB.fillColor = SKColor(red: 0.25, green: 0.50, blue: 0.85, alpha: 0.06)
        nebulaB.strokeColor = .clear
        nebulaB.name = "nebulaB"
        nebulaB.zPosition = -10
        addChild(nebulaB)

        // 防线：金色圆角横线 + 辉光底层 + 两端锚塔。护盾耗尽时变红示警
        let glow = SKShapeNode(rectOf: CGSize(width: 10, height: 12), cornerRadius: 6)
        glow.fillColor = lineColor.withAlphaComponent(0.22)
        glow.strokeColor = .clear
        glow.name = "lineGlow"
        glow.zPosition = -1
        addChild(glow)
        let line = SKShapeNode(rectOf: CGSize(width: 10, height: 6), cornerRadius: 3)
        line.fillColor = lineColor
        line.strokeColor = .clear
        line.name = "shieldLine"
        line.zPosition = 0
        addChild(line)
        for name in ["pylonL", "pylonR"] {
            let pylon = SKShapeNode(circleOfRadius: 7)
            pylon.fillColor = SKColor(red: 0.16, green: 0.20, blue: 0.34, alpha: 1)
            pylon.strokeColor = lineColor
            pylon.lineWidth = 2.5
            pylon.name = name
            pylon.zPosition = 1
            addChild(pylon)
        }

        // 护盾是机制资源（孩子要盯着的数字），保留常驻胶囊；
        // 击落数是成绩——常驻胶囊退役，结算层 sessionBadge 承担
        let shieldPill = makeScorePill(label: "护盾",
                                       fill: GameArt.cardFill,
                                       border: SKColor(red: 0.45, green: 0.72, blue: 0.85, alpha: 1),
                                       textColor: SKColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1))
        shieldPill.pill.name = "shieldPillNode"
        shieldPill.text.name = "shieldTextNode"
        addChild(shieldPill.pill)
        addChild(shieldPill.text)
        shieldLabel = shieldPill.text

        layoutScenery()
    }

    /// 防线与装饰随尺寸重铺（SKShapeNode 的 path 定宽，只挪 position 不够）
    private func layoutScenery() {
        let lineW = max(size.width - 140, 200)
        if let line = childNode(withName: "shieldLine") as? SKShapeNode {
            line.path = CGPath(roundedRect: CGRect(x: -lineW / 2, y: -3, width: lineW, height: 6),
                               cornerWidth: 3, cornerHeight: 3, transform: nil)
            line.position = CGPoint(x: size.width / 2, y: lineY)
        }
        if let glow = childNode(withName: "lineGlow") as? SKShapeNode {
            glow.path = CGPath(roundedRect: CGRect(x: -lineW / 2, y: -6, width: lineW, height: 12),
                               cornerWidth: 6, cornerHeight: 6, transform: nil)
            glow.position = CGPoint(x: size.width / 2, y: lineY)
        }
        childNode(withName: "pylonL")?.position = CGPoint(x: size.width / 2 - lineW / 2, y: lineY)
        childNode(withName: "pylonR")?.position = CGPoint(x: size.width / 2 + lineW / 2, y: lineY)
        childNode(withName: "nebulaA")?.position = CGPoint(x: size.width * 0.22, y: size.height * 0.72)
        childNode(withName: "nebulaB")?.position = CGPoint(x: size.width * 0.80, y: size.height * 0.38)
        childNode(withName: "shieldPillNode")?.position = CGPoint(x: 76, y: size.height - 34)
        childNode(withName: "shieldTextNode")?.position = CGPoint(x: 76, y: size.height - 34)
    }

    private func buildTurret() {
        turret.name = "turret"
        let base = SKShapeNode(rectOf: CGSize(width: 46, height: 16), cornerRadius: 7)
        base.fillColor = SKColor(red: 0.20, green: 0.24, blue: 0.40, alpha: 1)
        base.strokeColor = SKColor(red: 0.36, green: 0.42, blue: 0.62, alpha: 1)
        base.lineWidth = 2
        base.position = CGPoint(x: 0, y: -14)
        turret.addChild(base)
        let dome = SKShapeNode(circleOfRadius: 11)
        dome.fillColor = SKColor(red: 0.85, green: 0.70, blue: 0.30, alpha: 1)
        dome.strokeColor = SKColor(red: 0.62, green: 0.48, blue: 0.16, alpha: 1)
        dome.lineWidth = 2
        dome.position = CGPoint(x: 0, y: -2)
        turret.addChild(dome)
        barrel = SKShapeNode(rectOf: CGSize(width: 8, height: 26), cornerRadius: 4)
        barrel.fillColor = SKColor(red: 0.72, green: 0.57, blue: 0.20, alpha: 1)
        barrel.strokeColor = SKColor(red: 0.52, green: 0.40, blue: 0.13, alpha: 1)
        barrel.lineWidth = 2
        barrel.position = CGPoint(x: 0, y: 10)
        turret.addChild(barrel)
        turret.zPosition = 2   // 低于舰体（5/4.5/4）：舰从炮塔前掠过，炮塔不压字
        addChild(turret)
        layoutTurret()
    }

    private func layoutTurret() {
        turret.position = CGPoint(x: size.width / 2, y: lineY - 12)
    }

    /// 炮口（barrel 顶端附近）
    private var muzzlePoint: CGPoint {
        CGPoint(x: turret.position.x, y: turret.position.y + 24)
    }

    /// 炮管指向当前舰（读状态推导的位置，不追替身动画的中间帧）
    private func aimTurret() {
        guard let ship = ships.first else {
            barrel.zRotation = 0
            barrel.position = CGPoint(x: 0, y: 10)
            return
        }
        let dx = ship.node.position.x - muzzlePoint.x
        let dy = ship.node.position.y - muzzlePoint.y
        barrel.zRotation = atan2(dy, dx) - .pi / 2
        let len = max(sqrt(dx * dx + dy * dy), 1)
        barrel.position = CGPoint(x: dx / len * 10, y: 10 + dy / len * 10)
    }

    private func recoilTurret() {
        barrel.removeAction(forKey: "recoil")
        barrel.run(.sequence([
            .scaleY(to: 0.7, duration: 0.045),
            .scaleY(to: 1, duration: 0.09),
        ]), withKey: "recoil")
    }

    // MARK: 舰队

    /// 词长 → 基础逼近速度（pt/s）：ZType「词长即舰体」——短词小而快，
    /// 长词大而慢，反应时间大致拉平，难度差异落在词本身
    private func baseSpeed(for text: String) -> CGFloat {
        switch text.count {
        case ...4: return 30
        case 5...7: return 22
        default: return 16
        }
    }

    private func fontSize(for text: String) -> CGFloat {
        text.count > 14 ? 20 : (text.count > 8 ? 25 : 30)
    }

    /// progress → 屏幕 y：0 = 入场高度（顶部），1 = 防线（底部）。
    /// SpriteKit y 向上，progress 增大必须往下走
    private func shipY(for progress: CGFloat) -> CGFloat {
        spawnY - travel * progress
    }

    private func spawnShip(unitIndex: Int, text: String) {
        let slot = ships.count
        guard slot < laneRatios.count else { return }
        let node = SKNode()
        node.name = "ship\(unitIndex)"

        // 键帽舰体：圆角方 + 键帽首字母——「打它的首字母」的实体隐喻
        let body = SKShapeNode(rectOf: CGSize(width: 44, height: 32), cornerRadius: 9)
        body.fillColor = SKColor(red: 0.23, green: 0.27, blue: 0.45, alpha: 1)
        body.strokeColor = SKColor(red: 0.42, green: 0.48, blue: 0.70, alpha: 1)
        body.lineWidth = 2.5
        node.addChild(body)
        // 顶部减速焰（下行舰尾朝上，橙色小焰脉动）
        let flame = SKShapeNode(ellipseOf: CGSize(width: 9, height: 15))
        flame.fillColor = SKColor(red: 1, green: 0.60, blue: 0.22, alpha: 0.9)
        flame.strokeColor = .clear
        flame.position = CGPoint(x: 0, y: 22)
        flame.zPosition = -1
        body.addChild(flame)
        flame.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.45, duration: 0.16),
            .fadeAlpha(to: 0.9, duration: 0.16),
        ])))

        // 键帽首字母（ASCII 字母才展示，CJK 回退为空不挡画面）
        let keyLabel = SKLabelNode(text: "")
        keyLabel.fontName = GameArt.roundedFontName
        keyLabel.fontSize = 16
        keyLabel.fontColor = SKColor(white: 0.96, alpha: 1)
        keyLabel.verticalAlignmentMode = .center
        keyLabel.horizontalAlignmentMode = .center
        keyLabel.zPosition = 1
        body.addChild(keyLabel)
        if let first = text.first, first.isASCII, first.isLetter {
            keyLabel.text = String(first).uppercased()
        }

        // 锁定环（当前舰专属，慢旋转）
        let ring = SKShapeNode(circleOfRadius: 33)
        ring.strokeColor = SKColor(red: 1.0, green: 0.78, blue: 0.30, alpha: 0.55)
        ring.fillColor = .clear
        ring.lineWidth = 1.5
        ring.zPosition = -2
        ring.isHidden = true
        node.addChild(ring)
        ring.run(.repeatForever(.rotate(byAngle: .pi * 2, duration: 7)))

        // 词卡挂在舰体下方（卡随字加高，锚点下移留出舰底间隙）
        let (container, card, label) = GameArt.makeWordCard()
        container.position = CGPoint(x: 0, y: -50)
        container.zPosition = 1
        node.addChild(container)
        GameArt.layoutWordCard(card, label: label, unit: text, typed: 0,
                               fontSize: fontSize(for: text), height: 44, minWidth: 90)

        var ship = Ship(unitIndex: unitIndex, text: text, node: node, body: body,
                        keyLabel: keyLabel, card: card, label: label, ring: ring,
                        progress: 0, x: size.width * laneRatios[slot],
                        baseSpeed: baseSpeed(for: text))
        node.position = CGPoint(x: ship.x, y: shipY(for: ship.progress))
        node.zPosition = 5 - CGFloat(slot) * 0.5
        addChild(node)
        ships.append(ship)
        popIn(node, from: 0.4, withKey: "spawn\(unitIndex)")
    }

    /// 换词后的舰队推进：移除已爆裂的当前舰，后续舰前移补位并从引擎补充新舰。
    /// 全部状态（数组、progress）当帧落定；滑移由 update 的航道插值承担
    private func promoteFleet(typed: Int) {
        if !ships.isEmpty {
            ships[0].node.removeFromParent()
            ships.removeFirst()
        }
        guard let engine = activeEngine else { return }
        while ships.count < fleetSize {
            let nextIdx = (ships.last?.unitIndex ?? engine.unitIndex - 1) + 1
            guard nextIdx < engine.units.count else { break }
            spawnShip(unitIndex: nextIdx, text: engine.units[nextIdx])
        }
        // 槽位属性：当前舰亮锁定环与金边，后续舰降调
        for i in ships.indices {
            let isCurrent = i == 0
            ships[i].ring.isHidden = !isCurrent
            ships[i].body.strokeColor = isCurrent
                ? SKColor(red: 0.95, green: 0.62, blue: 0.25, alpha: 1)
                : SKColor(red: 0.42, green: 0.48, blue: 0.70, alpha: 1)
            ships[i].node.alpha = isCurrent ? 1 : 0.78
        }
        letterIndex.rebuild(words: ships.dropFirst().map(\.text))
        renderFleet(expected: engine.expected, typed: typed)
    }

    /// 渲染整队文字：当前舰走打字进度配色，后续舰雾灰 + 首字母热提示
    private func renderFleet(expected: Character?, typed: Int) {
        let hotSlots = letterIndex.indices(matching: expected).map { $0 + 1 }
        for i in ships.indices {
            if i == 0 {
                GameArt.layoutWordCard(ships[i].card, label: ships[i].label,
                                       unit: ships[i].text, typed: typed,
                                       fontSize: fontSize(for: ships[i].text),
                                       height: 44, minWidth: 90)
            } else {
                let hot = hotSlots.contains(i)
                let str = NSMutableAttributedString(
                    string: ships[i].text,
                    attributes: [.font: GameArt.latinFont(fontSize(for: ships[i].text) * 0.72),
                                 .foregroundColor: SKColor(white: 0.88, alpha: 0.6)])
                if hot, !ships[i].text.isEmpty {
                    str.addAttribute(.foregroundColor,
                                     value: SKColor(red: 1.0, green: 0.62, blue: 0.15, alpha: 1),
                                     range: NSRange(location: 0, length: 1))
                }
                ships[i].label.attributedText = str
            }
        }
    }

    // MARK: 弹道与演出（替身）

    private func fireBolt(big: Bool) {
        guard let ship = ships.first else { return }
        let muzzle = muzzlePoint
        let target = ship.node.position
        let dx = target.x - muzzle.x, dy = target.y - muzzle.y
        let len = max(sqrt(dx * dx + dy * dy), 1)
        let bolt = SKShapeNode(circleOfRadius: big ? 8 : 5)
        bolt.fillColor = big
            ? SKColor(red: 1, green: 0.78, blue: 0.30, alpha: 1)
            : SKColor(red: 1, green: 0.85, blue: 0.4, alpha: 1)
        bolt.strokeColor = .clear
        bolt.position = CGPoint(x: muzzle.x + dx / len * 20, y: muzzle.y + dy / len * 20)
        bolt.zPosition = 7
        addChild(bolt)
        if big {
            bolt.run(.repeatForever(.sequence([
                .scale(to: 1.25, duration: 0.08),
                .scale(to: 1, duration: 0.08),
            ])))
        }
        bolt.run(.sequence([
            .move(to: target, duration: big ? 0.10 : 0.13),
            .run { [weak self] in self?.boltFlare(at: target, big: big) },
            .removeFromParent(),
        ]))
    }

    private func boltFlare(at point: CGPoint, big: Bool) {
        burstStars(at: point, count: big ? 9 : 4, spread: big ? 32 : 14)
        guard big else { return }
        let ring = SKShapeNode(circleOfRadius: 10)
        ring.strokeColor = SKColor(red: 1, green: 0.80, blue: 0.35, alpha: 0.9)
        ring.fillColor = .clear
        ring.lineWidth = 3
        ring.position = point
        ring.zPosition = 7
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 4, duration: 0.3), .fadeAlpha(to: 0, duration: 0.3)]),
            .removeFromParent(),
        ]))
    }

    /// 舰体碎裂：碎片替身 + 星星爆点（真身由 promoteFleet 移除，替身负责余韵）
    private func shatterShip(_ ship: Ship) {
        let hitPoint = ship.node.position
        for _ in 0..<6 {
            let chip = SKShapeNode(rectOf: CGSize(width: CGFloat.random(in: 5...10),
                                                  height: CGFloat.random(in: 4...8)), cornerRadius: 2)
            chip.fillColor = SKColor(red: 0.30, green: 0.35, blue: 0.55, alpha: 1)
            chip.strokeColor = .clear
            chip.position = hitPoint
            chip.zPosition = 4
            addChild(chip)
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let dest = CGPoint(x: hitPoint.x + cos(angle) * 64,
                               y: hitPoint.y + sin(angle) * 64)
            chip.run(.sequence([
                .group([.move(to: dest, duration: 0.38), .rotate(byAngle: 2.2, duration: 0.38),
                        .fadeAlpha(to: 0, duration: 0.38)]),
                .removeFromParent(),
            ]))
        }
        burstStars(at: hitPoint, count: 12, spread: 42)
    }

    /// 防线受击涟漪：触点处光环放大淡出
    private func lineRipple(at point: CGPoint) {
        let ring = SKShapeNode(circleOfRadius: 16)
        ring.strokeColor = lineColor.withAlphaComponent(0.9)
        ring.fillColor = SKColor(red: 1, green: 0.80, blue: 0.35, alpha: 0.12)
        ring.lineWidth = 3
        ring.position = point
        ring.zPosition = 3
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 3.2, duration: 0.32), .fadeAlpha(to: 0, duration: 0.32)]),
            .removeFromParent(),
        ]))
    }

    /// 星尘冲击（EMP 的无失败翻译）：金环自防线扩散，把全部后续舰推回远处。
    /// 只动 progress（状态），扩散环是替身
    private func stardustShockwave() {
        let center = CGPoint(x: size.width / 2, y: lineY)
        let ring = SKShapeNode(circleOfRadius: 24)
        ring.strokeColor = SKColor(red: 1.0, green: 0.82, blue: 0.35, alpha: 0.95)
        ring.fillColor = SKColor(red: 1.0, green: 0.85, blue: 0.45, alpha: 0.10)
        ring.lineWidth = 5
        ring.position = center
        ring.zPosition = 8
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 9, duration: 0.5), .fadeAlpha(to: 0, duration: 0.5)]),
            .removeFromParent(),
        ]))
        for i in 1..<ships.count {
            ships[i].progress *= 0.35
        }
        SoundEngine.shared.play(.shieldImpact)
        screenShake(intensity: 6)
        flash(SKColor(red: 1.0, green: 0.85, blue: 0.45, alpha: 1), peak: 0.10, duration: 0.28)
        rewardText("星尘冲击！全队击退",
                   at: CGPoint(x: center.x, y: center.y + 64),
                   color: SKColor(red: 0.75, green: 0.55, blue: 0.98, alpha: 1),
                   fontSize: 20)
        burstStars(at: center, count: 12, spread: 60)
    }

    // MARK: 护盾

    /// 防线配色随护盾状态刷新（金=有盾，红=力场告急）
    private func refreshLineColor() {
        (childNode(withName: "shieldLine") as? SKShapeNode)?.fillColor = lineColor
        for name in ["pylonL", "pylonR"] {
            (childNode(withName: name) as? SKShapeNode)?.strokeColor = lineColor
        }
    }

    /// 触线：扣 1 格护盾 + 舰被撞回半程。护盾耗尽不判负——力场把舰拦停在
    /// 线上（update 冻结推进），完成单词回充；恐惧感全在演出层
    private func handleLineImpact() {
        guard shields > 0, let ship = ships.first else { return }
        let hitPoint = CGPoint(x: ship.x, y: shipY(for: 1))
        ships[0].progress = 0.55
        shields = max(shields - 1, 0)
        shieldLabel.text = "护盾 \(shields)"
        refreshLineColor()
        squashPulse(childNode(withName: "shieldPillNode") ?? SKNode(), amount: 0.2, withKey: "shieldPulse")
        SoundEngine.shared.play(.shieldImpact)
        lineRipple(at: hitPoint)
        burstStars(at: hitPoint, count: 10, spread: 34,
                   colors: [SKColor(red: 1, green: 0.82, blue: 0.30, alpha: 1),
                            SKColor(red: 1, green: 0.60, blue: 0.25, alpha: 1)])
        screenShake(intensity: 4)
        flash(SKColor(red: 0.95, green: 0.35, blue: 0.30, alpha: 1), peak: 0.08, duration: 0.22)
        if shields == 0 {
            rewardText("护盾耗尽！防线力场拦住了它",
                       at: CGPoint(x: size.width / 2, y: lineY + 92),
                       color: SKColor(red: 0.92, green: 0.42, blue: 0.30, alpha: 1),
                       fontSize: 18)
        }
    }

    // MARK: 表现钩子

    override func resetGame() {
        defending = true
        shields = maxShields
        kills = 0
        completedInWave = 0
        recentKeys = []
        lastFrameTime = 0
        ships.forEach { $0.node.removeFromParent() }
        ships.removeAll()
        letterIndex = FirstLetterIndex()
        shieldLabel.text = "护盾 \(shields)"
        refreshLineColor()
        aimTurret()
        showHint()
    }

    /// 封面姿势：三舰压境——当前舰放大 + 锁定环 + 金边压到半程，炮管瞄准；
    /// 护盾胶囊让位（GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        childNode(withName: "shieldPillNode")?.isHidden = true
        childNode(withName: "shieldTextNode")?.isHidden = true
        spawnShip(unitIndex: 0, text: "warp")
        spawnShip(unitIndex: 1, text: "moon")
        spawnShip(unitIndex: 2, text: "mars")
        let progress: [CGFloat] = [0.5, 0.15, 0.28]
        for i in ships.indices {
            let isCurrent = i == 0
            ships[i].progress = progress[i]
            ships[i].node.position = CGPoint(x: ships[i].x, y: shipY(for: progress[i]))
            if isCurrent { ships[i].node.setScale(1.18) }
            ships[i].ring.isHidden = !isCurrent
            ships[i].body.strokeColor = isCurrent
                ? SKColor(red: 0.95, green: 0.62, blue: 0.25, alpha: 1)
                : SKColor(red: 0.42, green: 0.48, blue: 0.70, alpha: 1)
            ships[i].node.alpha = isCurrent ? 1 : 0.78
        }
        aimTurret()
        guard let first = ships.first else { return }
        GameArt.layoutWordCard(first.card, label: first.label,
                               unit: first.text, typed: 2,
                               fontSize: fontSize(for: first.text),
                               height: 44, minWidth: 90)
        for ship in ships.dropFirst() {
            ship.label.attributedText = NSMutableAttributedString(
                string: ship.text,
                attributes: [.font: GameArt.latinFont(fontSize(for: ship.text) * 0.72),
                             .foregroundColor: SKColor(white: 0.88, alpha: 0.6)])
        }
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 波次开场横幅：第 2 波起每次整波推进后提示增援
            if let engine = activeEngine,
               engine.unitIndex > 0, engine.unitIndex % waveLength == 0 {
                rewardText("第 \(currentWave) 波 增援来袭！",
                           at: CGPoint(x: size.width / 2, y: size.height * 0.5),
                           color: SKColor(red: 0.62, green: 0.66, blue: 0.98, alpha: 1),
                           fontSize: 22)
            }
            promoteFleet(typed: typed)
        } else if !ships.isEmpty {
            renderFleet(expected: activeEngine?.expected, typed: typed)
        }
        aimTurret()
    }

    override func onCorrect() {
        guard !ships.isEmpty else { return }
        noteKey(true)
        // 打对：小击退（ZType 的命中顶推感）
        ships[0].progress = max(ships[0].progress - 0.03, 0)
        squashPulse(ships[0].body, amount: 0.12, withKey: "shipPulse")
        SoundEngine.shared.play(.laserShot)
        fireBolt(big: false)
        recoilTurret()
        comboShout(streak: streak, at: ships[0].node.position)
    }

    override func onWrong() {
        guard !ships.isEmpty else { return }
        noteKey(false)
        // 打错：当前舰猛冲一格（不重置单词进度——ZType 低惩罚错误模型）。
        // 摇晃打在 body 上：node 的 position 每帧由状态推导，动作会被冲掉
        ships[0].progress = min(ships[0].progress + 0.07, 1)
        shakeNode(ships[0].body, amplitude: 7)
        if ships[0].progress >= 1, shields > 0 {
            handleLineImpact()
        }
        aimTurret()
    }

    override func onUnitCompleted() {
        guard !ships.isEmpty else { return }
        let ship = ships[0]
        kills += 1
        completedInWave += 1

        let shieldsBefore = shields
        // 星尘冲击：护盾承压（≤2）时完成单词 → 救援性全队击退（EMP 的无失败翻译）
        if shieldsBefore <= 2, ships.count > 1 {
            stardustShockwave()
        }
        // 完成单词回充护盾（ZType 没有的资源循环：压力越大，完词奖励越有感）
        if shields < maxShields {
            shields += 1
            shieldLabel.text = "护盾 \(shields)"
            refreshLineColor()
            if shieldsBefore == 0 {
                rewardText("护盾回充 +1",
                           at: CGPoint(x: ship.node.position.x, y: ship.node.position.y + 84),
                           color: SKColor(red: 0.45, green: 0.85, blue: 0.55, alpha: 1),
                           fontSize: 18)
            }
        }

        // 击落演出：远处击碎补一发大拦截弹（「防线主动拦下来」的因果）+ 碎裂替身
        let farKill = ship.progress <= holdProgress
        fireBolt(big: farKill)
        recoilTurret()
        shatterShip(ship)
        screenShake(intensity: 3)

        // 波清：整波 4 词完成且还有后续 → 防线告捷 + 表现分
        if completedInWave >= waveLength,
           let engine = activeEngine, engine.unitIndex < engine.units.count {
            completedInWave = 0
            scoreBonus(40)
            rewardText("第 \(max(currentWave - 1, 1)) 波 防线告捷！+40",
                       at: CGPoint(x: size.width / 2, y: shipY(for: 0.5)),
                       color: SKColor(red: 1.0, green: 0.72, blue: 0.20, alpha: 1),
                       fontSize: 24)
            burstStars(at: CGPoint(x: size.width / 2, y: shipY(for: 0.5)), count: 12, spread: 56)
            SoundEngine.shared.play(.lapComplete)
        }
        hideHint()
    }

    override func onSessionCompleted() {
        defending = false
        // 场上残余舰体淡出，把舞台让给通关庆祝
        for ship in ships {
            ship.node.run(.sequence([
                .fadeAlpha(to: 0, duration: 0.4),
                .removeFromParent(),
            ]))
        }
    }

    /// 词完成得分飘字从刚碎裂的舰体位置起飞（此刻真身尚未被 promoteFleet 移除）
    override var wordScoreAnchor: CGPoint {
        ships.first?.node.position ?? CGPoint(x: size.width / 2, y: size.height * 0.55)
    }

    /// 结算层徽标：击落数随场景一起消失太可惜——这是星舰局的招牌成绩
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "bolt.fill", text: "击落 \(kills) 艘敌舰")
    }

    override func celebrationText() -> String { "🛡️ 防线守住了！" }

    // MARK: 玩法提示

    /// 首词规则提示：一行字讲清核心循环，打完第一个词即退场
    private func showHint() {
        childNode(withName: "howHint")?.removeFromParent()
        let hint = SKLabelNode(text: "敌舰带着词飞过来了！打对就击落，打错它就冲！")
        hint.fontName = "HiraginoSans-W6"
        hint.fontSize = 14
        hint.fontColor = SKColor(white: 1, alpha: 0.6)
        hint.position = CGPoint(x: size.width / 2, y: 16)
        hint.zPosition = 5
        hint.name = "howHint"
        hint.alpha = 0
        addChild(hint)
        hint.run(.fadeAlpha(to: 1, duration: 0.4))
    }

    private func hideHint() {
        guard let hint = childNode(withName: "howHint") else { return }
        hint.removeAllActions()
        hint.run(.sequence([.fadeAlpha(to: 0, duration: 0.35), .removeFromParent()]))
    }

    // MARK: 推进循环

    /// 每帧：航道滑移插值 + 舰体按 progress 下压。状态（progress）只在这里与
    /// 事件帧里改写；节点位置是纯推导，任何一帧都从状态重建
    override func update(_ currentTime: TimeInterval) {
        super.update(currentTime)
        guard defending, !finished, !ships.isEmpty else {
            lastFrameTime = currentTime
            return
        }
        if lastFrameTime == 0 {
            lastFrameTime = currentTime
            return
        }
        let dt = CGFloat(min(currentTime - lastFrameTime, 1.0 / 30.0))
        lastFrameTime = currentTime

        let eff = waveFactor * ddaFactor
        for i in ships.indices {
            let targetX = size.width * laneRatios[i]
            ships[i].x += (targetX - ships[i].x) * min(dt * 6, 1)
            if i == 0 {
                // 当前舰全速逼近；护盾耗尽且已触线 → 力场拦停（悬停在 1 不再推进）
                if ships[0].progress < 1 {
                    let speed = ships[0].baseSpeed * eff
                    ships[0].progress = min(ships[0].progress + speed * dt / travel, 1)
                }
                ships[0].node.position = CGPoint(x: ships[0].x, y: shipY(for: ships[0].progress))
            } else {
                // 后续舰慢速漂到等待线悬停（不许抢跑触线）
                if ships[i].progress < holdProgress {
                    ships[i].progress = min(ships[i].progress + 7 * dt / travel, holdProgress)
                }
                ships[i].node.position = CGPoint(x: ships[i].x, y: shipY(for: ships[i].progress))
            }
        }
        // 触线判定：状态到达即处理（推进逼近与打错冲锋共用同一入口）
        if let current = ships.first, current.progress >= 1, shields > 0 {
            handleLineImpact()
        }
        aimTurret()
    }
}
