#if DEBUG
import AppKit
import Metal
import SpriteKit
import TypeStarCore

/// 无头视觉回归快照（DEBUG 专用）：不依赖屏幕/窗口/锁屏状态，用 SKRenderer 把
/// 各游戏场景离屏渲染成 PNG。截屏 API 在屏幕睡眠/锁定时会拿到黑图或锁屏壁纸，
/// 离屏渲染是唯一稳定通道；也用于改动后的前后对比回归。
///
/// 用法：TYPESTAR_SNAP=appleCatch,whackMoles TYPESTAR_SNAP_OUT=<目录> TypeStar
/// 每个游戏输出三张：0-new（新词入场）/ 1-mid（打到一半）/ 2-done（完成换词后）。
@MainActor
enum DiagSnapshot {

    /// 处理快照请求；返回 true 表示处于快照模式（调用方应直接退出 App）
    static func runIfNeeded() -> Bool {
        // 竞态压力模式：TYPESTAR_STRESS=<gameId> 逐键检查目标节点可见性，
        // 复现"该出现的东西没出现"类 bug（换词表演与快速连打的竞态）
        if let stress = ProcessInfo.processInfo.environment[AppDiagnostics.stress] {
            runStress(gameId: stress)
            return true
        }
        guard let spec = ProcessInfo.processInfo.environment[AppDiagnostics.snap] else { return false }
        let out = ProcessInfo.processInfo.environment[AppDiagnostics.snapOut]
            ?? "build/diag/snapshots"
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let units = ["sunflower", "duck", "duck", "mint", "tree"]
        for raw in spec.split(separator: ",") {
            let game = GameKind(id: String(raw))
            guard game != .plain, let scene = game.makeScene() else { continue }
            snap(scene: scene, game: game, units: units, out: out)
        }
        return true
    }

    // MARK: 竞态压力测试

    /// 模拟真人节奏打完整局：跨词快速连打（0.35s 换词窗口内来下一词首键）、
    /// 偶发打错、同字符背靠背（触发引擎防抖）。每键后检查主体节点是否可见。
    private static func runStress(gameId: String) {
        let game = GameKind(id: gameId)
        guard game != .plain, let scene = game.makeScene() else {
            print("[stress] 未知游戏 \(gameId)")
            return
        }
        let units = ["fj", "fj", "fj", "ff", "ff", "jj", "fjf", "fjf"]
        let engine = TypingEngine(units: units, goals: StageGoals(), mode: .blockOnError)
        scene.bootstrap(engine: engine)

        var time: TimeInterval = 0
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = SKRenderer(device: device)
        renderer.scene = scene

        func tick(_ dt: TimeInterval) {
            let frames = max(1, Int(dt / (1.0 / 60.0)))
            for _ in 0..<frames {
                time += 1.0 / 60.0
                renderer.update(atTime: time)
            }
        }

        // 等墙钟 dt：必须让主线程跑 RunLoop，换词的墙钟 Task（MainActor.run）
        // 才会执行——纯 Thread.sleep 会卡死主队列，模拟不出真实 App 的事件循环
        func pump(_ dt: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(dt))
            tick(dt)
        }

        // 与 App 同路径：引擎结果必须转发给场景（此前漏了这步，场景全程没收到事件）
        func submit(_ ch: Character) -> KeyResult? {
            let r = engine.input(ch)
            if let r { scene.handle(result: r, engine: engine) }
            return r
        }

        // 各游戏主体节点名：地鼠/苹果/气球可见性即"目标是否在场"
        func checkVisible(_ step: String, strict: Bool = true) {
            var issues: [String] = []
            // 只断言"该在却不在"（hidden）；alpha<1 属于弹出/入场动画中段，不算丢
            if let s = scene as? WhackMolesScene {
                if s.moleHiddenForTest {
                    issues.append("mole hidden")
                }
            } else if let s = scene as? AppleCatchScene {
                if s.appleHiddenForTest { issues.append("apple hidden") }
            } else if let s = scene as? BalloonsScene {
                if s.balloonHiddenForTest { issues.append("balloon hidden") }
            } else if let s = scene as? SwordScene {
                if s.enemyHiddenForTest { issues.append("enemy hidden") }
            }
            if let e = engine.currentUnit, !e.isEmpty, engine.result == nil {
                // strict=false：换词表演窗口（缩回 0.22s → 延迟 apply 0.35s）里的隐藏是设计行为
                let tag = issues.isEmpty ? "OK" : (strict ? "!! \(issues.joined(separator: "; "))" : "待入场(\(issues.joined(separator: "; ")))")
                var raw = ""
                if let s = scene as? WhackMolesScene {
                    raw = " [mole hidden=\(s.moleHiddenForTest) alpha=\(s.moleAlphaForTest)]"
                }
                print("[stress] \(step) unit=\(e) typed=\(engine.charIndex) → \(tag)\(raw)")
            }
        }

