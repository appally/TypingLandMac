import Foundation
import SpriteKit
import TypeStarCore

/// 「流星护卫」：陨石携着当前词从远方逼近小行星，每打对一个键，炮台
/// 发一发光弹把陨石轰退一格；打完整词炮台再补一发拦截弹把它轰碎（远处
/// 击碎也有「星球主动拦下来」的因果）；打错陨石猛冲两格。连击越高火力
/// 越强（≥5 双发、≥10 三连发、≥20 拖尾震屏、≥50 贯穿拦截弹）。撞到护罩
/// 不判负——弹回半程并扣一格护盾，护盾扣光当场充回；但碎盾那一下给足
/// 后果演出：红闪 + 穹顶裂纹（本个护盾周期内累积，充回即修复）+ 行星
/// 吓懵，孩子永远有下一颗陨石可打。护盾状态长在世界本体上（护罩三段弧
/// 光 + 左上角盾形图标），dist ≤ 2 时护罩红环呼吸 + 心跳低音。进阶课程
/// （W4 起）开启自主漂移：停手太久陨石自己一格格逼近。陨石距离 dist 是
/// 唯一状态（0...maxDist，越小越近），事件当帧更新；光弹、碎裂、护罩闪
/// 光、漂移逼近全是替身动画/装饰动作。
final class MeteorGuardScene: TypingGameScene {

    private let domeRadius: CGFloat = 118
    private let rockRadius: CGFloat = 30

    /// 护盾图标（3 枚盾形，替代旧文字胶囊）：受击熄一枚，状态一眼可读
    private var shieldIcons: [SKShapeNode] = []
    /// 护罩分段（3 段弧光 = 3 格护盾）：受击熄一段，护盾状态长在世界本体上
    private var domeSegments: [SKShapeNode] = []
    private let domeLitColor = SKColor(red: 0.62, green: 0.66, blue: 0.98, alpha: 0.8)
    private let domeDimColor = SKColor(red: 0.62, green: 0.66, blue: 0.98, alpha: 0.16)
    /// 险情红环：dist ≤ dangerDist 时贴着护罩呼吸，心跳低音由 update 按拍驱动
    private var dangerActive = false
    private var nextHeartbeatAt: TimeInterval = 0
    /// 险情距离档：与行星惊恐 O 嘴档（maxDist/4）对齐
    private let dangerDist = 2
    /// 炮管冷/热两态色（连击 ≥10 发烫，打错熄火回冷）
    private let turretCalmColor = SKColor(red: 0.72, green: 0.57, blue: 0.20, alpha: 1)
    private let turretHotColor = SKColor(red: 0.98, green: 0.74, blue: 0.26, alpha: 1)
    private var meteorNode = SKNode()
    private var meteorBody = SKShapeNode()
    private var meteorCardAnchor = SKNode()
    private var meteorCard = SKShapeNode()
    private var meteorLabel = SKLabelNode(text: "")
    private var planetNode = SKNode()
    /// 行星视觉层：待机浮动挂在它身上，与 layoutScenery 定位的 planetNode
    /// 分层——待机 moveBy 和受击震动不抢同一个 position
    private var planetFloat = SKNode()
    private var turretBarrel = SKShapeNode()
    /// 行星表情（同步自 dist）：远=微笑，中=抿嘴，近=惊恐 O 型嘴
    private var planetMouth = SKShapeNode()
    private var pupils: [SKShapeNode] = []
    /// 瞳孔基准位（followEyes 在此基础上朝陨石方向微调）
    private let pupilHome = [CGPoint(x: -32.5, y: 8), CGPoint(x: -10.5, y: 8)]
    private var backdrop: SKSpriteNode?

    /// 自主漂移间隔基础值（秒）：每次停手满这么久逼近一格。练习场按课程
    /// 档位设定（W4=7 / W6=5.5 / W8=4；W1-3 温和待机 15）；局内每击碎 3 颗
    /// 再收紧（见 onUnitCompleted 的 currentDriftInterval）
    var driftInterval: TimeInterval = 7 {
        didSet { currentDriftInterval = driftInterval }
    }
    /// 局内生效的漂移间隔（resetGame 归位为基础值，击碎推进渐强）
    private var currentDriftInterval: TimeInterval = 7

    /// 陨石词缀：把课程难度「翻译」成游戏语言——长词生成巨岩、短词生成
    /// 碎石堆、普通词偶发金陨石。词缀主要是预告与稀有奖励（词长的信息
    /// 提前可见），机制差异只有两处：巨岩撞盾扣 2 格、碎石堆每打对一键
    /// 崩掉一块。会话最后一词强制 Boss 化
    private enum Affix {
        case normal    // 普通陨石
        case gold      // 金陨石（约 1/8 稀有）：击碎走 scoreBonus 双倍词分
        case boulder   // 巨岩（词 ≥8 字母）：生成即大石，撞盾扣 2 格
        case cluster   // 碎石堆（词 ≤3 字母）：一大 N 小，每键崩一块
        case boss      // 终局 Boss（会话最后一词）：巨岩 + 暗红描边 + 全程漂移
    }
    private var affix = Affix.normal
    /// 碎石堆的小石块（挂在 meteorNode 上，不随岩体逐键缩放）
    private var pebbles: [SKShapeNode] = []
    /// 词缀的岩体基础缩放（renderUnit 的逐键缩小在此基础上叠乘）
    private var affixBaseScale: CGFloat {
        switch affix {
        case .boulder: return 1.3
        case .boss: return 1.25
        case .cluster: return 0.8
        case .normal, .gold: return 1
        }
    }
    /// 下一颗陨石预告剪影（远方浮现，大小随词长；纯装饰不承载状态）
    private var nextGhost = SKNode()

    private var dist = 0
    private let maxDist = 10
    private var breakCount = 0
    private var shields = 3
    /// 表情姿势记忆：只在姿势变化时换 path + 小弹一下，不做每键脉冲
    private var lastSmile: CGFloat = 1

    /// 连击火力档（纯表现层，与记分板倍率档 20/50 双通道对齐）：
    /// 0 单发 → 1 双发(≥5) → 2 三连发(≥10) → 3 拖尾+命中小震(≥20, ×2 档)
    /// → 4 贯穿拦截弹(≥50, ×3 档)。连击越高炮台越强——把「别打错」的教育
    /// 目标和「想看满级火力」的游戏欲望焊在同一个反馈上
    private var firepowerTier: Int {
        if streak >= 50 { return 4 }
        if streak >= 20 { return 3 }
        if streak >= 10 { return 2 }
        if streak >= 5 { return 1 }
        return 0
    }

    /// 自主漂移开关：由练习场按课程档位开启并设定 driftInterval
    /// （W1-3 温和待机 15s，W4+ 逐档收紧）
    var driftEnabled = false
    private var nextDriftAt: TimeInterval = 0
    private var lastFrameTime: TimeInterval = 0

