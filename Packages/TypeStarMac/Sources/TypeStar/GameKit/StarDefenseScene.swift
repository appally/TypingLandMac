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
/// 子节点（art）上，不能打 node——node 的 position 每帧都被状态重建。
///
/// 视觉语言（贴纸绘本风统一口径）：敌舰 = 键帽座舱 + 飞碟舰体 + 双层尾焰，
/// 防线 = 力场墙 + 能量流光 + 烽火塔（护盾耗尽全线转红呼吸），炮台 = 圆顶
/// 炮塔绕轴瞄准 + 枪口闪光；当前舰金边 + 四角锁定括弧，后续舰降调 + 首字母
/// 热提示；危险预告光随当前舰压近在触点升温。
final class StarDefenseScene: TypingGameScene {

    // MARK: 调色板（深空夜航：舰体长春花蓝、防线暖金、告警绯红）

    private static let goldLine = SKColor(red: 1.0, green: 0.79, blue: 0.30, alpha: 1)
    private static let goldDeep = SKColor(red: 0.62, green: 0.44, blue: 0.12, alpha: 1)
    private static let dangerRed = SKColor(red: 1.0, green: 0.36, blue: 0.28, alpha: 1)
    private static let hullFill = SKColor(red: 0.33, green: 0.37, blue: 0.57, alpha: 1)
    private static let hullEdge = SKColor(red: 0.13, green: 0.15, blue: 0.28, alpha: 1)
    private static let canopyFill = SKColor(red: 0.19, green: 0.22, blue: 0.38, alpha: 1)
    private static let slateEdge = SKColor(red: 0.36, green: 0.41, blue: 0.58, alpha: 1)
    private static let windowGlow = SKColor(red: 0.65, green: 0.89, blue: 1.0, alpha: 1)
    private static let flameOuter = SKColor(red: 1.0, green: 0.54, blue: 0.16, alpha: 0.92)
    private static let flameInner = SKColor(red: 1.0, green: 0.84, blue: 0.37, alpha: 0.95)
    private static let plasmaCore = SKColor(red: 1.0, green: 0.91, blue: 0.66, alpha: 1)
    private static let cardCoolEdge = SKColor(red: 0.76, green: 0.80, blue: 0.87, alpha: 1)

    // MARK: 布局几何

    /// 防线高度（炮台基座、舰体触线的同一水平基准）
    private var lineY: CGFloat { 64 }
    /// 入场高度（顶部 HUD 胶囊之下；舰体尾焰尖不进 HUD 行）
    private var spawnY: CGFloat { size.height - 98 }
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
        /// 舰体美术容器：摇晃/挤压脉冲打这里（node 的 position 每帧由状态重建）
        let art: SKNode
        let hull: SKShapeNode
        let canopy: SKShapeNode
        let keyLabel: SKLabelNode
        let brackets: SKNode
        let halo: SKSpriteNode
        let card: SKShapeNode
        let label: SKLabelNode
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

    private var shieldPill = SKShapeNode()
    private var shieldPips: [SKShapeNode] = []
    private var turret = SKNode()
    private var barrelPivot = SKNode()
    private var barrel = SKShapeNode()
    /// 当前舰触线预告光：progress 越接近 1，防线上的光斑越亮（危险预告）
    private var threatGlow = SKSpriteNode()
    /// 规则提示是否还在屏上（首舰过半程时软退场，给触线词卡让位）
    private var hintVisible = false

