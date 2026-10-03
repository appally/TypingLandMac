#if DEBUG
import AppKit
import Metal
import SpriteKit
import TypeStarCore

/// 星乐场瓦片专用封面生成（DEBUG）：每个游戏场景 init 后的静态布景 +
/// `applyCoverPose()` 摆出的封面姿势，离屏渲成与瓦片封面带同比例（2.25:1）
/// 的 jpg，落进 Sources/TypeStar/Resources/GameCovers/<gameId>.jpg，
/// 供 GameBackdrop.cover(for:) 优先加载（水彩底图退为缺图回退）。
/// 封面即游戏本尊的定格照：接苹果有苹果与篮、打地鼠有探头地鼠——
/// 不再是「氛围底图 + 读名字猜玩法」。
///
/// 渲染纪律与 DiagSnapshot 完全同源（同一套离屏坑踩平后的结论）：
/// SKRenderer 无视口会把 .resizeFill 场景尺寸瞬时归零——预热后、摆姿势前
/// 必须把尺寸再摆正一次；SKRenderer 首批 encode 撞管线惰性编译出黑图——
/// 渲两帧弃第一帧；SKAction 节拍按 60fps 逐帧推进，不跳大步长。
///
/// 用法：TYPESTAR_COVERSNAP=<输出目录> TypeStar（Scripts/make-game-covers.sh）
@MainActor
enum GameCoverSnapshot {

    /// 瓦片封面带的显示比例（ArcadeView 瓦片约 207×92pt = 2.25:1）。
    /// 按这个比例构图，scaledToFill 铺进瓦片几乎零裁切；英雄横幅取右侧
    /// 竖条也落在构图有意留白的一侧
    private static let coverSize = CGSize(width: 780, height: 347)

    /// 处理封面生成请求；返回 true 表示处于封面模式（调用方直接退出 App）
    static func runIfNeeded() -> Bool {
        guard let out = ProcessInfo.processInfo.environment[AppDiagnostics.coverSnap] else {
            return false
        }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for game in GameKind.allCases where game != .plain {
            guard let scene = game.makeScene() else { continue }
            snap(scene: scene, game: game, out: out)
        }
        return true
    }

    private static func snap(scene: TypingGameScene, game: GameKind, out: String) {
        // 设计稿 780×360 ≠ 封面比例：显式置为封面尺寸触发 didChangeSize，
        // 各场景的布局钩子（含 init 未布局的气球/花园/火箭/迷宫）按封面重排
        scene.size = coverSize
        var time: TimeInterval = 0
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = SKRenderer(device: device)
        renderer.scene = scene

        // 60fps 逐帧推进：SKAction 的起止时间以 update(atTime:) 节拍计算
        func advance(_ dt: TimeInterval) {
            let frames = max(1, Int(dt / (1.0 / 60.0)))
            for _ in 0..<frames {
                time += 1.0 / 60.0
                renderer.update(atTime: time)
            }
        }

        // 待机动画（云漂移/呼吸/闪烁）走入稳定态；顺手烧掉 renderer 头几帧。
        // 丢弃渲染必须在这里发生一次：renderer 有了视口之后，后续 update
        // 才不会把 .resizeFill 场景尺寸归零（否则摆姿势时尺寸是 0，渲染全黑）
        for _ in 0..<24 { advance(1.0 / 60.0) }
        writeJPEG(renderer: renderer, game: game, out: out, discard: true)
        // 预热会把 .resizeFill 尺寸瞬时归零（无视口可量），摆姿势前再摆正——
        // 姿势里的锚点全部按 scene.size 推导，0 尺寸会把布局钉死在原点
        scene.size = coverSize
        scene.applyCoverPose()
        advance(0.4)   // 姿势附带的一次性动作（pop-in、点亮）走完再拍
        writeJPEG(renderer: renderer, game: game, out: out)
    }

    // MARK: 离屏渲染（2x，JPG 落盘）

    private static func writeJPEG(renderer: SKRenderer, game: GameKind, out: String, discard: Bool = false) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            print("[coversnap] 无 Metal 设备，跳过 \(game.rawValue)")
            return
        }
        let scale = 2
        let width = Int(coverSize.width) * scale
        let height = Int(coverSize.height) * scale

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height,
            mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        guard let texture = device.makeTexture(descriptor: desc),
              let queue = device.makeCommandQueue() else { return }

        // 首帧管线预热：首次 encode 撞 shader 惰性编译会拿全黑图，渲一帧弃掉
        func renderPass() -> (MTLCommandBuffer, MTLRenderPassDescriptor)? {
            guard let buffer = queue.makeCommandBuffer() else { return nil }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            renderer.render(withViewport: CGRect(x: 0, y: 0, width: width, height: height),
                            commandBuffer: buffer, renderPassDescriptor: pass)
            buffer.commit()
            buffer.waitUntilCompleted()
            return (buffer, pass)
        }
        _ = renderPass()
        guard let buffer2 = queue.makeCommandBuffer() else { return }
        let pass2 = MTLRenderPassDescriptor()
        pass2.colorAttachments[0].texture = texture
        pass2.colorAttachments[0].loadAction = .clear
        pass2.colorAttachments[0].storeAction = .store
        pass2.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        renderer.render(withViewport: CGRect(x: 0, y: 0, width: width, height: height),
                        commandBuffer: buffer2, renderPassDescriptor: pass2)
        buffer2.commit()
        buffer2.waitUntilCompleted()

        // RGBA 字节 → CGImage → JPG（封面入库走 jpg，与水彩底图同格式同量级）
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
        let url = URL(fileURLWithPath: "\(out)/\(game.rawValue).jpg")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL,
                                                         "public.jpeg" as CFString, 1, nil) else {
            return
        }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(dest, image, options as CFDictionary)
        CGImageDestinationFinalize(dest)
        print("[coversnap] \(url.path)")
    }
}
#endif