    /// 穹顶圆心（护罩、陨石轨道、炮台朝向共用同一个锚）
    private var domeCenter: CGPoint {
        CGPoint(x: size.width * 0.80, y: size.height * 0.42)
    }

    /// 距离 → 屏幕位置：dist=0 贴着护罩，dist=maxDist 在远端
    private func meteorPoint(atDistance d: Int) -> CGPoint {
        let t = CGFloat(d) / CGFloat(maxDist)
        let far = CGPoint(x: size.width * 0.10, y: size.height * 0.62)
        // 触点沿「穹心 → 远端」方向停在穹顶半径 + 岩石半径处：
        // dist=0 时岩石真的贴上护罩，而不是悬在护罩外 32pt
        let c = domeCenter
        let dx = far.x - c.x, dy = far.y - c.y
        let len = max(sqrt(dx * dx + dy * dy), 1)
        let touch = domeRadius + rockRadius
        let home = CGPoint(x: c.x + dx / len * touch, y: c.y + dy / len * touch)
        return CGPoint(x: home.x + (far.x - home.x) * t,
                       y: home.y + (far.y - home.y) * t + sin(t * .pi) * 30)
    }

    private var meteorPoint: CGPoint { meteorPoint(atDistance: dist) }

    /// 炮口（炮台基座中心，与 buildPlanet 里基座同一坐标）
    private var muzzlePoint: CGPoint {
        CGPoint(x: planetNode.position.x - 30, y: planetNode.position.y + 48)
    }

    override init(size: CGSize) {
        super.init(size: size)
        configureScoreboard(kind: .meteorGuard)
        backgroundColor = SKColor(red: 0.08, green: 0.09, blue: 0.20, alpha: 1)
        backdrop = GameBackdrop.sprite(named: "nightSky", opacity: 0.55)
        if let backdrop { addChild(backdrop) }
        buildScenery()
        buildPlanet()
        buildMeteor()
        buildNextGhost()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        if let backdrop { GameBackdrop.layoutCover(backdrop, in: size) }
        layoutScenery()
        // 规则提示行随尺寸重排（诊断管线预热会把场景尺寸瞬时归零，
        // bootstrap 在零尺寸窗口里建的提示会停在 x=0）
        childNode(withName: "howHint")?.position = CGPoint(x: size.width / 2, y: 16)
        meteorNode.position = meteorPoint
        nextGhost.position = ghostPoint
        aimTurret()
        followEyes()
    }

    // MARK: 场景

    private func buildScenery() {
        for i in 0..<30 {
            let star = SKShapeNode(circleOfRadius: CGFloat.random(in: 1.2...2.6))
            star.fillColor = SKColor(white: 1, alpha: CGFloat.random(in: 0.35...0.9))
            star.strokeColor = .clear
            star.name = "skyStar\(i)"
            addChild(star)
            star.run(.repeatForever(.sequence([
                .fadeAlpha(to: 0.25, duration: TimeInterval.random(in: 0.8...1.8)),
                .fadeAlpha(to: 1, duration: TimeInterval.random(in: 0.8...1.8)),
            ])))
        }

        // 轨迹虚线：远端 → 护罩触点。第一次玩的孩子靠它读懂「陨石在逼近什么、
        // 打对为什么会后退」，也让触点几何关系可见
        let lane = SKShapeNode()
        lane.name = "lane"
        lane.strokeColor = SKColor(white: 1, alpha: 0.15)
        lane.lineWidth = 2
        lane.zPosition = -2
        addChild(lane)

        // 护罩：贴着行星的淡紫圆盘。描边改为 3 段弧光（= 3 格护盾），受击熄
        // 一段——「还剩几格」长在世界本体上，不再只靠角落一枚数字胶囊
        let dome = SKShapeNode(circleOfRadius: domeRadius)
        dome.fillColor = SKColor(red: 0.55, green: 0.50, blue: 0.95, alpha: 0.10)
        dome.strokeColor = .clear
        dome.name = "dome"
        dome.zPosition = -1
        addChild(dome)
        for i in 0..<3 {
            let gap = CGFloat(16.0 * .pi / 180)
            let segSpan = 2 * .pi / 3 - gap
            let start = -.pi / 2 + gap / 2 + CGFloat(i) * 2 * .pi / 3
            let path = CGMutablePath()
            path.addArc(center: .zero, radius: domeRadius,
                        startAngle: start, endAngle: start + segSpan, clockwise: false)
            let seg = SKShapeNode(path: path)
            seg.strokeColor = domeLitColor
            seg.fillColor = .clear
            seg.lineWidth = 3
            seg.lineCap = .round
            seg.name = "domeSeg\(i)"
            seg.zPosition = -1
            addChild(seg)
            domeSegments.append(seg)
        }

        // 险情红环：dist ≤ 2 时贴着护罩呼吸（心跳低音由 update 按拍驱动），
        // 与行星的惊恐 O 嘴同档出现——「快撞上了」先于读任何数字
        let danger = SKShapeNode(circleOfRadius: domeRadius + 6)
        danger.fillColor = .clear
        danger.strokeColor = SKColor(red: 0.95, green: 0.38, blue: 0.32, alpha: 1)
        danger.lineWidth = 5
        danger.lineCap = .round
        danger.name = "dangerRing"
        danger.zPosition = -1
        danger.isHidden = true
        danger.alpha = 0
        addChild(danger)

        // 护盾是机制资源（孩子要盯着的数字）：3 枚盾形图标替代旧文字胶囊，
        // 受击时对应图标熄灭，与护罩分段读同一份 shields 状态
        let icons = SKNode()
        icons.name = "shieldIcons"
        for i in 0..<3 {
            let icon = SKShapeNode(path: Self.shieldPath(width: 15, height: 18))
            icon.fillColor = SKColor(red: 0.45, green: 0.72, blue: 0.85, alpha: 1)
            icon.strokeColor = SKColor(white: 1, alpha: 0.9)
            icon.lineWidth = 1.5
            icon.position = CGPoint(x: CGFloat(i - 1) * 22, y: 0)
            icon.zPosition = 21
            icons.addChild(icon)
            shieldIcons.append(icon)
        }
        addChild(icons)

        layoutScenery()
    }

    private func layoutScenery() {
        childNode(withName: "dome")?.position = domeCenter
        for seg in domeSegments { seg.position = domeCenter }
        childNode(withName: "dangerRing")?.position = domeCenter
        childNode(withName: "shieldIcons")?.position = CGPoint(x: 76, y: size.height - 34)
        planetNode.position = domeCenter
        layoutLane()
        for i in 0..<30 {
            if let star = childNode(withName: "skyStar\(i)") {
                let seed = CGFloat(i)
                star.position = CGPoint(
                    x: 12 + (seed * 89).truncatingRemainder(dividingBy: max(size.width - 24, 1)),
                    y: 12 + (seed * 53).truncatingRemainder(dividingBy: max(size.height - 24, 1)))
            }
        }
    }

