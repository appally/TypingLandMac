import Foundation
import SpriteKit
import TypingLandCore

/// 「打地鼠」：地鼠举着当前词从草地洞口弹出，打对一键锤子敲一下，
/// 打完整词地鼠缩回洞里；打错地鼠左右扭动嘲笑。
final class WhackMolesScene: TypingGameScene {

    private var moleNode = SKNode()
    private var moleBody = SKShapeNode()
    private var wordLabel = SKLabelNode(text: "")
    private var bubbleNode = SKShapeNode()
    private var hammerNode = SKNode()
    /// 击破计数胶囊（裸数字没有语义，统一用「敲掉 N」）
    private var scorePill = SKShapeNode()
    private var scoreLabel = SKLabelNode(text: "敲掉 0")

    private var caughtCount = 0
    private var currentHoleIndex = 1

    private var holePoints: [CGPoint] {
        [0.22, 0.5, 0.78].map { CGPoint(x: size.width * $0, y: size.height * 0.24) }
    }

    override init(size: CGSize) {
        super.init(size: size)
        // 天空 = 场景底色（任何窗口比例下都严丝合缝）；草地是全宽底部锚定矩形，resize 时重建。
        // 旧实现用一块"天空色板"节点挂在上 42%，但场景是 .resizeFill（实际尺寸 ≠ 780×360
        // 设计稿），didChangeSize 只补位置不补尺寸，结果渲染成悬在场景中部的漂浮大板。
        backgroundColor = SKColor(red: 0.78, green: 0.91, blue: 0.99, alpha: 1)
        buildField()
        buildMole()
        buildHammer()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        layoutGround()
        layoutHoles()
        moleNode.position = holePoints[currentHoleIndex]
        scorePill.position = CGPoint(x: 66, y: size.height - 42)
        scoreLabel.position = scorePill.position
    }

    // MARK: 场景

    private func buildField() {
        layoutGround()
        layoutHoles()

        // 击破计数：胶囊底 + 带标签文字（与武士刀「击破 N」同一套表达）
        let (pill, label) = makeScorePill(label: "敲掉",
                                          fill: SKColor(red: 0.96, green: 0.99, blue: 0.92, alpha: 0.9),
                                          border: SKColor(red: 0.45, green: 0.62, blue: 0.30, alpha: 1),
                                          textColor: SKColor(red: 0.25, green: 0.35, blue: 0.15, alpha: 1))
        scorePill = pill
        scoreLabel = label
        scorePill.position = CGPoint(x: 66, y: size.height - 42)
        scorePill.name = "score"
        addChild(scorePill)
        scoreLabel.position = scorePill.position
        addChild(scoreLabel)
    }

    /// 草地：全宽 + 底部锚定（中心在 0.28h、高 0.56h → 恰好铺满下沿到 0.56h），放大 20% 防边缘露缝
    private func layoutGround() {
        childNode(withName: "ground")?.removeFromParent()
        let ground = SKShapeNode(rectOf: CGSize(width: max(size.width * 1.2, 800),
                                                height: size.height * 0.56))
        ground.fillColor = SKColor(red: 0.68, green: 0.87, blue: 0.55, alpha: 1)
        ground.strokeColor = .clear
        ground.name = "ground"
        ground.zPosition = -1
        ground.position = CGPoint(x: size.width / 2, y: size.height * 0.28)
        addChild(ground)
    }

    private func layoutHoles() {
        enumerateChildNodes(withName: "//hole*") { node, _ in node.removeFromParent() }
        for (i, point) in holePoints.enumerated() {
            let hole = SKShapeNode(ellipseOf: CGSize(width: 110, height: 34))
            hole.fillColor = SKColor(red: 0.32, green: 0.22, blue: 0.12, alpha: 1)
            hole.strokeColor = SKColor(red: 0.45, green: 0.32, blue: 0.18, alpha: 1)
            hole.lineWidth = 4
            hole.position = point
            hole.zPosition = 2
            hole.name = "hole\(i)"
            addChild(hole)
        }
    }

