import Foundation
import SpriteKit
import TypeStarCore

/// 「打气球」：气球带着当前词升空，打对一键充气变大一分，
/// 打完整词气球爆裂成碎片；打错气球晃动着往下坠一点。
final class BalloonsScene: TypingGameScene {

    private var balloonNode = SKNode()
    private var balloonBody = SKShapeNode()
    private var balloonPill = SKShapeNode()
    private var balloonLabel = SKLabelNode(text: "")
    private var stringNode = SKShapeNode()
    private var poppedCount = 0
    /// 爆掉计数胶囊（裸数字没有语义）
    private var poppedPill = SKShapeNode()
    private var poppedLabel = SKLabelNode(text: "爆掉 0")
    /// 上一个气球配色下标（换色去重：连续两个同色气球像没换过）
    private var lastColorIndex = -1

    private var balloonPoint: CGPoint { CGPoint(x: size.width * 0.5, y: size.height * 0.58) }

    /// 气球配色（随机轮换）
    private let palette: [SKColor] = [
        SKColor(red: 0.92, green: 0.32, blue: 0.30, alpha: 1),
        SKColor(red: 0.98, green: 0.66, blue: 0.20, alpha: 1),
        SKColor(red: 0.36, green: 0.62, blue: 0.94, alpha: 1),
        SKColor(red: 0.58, green: 0.40, blue: 0.86, alpha: 1),
        SKColor(red: 0.30, green: 0.72, blue: 0.52, alpha: 1),
    ]

    override init(size: CGSize) {
        super.init(size: size)
        buildSky()
        buildBalloon()
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    override func didChangeSize(_ oldSize: CGSize) {
        poppedPill.position = CGPoint(x: 66, y: size.height - 42)
        poppedLabel.position = poppedPill.position
        balloonNode.position = balloonPoint
    }

    // MARK: 场景

    private func buildSky() {
        // 漂浮的远气球（装饰）
        for i in 0..<4 {
            let deco = SKShapeNode(ellipseOf: CGSize(width: 34, height: 42))
            deco.fillColor = palette[i % palette.count].withAlphaComponent(0.35)
            deco.strokeColor = .clear
            deco.position = CGPoint(x: size.width * (0.12 + 0.25 * CGFloat(i)),
                                    y: size.height * 0.22)
            let float = SKAction.sequence([
                .moveBy(x: 0, y: 18, duration: 3 + TimeInterval(i)),
                .moveBy(x: 0, y: -18, duration: 3 + TimeInterval(i)),
            ])
            deco.run(.repeatForever(float))
            addChild(deco)
        }

        // 爆掉计数：胶囊底 + 带标签文字（与「击破 N」「敲掉 N」同一套表达）
        let (pill, label) = makeScorePill(label: "爆掉",
                                          fill: SKColor(white: 1, alpha: 0.75),
                                          border: SKColor(red: 0.80, green: 0.80, blue: 0.82, alpha: 1),
                                          textColor: SKColor(white: 0.25, alpha: 1))
        poppedPill = pill
        poppedLabel = label
        poppedPill.position = CGPoint(x: 66, y: size.height - 42)
        addChild(poppedPill)
        poppedLabel.position = poppedPill.position
        addChild(poppedLabel)
    }

    private func buildBalloon() {
        balloonBody = SKShapeNode(ellipseOf: CGSize(width: 132, height: 158))
        balloonBody.strokeColor = SKColor(white: 1.0, alpha: 0.55)
        balloonBody.lineWidth = 3
        balloonNode.addChild(balloonBody)

        // 气球结
        let knot = SKShapeNode(rectOf: CGSize(width: 12, height: 8), cornerRadius: 2)
        knot.fillColor = SKColor(white: 1.0, alpha: 0.6)
        knot.strokeColor = .clear
        knot.position = CGPoint(x: 0, y: -82)
        balloonNode.addChild(knot)

        // 线
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -84))
        path.addQuadCurve(to: CGPoint(x: 0, y: -130), control: CGPoint(x: 14, y: -108))
        stringNode = SKShapeNode(path: path)
        stringNode.strokeColor = SKColor(white: 0.35, alpha: 0.7)
        stringNode.lineWidth = 2
        balloonNode.addChild(stringNode)

        balloonPill = SKShapeNode(rectOf: CGSize(width: 86, height: 34), cornerRadius: 12)
        balloonPill.fillColor = SKColor(red: 0.10, green: 0.10, blue: 0.14, alpha: 0.60)
        balloonPill.strokeColor = SKColor(white: 1.0, alpha: 0.22)
        balloonPill.lineWidth = 1
        balloonPill.position = CGPoint(x: 0, y: 0)
        balloonPill.zPosition = 1.9
        balloonNode.addChild(balloonPill)

        balloonLabel.fontName = "HelveticaNeue-Bold"
        balloonLabel.verticalAlignmentMode = .center
        balloonLabel.zPosition = 2
        balloonNode.addChild(balloonLabel)

        balloonNode.position = balloonPoint
        balloonNode.isHidden = true
        addChild(balloonNode)