    /// 轨迹虚线沿陨石同一条弧线铺（采样 meteorPoint，改轨道公式自动跟随）
    private func layoutLane() {
        guard let lane = childNode(withName: "lane") as? SKShapeNode else { return }
        let path = CGMutablePath()
        let steps = 18
        for i in 0...steps {
            let d = maxDist - Int((CGFloat(i) / CGFloat(steps)) * CGFloat(maxDist))
            let p = meteorPoint(atDistance: max(d, 0))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        lane.path = path.copy(dashingWithPhase: 0, lengths: [CGFloat(7), CGFloat(7)])
    }

    private func buildPlanet() {
        planetNode.name = "planet"
        planetFloat.name = "planetFloat"
        let body = SKShapeNode(circleOfRadius: 58)
        body.fillColor = SKColor(red: 0.36, green: 0.62, blue: 0.55, alpha: 1)
        body.strokeColor = SKColor(red: 0.26, green: 0.47, blue: 0.42, alpha: 1)
        body.lineWidth = 3
        planetFloat.addChild(body)
        // 地表小坑
        for (dx, dy, r) in [(-20.0, 14.0, 9.0), (18.0, -12.0, 7.0), (6.0, 24.0, 5.0)] {
            let crater = SKShapeNode(circleOfRadius: r)
            crater.fillColor = SKColor(red: 0.28, green: 0.50, blue: 0.44, alpha: 1)
            crater.strokeColor = .clear
            crater.position = CGPoint(x: dx, y: dy)
            planetFloat.addChild(crater)
        }
        // 面向陨石的眼睛（瞳孔基准偏左，followEyes 持续朝陨石方向微调）
        for (i, dx) in [-30.0, -8.0].enumerated() {
            let white = SKShapeNode(circleOfRadius: 7)
            white.fillColor = .white
            white.strokeColor = SKColor(white: 0.2, alpha: 0.6)
            white.lineWidth = 1.5
            white.position = CGPoint(x: dx, y: 8)
            planetFloat.addChild(white)
            let pupil = SKShapeNode(circleOfRadius: 3)
            pupil.fillColor = SKColor(white: 0.15, alpha: 1)
            pupil.strokeColor = .clear
            pupil.position = pupilHome[i]
            planetFloat.addChild(pupil)
            pupils.append(pupil)
        }
        planetMouth = SKShapeNode(path: Self.mouthPath(smile: 1))
        planetMouth.strokeColor = SKColor(white: 0.15, alpha: 0.8)
        planetMouth.fillColor = .clear
        planetMouth.lineWidth = 2.5
        planetMouth.position = CGPoint(x: -19, y: -8)
        planetFloat.addChild(planetMouth)
        // 顶部炮台：基座 + 指向陨石的炮管（光弹从炮口射出，命中时有后坐）
        let base = SKShapeNode(circleOfRadius: 9)
        base.fillColor = SKColor(red: 0.85, green: 0.70, blue: 0.30, alpha: 1)
        base.strokeColor = SKColor(red: 0.62, green: 0.48, blue: 0.16, alpha: 1)
        base.lineWidth = 2
        base.position = CGPoint(x: -30, y: 48)
        planetFloat.addChild(base)
        turretBarrel = SKShapeNode(rectOf: CGSize(width: 9, height: 26), cornerRadius: 4)
        turretBarrel.fillColor = turretCalmColor
        turretBarrel.strokeColor = SKColor(red: 0.52, green: 0.40, blue: 0.13, alpha: 1)
        turretBarrel.lineWidth = 2
        turretBarrel.position = CGPoint(x: -30, y: 60)
        planetFloat.addChild(turretBarrel)

        planetNode.addChild(planetFloat)
        // 待机浮动挂视觉层（±2.5pt 呼吸），不与 planetNode 的受击震动打架
        planetFloat.run(.repeatForever(.sequence([
            .moveBy(x: 0, y: 2.5, duration: 1.7),
            .moveBy(x: 0, y: -2.5, duration: 1.7),
        ])))
        addChild(planetNode)
    }

    /// 嘴型：smile 正=微笑弧，0=抿嘴直线，负=惊恐的"o"型圆
    static func mouthPath(smile: CGFloat) -> CGPath {
        if smile < 0 {
            return CGPath(ellipseIn: CGRect(x: -5, y: -6, width: 10, height: 10), transform: nil)
        }
        if smile == 0 {
            return CGPath(rect: CGRect(x: -8, y: -1.5, width: 16, height: 3), transform: nil)
        }
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -8, y: 2))
        p.addQuadCurve(to: CGPoint(x: 8, y: 2), control: CGPoint(x: 0, y: 2 - 8 * smile))
        return p
    }

    /// 按 dist 同步行星表情（状态当帧落定）；姿势变化时嘴型小弹一下过渡
    private func renderPlanetFace() {
        let smile: CGFloat
        if dist > maxDist / 2 {
            smile = 1
        } else if dist > maxDist / 4 {
            smile = 0
        } else {
            smile = -1
        }
        guard smile != lastSmile else { return }
        lastSmile = smile
        planetMouth.path = Self.mouthPath(smile: smile)
        planetMouth.setScale(0.65)
        planetMouth.removeAction(forKey: "mouthPop")
        planetMouth.run(.scale(to: 1, duration: 0.12), withKey: "mouthPop")
    }

    /// 护盾状态当帧刷到世界本体：护罩分段与图标随 shields 亮/熄。熄格的
    /// 闪烁余韵由调用方做（这里是状态落定，不含延迟补帧）
    private func renderShieldState() {
        for (i, seg) in domeSegments.enumerated() {
            seg.strokeColor = i < shields ? domeLitColor : domeDimColor
        }
        for (i, icon) in shieldIcons.enumerated() {
            let lit = i < shields
            icon.fillColor = SKColor(red: 0.45, green: 0.72, blue: 0.85, alpha: lit ? 1 : 0.22)
            icon.strokeColor = SKColor(white: 1, alpha: lit ? 0.9 : 0.35)
        }
    }

    /// 险情演出开关：dist ≤ dangerDist 时护罩红环呼吸。状态当帧落定，红环
    /// 只做装饰动作；心跳低音由 update 按拍驱动（场景暂停时 update 不跑，
    /// 心跳自然冻结）
    private func renderDanger() {
        let danger = dist <= dangerDist && !meteorNode.isHidden
        guard danger != dangerActive else { return }
        dangerActive = danger
        guard let ring = childNode(withName: "dangerRing") else { return }
        ring.removeAction(forKey: "dangerPulse")
        if danger {
            nextHeartbeatAt = lastFrameTime + 0.1
            ring.isHidden = false
            ring.run(.repeatForever(.sequence([
                .fadeAlpha(to: 0.6, duration: 0.4),
                .fadeAlpha(to: 0.1, duration: 0.4),
            ])), withKey: "dangerPulse")
        } else {
            ring.isHidden = true
            ring.alpha = 0
        }
    }

    private func buildMeteor() {
        meteorNode.name = "meteor"
        meteorBody = SKShapeNode(path: Self.rockPath(radius: rockRadius))
        meteorBody.fillColor = SKColor(red: 0.52, green: 0.42, blue: 0.36, alpha: 1)
        meteorBody.strokeColor = SKColor(red: 0.38, green: 0.30, blue: 0.25, alpha: 1)
        meteorBody.lineWidth = 3
        meteorNode.addChild(meteorBody)

        // 尾焰：根部藏进岩石、尖端拖在行进反侧，双层（外焰 + 亮芯）。挂在
        // meteorBody 下随打字进度一起缩——旧版岩石缩尾焰不缩，会断开成
        // 一根飘着的「橙色箭头」。zPosition -1 压在岩石填充后面
        let tail = SKNode()
        tail.name = "tail"
        tail.zPosition = -1
        let flame = SKShapeNode(path: Self.flamePath(tip: -58, half: 12))
        flame.fillColor = SKColor(red: 1, green: 0.60, blue: 0.22, alpha: 0.9)
        flame.strokeColor = .clear
        tail.addChild(flame)
        let core = SKShapeNode(path: Self.flamePath(tip: -42, half: 7))
        core.fillColor = SKColor(red: 1, green: 0.80, blue: 0.35, alpha: 0.95)
        core.strokeColor = .clear
        core.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.55, duration: 0.14),
            .fadeAlpha(to: 1, duration: 0.14),
        ])))
        tail.addChild(core)
        meteorBody.addChild(tail)

        // 岩石待机轻晃（±3°，不规则轮廓让它可感知）；与位移/缩放分属不同属性
        meteorBody.run(.repeatForever(.sequence([
            .rotate(byAngle: 0.055, duration: 1.1),
            .rotate(byAngle: -0.055, duration: 1.1),
        ])))

        // 词卡（奶油底）挂在陨石下方——上方两端是计分胶囊，下方全程无遮挡。
        // 卡随字加高，锚点下移不压岩底
        let (container, card, label) = GameArt.makeWordCard()
        meteorCard = card
        meteorLabel = label
        meteorCardAnchor = container
        container.position = CGPoint(x: 0, y: -58)
        container.zPosition = 1
        meteorNode.addChild(container)
        // 词卡轻微上下浮（与岩石晃动错拍，整颗陨石是「活着」的）
        container.run(.repeatForever(.sequence([
            .moveBy(x: 0, y: 2, duration: 1.3),
            .moveBy(x: 0, y: -2, duration: 1.3),
        ])))

        meteorNode.isHidden = true
        addChild(meteorNode)
    }

    /// 尾焰轮廓：根部在岩石内 (−12, ±half)，两条二次曲线收拢到尖端 (tip, 0)
    static func flamePath(tip: CGFloat, half: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -12, y: -half))
        p.addQuadCurve(to: CGPoint(x: tip, y: 0), control: CGPoint(x: tip * 0.55, y: -half * 0.8))
        p.addQuadCurve(to: CGPoint(x: -12, y: half), control: CGPoint(x: tip * 0.55, y: half * 0.8))
        p.closeSubpath()
        return p
    }

    /// 不规则岩石轮廓
    static func rockPath(radius: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let bumps: [CGFloat] = [1, 0.82, 1.08, 0.9, 1.02, 0.78, 1.05, 0.88]
        for (i, b) in bumps.enumerated() {
            let angle = CGFloat(i) / CGFloat(bumps.count) * .pi * 2
            let point = CGPoint(x: cos(angle) * radius * b, y: sin(angle) * radius * b)
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }

    /// 盾形图标轮廓：顶部圆弧 + 下收尖底
    static func shieldPath(width: CGFloat, height: CGFloat) -> CGPath {
        let w = width, h = height
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: h * 0.72))
        p.addQuadCurve(to: CGPoint(x: w, y: h * 0.72), control: CGPoint(x: w / 2, y: h * 1.06))
        p.addLine(to: CGPoint(x: w * 0.92, y: h * 0.34))
        p.addQuadCurve(to: CGPoint(x: w / 2, y: 0), control: CGPoint(x: w * 0.78, y: h * 0.1))
        p.addQuadCurve(to: CGPoint(x: w * 0.08, y: h * 0.34), control: CGPoint(x: w * 0.22, y: h * 0.1))
        p.closeSubpath()
        return p
    }

    private func renderMeteor() {
        meteorNode.run(.move(to: meteorPoint, duration: 0.14), withKey: "drift")
    }

    /// 被光弹轰退：沿弹道方向先弹开一点再滑回落点（「被击中弹开」的弹性，
    /// 与打错的猛冲形成两种一眼可分的运动语言）
    private func knockbackMeteor() {
        meteorNode.removeAction(forKey: "drift")
        let from = meteorNode.position
        let to = meteorPoint
        let dx = to.x - from.x, dy = to.y - from.y
        let len = max(sqrt(dx * dx + dy * dy), 1)
        let past = CGPoint(x: to.x + dx / len * 9, y: to.y + dy / len * 9)
        let fling = SKAction.move(to: past, duration: 0.09)
        fling.timingMode = .easeOut
        let settle = SKAction.move(to: to, duration: 0.08)
        settle.timingMode = .easeInEaseOut
        meteorNode.run(.sequence([fling, settle]), withKey: "drift")
    }

    /// 打错的猛冲：急加速直扑 + 尾焰瞬间拉长——打对/打错 0.1s 内靠运动节奏
    /// 就能分清，不用等位置变化
    private func dashMeteor() {
        meteorNode.removeAction(forKey: "drift")
        let dash = SKAction.move(to: meteorPoint, duration: 0.07)
        dash.timingMode = .easeIn
        meteorNode.run(dash, withKey: "drift")
        if let tail = meteorBody.childNode(withName: "tail") {
            tail.removeAction(forKey: "dashFlame")
            tail.run(.sequence([
                .scaleX(to: 1.6, duration: 0.06),
                .scaleX(to: 1, duration: 0.2),
            ]), withKey: "dashFlame")
        }
    }

    // MARK: 炮台与眼睛

    /// 炮管指向陨石的落点（读状态位，不追替身动画的中间帧）
    private func aimTurret() {
        let dx = meteorPoint.x - muzzlePoint.x
        let dy = meteorPoint.y - muzzlePoint.y
        turretBarrel.zRotation = atan2(dy, dx) - .pi / 2
        let len = max(sqrt(dx * dx + dy * dy), 1)
        turretBarrel.position = CGPoint(x: -30 + dx / len * 12, y: 48 + dy / len * 12)
    }

    private func recoilTurret() {
        turretBarrel.removeAction(forKey: "recoil")
        turretBarrel.run(.sequence([
            .scaleY(to: 0.7, duration: 0.045),
            .scaleY(to: 1, duration: 0.09),
        ]), withKey: "recoil")
    }

    /// 炮管热度与连击档联动：≥10 常驻亮金（火力的视觉身份），打错回冷
    private func renderTurretHeat() {
        turretBarrel.fillColor = firepowerTier >= 2 ? turretHotColor : turretCalmColor
    }

    /// 打错熄火：炮管瞬时灰掉，再由 renderTurretHeat 恢复。延迟恢复只是装饰
    /// 动作——期间任何 onCorrect 的即时 renderTurretHeat 都会覆盖成正确颜色
    private func turretMisfire() {
        turretBarrel.removeAction(forKey: "misfire")
        turretBarrel.fillColor = SKColor(white: 0.58, alpha: 1)
        turretBarrel.run(.sequence([
            .wait(forDuration: 0.3),
            .run { [weak self] in self?.renderTurretHeat() },
        ]), withKey: "misfire")
    }

    /// 瞳孔朝陨石方向微调（远=左下看，近=正视来敌）
    private func followEyes() {
        guard pupils.count == pupilHome.count else { return }
        let dx = meteorPoint.x - planetNode.position.x
        let dy = meteorPoint.y - planetNode.position.y
        let len = max(sqrt(dx * dx + dy * dy), 1)
        let ox = dx / len * 2.5, oy = dy / len * 2.5
        for (i, pupil) in pupils.enumerated() {
            pupil.position = CGPoint(x: pupilHome[i].x + ox, y: pupilHome[i].y + oy)
        }
    }

    // MARK: 光弹

    /// 炮台射击：小弹 = 每键一发的常规轰击（连击火力档升齐发数与外观）；
    /// 大弹 = 词完成的拦截弹（更粗、带脉冲、命中带冲击环；火力满档升级为
    /// 贯穿弹）。delay 弹先隐着，起飞那一刻才读陨石落点定向——替身动画的
    /// 取景，不承载任何状态（状态早在事件帧落定）
    private func fireBolt(big: Bool, tier: Int = 0, delay: TimeInterval = 0) {
        let muzzle = muzzlePoint
        let radius = big ? (tier >= 4 ? 11.0 : 8.0) : (tier >= 2 ? 6.5 : 5.0)
        let bolt = SKShapeNode(circleOfRadius: radius)
        bolt.fillColor = big
            ? SKColor(red: 1, green: 0.78, blue: 0.30, alpha: 1)
            : (tier >= 3 ? SKColor(red: 1, green: 0.70, blue: 0.22, alpha: 1)
                         : SKColor(red: 1, green: 0.85, blue: 0.4, alpha: 1))
        bolt.strokeColor = .clear
        bolt.position = muzzle
        bolt.alpha = delay > 0 ? 0 : 1   // 排队待发的弹先隐身，出膛才显形
        bolt.zPosition = 2
        addChild(bolt)
        if big {
            bolt.run(.repeatForever(.sequence([
                .scale(to: 1.25, duration: 0.08),
                .scale(to: 1, duration: 0.08),
            ])))
        }
        bolt.run(.sequence([
            .wait(forDuration: delay),
            .run { [weak self] in self?.launchBolt(bolt, big: big, tier: tier) },
        ]))
    }

    /// 出膛：按发射那一刻的陨石位置定向；火力 ≥3 档给光弹加尾焰
    private func launchBolt(_ bolt: SKNode, big: Bool, tier: Int) {
        let muzzle = muzzlePoint
        let target = meteorNode.position
        let dx = target.x - muzzle.x, dy = target.y - muzzle.y
        let len = max(sqrt(dx * dx + dy * dy), 1)
        let ux = dx / len, uy = dy / len
        bolt.alpha = 1
        bolt.position = CGPoint(x: muzzle.x + ux * 22, y: muzzle.y + uy * 22)
        if tier >= 3 {
            // 尾焰轮廓尖端朝 -x；让它拖在行进反侧需旋转 θ（-x 轴旋 θ 后指向 θ+π）
            let tail = SKShapeNode(path: Self.flamePath(tip: -20, half: 4))
            tail.fillColor = SKColor(red: 1, green: 0.80, blue: 0.35, alpha: 0.7)
            tail.strokeColor = .clear
            tail.zRotation = atan2(dy, dx)
            tail.zPosition = -1
            bolt.addChild(tail)
        }
        bolt.run(.sequence([
            .move(to: target, duration: big ? 0.09 : 0.12),
            .run { [weak self] in self?.boltFlare(at: target, big: big, tier: tier) },
            .removeFromParent(),
        ]))
    }

    /// 命中火花：小弹一点小星；大弹加一圈扩散冲击环（贯穿弹再叠震屏与双环）
    private func boltFlare(at point: CGPoint, big: Bool, tier: Int = 0) {
        burstStars(at: point, count: big ? 8 : 4, spread: big ? 30 : 14)
        guard big || tier >= 3 else { return }
        if tier >= 3, !big { screenShake(intensity: 2.5) }
        let ring = SKShapeNode(circleOfRadius: big ? 10 : 8)
        ring.strokeColor = SKColor(red: 1, green: 0.80, blue: 0.35, alpha: 0.9)
        ring.fillColor = .clear
        ring.lineWidth = 3
        ring.position = point
        ring.zPosition = 2
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 4, duration: 0.3), .fadeAlpha(to: 0, duration: 0.3)]),
            .removeFromParent(),
        ]))
        if big, tier >= 4 {
            screenShake(intensity: 5)
            burstStars(at: point, count: 6, spread: 40)
        }
    }

    // MARK: 表现钩子

    override func resetGame() {
        dist = maxDist / 2
        breakCount = 0
        shields = 3
        lastSmile = 1
        affix = .normal
        pebbles.forEach { $0.removeFromParent() }
        pebbles.removeAll()
        currentDriftInterval = driftInterval
        renderShieldState()
        removeDomeCracks()
        renderTurretHeat()
        planetMouth.path = Self.mouthPath(smile: 1)
        planetMouth.setScale(1)
        meteorNode.removeAction(forKey: "drift")
        meteorNode.position = meteorPoint
        meteorNode.isHidden = false
        aimTurret()
        followEyes()
        renderDanger()
        nextDriftAt = lastFrameTime + driftInterval
        showHint()
    }

    /// 封面姿势：陨石悬在半程、炮管瞄准、护盾图标让位——警戒中的行星
    /// （GameCoverSnapshot 离屏生成；resetGame 开局即半程，姿势与开局一致）
    override func applyCoverPose() {
        childNode(withName: "shieldIcons")?.isHidden = true
        meteorNode.isHidden = false
        meteorNode.setScale(1)
        meteorBody.setScale(1)
        meteorNode.position = meteorPoint
        GameArt.layoutWordCard(meteorCard, label: meteorLabel,
                               unit: "meteor", typed: 2, fontSize: 30,
                               height: 46, minWidth: 100)
        aimTurret()
        followEyes()
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 出生在半程：打对轰退、打错冲锋的拉锯从第一键就可见
            // （出生在 maxDist 时第一次 +1 就封顶，"轰退"永远看不见）
            dist = maxDist / 2
            meteorNode.setScale(0.4)
            meteorNode.removeAction(forKey: "spawn")
            let pop = SKAction.scale(to: 1, duration: 0.22)
            pop.timingMode = .easeInEaseOut
            meteorNode.run(pop, withKey: "spawn")
            meteorNode.isHidden = false
            aimTurret()
            followEyes()
            renderDanger()
            // 词缀与下一颗预告都在换词帧落定：巨岩/碎石把词长预告出来，
            // 金陨石是稀有惊喜，会话最后一词强制 Boss 化
            assignAffix(for: unit)
            renderNextGhost()
            if affix == .boss {
                rewardText("Boss 陨石来袭！",
                           at: CGPoint(x: size.width / 2, y: size.height * 0.72),
                           color: SKColor(red: 0.92, green: 0.38, blue: 0.30, alpha: 1),
                           fontSize: 24)
            } else {
                waveCheck()
            }
            // 新词重新给满停手宽限
            nextDriftAt = lastFrameTime + currentDriftInterval
        }
        // 陨石随打字进度缩小——"打碎它"的直观反馈（尾焰是 body 的子节点，
        // 一起缩）；词缀的岩体基础缩放在此叠乘
        let ratio = unit.isEmpty ? 1 : CGFloat(unit.count - typed) / CGFloat(unit.count)
        let bodyScale = (0.55 + 0.45 * max(ratio, 0.15)) * affixBaseScale
        meteorBody.setScale(bodyScale)

        // 词是这场戏的主角：字号给足（键帽最大 60pt，词卡必须压得住场面），
        // 例句级长词才收缩防溢出卡片
        let fontSize: CGFloat = unit.count > 14 ? 20 : (unit.count > 8 ? 25 : 30)
        GameArt.layoutWordCard(meteorCard, label: meteorLabel,
                               unit: unit, typed: typed, fontSize: fontSize,
                               height: 46, minWidth: 100)
    }

    // MARK: 词缀 · 波次 · 预告

    /// 按当前词分配词缀：Boss（会话最后一词）> 金陨石（1/8）> 按词长落
    /// 巨岩/碎石堆。换词帧调用，状态当帧落定
    private func assignAffix(for unit: String) {
        pebbles.forEach { $0.removeFromParent() }
        pebbles.removeAll()
        let isLastWord = activeEngine.map { $0.unitIndex >= $0.units.count - 1 } ?? false
        if isLastWord {
            affix = .boss
        } else if Int.random(in: 0..<8) == 0 {
            affix = .gold
        } else if unit.count >= 8 {
            affix = .boulder
        } else if unit.count <= 3 {
            affix = .cluster
        } else {
            affix = .normal
        }
        switch affix {
        case .gold:
            meteorBody.fillColor = SKColor(red: 1.0, green: 0.80, blue: 0.28, alpha: 1)
            meteorBody.strokeColor = SKColor(red: 0.85, green: 0.62, blue: 0.14, alpha: 1)
        case .boulder:
            meteorBody.fillColor = SKColor(red: 0.45, green: 0.36, blue: 0.31, alpha: 1)
            meteorBody.strokeColor = SKColor(red: 0.32, green: 0.25, blue: 0.21, alpha: 1)
        case .boss:
            meteorBody.fillColor = SKColor(red: 0.38, green: 0.30, blue: 0.34, alpha: 1)
            meteorBody.strokeColor = SKColor(red: 0.80, green: 0.32, blue: 0.28, alpha: 1)
        case .cluster:
            meteorBody.fillColor = SKColor(red: 0.55, green: 0.45, blue: 0.38, alpha: 1)
            meteorBody.strokeColor = SKColor(red: 0.40, green: 0.32, blue: 0.27, alpha: 1)
            // 碎石挂在 meteorNode（不随岩体逐键缩放），每打对一键崩一块
            for (dx, dy, r) in [(-30.0, 16.0, 9.0), (26.0, -8.0, 8.0), (8.0, -27.0, 7.0)] {
                let pebble = SKShapeNode(path: Self.rockPath(radius: r))
                pebble.fillColor = meteorBody.fillColor
                pebble.strokeColor = meteorBody.strokeColor
                pebble.lineWidth = 2
                pebble.position = CGPoint(x: dx, y: dy)
                pebble.zPosition = -1
                meteorNode.addChild(pebble)
                pebbles.append(pebble)
            }
        case .normal:
            meteorBody.fillColor = SKColor(red: 0.52, green: 0.42, blue: 0.36, alpha: 1)
            meteorBody.strokeColor = SKColor(red: 0.38, green: 0.30, blue: 0.25, alpha: 1)
        }
    }

    /// 下一颗陨石的远方预告：剪影大小随词长（巨岩/碎石提前可见），只给
    /// 形状不给词面——制造「下一颗已经在路上」的连续紧迫感，又不剧透
    /// 单词（听写模式下词面更不能提前上屏）
    private func renderNextGhost() {
        guard let engine = activeEngine, engine.unitIndex + 1 < engine.units.count else {
            nextGhost.removeAction(forKey: "ghostIn")
            nextGhost.run(.fadeAlpha(to: 0, duration: 0.3))
            return
        }
        let next = engine.units[engine.unitIndex + 1]
        let scale: CGFloat = next.count >= 8 ? 1.15 : (next.count <= 3 ? 0.62 : 0.88)
        nextGhost.setScale(scale)
        nextGhost.position = ghostPoint
        nextGhost.removeAction(forKey: "ghostIn")
        nextGhost.run(.group([
            .fadeAlpha(to: 0.42, duration: 0.45),
            .sequence([.scale(to: scale * 1.1, duration: 0.22), .scale(to: scale, duration: 0.22)]),
        ]), withKey: "ghostIn")
    }

    /// 预告剪影的位置：轨迹远端上方的天空，与陨石的最远退位点错开
    private var ghostPoint: CGPoint {
        CGPoint(x: size.width * 0.10 + 26, y: size.height * 0.62 + 64)
    }

    private func buildNextGhost() {
        nextGhost.name = "nextGhost"
        let body = SKShapeNode(path: Self.rockPath(radius: 26))
        body.fillColor = SKColor(red: 0.30, green: 0.28, blue: 0.42, alpha: 1)
        body.strokeColor = SKColor(white: 1, alpha: 0.3)
        body.lineWidth = 2
        nextGhost.addChild(body)
        nextGhost.zPosition = -3
        nextGhost.alpha = 0
        addChild(nextGhost)
    }

    /// 波次结构：会话词表三等分，波界换词时护盾充回 + 波次横幅——一局
    /// 有了「渐强 → 高潮 → 落幕」的心理节拍，护盾也从假资源变成波间资源。
    /// 词表太短（<6 词）不分波
    private func waveCheck() {
        guard let engine = activeEngine, engine.units.count >= 6 else { return }
        let n = engine.units.count
        guard engine.unitIndex == n / 3 || engine.unitIndex == 2 * n / 3 else { return }
        shields = 3
        renderShieldState()
        removeDomeCracks()
        rewardText(engine.unitIndex == n / 3 ? "第 2 波来袭！" : "第 3 波来袭！",
                   at: CGPoint(x: size.width / 2, y: size.height * 0.72),
                   color: SKColor(red: 1.0, green: 0.62, blue: 0.18, alpha: 1),
                   fontSize: 22)
        SoundEngine.shared.play(.comboMilestone)
    }

    override func onCorrect() {
        dist = min(dist + 1, maxDist)
        knockbackMeteor()
        renderPlanetFace()
        renderDanger()
        aimTurret()
        followEyes()
        renderTurretHeat()
        meteorNode.run(.sequence([.scale(to: 1.06, duration: 0.05), .scale(to: 1, duration: 0.07)]),
                       withKey: "hit")
        SoundEngine.shared.play(.laserShot)
        // 连击火力：档位越高齐发越多；排队弹错 70ms 起飞，读的是起飞那一刻
        // 的陨石位置（launchBolt 内取景）
        let tier = firepowerTier
        fireBolt(big: false, tier: tier)
        if tier >= 1 { fireBolt(big: false, tier: tier, delay: 0.07) }
        if tier >= 2 { fireBolt(big: false, tier: tier, delay: 0.14) }
        recoilTurret()
        // 碎石堆：每打对一键崩掉一块小石（「削石」的直观反馈；弹走的小石
        // 是替身动画，不承载状态）
        if let pebble = pebbles.popLast() {
            let world = CGPoint(x: meteorNode.position.x + pebble.position.x,
                                y: meteorNode.position.y + pebble.position.y)
            let fill = pebble.fillColor
            pebble.removeFromParent()
            let chip = SKShapeNode(path: Self.rockPath(radius: 8))
            chip.fillColor = fill
            chip.strokeColor = .clear
            chip.position = world
            chip.zPosition = -1
            addChild(chip)
            let angle = CGFloat.random(in: 0...(2 * .pi))
            chip.run(.sequence([
                .group([.moveBy(x: cos(angle) * 44, y: sin(angle) * 44 - 14, duration: 0.32),
                        .rotate(byAngle: 1.4, duration: 0.32),
                        .fadeAlpha(to: 0, duration: 0.32)]),
                .removeFromParent(),
            ]))
        }
        // 连击喝彩（每 5 连击的角色头顶徽章）：补上缺口——「×2/×3」倍率到档
        // 在这个场景此前完全无播报
        comboShout(streak: streak, at: meteorNode.position)
    }

    override func onWrong() {
        dist = max(dist - 2, 0)
        dashMeteor()
        renderPlanetFace()
        renderDanger()
        aimTurret()
        followEyes()
        renderTurretHeat()
        turretMisfire()
        shakeNode(meteorNode, amplitude: 6)
        checkImpact()
    }

    /// 陨石贴脸：撞护罩 → 弹回半程、扣盾；盾空了当场充回（不判负）。
    /// 每次撞击都有可感知的后果：护罩涟漪 + 行星吓懵 0.8s；碎盾那一下再加
    /// 红闪 + 穹顶裂纹（保留到本词打完）——恐惧感来自演出，不来自判负
    private func checkImpact() {
        guard dist <= 0 else { return }
        let hitPoint = meteorNode.position
        dist = maxDist / 2
        renderMeteor()
        aimTurret()
        followEyes()
        // 巨岩/Boss 质量更大：一撞扣 2 格护盾
        let damage = affix == .boulder || affix == .boss ? 2 : 1
        shields = max(shields - damage, 0)
        let depleted = shields == 0
        if depleted { shields = 3 }   // 状态当场充回；碎盾演出只是装饰
        renderShieldState()
        squashPulse(childNode(withName: "shieldIcons") ?? SKNode(), amount: 0.2, withKey: "shieldPulse")
        SoundEngine.shared.play(.shieldImpact)
        shieldRipple()
        burstStars(at: hitPoint, count: depleted ? 16 : 10)
        planetNode.run(.sequence([
            .moveBy(x: 5, y: 0, duration: 0.05),
            .moveBy(x: -10, y: 0, duration: 0.08),
            .moveBy(x: 5, y: 0, duration: 0.05),
        ]))
        // 吓懵：dist 已弹回半程，惊恐 O 型嘴定格 0.8s 再回到状态脸
        // （装饰动作；期间任何按键的 renderPlanetFace 都会即时纠正）
        lastSmile = -1
        planetMouth.path = Self.mouthPath(smile: -1)
        planetMouth.run(.sequence([
            .wait(forDuration: 0.8),
            .run { [weak self] in self?.renderPlanetFace() },
        ]), withKey: "dizzy")
        if depleted {
            // 碎盾充回：本个护盾周期的裂纹清场（满盾 = 干净护罩），
            // 红闪 + 撞击播报给足后果演出
            removeDomeCracks()
            flash(SKColor(red: 0.95, green: 0.35, blue: 0.30, alpha: 1), peak: 0.14, duration: 0.4)
            rewardText("陨石撞上了！",
                       at: CGPoint(x: domeCenter.x, y: domeCenter.y + domeRadius + 34),
                       color: SKColor(red: 0.92, green: 0.35, blue: 0.28, alpha: 1),
                       fontSize: 20)
        } else {
            // 掉盾留痕：熄段闪烁一下，裂纹在本个护盾周期内累积——护罩记得
            // 每一次撞击，直到充回才修复
            if shields < domeSegments.count {
                domeSegments[shields].run(.sequence([
                    .fadeAlpha(to: 0.25, duration: 0.07),
                    .fadeAlpha(to: 1, duration: 0.15),
                ]), withKey: "segFlicker")
            }
            addDomeCrack(along: hitPoint)
        }
    }

    /// 护罩受击涟漪：贴着穹顶的一圈光环放大淡出（护罩「吸收了这一撞」）
    private func shieldRipple() {
        let ring = SKShapeNode(circleOfRadius: domeRadius)
        ring.fillColor = SKColor(red: 0.62, green: 0.66, blue: 0.98, alpha: 0.16)
        ring.strokeColor = SKColor(red: 0.75, green: 0.80, blue: 1, alpha: 0.9)
        ring.lineWidth = 4
        ring.position = domeCenter
        ring.zPosition = 0
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 1.09, duration: 0.3), .fadeAlpha(to: 0, duration: 0.3)]),
            .removeFromParent(),
        ]))
    }

    // MARK: 掉盾裂纹

    /// 从撞点沿护罩面放射的裂纹。每次掉盾追加一道、在本个护盾周期内累积
    /// （充回时清场）——护罩记得每一次撞击，世界不再失忆
    private func addDomeCrack(along hitPoint: CGPoint) {
        let c = domeCenter
        let dx = hitPoint.x - c.x, dy = hitPoint.y - c.y
        let len = max(sqrt(dx * dx + dy * dy), 1)
        let ux = dx / len, uy = dy / len   // 撞点的径向朝外单位向量
        // 局部坐标（+x = 径向朝外，+y = 切向）：主裂朝星球内侧劈，两条分叉
        // 沿护罩面向两侧撇——玻璃受击的放射纹
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: hitPoint.x + ux * x - uy * y, y: hitPoint.y + uy * x + ux * y)
        }
        let path = CGMutablePath()
        path.move(to: pt(2, 0)); path.addLine(to: pt(-13, 5)); path.addLine(to: pt(-26, -2))
        path.move(to: pt(0, 0)); path.addLine(to: pt(-6, 13)); path.addLine(to: pt(-15, 19))
        path.move(to: pt(0, 0)); path.addLine(to: pt(-4, -12)); path.addLine(to: pt(-11, -18))
        let crack = SKShapeNode(path: path)
        crack.strokeColor = SKColor(white: 1, alpha: 0.85)
        crack.lineWidth = 2
        crack.lineCap = .round
        crack.zPosition = 1
        crack.name = "domeCrack"
        addChild(crack)
    }

    private func removeDomeCracks() {
        children.filter { $0.name == "domeCrack" }.forEach { $0.removeFromParent() }
    }

    override func onUnitCompleted() {
        breakCount += 1
        rewardText("+1", at: CGPoint(x: meteorNode.position.x, y: meteorNode.position.y + 90), fontSize: 22)
        screenShake(intensity: 4)
        // 行星欢呼：词完成的一次性小跳（挂在 planetNode，与 planetFloat 的
        // 待机呼吸分属两层；与受击震动同为瞬时 move，叠帧无害）
        planetNode.removeAction(forKey: "cheer")
        planetNode.run(.sequence([
            .moveBy(x: 0, y: 8, duration: 0.12),
            .moveBy(x: 0, y: -8, duration: 0.16),
        ]), withKey: "cheer")
        // 拦截弹：炮台补一发大的——打得好时陨石碎在中远端，光靠原地爆裂
        // 没有「星球主动拦下来」的因果
        let hitPoint = meteorNode.position
        let farKill = dist >= maxDist / 2
        fireBolt(big: farKill, tier: firepowerTier)
        recoilTurret()
        // 金陨石：稀有击碎的额外表现分（走 scoreBonus 通道，不碰统一记分公式）
        if affix == .gold, let engine = activeEngine {
            let len = engine.units[max(engine.unitIndex - 1, 0)].count
            let bonus = 10 * max(len, 1)
            scoreBonus(bonus)
            rewardText("金陨石 +\(bonus)！",
                       at: CGPoint(x: hitPoint.x, y: hitPoint.y + 48),
                       color: SKColor(red: 1.0, green: 0.78, blue: 0.20, alpha: 1),
                       fontSize: 18)
        }
        // 局内渐强：每击碎 3 颗，漂移间隔收紧 0.5s（下限 3.5s）——不依赖
        // 课程档位，一局内部自然「越来越紧张」
        if breakCount % 3 == 0 {
            currentDriftInterval = max(driftInterval - 0.5 * Double(breakCount / 3), 3.5)
        }
        // 真身立即藏起（新陨石由 renderUnit(isNew:) 弹出），碎片替身负责余韵
        meteorNode.isHidden = true
        for _ in 0..<7 {
            let chip = SKShapeNode(path: Self.rockPath(radius: CGFloat.random(in: 5...10)))
            chip.fillColor = meteorBody.fillColor
            chip.strokeColor = .clear
            chip.position = hitPoint
            chip.zPosition = -1
            addChild(chip)
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let dest = CGPoint(x: chip.position.x + cos(angle) * 70,
                               y: chip.position.y + sin(angle) * 70)
            chip.run(.sequence([
                .group([.move(to: dest, duration: 0.4), .rotate(byAngle: 2, duration: 0.4),
                        .fadeAlpha(to: 0, duration: 0.4)]),
                .removeFromParent(),
            ]))
        }
        burstStars(at: hitPoint, count: farKill ? 14 : 10)
        hideHint()
    }

    /// 词完成得分飘字从陨石碎裂点起飞（基类在 onUnitCompleted 之后调用，
    /// 此刻真身刚藏起、位置未变）——「敲完词 → 碎 → 涨分」同一条因果链
    override var wordScoreAnchor: CGPoint { meteorNode.position }

    /// 结算层徽标：击碎几颗是本局的招牌成绩（常驻计数胶囊已退役）
    override var sessionBadge: (icon: String, text: String)? {
        (icon: "sparkles", text: "击碎 \(breakCount) 颗陨石")
    }

    override func onSessionCompleted() {
        nextGhost.removeAction(forKey: "ghostIn")
        nextGhost.run(.fadeAlpha(to: 0, duration: 0.3))
    }

    override func celebrationText() -> String { "🛡️ 星球安全！" }

    // MARK: 玩法提示

    /// 首词规则提示：一行字讲清核心循环，打完第一个词即退场
    private func showHint() {
        childNode(withName: "howHint")?.removeFromParent()
        let hint = SKLabelNode(text: "打对的键会把陨石轰退；打错它会猛冲过来！")
        hint.fontName = GameArt.cjkRoundedFontName
        hint.fontSize = 14
        hint.fontColor = SKColor(white: 1, alpha: 0.62)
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

    // MARK: 自主漂移（W4+ 课程开启）

    /// 停手压力：每 driftInterval 秒陨石自己逼近一格。update 只在场景运行时
    /// 被调（练习场失焦/结算时 isPaused，漂移自然冻结）；长时间停滞后重新
    /// 计时，不把欠下的距离一次性补齐
    override func update(_ currentTime: TimeInterval) {
        super.update(currentTime)
        lastFrameTime = currentTime
        // 险情心跳：按拍驱动（场景失焦/结算被暂停时 update 不跑，心跳冻结）
        if dangerActive, !finished, !meteorNode.isHidden, currentTime >= nextHeartbeatAt {
            nextHeartbeatAt = currentTime + 0.9
            SoundEngine.shared.play(.heartbeat)
        }
        guard driftEnabled || affix == .boss, !finished, !meteorNode.isHidden else { return }
        guard currentTime >= nextDriftAt else { return }
        if currentTime - nextDriftAt > currentDriftInterval * 2 {
            nextDriftAt = currentTime + currentDriftInterval
            return
        }
        nextDriftAt = currentTime + currentDriftInterval
        creep()
    }

    /// 缓慢逼近一格：与轰退（弹开）/猛冲（急扑）不同的第三种运动节奏——「漂」
    private func creep() {
        dist = max(dist - 1, 0)
        meteorNode.removeAction(forKey: "drift")
        let creep = SKAction.move(to: meteorPoint, duration: 0.5)
        creep.timingMode = .easeInEaseOut
        meteorNode.run(creep, withKey: "drift")
        renderPlanetFace()
        renderDanger()
        aimTurret()
        followEyes()
        checkImpact()
    }
}