    private func buildMole() {
        // 身体（半圆丘形，用椭圆近似）
        moleBody = SKShapeNode(ellipseOf: CGSize(width: 84, height: 96))
        moleBody.fillColor = SKColor(red: 0.62, green: 0.44, blue: 0.28, alpha: 1)
        moleBody.strokeColor = SKColor(red: 0.45, green: 0.30, blue: 0.16, alpha: 1)
        moleBody.lineWidth = 3
        moleBody.zPosition = 3
        moleNode.addChild(moleBody)

        // 鼻子 + 眼睛
        let snout = SKShapeNode(ellipseOf: CGSize(width: 26, height: 18))
        snout.fillColor = SKColor(red: 0.88, green: 0.64, blue: 0.50, alpha: 1)
        snout.strokeColor = .clear
        snout.position = CGPoint(x: 0, y: -6)
        snout.zPosition = 4
        moleNode.addChild(snout)
        for dx in [-16.0, 16.0] {
            let eye = SKShapeNode(circleOfRadius: 5)
            eye.fillColor = .black
            eye.strokeColor = .clear
            eye.position = CGPoint(x: dx, y: 20)
            eye.zPosition = 4
            moleNode.addChild(eye)
        }
        // 胡须
        for (dx, dy) in [(-24.0, -4.0), (24.0, -4.0)] {
            let whisker = SKShapeNode(rectOf: CGSize(width: 18, height: 2.5), cornerRadius: 1)
            whisker.fillColor = SKColor(white: 0.95, alpha: 0.8)
            whisker.strokeColor = .clear
            whisker.position = CGPoint(x: dx, y: dy)
            whisker.zPosition = 4
            moleNode.addChild(whisker)
        }

        // 词气泡（挂在头顶）
        bubbleNode = SKShapeNode(rectOf: CGSize(width: 190, height: 48), cornerRadius: 14)
        bubbleNode.fillColor = .white
        bubbleNode.strokeColor = SKColor(red: 0.80, green: 0.80, blue: 0.82, alpha: 1)
        bubbleNode.lineWidth = 2
        bubbleNode.position = CGPoint(x: 0, y: 92)
        bubbleNode.zPosition = 5
        moleNode.addChild(bubbleNode)

        wordLabel.fontName = "HelveticaNeue-Bold"
        wordLabel.fontColor = SKColor(white: 0.15, alpha: 1)
        wordLabel.verticalAlignmentMode = .center
        wordLabel.position = bubbleNode.position
        wordLabel.zPosition = 6
        moleNode.addChild(wordLabel)

        moleNode.position = holePoints[currentHoleIndex]
        moleNode.isHidden = true
        addChild(moleNode)
    }

    private func buildHammer() {
        let handle = SKShapeNode(rectOf: CGSize(width: 10, height: 58), cornerRadius: 5)
        handle.fillColor = SKColor(red: 0.72, green: 0.50, blue: 0.26, alpha: 1)
        handle.strokeColor = .clear
        handle.position = CGPoint(x: 0, y: 0)
        hammerNode.addChild(handle)
        let head = SKShapeNode(rectOf: CGSize(width: 46, height: 26), cornerRadius: 8)
        head.fillColor = SKColor(white: 0.75, alpha: 1)
        head.strokeColor = SKColor(white: 0.45, alpha: 1)
        head.lineWidth = 2
        head.position = CGPoint(x: 0, y: 34)
        hammerNode.addChild(head)
        hammerNode.zPosition = 8
        hammerNode.isHidden = true
        addChild(hammerNode)
    }

    // MARK: 表现钩子

    #if DEBUG
    /// 竞态压力测试探针：主体是否处于"该出现却消失"的状态
    var moleHiddenForTest: Bool { moleNode.isHidden }
    var moleAlphaForTest: CGFloat { moleNode.alpha }
    var moleScaleForTest: CGFloat { moleNode.xScale }
    var scoreTextForTest: String { scoreLabel.text ?? "?" }
    /// 节点动作推进探针（离屏渲染器验证用）
    func runNodeWaitProbe(_ done: @escaping () -> Void) {
        probeDone = done
        moleNode.run(.sequence([
            .wait(forDuration: 0.2),
            .run { [weak self] in self?.probeDone?() },
        ]), withKey: "probe")
    }
    private var probeDone: (() -> Void)?
    #endif