        // 缓慢漂移
        let drift = SKAction.sequence([
            .moveBy(x: 12, y: 8, duration: 2.2),
            .moveBy(x: -12, y: -8, duration: 2.2),
        ])
        balloonNode.run(.repeatForever(drift), withKey: "drift")
    }

    // MARK: 表现钩子


    #if DEBUG
    var balloonHiddenForTest: Bool { balloonNode.isHidden }
    #endif


    override func resetGame() {
        poppedCount = 0
        poppedLabel.text = "爆掉 0"
        lastColorIndex = -1
        balloonNode.isHidden = true
    }

    override func renderUnit(_ unit: String, typed: Int, isNew: Bool) {
        if isNew {
            // 换色不与上一个重复：连着两个同色气球看起来像"没换"
            var next = lastColorIndex
            while next == lastColorIndex {
                next = Int.random(in: 0..<palette.count)
            }
            lastColorIndex = next
            balloonBody.fillColor = palette[next]
            balloonNode.isHidden = false
            balloonNode.position = CGPoint(x: balloonPoint.x, y: -100)
            balloonNode.setScale(0.5)
            let rise = SKAction.group([
                .move(to: balloonPoint, duration: 0.4),
                .scale(to: 1.0, duration: 0.4),
            ])
            rise.timingMode = .easeOut
            balloonNode.run(rise)
        }
        let fontSize: CGFloat = unit.count > 11 ? 16 : (unit.count > 7 ? 21 : 26)
        let pillW = max(80, CGFloat(unit.count) * (fontSize * 0.62) + 24)
        balloonPill.path = CGPath(roundedRect: CGRect(x: -pillW/2, y: -17, width: pillW, height: 34), cornerWidth: 12, cornerHeight: 12, transform: nil)
        balloonLabel.attributedText = outlined(styled(unit: unit, typed: typed, fontSize: fontSize))
        // 随进度充气
        let inflate = 1.0 + CGFloat(typed) * 0.05
        balloonNode.removeAction(forKey: "inflate")
        balloonNode.run(.scale(to: inflate, duration: 0.12), withKey: "inflate")
    }

    private func outlined(_ source: NSAttributedString) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: source)
        let full = NSRange(location: 0, length: out.length)
        out.addAttribute(.strokeWidth, value: -3.0, range: full)
        out.addAttribute(.strokeColor, value: SKColor(red: 0.12, green: 0.12, blue: 0.16, alpha: 0.9), range: full)
        return out
    }

    override func onCorrect() {
        // 充气脉冲：相对当前 scale 的呼吸感，不能用绝对 scale——
        // 那会把 renderUnit 里按进度充起来的气球打回 1.0，充气进度直接丢失
        balloonNode.removeAction(forKey: "pulse")
        let base = balloonNode.xScale
        let pulse = SKAction.sequence([
            .scale(to: base * 1.06, duration: 0.06),
            .scale(to: base, duration: 0.08),
        ])
        balloonNode.run(pulse, withKey: "pulse")
    }

    override func onWrong() {
        // 晃动 + 沉一下再浮回（必须回正：moveBy 不回正的话，同词内打错多次
        // 气球会一路坠出场景底部）
        let wobble = SKAction.sequence([
            .rotate(toAngle: 0.12, duration: 0.08),
            .rotate(toAngle: -0.12, duration: 0.1),
            .rotate(toAngle: 0, duration: 0.08),
        ])
        balloonNode.run(wobble, withKey: "wobble")
        balloonNode.removeAction(forKey: "dip")
        let dip = SKAction.sequence([
            .moveBy(x: 0, y: -10, duration: 0.12),
            .moveBy(x: 0, y: 10, duration: 0.18),
        ])
        dip.timingMode = .easeInEaseOut
        balloonNode.run(dip, withKey: "dip")
    }

    override func onUnitCompleted() {
        poppedCount += 1
        poppedLabel.text = "爆掉 \(poppedCount)"
        pop(at: balloonNode.position, color: balloonBody.fillColor)
        balloonNode.isHidden = true
    }

    /// 爆裂：碎片飞散 + 爆点
    private func pop(at point: CGPoint, color: SKColor) {
        for i in 0..<12 {
            let frag = SKShapeNode(rectOf: CGSize(width: 16, height: 20), cornerRadius: 5)
            frag.fillColor = i % 3 == 0 ? SKColor.white : color
            frag.strokeColor = .clear
            frag.position = point
            frag.zRotation = CGFloat.random(in: 0...(.pi * 2))
            frag.zPosition = 3
            addChild(frag)
            let angle = CGFloat(i) / 12 * .pi * 2 + CGFloat.random(in: -0.2...0.2)
            let dist = CGFloat.random(in: 60...110)
            let dest = CGPoint(x: point.x + cos(angle) * dist, y: point.y + sin(angle) * dist)
            let fly = SKAction.group([
                .move(to: dest, duration: 0.45),
                .rotate(byAngle: CGFloat.random(in: -2...2), duration: 0.45),
                .fadeAlpha(to: 0.1, duration: 0.45),
            ])
            frag.run(.sequence([fly, .removeFromParent()]))
        }
        burstStars(at: point, count: 8)
    }
}