        // 验证 renderer.update 是否真的推进 SKAction：场景动作与节点动作分开验证
        var waitFired = false
        scene.run(.wait(forDuration: 0.35)) { waitFired = true }
        var nodeWaitFired = false
        scene.run(.wait(forDuration: 0.1)) {
            // 场景动作体里再挂节点动作，模拟真实调度路径
        }
        tick(0.2)
        if let s = scene as? WhackMolesScene {
            s.runNodeWaitProbe { nodeWaitFired = true }
        }
        tick(0.5)
        print("[stress] action-advance: sceneWait=\(waitFired) nodeWait=\(nodeWaitFired) (都应为 true)")

        tick(0.3)
        checkVisible("boot")

        let rhythm: [TimeInterval] = [0.35, 0.08, 0.4, 0.12, 0.6, 0.1, 0.3, 0.09, 0.5, 0.15]
        var ri = 0
        var wrongCooldown = 0
        outer: for (ui, unit) in units.enumerated() {
            for (ci, ch) in unit.enumerated() {
                // 跨词首键贴近上一键（0.08~0.15s，落在 0.35s 换词窗口内）
                let gap = rhythm[ri % rhythm.count]
                ri += 1
                pump(gap)

                var result = submit(ch)
                if result == nil {
                    checkVisible("swallowed '\(ch)' u\(ui)c\(ci)", strict: false)
                    continue
                }
                if case .unitCompleted = result {
                    // 刚敲完一词：真身立即隐藏进入换词表演期，隐藏是设计行为
                    checkVisible("done '\(ch)' u\(ui)c\(ci)", strict: false)
                    if case .sessionCompleted = result { break outer }
                    continue
                }
                // 偶发打错（blockOnError 不推进，只触发 onWrong）
                if wrongCooldown == 0, ui % 3 == 2, ci == 0 {
                    _ = submit("q")
                    wrongCooldown = 3
                }
                wrongCooldown -= 1
                if case .sessionCompleted = result { break outer }
                checkVisible("typed '\(ch)' u\(ui)c\(ci)")
                result = nil
            }
        }
        tick(0.8)
        checkVisible("final")
        print("[stress] 完成")
    }

    /// 练习场里 GameHostView 的实际视口：游戏卡与键盘 clamp 到
    /// GameKind.viewportMaxWidth（980）后，这是超宽窗口下的稳态视口上限，
    /// 常规窗口下场景比它窄（.resizeFill 收缩，布局钩子同样成立）。
    /// 场景是 .resizeFill：scene.size 会被改成视口尺寸，布局钩子按真实视口重排，
    /// 所以离屏快照必须用真实视口而不是 780×360 设计稿，否则布局和 App 内不一致。
    private static var viewSize: CGSize {
        CGSize(width: GameKind.viewportMaxWidth, height: GameKind.viewportHeight)
    }

    /// 拍 1-mid 前的空转秒数（AppDiagnostics.snapHold）：氛围稳态（悬停示警、
    /// 仪表耗尽）需要场景先走几秒才出现，0 = 不等待（既有行为不变）
    private static var snapHold: TimeInterval {
        guard let raw = ProcessInfo.processInfo.environment[AppDiagnostics.snapHold],
              let value = Double(raw) else { return 0 }
        return max(0, value)
    }

    private static func snap(scene: TypingGameScene, game: GameKind, units: [String], out: String) {
        // 离屏渲染没有 SKView，.resizeFill 不会把场景改成真实视口——场景会停在
        // 780×360 设计稿被放大裁切（布局失真）。这里显式置为真实视口尺寸，
        // 触发 didChangeSize 让各场景的布局钩子按 App 内条件重排
        scene.size = viewSize
        let goals = StageGoals()
        let engine = TypingEngine(units: units, goals: goals, mode: .blockOnError)
        // 彻底预热：bootstrap 前空转若干帧并丢弃渲染。新建的 SKRenderer 头几帧
        // encode 拿不到内容（0-new 恒黑的根因），与渲染次数/时序相关，先烧掉
        var time: TimeInterval = 0
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = SKRenderer(device: device)
        renderer.scene = scene

        // 按 60fps 逐帧推进：SKAction 的起止时间以 update(atTime:) 的节拍计算，
        // 大步长跳帧会让新调度动作停留在起始帧（白闪不退、入场动画不动）
        func advance(_ dt: TimeInterval) {
            let frames = max(1, Int(dt / (1.0 / 60.0)))
            for _ in 0..<frames {
                time += 1.0 / 60.0
                renderer.update(atTime: time)
            }
        }

        // 等墙钟 dt：跑主线程 RunLoop 让墙钟 Task 的续体执行，再推进渲染时钟
        func pump(_ dt: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(dt))
            advance(dt)
        }

        for _ in 0..<20 { advance(1.0 / 60.0) }
        writePNG(renderer: renderer, game: game, tag: "warmup", out: out, discard: true)

        // 预热的 renderer.update 会把 .resizeFill 场景尺寸瞬时归零（无视口可量），
        // 若就此 bootstrap，引擎事件里按 scene.size 推导的锚点（气球升点、洞口、
        // 胶囊带…）全部算成 0 点，之后尺寸恢复也追不回已排定的动作——bootstrap
        // 前必须把尺寸再摆正一次
        scene.size = viewSize
        scene.bootstrap(engine: engine)

        // 0：新词入场（动画走到一半的姿势）
        pump(0.12)
        writePNG(renderer: renderer, game: game, tag: "0-new", out: out)

        // 1：打到一半（先按 snapHold 空转，让爬升/悬停这类氛围稳态走到位）
        let word = units[0]
        pump(snapHold)
        for ch in word.prefix(word.count / 2) {
            handle(engine.input(ch), engine: engine, scene: scene)
            // 引擎防抖按真实墙钟计时：pump 拉开真实间隔，advance 走场景时间
            pump(0.11)
        }
        pump(0.1)
        writePNG(renderer: renderer, game: game, tag: "1-mid", out: out)

        // 2：打错一键（引擎 blockOnError 不推进，场景收到 onWrong 表现）
        let expected = engine.expected.map(String.init) ?? "x"
        let wrongChar = expected == "q" ? "j" : "q"
        handle(engine.input(Character(wrongChar)), engine: engine, scene: scene)
        pump(0.05)
        writePNG(renderer: renderer, game: game, tag: "2-wrong", out: out)

        // 3：完成当前词 + 延迟换词之后（下一词已入场）
        for ch in word.dropFirst(word.count / 2) {
            handle(engine.input(ch), engine: engine, scene: scene)
            pump(0.11)
        }
        pump(0.3)   // 全同步状态机：换词当帧已完成，这里只给出场动画留点时间
        writePNG(renderer: renderer, game: game, tag: "3-done", out: out)

        // 4：打完整局（sessionCompleted → 通用庆祝横幅 + 彩带）。
        // 键间隔要大于引擎同字符防抖窗口，否则收尾键被吞、整局永远打不完
        outer: for unit in units.dropFirst(1) {
            for ch in unit {
                if let r = engine.input(ch) {
                    scene.handle(result: r, engine: engine)
                    if case .sessionCompleted = r { break outer }
                }
                pump(0.13)
            }
        }
        pump(0.5)
        writePNG(renderer: renderer, game: game, tag: "4-celebration", out: out)
    }

    private static func handle(_ result: KeyResult?, engine: TypingEngine, scene: TypingGameScene) {
        guard let result else { return }
        scene.handle(result: result, engine: engine)
    }

    // MARK: 离屏渲染

    /// 2x 分辨率渲染（retina 品质，肉眼看细节足够）；discard=true 只渲染不落盘（预热用）
    private static func writePNG(renderer: SKRenderer, game: GameKind, tag: String, out: String, discard: Bool = false) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            print("[snap] 无 Metal 设备，跳过 \(game.rawValue)")
            return
        }
        let scale = 2
        let width = Int(viewSize.width) * scale
        let height = Int(viewSize.height) * scale

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height,
            mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        guard let texture = device.makeTexture(descriptor: desc),
              let queue = device.makeCommandQueue(),
              let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

        // 首帧管线预热：writePNG 每次新建 device/queue，首次渲染撞上 shader
        // 管线惰性编译会拿到全黑图（每批第一张 0-new 恒黑的根因），先渲一帧弃掉
        renderer.render(withViewport: CGRect(x: 0, y: 0, width: width, height: height),
                        commandBuffer: buffer, renderPassDescriptor: pass)
        buffer.commit()
        buffer.waitUntilCompleted()

        guard let buffer2 = queue.makeCommandBuffer() else { return }
        renderer.render(withViewport: CGRect(x: 0, y: 0, width: width, height: height),
                        commandBuffer: buffer2, renderPassDescriptor: pass)
        buffer2.commit()               // 不 commit 的话 waitUntilCompleted 永远等不到
        buffer2.waitUntilCompleted()

        // RGBA 字节 → CGImage → PNG
        let bytesPerRow = width * 4
        var data = [UInt8](repeating: 0, count: bytesPerRow * height)
        texture.getBytes(&data, bytesPerRow: bytesPerRow,
                         from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: &data, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: bytesPerRow, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        guard let image = ctx.makeImage() else { return }
        if discard { return }
        let url = URL(fileURLWithPath: "\(out)/\(game.rawValue)-\(tag).png")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        print("[snap] \(url.path)")
    }
}
#endif