    override func resetGame() {
        caughtCount = 0
        scoreLabel.text = "敲掉 0"
        moleNode.isHidden = true
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 缩回表演由替身完成（见 onUnitCompleted），真身没有残留动画需要取消
            moleNode.alpha = 1
            // 换个洞口弹出
            let next = (0..<holePoints.count).filter { $0 != currentHoleIndex }.randomElement() ?? 0
            currentHoleIndex = next
            moleNode.position = holePoints[next]
            moleNode.isHidden = false
            moleNode.setScale(0.3)
            moleNode.alpha = 0.4
            let rise = SKAction.group([
                .scale(to: 1.0, duration: 0.22),
                .fadeAlpha(to: 1.0, duration: 0.22),
            ])
            moleNode.run(rise)
            dirtPuff(at: CGPoint(x: moleNode.position.x, y: moleNode.position.y - 6))
        }
        wordLabel.attributedText = styled(unit: unit, typed: typed,
                                          fontSize: unit.count > 10 ? 20 : 26)
    }

    /// 出洞扬尘：新洞口先冒一撮土，孩子的视线跟着土走，不用满场找词
    private func dirtPuff(at point: CGPoint) {
        for dx in [-20.0, 0, 20.0] {
            let d = SKShapeNode(circleOfRadius: CGFloat.random(in: 4...7))
            d.fillColor = SKColor(red: 0.45, green: 0.32, blue: 0.18, alpha: 0.75)
            d.strokeColor = .clear
            d.position = CGPoint(x: point.x + dx, y: point.y)
            d.zPosition = 1.5
            addChild(d)
            d.run(.sequence([
                .group([.moveBy(x: dx * 1.2, y: CGFloat.random(in: 8...18), duration: 0.3),
                        .fadeAlpha(to: 0, duration: 0.3)]),
                .removeFromParent(),
            ]))
        }
    }

    override func onCorrect() {
        // 锤子落到地鼠头顶敲一下，地鼠被压扁一点
        hammerNode.isHidden = false
        hammerNode.position = CGPoint(x: moleNode.position.x, y: moleNode.position.y + 120)
        hammerNode.zRotation = 0.9
        // 加 key 让新一轮敲击取代上一轮：否则连打时旧动画的终点 isHidden=true
        // 会在新一轮挥锤中途把锤子藏掉（同类竞态的轻量版）
        hammerNode.removeAction(forKey: "bonk")
        let bonk = SKAction.sequence([
            .group([.moveBy(x: 0, y: -46, duration: 0.08),
                    .rotate(toAngle: 0.15, duration: 0.08)]),
            .wait(forDuration: 0.08),
            .moveBy(x: 0, y: 46, duration: 0.12),
            .run { [hammerNode] in hammerNode.isHidden = true },
        ])
        hammerNode.run(bonk, withKey: "bonk")

        moleNode.removeAction(forKey: "squash")
        let squash = SKAction.sequence([
            .scaleX(to: 1.15, duration: 0.06),
            .scaleX(to: 1.0, duration: 0.1),
        ])
        moleNode.run(squash, withKey: "squash")
    }

    override func onWrong() {
        shakeNode(moleNode, amplitude: 10)
    }

    override func onUnitCompleted() {
        caughtCount += 1
        scoreLabel.text = "敲掉 \(caughtCount)"
        burstStars(at: moleNode.position, count: 12)
        // 缩回表演交给一次性替身，真身立即隐藏。旧实现把 isHidden=true 挂在缩回
        // 动画的终点回调里，与延迟 0.35s 的新词弹出赛跑——真机上发生过终点回调
        // 晚于弹出执行（渲染冻结恢复/掉帧/事件排队等时序交错），把刚弹出的地鼠
        // 永久藏掉（表现为"该出地鼠了但洞是空的"）。真身可见性不再依赖任何动画
        // 终态后，这类竞态整类消除（接苹果/打气球/武士刀本就是此模式）
        duckAwayGhost()
        moleNode.isHidden = true
    }

    /// 替身地鼠在原地演完缩回再自删；与真身状态完全无关
    private func duckAwayGhost() {
        guard let ghost = moleNode.copy() as? SKNode else { return }
        ghost.zPosition = moleNode.zPosition
        addChild(ghost)
        ghost.run(.sequence([
            .group([.scale(to: 0.3, duration: 0.22), .fadeAlpha(to: 0, duration: 0.22)]),
            .removeFromParent(),
        ]))
    }
}