    /// 护盾耗尽 = 力场告急：全线转红 + 呼吸脉冲
    private var dangerActive: Bool { shields == 0 }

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
        GameArt.starField(in: size, count: 42, parent: self, seed: 33, sparkles: 6)
        buildScenery()
        buildTurret()
        configureScoreboard(kind: .starDefense)
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    /// 水彩氛围底图（GameBackdrop，zPosition -19 垫底）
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
        childNode(withName: "howHint")?.position = CGPoint(x: size.width / 2, y: 15)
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
        GameArt.starField(in: size, count: 42, parent: self, seed: 33, sparkles: 6)
    }

    // MARK: 场景搭建

    private func buildScenery() {
        // 深空薄雾：两团径向辉光星云（软光斑，比平涂椭圆有纵深，纯装饰）
        let nebulaA = GameArt.glowSprite(diameter: 430,
                                         color: SKColor(red: 0.44, green: 0.38, blue: 0.88, alpha: 1))
        nebulaA.alpha = 0.13
        nebulaA.name = "nebulaA"
        nebulaA.zPosition = -9
        addChild(nebulaA)
        let nebulaB = GameArt.glowSprite(diameter: 360,
                                         color: SKColor(red: 0.28, green: 0.52, blue: 0.90, alpha: 1))
        nebulaB.alpha = 0.10
        nebulaB.name = "nebulaB"
        nebulaB.zPosition = -9
        addChild(nebulaB)

        // 远景行星：环带土星贴纸（纯装饰的构图锚点，右上角留白不再空）
        let planet = buildPlanet()
        planet.name = "planet"
        planet.zPosition = -8
        addChild(planet)

        // 防线四件套：力场墙（贴线往上化开的体积光）+ 辉光层 + 能量芯线 +
        // 两端烽火塔。护盾耗尽时全线转红并呼吸示警
        let glow = SKShapeNode(rectOf: CGSize(width: 10, height: 14), cornerRadius: 7)
        glow.fillColor = Self.goldLine.withAlphaComponent(0.20)
        glow.strokeColor = .clear
        glow.name = "lineGlow"
        glow.zPosition = -1
        addChild(glow)
        let line = SKShapeNode(rectOf: CGSize(width: 10, height: 5), cornerRadius: 2.5)
        line.fillColor = Self.goldLine
        line.strokeColor = .clear
        line.name = "shieldLine"
        line.zPosition = 0
        addChild(line)
        for name in ["pylonL", "pylonR"] {
            let tower = SKShapeNode(rectOf: CGSize(width: 12, height: 30), cornerRadius: 5)
            tower.fillColor = SKColor(red: 0.11, green: 0.13, blue: 0.25, alpha: 1)
            tower.strokeColor = Self.goldLine
            tower.lineWidth = 2.5
            tower.name = name
            tower.zPosition = 1
            addChild(tower)
            let beacon = SKShapeNode(circleOfRadius: 3.2)
            beacon.fillColor = Self.goldLine
            beacon.strokeColor = .clear
            beacon.name = name == "pylonL" ? "beaconL" : "beaconR"
            beacon.zPosition = 1.1
            addChild(beacon)
        }
        rebuildForceWall()
        buildDashFlow()

        // 危险预告光：当前舰压近防线时在触点下方亮起的金色光斑
        threatGlow = GameArt.glowSprite(diameter: 120, color: Self.goldLine)
        threatGlow.alpha = 0
        threatGlow.name = "threatGlow"
        threatGlow.zPosition = 0.4
        addChild(threatGlow)

        // 护盾是机制资源（孩子要盯着的数字）：深色底胶囊 + 五格点条，
        // 掉盾/回盾看格子增减，不用读数
        shieldPill = SKShapeNode(rectOf: CGSize(width: 138, height: 24), cornerRadius: 12)
        shieldPill.fillColor = SKColor(red: 0.08, green: 0.10, blue: 0.20, alpha: 0.92)
        shieldPill.strokeColor = SKColor(red: 0.29, green: 0.34, blue: 0.50, alpha: 1)
        shieldPill.lineWidth = 1.5
        shieldPill.zPosition = 21
        shieldPill.name = "shieldPillNode"
        let shieldTitle = SKLabelNode(text: "护盾")
        shieldTitle.fontName = GameArt.cjkRoundedFontName
        shieldTitle.fontSize = 11
        shieldTitle.fontColor = SKColor(red: 0.58, green: 0.65, blue: 0.81, alpha: 1)
        shieldTitle.verticalAlignmentMode = .center
        shieldTitle.horizontalAlignmentMode = .center
        shieldTitle.position = CGPoint(x: -46, y: 0)
        shieldTitle.zPosition = 1
        shieldTitle.name = "shieldTextNode"
        shieldPill.addChild(shieldTitle)
        for i in 0..<maxShields {
            let pip = SKShapeNode(rectOf: CGSize(width: 12, height: 12), cornerRadius: 4)
            pip.fillColor = Self.goldLine
            pip.strokeColor = Self.goldDeep
            pip.lineWidth = 1
            pip.position = CGPoint(x: -20 + CGFloat(i) * 17, y: 0)
            pip.name = "shieldPip\(i)"
            shieldPill.addChild(pip)
            shieldPips.append(pip)
        }
        addChild(shieldPill)

        layoutScenery()
    }

    /// 远景行星：环带土星贴纸（后环 + 球体 + 气态条纹 + 前环弧）
    private func buildPlanet() -> SKNode {
        let planet = SKNode()
        planet.zRotation = -0.32
        planet.alpha = 0.85
        let ringColor = SKColor(red: 0.79, green: 0.73, blue: 0.95, alpha: 0.8)
        let ringBack = SKShapeNode(ellipseOf: CGSize(width: 48, height: 14))
        ringBack.strokeColor = ringColor
        ringBack.fillColor = .clear
        ringBack.lineWidth = 3
        planet.addChild(ringBack)
        let body = SKShapeNode(circleOfRadius: 14.5)
        body.fillColor = SKColor(red: 0.54, green: 0.46, blue: 0.85, alpha: 1)
        body.strokeColor = SKColor(red: 0.33, green: 0.27, blue: 0.62, alpha: 1)
        body.lineWidth = 2
        planet.addChild(body)
        let band = SKShapeNode(ellipseOf: CGSize(width: 21, height: 6))
        band.fillColor = SKColor(red: 0.42, green: 0.35, blue: 0.75, alpha: 0.75)
        band.strokeColor = .clear
        band.position = CGPoint(x: 0, y: -4)
        planet.addChild(band)
        // 前环弧：一条向下鼓的弧线盖在球体前面，环才有「绕一圈」的立体感
        let arc = CGMutablePath()
        arc.move(to: CGPoint(x: -23.5, y: 0))
        arc.addQuadCurve(to: CGPoint(x: 23.5, y: 0), control: CGPoint(x: 0, y: -9.5))
        let front = SKShapeNode(path: arc)
        front.strokeColor = ringColor
        front.fillColor = .clear
        front.lineWidth = 3
        front.lineCap = .round
        planet.addChild(front)
        return planet
    }

    /// 防线与装饰随尺寸重铺（SKShapeNode 的 path 定宽，只挪 position 不够）
    private func layoutScenery() {
        let lineW = max(size.width - 140, 200)
        if let line = childNode(withName: "shieldLine") as? SKShapeNode {
            line.path = CGPath(roundedRect: CGRect(x: -lineW / 2, y: -2.5, width: lineW, height: 5),
                               cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
            line.position = CGPoint(x: size.width / 2, y: lineY)
        }
        if let glow = childNode(withName: "lineGlow") as? SKShapeNode {
            glow.path = CGPath(roundedRect: CGRect(x: -lineW / 2, y: -7, width: lineW, height: 14),
                               cornerWidth: 7, cornerHeight: 7, transform: nil)
            glow.position = CGPoint(x: size.width / 2, y: lineY)
        }
        let endX = lineW / 2
        childNode(withName: "pylonL")?.position = CGPoint(x: size.width / 2 - endX, y: lineY + 2)
        childNode(withName: "pylonR")?.position = CGPoint(x: size.width / 2 + endX, y: lineY + 2)
        childNode(withName: "beaconL")?.position = CGPoint(x: size.width / 2 - endX, y: lineY + 21)
        childNode(withName: "beaconR")?.position = CGPoint(x: size.width / 2 + endX, y: lineY + 21)
        childNode(withName: "nebulaA")?.position = CGPoint(x: size.width * 0.24, y: size.height * 0.68)
        childNode(withName: "nebulaB")?.position = CGPoint(x: size.width * 0.82, y: size.height * 0.30)
        childNode(withName: "planet")?.position = CGPoint(x: size.width - 62, y: size.height - 54)
        childNode(withName: "shieldPillNode")?.position = CGPoint(x: 82, y: size.height - 32)
        rebuildForceWall()
        buildDashFlow()
        // 烽火塔信标错拍闪烁（布局钩子幂等：重铺时重新起拍）
        for (name, delay) in [("beaconL", 0.0), ("beaconR", 0.65)] {
            guard let beacon = childNode(withName: name) else { continue }
            beacon.removeAction(forKey: "blink")
            beacon.run(.sequence([
                .wait(forDuration: delay),
                .repeatForever(.sequence([
                    .fadeAlpha(to: 0.25, duration: 0.65),
                    .fadeAlpha(to: 1, duration: 0.65),
                ])),
            ]), withKey: "blink")
        }
    }

    /// 力场墙：贴着防线往上化开的同色雾（体积感的来源），告急时换红并加深
    private func rebuildForceWall() {
        childNode(withName: "forceWall")?.removeFromParent()
        let lineW = max(size.width - 140, 200)
        let color = dangerActive ? Self.dangerRed : Self.goldLine
        let wall = GameArt.fadeWallSprite(width: lineW - 6, height: 68, color: color,
                                          topAlpha: 0, bottomAlpha: dangerActive ? 0.26 : 0.19)
        wall.name = "forceWall"
        wall.zPosition = -0.5
        wall.alpha = 0.6
        wall.position = CGPoint(x: size.width / 2, y: lineY + 31)
        addChild(wall)
    }

    /// 能量流光：三段亮斑沿防线循环巡航（防线是「活的能量场」不是滑杆）
    private func buildDashFlow() {
        childNode(withName: "dashFlow")?.removeFromParent()
        let lineW = max(size.width - 140, 200)
        let startX = size.width / 2 - lineW / 2 - 10
        let container = SKNode()
        container.name = "dashFlow"
        for k in 0..<3 {
            let dash = SKShapeNode(rectOf: CGSize(width: 20, height: 4), cornerRadius: 2)
            dash.fillColor = Self.plasmaCore
            dash.strokeColor = .clear
            dash.alpha = 0
            dash.position = CGPoint(x: startX, y: lineY)
            dash.zPosition = 0.6
            container.addChild(dash)
            let cruise = SKAction.sequence([
                .fadeAlpha(to: 0.85, duration: 0.2),
                .group([
                    .moveBy(x: lineW + 24, y: 0, duration: 2.6),
                    .sequence([.wait(forDuration: 2.15), .fadeAlpha(to: 0, duration: 0.45)]),
                ]),
                .run { [weak dash] in dash?.position.x = startX },
            ])
            cruise.timingMode = .linear
            dash.run(.sequence([.wait(forDuration: Double(k) * 0.87), .repeatForever(cruise)]))
        }
        addChild(container)
    }

    // MARK: 炮塔

    private func buildTurret() {
        turret.name = "turret"
        // 基座：宽圆角座 + 双铆钉
        let base = SKShapeNode(rectOf: CGSize(width: 54, height: 13), cornerRadius: 6)
        base.fillColor = SKColor(red: 0.14, green: 0.16, blue: 0.29, alpha: 1)
        base.strokeColor = Self.slateEdge
        base.lineWidth = 2
        base.position = CGPoint(x: 0, y: -17)
        turret.addChild(base)
        for dx in [-19.0, 19.0] {
            let rivet = SKShapeNode(circleOfRadius: 1.8)
            rivet.fillColor = SKColor(red: 0.56, green: 0.63, blue: 0.78, alpha: 0.9)
            rivet.strokeColor = .clear
            rivet.position = CGPoint(x: dx, y: -17)
            turret.addChild(rivet)
        }
        // 圆顶炮塔：金顶 + 高光点
        let dome = SKShapeNode(circleOfRadius: 12)
        dome.fillColor = SKColor(red: 0.94, green: 0.69, blue: 0.24, alpha: 1)
        dome.strokeColor = Self.goldDeep
        dome.lineWidth = 2
        dome.position = CGPoint(x: 0, y: -2)
        turret.addChild(dome)
        let domeGlint = SKShapeNode(circleOfRadius: 3)
        domeGlint.fillColor = SKColor(white: 1, alpha: 0.55)
        domeGlint.strokeColor = .clear
        domeGlint.position = CGPoint(x: -4, y: 2)
        turret.addChild(domeGlint)
        // 炮管绕圆心转轴瞄准（旧版直接平移炮管节点，看起来「断臂」）
        barrelPivot.position = CGPoint(x: 0, y: -2)
        let collar = SKShapeNode(rectOf: CGSize(width: 14, height: 9), cornerRadius: 4)
        collar.fillColor = SKColor(red: 0.48, green: 0.34, blue: 0.08, alpha: 1)
        collar.strokeColor = .clear
        collar.position = CGPoint(x: 0, y: 4)
        barrelPivot.addChild(collar)
        barrel = SKShapeNode(rectOf: CGSize(width: 9, height: 26), cornerRadius: 4.5)
        barrel.fillColor = SKColor(red: 0.78, green: 0.57, blue: 0.14, alpha: 1)
        barrel.strokeColor = SKColor(red: 0.48, green: 0.34, blue: 0.08, alpha: 1)
        barrel.lineWidth = 2
        barrel.position = CGPoint(x: 0, y: 11)
        barrelPivot.addChild(barrel)
        let muzzleBand = SKShapeNode(rectOf: CGSize(width: 11, height: 5), cornerRadius: 2.5)
        muzzleBand.fillColor = SKColor(red: 1.0, green: 0.88, blue: 0.54, alpha: 1)
        muzzleBand.strokeColor = .clear
        muzzleBand.position = CGPoint(x: 0, y: 23)
        barrelPivot.addChild(muzzleBand)
        let charge = GameArt.glowSprite(diameter: 22, color: Self.plasmaCore)
        charge.alpha = 0.3
        charge.position = CGPoint(x: 0, y: 22)
        charge.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.14, duration: 0.9),
            .fadeAlpha(to: 0.38, duration: 0.9),
        ])))
        barrelPivot.addChild(charge)
        barrelPivot.zPosition = 2
        turret.addChild(barrelPivot)
        turret.zPosition = 2   // 低于舰体（5/4.5/4）：舰从炮塔前掠过，炮塔不压字
        addChild(turret)
        layoutTurret()
    }

    private func layoutTurret() {
        turret.position = CGPoint(x: size.width / 2, y: lineY - 12)
    }

    /// 炮口（炮管顶端，随转轴旋转推导）
    private var muzzlePoint: CGPoint {
        let ang = barrelPivot.zRotation
        return CGPoint(x: turret.position.x - sin(ang) * 25,
                       y: turret.position.y - 2 + cos(ang) * 25)
    }

    /// 炮管指向当前舰（读状态推导的位置，不追替身动画的中间帧）；带一点
    /// 追踪权重让瞄准有「转过去」的机械感。舰永远在炮口上方，角度无绕圈
    private func aimTurret() {
        guard let ship = ships.first else {
            barrelPivot.zRotation *= 0.8
            return
        }
        let dx = ship.node.position.x - muzzlePoint.x
        let dy = ship.node.position.y - muzzlePoint.y
        let target = atan2(dy, dx) - .pi / 2
        barrelPivot.zRotation += (target - barrelPivot.zRotation) * 0.3
    }

    private func recoilTurret() {
        barrel.removeAction(forKey: "recoil")
        barrel.run(.sequence([
            .scaleY(to: 0.68, duration: 0.045),
            .scaleY(to: 1, duration: 0.09),
        ]), withKey: "recoil")
    }

    /// 枪口闪光：发射瞬间的短促光斑（比弹丸早一帧出现，弹药感）
    private func muzzleFlash() {
        let flashNode = GameArt.glowSprite(diameter: 30, color: Self.plasmaCore)
        flashNode.alpha = 0.9
        flashNode.position = muzzlePoint
        flashNode.zPosition = 7
        addChild(flashNode)
        flashNode.run(.sequence([
            .group([.scale(to: 1.5, duration: 0.14), .fadeAlpha(to: 0, duration: 0.14)]),
            .removeFromParent(),
        ]))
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
        let art = SKNode()
        node.addChild(art)

        // 舰底柔光晕：把舰从深色底图里「托」出来
        let halo = GameArt.glowSprite(diameter: 110,
                                      color: SKColor(red: 0.48, green: 0.44, blue: 0.88, alpha: 1))
        halo.alpha = 0.15
        halo.position = CGPoint(x: 0, y: 4)
        halo.zPosition = -3
        art.addChild(halo)

        // 四角锁定括弧（当前舰专属，慢旋转 + 呼吸）。压在舰体之上、
        // 只占四角不占字面——「取景框」式的目标感
        let brackets = SKNode()
        let bracketPath = CGMutablePath()
        for (sx, sy) in [(1.0, 1.0), (1.0, -1.0), (-1.0, 1.0), (-1.0, -1.0)] {
            let cx = CGFloat(sx) * 31, cy = CGFloat(sy) * 24
            bracketPath.move(to: CGPoint(x: cx - CGFloat(sx) * 11, y: cy))
            bracketPath.addLine(to: CGPoint(x: cx, y: cy))
            bracketPath.addLine(to: CGPoint(x: cx, y: cy - CGFloat(sy) * 9))
        }
        let bracketShape = SKShapeNode(path: bracketPath)
        bracketShape.strokeColor = Self.goldLine
        bracketShape.fillColor = .clear
        bracketShape.lineWidth = 2.5
        bracketShape.lineCap = .round
        brackets.addChild(bracketShape)
        brackets.zPosition = 3.5
        brackets.isHidden = true
        brackets.run(.repeatForever(.rotate(byAngle: .pi * 2, duration: 9)))
        brackets.run(.repeatForever(.sequence([
            .scale(to: 1.05, duration: 0.8),
            .scale(to: 0.97, duration: 0.8),
        ])))
        art.addChild(brackets)

        // 双层减速焰（下行舰尾朝上）：外橙内金的跳动火舌
        let flameGroup = SKNode()
        flameGroup.position = CGPoint(x: 0, y: 45)
        flameGroup.zPosition = -1
        let flameOut = SKShapeNode(ellipseOf: CGSize(width: 11, height: 17))
        flameOut.fillColor = Self.flameOuter
        flameOut.strokeColor = .clear
        flameGroup.addChild(flameOut)
        let flameIn = SKShapeNode(ellipseOf: CGSize(width: 5, height: 9))
        flameIn.fillColor = Self.flameInner
        flameIn.strokeColor = .clear
        flameIn.position = CGPoint(x: 0, y: -2)
        flameGroup.addChild(flameIn)
        flameGroup.run(.repeatForever(.sequence([
            .scaleY(to: 1.22, duration: 0.13),
            .scaleY(to: 0.92, duration: 0.13),
        ])))
        art.addChild(flameGroup)

        // 键帽座舱：圆角帽 + 首字母——「打它的首字母」的实体隐喻
        let canopy = SKShapeNode(rectOf: CGSize(width: 30, height: 26), cornerRadius: 8)
        canopy.fillColor = Self.canopyFill
        canopy.strokeColor = Self.slateEdge
        canopy.lineWidth = 2.5
        canopy.position = CGPoint(x: 0, y: 27)
        canopy.zPosition = 1
        art.addChild(canopy)
        let keyLabel = SKLabelNode(text: "")
        keyLabel.fontName = GameArt.roundedFontName
        keyLabel.fontSize = 15
        keyLabel.fontColor = SKColor(white: 0.96, alpha: 1)
        keyLabel.verticalAlignmentMode = .center
        keyLabel.horizontalAlignmentMode = .center
        keyLabel.position = CGPoint(x: 0, y: 27)
        keyLabel.zPosition = 2
        art.addChild(keyLabel)
        if let first = text.first, first.isASCII, first.isLetter {
            keyLabel.text = String(first).uppercased()
        }

        // 飞碟舰体：主椭圆 + 顶部高光 + 三点舷窗
        let hull = SKShapeNode(ellipseOf: CGSize(width: 58, height: 16))
        hull.fillColor = Self.hullFill
        hull.strokeColor = Self.hullEdge
        hull.lineWidth = 2.5
        hull.position = CGPoint(x: 0, y: 6)
        hull.zPosition = 2
        art.addChild(hull)
        let hullGlint = SKShapeNode(ellipseOf: CGSize(width: 40, height: 5))
        hullGlint.fillColor = SKColor(white: 1, alpha: 0.32)
        hullGlint.strokeColor = .clear
        hullGlint.position = CGPoint(x: -3, y: 11)
        hullGlint.zPosition = 2.4
        art.addChild(hullGlint)
        for dx in [-14.0, 0.0, 14.0] {
            let window = SKShapeNode(circleOfRadius: 2.3)
            window.fillColor = Self.windowGlow
            window.strokeColor = .clear
            window.alpha = 0.95
            window.position = CGPoint(x: dx, y: 5)
            window.zPosition = 2.5
            art.addChild(window)
        }

        // 词卡挂在舰体下方（卡随字加高，锚点下移留出舰底间隙）
        let (container, card, label) = GameArt.makeWordCard()
        container.position = CGPoint(x: 0, y: -32)
        container.zPosition = 1
        art.addChild(container)
        GameArt.layoutWordCard(card, label: label, unit: text, typed: 0,
                               fontSize: fontSize(for: text), height: 36, minWidth: 76)

        let ship = Ship(unitIndex: unitIndex, text: text, node: node, art: art,
                        hull: hull, canopy: canopy, keyLabel: keyLabel,
                        brackets: brackets, halo: halo, card: card, label: label,
                        progress: 0, x: size.width * laneRatios[slot],
                        baseSpeed: baseSpeed(for: text))
        node.position = CGPoint(x: ship.x, y: shipY(for: ship.progress))
        node.zPosition = 5 - CGFloat(slot) * 0.5
        addChild(node)
        ships.append(ship)
        popIn(node, from: 0.4, withKey: "spawn\(unitIndex)")
        warpInRing(at: node.position)
    }

    /// 舰入场时的空间涟漪：一圈淡蓝光环在入场点荡开（「跃迁抵达」的暗示）
    private func warpInRing(at point: CGPoint) {
        let ring = SKShapeNode(circleOfRadius: 9)
        ring.strokeColor = Self.windowGlow.withAlphaComponent(0.8)
        ring.fillColor = .clear
        ring.lineWidth = 2.5
        ring.position = point
        ring.zPosition = 4
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 3.4, duration: 0.34), .fadeAlpha(to: 0, duration: 0.34)]),
            .removeFromParent(),
        ]))
    }

    /// 槽位属性：当前舰金边 + 锁定括弧 + 更亮的轮廓光；后续舰整体降调
    private func styleShip(_ ship: Ship, current: Bool) {
        ship.brackets.isHidden = !current
        ship.canopy.strokeColor = current ? Self.goldLine : Self.slateEdge
        ship.halo.alpha = current ? 0.22 : 0.13
        ship.card.strokeColor = current ? GameArt.cardBorder : Self.cardCoolEdge
        ship.node.alpha = current ? 1 : 0.85
    }

    /// 后续舰词卡：小一号的雾蓝字面 + 首字母热提示（轮到它时首键相同）
    private func styleUpcomingCard(_ ship: Ship, hot: Bool) {
        let size = fontSize(for: ship.text) * 0.7
        GameArt.layoutWordCard(ship.card, label: ship.label, unit: ship.text, typed: 0,
                               fontSize: size, height: 28, minWidth: 60)
        let str = NSMutableAttributedString(
            string: ship.text,
            attributes: [.font: GameArt.latinFont(size),
                         .foregroundColor: SKColor(red: 0.40, green: 0.45, blue: 0.56, alpha: 1)])
        if hot, !ship.text.isEmpty {
            str.addAttribute(.foregroundColor,
                             value: SKColor(red: 0.91, green: 0.44, blue: 0.05, alpha: 1),
                             range: NSRange(location: 0, length: 1))
        }
        ship.label.attributedText = str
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
        // 槽位属性：当前舰亮锁定括弧与金边，后续舰降调
        for i in ships.indices {
            styleShip(ships[i], current: i == 0)
        }
        letterIndex.rebuild(words: ships.dropFirst().map(\.text))
        renderFleet(expected: engine.expected, typed: typed)
    }

    /// 渲染整队文字：当前舰走打字进度配色，后续舰雾蓝 + 首字母热提示
    private func renderFleet(expected: Character?, typed: Int) {
        let hotSlots = letterIndex.indices(matching: expected).map { $0 + 1 }
        for i in ships.indices {
            if i == 0 {
                GameArt.layoutWordCard(ships[i].card, label: ships[i].label,
                                       unit: ships[i].text, typed: typed,
                                       fontSize: fontSize(for: ships[i].text),
                                       height: 36, minWidth: 76)
            } else {
                styleUpcomingCard(ships[i], hot: hotSlots.contains(i))
            }
        }
    }

    // MARK: 弹道与演出（替身）

    private func fireBolt(big: Bool) {
        guard let ship = ships.first else { return }
        let muzzle = muzzlePoint
        // 瞄准舰体下缘（舰心下方 8pt）：命中光斑落在舰腹与词卡之间，
        // 不糊键帽字母——字母是孩子要盯的目标
        let target = CGPoint(x: ship.node.position.x, y: ship.node.position.y - 8)
        let dx = target.x - muzzle.x, dy = target.y - muzzle.y
        let len = max(sqrt(dx * dx + dy * dy), 1)
        let bolt = SKNode()
        let glow = GameArt.glowSprite(diameter: big ? 34 : 22, color: Self.goldLine)
        glow.alpha = 0.55
        bolt.addChild(glow)
        let core = SKShapeNode(ellipseOf: CGSize(width: big ? 8 : 5.5, height: big ? 17 : 12))
        core.fillColor = Self.plasmaCore
        core.strokeColor = .clear
        bolt.addChild(core)
        bolt.zRotation = atan2(dy, dx) - .pi / 2
        bolt.position = CGPoint(x: muzzle.x + dx / len * 16, y: muzzle.y + dy / len * 16)
        bolt.zPosition = 7
        addChild(bolt)
        bolt.run(.sequence([
            .move(to: target, duration: big ? 0.10 : 0.13),
            .run { [weak self] in self?.boltFlare(at: target, big: big) },
            .removeFromParent(),
        ]))
        muzzleFlash()
    }

    private func boltFlare(at point: CGPoint, big: Bool) {
        if big {
            miniSparks(at: point, count: 9, spread: 30,
                       colors: [Self.goldLine, Self.flameInner, SKColor(white: 1, alpha: 0.95)])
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
        } else {
            // 小命中：短促光斑 + 三两粒小火星（火星大了会糊住键帽字母）
            let flare = GameArt.glowSprite(diameter: 28, color: Self.plasmaCore)
            flare.alpha = 0.75
            flare.position = point
            flare.zPosition = 7
            flare.setScale(0.7)
            addChild(flare)
            flare.run(.sequence([
                .group([.scale(to: 1.25, duration: 0.16), .fadeAlpha(to: 0, duration: 0.16)]),
                .removeFromParent(),
            ]))
            miniSparks(at: point, count: 3, spread: 10,
                       colors: [Self.plasmaCore, Self.flameInner])
        }
    }

    /// 迷你火星：小号星点替身（比 burstStars 小一号、层级压在补位舰之下，
    /// 命中反馈不糊下一个目标）
    private func miniSparks(at point: CGPoint, count: Int, spread: CGFloat,
                            colors: [SKColor]) {
        for i in 0..<count {
            let spark = SKShapeNode(path: Self.starPath(radius: CGFloat.random(in: 2.6...4.2)))
            spark.fillColor = colors[i % colors.count]
            spark.strokeColor = .clear
            spark.position = point
            spark.zRotation = CGFloat.random(in: 0...(.pi))
            spark.zPosition = 4.4
            addChild(spark)
            let angle = CGFloat(i) / CGFloat(count) * .pi * 2 + CGFloat.random(in: -0.4...0.4)
            let dest = CGPoint(x: point.x + cos(angle) * spread * CGFloat.random(in: 0.7...1.3),
                               y: point.y + sin(angle) * spread * CGFloat.random(in: 0.7...1.3))
            spark.run(.sequence([
                .group([.move(to: dest, duration: 0.26),
                        .rotate(byAngle: 1.2, duration: 0.26),
                        .fadeAlpha(to: 0, duration: 0.26)]),
                .removeFromParent(),
            ]))
        }
    }

    /// 舰体碎裂：白闪 + 冲击环 + 舰体色碎片 + 星星爆点（真身由 promoteFleet
    /// 移除，替身负责余韵）。全部余韵的 z 都压在补位舰（z ≥ 4）之下——
    /// 击落的烟花不能糊住下一艘舰的字母
    private func shatterShip(_ ship: Ship) {
        let hitPoint = ship.node.position
        let boom = GameArt.glowSprite(diameter: 78, color: Self.plasmaCore)
        boom.alpha = 0.9
        boom.position = hitPoint
        boom.zPosition = 4.6
        addChild(boom)
        boom.run(.sequence([
            .group([.scale(to: 1.7, duration: 0.3), .fadeAlpha(to: 0, duration: 0.3)]),
            .removeFromParent(),
        ]))
        let ring = SKShapeNode(circleOfRadius: 12)
        ring.strokeColor = Self.goldLine.withAlphaComponent(0.9)
        ring.fillColor = .clear
        ring.lineWidth = 3
        ring.position = hitPoint
        ring.zPosition = 4.6
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 3.6, duration: 0.34), .fadeAlpha(to: 0, duration: 0.34)]),
            .removeFromParent(),
        ]))
        let chipColors = [Self.hullFill, SKColor(red: 0.23, green: 0.26, blue: 0.44, alpha: 1),
                          Self.goldLine]
        for i in 0..<8 {
            let chip = SKShapeNode(rectOf: CGSize(width: CGFloat.random(in: 5...11),
                                                  height: CGFloat.random(in: 4...8)), cornerRadius: 2)
            chip.fillColor = chipColors[i % chipColors.count]
            chip.strokeColor = .clear
            chip.position = hitPoint
            chip.zPosition = 4.3
            addChild(chip)
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let dest = CGPoint(x: hitPoint.x + cos(angle) * CGFloat.random(in: 42...78),
                               y: hitPoint.y + sin(angle) * CGFloat.random(in: 42...78))
            chip.run(.sequence([
                .group([.move(to: dest, duration: 0.42), .rotate(byAngle: 2.4, duration: 0.42),
                        .fadeAlpha(to: 0, duration: 0.42)]),
                .removeFromParent(),
            ]))
        }
        miniSparks(at: hitPoint, count: 8, spread: 44,
                   colors: [Self.goldLine, Self.flameOuter, SKColor(white: 1, alpha: 0.95)])
    }

    /// 防线受击涟漪：触点处光环放大淡出 + 力场墙亮一拍 + 线段白闪
    private func lineRipple(at point: CGPoint) {
        let ring = SKShapeNode(circleOfRadius: 16)
        ring.strokeColor = (dangerActive ? Self.dangerRed : Self.goldLine).withAlphaComponent(0.9)
        ring.fillColor = SKColor(red: 1, green: 0.80, blue: 0.35, alpha: 0.12)
        ring.lineWidth = 3
        ring.position = point
        ring.zPosition = 3
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 3.2, duration: 0.32), .fadeAlpha(to: 0, duration: 0.32)]),
            .removeFromParent(),
        ]))
        if let wall = childNode(withName: "forceWall") {
            wall.removeAction(forKey: "wallFlare")
            wall.run(.sequence([
                .fadeAlpha(to: 1, duration: 0.07),
                .fadeAlpha(to: 0.6, duration: 0.3),
            ]), withKey: "wallFlare")
        }
        let seg = SKShapeNode(rectOf: CGSize(width: 84, height: 10), cornerRadius: 5)
        seg.fillColor = SKColor(white: 1, alpha: 0.75)
        seg.strokeColor = .clear
        seg.position = point
        seg.zPosition = 3
        addChild(seg)
        seg.run(.sequence([
            .group([.scaleX(to: 1.5, duration: 0.22), .fadeAlpha(to: 0, duration: 0.22)]),
            .removeFromParent(),
        ]))
    }

    /// 星尘冲击（EMP 的无失败翻译）：金环自防线扩散，把全部后续舰推回远处。
    /// 只动 progress（状态），扩散环是替身
    private func stardustShockwave() {
        let center = CGPoint(x: size.width / 2, y: lineY)
        for (radius, width, delay) in [(24.0, 5.0, 0.0), (10.0, 3.0, 0.08)] {
            let ring = SKShapeNode(circleOfRadius: radius)
            ring.strokeColor = SKColor(red: 1.0, green: 0.82, blue: 0.35, alpha: 0.95)
            ring.fillColor = SKColor(red: 1.0, green: 0.85, blue: 0.45, alpha: 0.10)
            ring.lineWidth = width
            ring.position = center
            ring.zPosition = 8
            addChild(ring)
            ring.run(.sequence([
                .wait(forDuration: delay),
                .group([.scale(to: 9, duration: 0.5), .fadeAlpha(to: 0, duration: 0.5)]),
                .removeFromParent(),
            ]))
        }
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

    /// 五格点条：亮格 = 剩余护盾。掉盾/回盾时底胶囊弹一下，边界格看得见增减
    private func refreshShieldPips() {
        for (i, pip) in shieldPips.enumerated() {
            let filled = i < shields
            pip.fillColor = filled ? Self.goldLine : SKColor(red: 0.14, green: 0.16, blue: 0.29, alpha: 1)
            pip.strokeColor = filled ? Self.goldDeep : SKColor(red: 0.22, green: 0.27, blue: 0.43, alpha: 1)
        }
        squashPulse(shieldPill, amount: 0.16, withKey: "shieldPulse")
    }

    /// 防线配色随护盾状态刷新：金 = 有盾，红 = 力场告急（芯线/辉光/墙/塔/流光
    /// 全线联动），告急时辉光层转呼吸脉冲
    private func refreshLineColor() {
        let color = dangerActive ? Self.dangerRed : Self.goldLine
        (childNode(withName: "shieldLine") as? SKShapeNode)?.fillColor = color
        let glowNode = childNode(withName: "lineGlow") as? SKShapeNode
        glowNode?.fillColor = color.withAlphaComponent(0.20)
        for name in ["pylonL", "pylonR"] {
            (childNode(withName: name) as? SKShapeNode)?.strokeColor = color
        }
        for name in ["beaconL", "beaconR"] {
            (childNode(withName: name) as? SKShapeNode)?.fillColor = color
        }
        if let dashes = childNode(withName: "dashFlow")?.children as? [SKShapeNode] {
            for dash in dashes {
                dash.fillColor = dangerActive ? SKColor(white: 1, alpha: 0.9) : Self.plasmaCore
            }
        }
        rebuildForceWall()
        glowNode?.removeAction(forKey: "dangerPulse")
        glowNode?.alpha = 1
        if dangerActive {
            glowNode?.run(.repeatForever(.sequence([
                .fadeAlpha(to: 0.5, duration: 0.55),
                .fadeAlpha(to: 1, duration: 0.55),
            ])), withKey: "dangerPulse")
        }
    }

    /// 触线：扣 1 格护盾 + 舰被撞回半程。护盾耗尽不判负——力场把舰拦停在
    /// 线上（update 冻结推进），完成单词回充；恐惧感全在演出层
    private func handleLineImpact() {
        guard shields > 0, let ship = ships.first else { return }
        let hitPoint = CGPoint(x: ship.x, y: shipY(for: 1))
        ships[0].progress = 0.55
        shields = max(shields - 1, 0)
        refreshShieldPips()
        refreshLineColor()
        SoundEngine.shared.play(.shieldImpact)
        lineRipple(at: hitPoint)
        burstStars(at: hitPoint, count: 10, spread: 34,
                   colors: [SKColor(red: 1, green: 0.82, blue: 0.30, alpha: 1),
                            SKColor(red: 1, green: 0.60, blue: 0.25, alpha: 1)])
        screenShake(intensity: 5)
        flash(SKColor(red: 0.95, green: 0.35, blue: 0.30, alpha: 1), peak: 0.08, duration: 0.22)
        if shields == 0 {
            rewardText("护盾耗尽！防线力场拦住了它",
                       at: CGPoint(x: size.width / 2, y: lineY + 92),
                       color: Self.dangerRed,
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
        refreshShieldPips()
        refreshLineColor()
        aimTurret()
        showHint()
    }

    /// 封面姿势：三舰压境——当前舰放大 + 锁定括弧 + 金边压到半程，炮管瞄准；
    /// 护盾胶囊让位（GameCoverSnapshot 离屏生成）
    override func applyCoverPose() {
        shieldPill.isHidden = true
        spawnShip(unitIndex: 0, text: "warp")
        spawnShip(unitIndex: 1, text: "moon")
        spawnShip(unitIndex: 2, text: "mars")
        let progress: [CGFloat] = [0.5, 0.15, 0.28]
        for i in ships.indices {
            ships[i].progress = progress[i]
            ships[i].node.position = CGPoint(x: ships[i].x, y: shipY(for: progress[i]))
            if i == 0 { ships[i].node.setScale(1.18) }
            styleShip(ships[i], current: i == 0)
        }
        aimTurret()
        guard let first = ships.first else { return }
        GameArt.layoutWordCard(first.card, label: first.label,
                               unit: first.text, typed: 2,
                               fontSize: fontSize(for: first.text),
                               height: 36, minWidth: 76)
        for ship in ships.dropFirst() {
            styleUpcomingCard(ship, hot: false)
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
        squashPulse(ships[0].art, amount: 0.12, withKey: "shipPulse")
        SoundEngine.shared.play(.laserShot)
        fireBolt(big: false)
        recoilTurret()
        comboShout(streak: streak, at: ships[0].node.position)
    }

    override func onWrong() {
        guard !ships.isEmpty else { return }
        noteKey(false)
        // 打错：当前舰猛冲一格（不重置单词进度——ZType 低惩罚错误模型）。
        // 摇晃打在 art 上：node 的 position 每帧由状态推导，动作会被冲掉
        ships[0].progress = min(ships[0].progress + 0.07, 1)
        shakeNode(ships[0].art, amplitude: 7)
        flashCanopy(ships[0])
        burstStars(at: ships[0].node.position, count: 3, spread: 16,
                   colors: [Self.dangerRed, SKColor(red: 1.0, green: 0.60, blue: 0.45, alpha: 1)])
        if ships[0].progress >= 1, shields > 0 {
            handleLineImpact()
        }
        aimTurret()
    }

    /// 打错反馈：座舱描边红一拍再回到槽位色（红 = 危险的颜色语法）
    private func flashCanopy(_ ship: Ship) {
        ship.canopy.removeAction(forKey: "canopyFlash")
        ship.canopy.run(.sequence([
            .run { ship.canopy.strokeColor = Self.dangerRed; ship.canopy.lineWidth = 3.5 },
            .wait(forDuration: 0.22),
            .run { [weak self] in
                guard let self, self.ships.first?.unitIndex == ship.unitIndex else { return }
                self.styleShip(self.ships[0], current: true)
            },
        ]), withKey: "canopyFlash")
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
            refreshShieldPips()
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

    /// 首词规则提示：胶囊浮条讲清核心循环；首舰过半程即软退场，
    /// 不与触线词卡打架
    private func showHint() {
        childNode(withName: "howHint")?.removeFromParent()
        hintVisible = true
        let hint = SKNode()
        hint.name = "howHint"
        let label = SKLabelNode(text: "敌舰带着词飞过来了！打对就击落，打错它就冲！")
        label.fontName = GameArt.cjkRoundedFontName
        label.fontSize = 13
        label.fontColor = SKColor(white: 1, alpha: 0.92)
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.zPosition = 1
        let pillW = label.frame.width + 36
        let pill = SKShapeNode(rectOf: CGSize(width: pillW, height: 22), cornerRadius: 11)
        pill.fillColor = SKColor(red: 0.07, green: 0.09, blue: 0.18, alpha: 0.9)
        pill.strokeColor = SKColor(red: 0.24, green: 0.29, blue: 0.47, alpha: 1)
        pill.lineWidth = 1
        pill.zPosition = 0
        hint.addChild(pill)
        hint.addChild(label)
        hint.position = CGPoint(x: size.width / 2, y: 15)
        hint.zPosition = 5
        hint.alpha = 0
        addChild(hint)
        hint.run(.fadeAlpha(to: 1, duration: 0.4))
    }

    private func hideHint() {
        guard let hint = childNode(withName: "howHint") else { return }
        hintVisible = false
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
        // 首舰过半程：规则提示软退场，把底部让给触线词卡
        if ships[0].progress > 0.55, hintVisible {
            hideHint()
        }
        // 危险预告：当前舰压近防线，触点光斑随 progress 升温
        threatGlow.alpha = max(0, min((ships[0].progress - 0.7) / 0.3, 1)) * 0.42
        threatGlow.position = CGPoint(x: ships[0].x, y: lineY + 8)
        aimTurret()
    }
}
