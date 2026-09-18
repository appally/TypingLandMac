import Foundation
import SpriteKit
import TypingLandCore

/// 小游戏场景基类：固定「引擎事件 → 游戏表现」的模板流程，子类只写表现钩子。
///
/// 事件语义（由练习场调用 `handle(result:engine:)`）：
/// - `.correct`          → `renderUnit(进度+1)` + `onCorrect()`
/// - `.wrong`            → `onWrong()`
/// - `.unitCompleted`    → `onUnitCompleted()` + 延迟 `unitAdvanceDelay` 后 `renderUnit(新词)`
/// - `.sessionCompleted` → `onUnitCompleted()` + `onSessionCompleted()` + 通用庆祝
class TypingGameScene: SKScene {

    /// 当前单元 id（用于检测换词）
    var currentUnitID = ""
    /// 终局后不再响应事件
    var finished = false

    /// 单元完成动画的换词延迟（落篮/爆裂等表演时间），子类可覆盖
    var unitAdvanceDelay: TimeInterval { 0.35 }

    /// 延迟换词任务（墙钟 Task）。旧实现用 SKAction.wait 承载这个状态转换：
    /// 它依赖渲染循环推进，SKView 因遮挡冻结、App Nap、机器高负载（真机见过
    /// 音频 HAL "skipping cycle due to overload"）停跳时，换词永不发生——
    /// 地鼠藏下去就再也不出来（用户实机复现的丢地鼠 bug）。墙钟 Task 与渲染
    /// 无关；bootstrap 时显式取消，旧引擎的词不会渲染进新一局。
    private var pendingUnitApply: Task<Void, Never>?

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = SKColor(red: 0.75, green: 0.89, blue: 0.98, alpha: 1)
    }

    required init?(coder: NSCoder) { fatalError("不支持 storyboard 初始化") }

    // MARK: 模板流程

    final func handle(result: KeyResult, engine: TypingEngine) {
        guard !finished else { return }
        switch result {
        case .correct:
            renderCurrent(engine)
            onCorrect()
        case .wrong:
            onWrong()
        case .unitCompleted:
            onUnitCompleted()
            renderCurrent(engine, delay: unitAdvanceDelay)
        case .sessionCompleted:
            onUnitCompleted()
            finished = true
            onSessionCompleted()
            celebrate()
        }
    }

    /// 开局 / 重开
    final func bootstrap(engine: TypingEngine) {
        finished = false
        currentUnitID = ""
        // 墙钟换词任务必须显式取消：它是闭包捕获的旧引擎，留着会把旧词渲染进新局
        pendingUnitApply?.cancel()
        pendingUnitApply = nil
        // 清掉上一局残留的表演动作，避免旧引擎状态覆盖新一局显示
        removeAllActions()
        // removeAllActions 只作用于场景自身，管不到子节点：通关横幅只做淡入、
        // 不会自行退场，重开时必须显式移除，否则一直遮挡新一局
        childNode(withName: "celebrationBanner")?.removeFromParent()
        resetGame()
        renderCurrent(engine)
    }

    final func renderCurrent(_ engine: TypingEngine, delay: TimeInterval = 0) {
        // 注意：延迟闭包执行时必须重读引擎状态，否则换词动画期间玩家已打出的
        // 新前缀会被过期快照覆盖（显示回退、重复入场动画）。
        let apply = { [weak self] in
            guard let self, let unit = engine.currentUnit, !unit.isEmpty else { return }
            let typed = engine.charIndex
            let isNew = unit != self.currentUnitID
            self.currentUnitID = unit
            self.renderUnit(unit, typed: typed, isNew: isNew)
        }
        if delay > 0 {
            // 同一帧内连过多词时（单字符课 + 快速连打）只保留最后一次换词，
            // 中间词从未展示过，没必要逐个补演
            pendingUnitApply?.cancel()
            pendingUnitApply = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
                guard !Task.isCancelled else { return }
                // SKNode 只能在主线程碰；handle 的所有调用方（SwiftUI 事件）都在主线程
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    apply()
                }
            }
        } else {
            apply()
        }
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

    // MARK: 共用工具

    /// 当前词富文本：已打绿、下一字符琥珀、其余半透明白（进度感更清晰）
    func styled(unit: String, typed: Int, fontSize: CGFloat) -> NSAttributedString {
        let base = [NSAttributedString.Key.font: NSFont.systemFont(ofSize: fontSize, weight: .bold)]
        let str = NSMutableAttributedString(string: unit, attributes: base)
        str.addAttribute(.foregroundColor, value: SKColor.white.withAlphaComponent(0.75),
                         range: NSRange(location: 0, length: unit.count))
        if typed > 0 {
            str.addAttribute(.foregroundColor, value: SKColor(red: 0.35, green: 0.95, blue: 0.55, alpha: 1),
                             range: NSRange(location: 0, length: min(typed, unit.count)))
        }
        if typed < unit.count {
            str.addAttribute(.foregroundColor, value: SKColor(red: 1.0, green: 0.76, blue: 0.2, alpha: 1),
                             range: NSRange(location: typed, length: 1))
        }
        return str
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

    /// 小星星爆点（五角星粒子，比素圆点更有"得星"的语义）
    func burstStars(at point: CGPoint, count: Int = 10) {
        for i in 0..<count {
            let spark = SKShapeNode(path: Self.starPath(radius: 5))
            spark.fillColor = [SKColor.yellow, SKColor.orange, SKColor.white][i % 3]
            spark.strokeColor = .clear
            spark.position = point
            spark.zRotation = CGFloat.random(in: 0...(.pi))
            spark.zPosition = 3
            addChild(spark)
            let angle = CGFloat(i) / CGFloat(count) * .pi * 2
            let dest = CGPoint(x: point.x + cos(angle) * 44, y: point.y + sin(angle) * 44)
            spark.run(.sequence([
                .group([.move(to: dest, duration: 0.35),
                        .rotate(byAngle: 1.5, duration: 0.35)]),
                .fadeAlpha(to: 0, duration: 0.2),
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

    /// 带标签的计数胶囊（"敲掉 3"这种裸数字看不懂语义，四个游戏必须同一套表达）。
    /// 返回（底板、文字），位置由子类按场景宽定位。
    func makeScorePill(label: String, fill: SKColor, border: SKColor, textColor: SKColor)
        -> (pill: SKShapeNode, text: SKLabelNode) {
        let pill = SKShapeNode(rectOf: CGSize(width: 116, height: 30), cornerRadius: 15)
        pill.fillColor = fill
        pill.strokeColor = border
        pill.lineWidth = 2
        pill.zPosition = 2
        let text = SKLabelNode(text: "\(label) 0")
        text.fontName = "HelveticaNeue-Bold"
        text.fontSize = 16
        text.fontColor = textColor
        text.verticalAlignmentMode = .center
        text.horizontalAlignmentMode = .center
        text.zPosition = 2.1
        return (pill, text)
    }

    /// 通用通关庆祝：横幅 + 彩带
    func celebrate(text: String = "🎉 全部完成！") {
        let banner = SKNode()
        banner.name = "celebrationBanner"   // bootstrap 时按名移除
        let label = SKLabelNode(text: text)
        label.fontName = "HelveticaNeue-Bold"
        label.fontSize = 34
        label.fontColor = SKColor(red: 0.16, green: 0.45, blue: 0.15, alpha: 1)
        label.position = CGPoint(x: size.width / 2, y: size.height * 0.62)
        banner.addChild(label)
        banner.zPosition = 5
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

        for _ in 0..<34 {
            let strip = SKShapeNode(rectOf: CGSize(width: 8, height: 16), cornerRadius: 3)
            strip.fillColor = [SKColor.systemRed, .systemBlue, .systemGreen,
                               .systemOrange, .systemPurple].randomElement()!
            strip.strokeColor = .clear
            strip.position = CGPoint(x: CGFloat.random(in: 0...size.width),
                                     y: size.height + CGFloat.random(in: 10...120))
            strip.zPosition = 4
            addChild(strip)
            let fall = SKAction.sequence([
                .moveBy(x: CGFloat.random(in: -60...60), y: -size.height - 160,
                        duration: TimeInterval.random(in: 1.6...2.8)),
                .removeFromParent(),
            ])
            strip.run(.group([fall, .repeatForever(.rotate(byAngle: .pi * 2, duration: 1.1))]))
        }
    }
}
