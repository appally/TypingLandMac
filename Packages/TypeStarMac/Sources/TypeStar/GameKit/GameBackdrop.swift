import SpriteKit

/// 小游戏背景氛围层：Resources/GameArt 下的柔和水彩底图（生成素材，
/// 版权归本项目），cover 模式铺满场景、压低透明度垫在所有内容之下。
/// 只承担氛围，不承担信息——词牌、计分、角色的对比度不依赖它。
/// 素材缺失时返回 nil，场景回退纯色底，功能不受影响（同 HandGuideAsset
/// 的回退纪律；加载结果进程内缓存，切场景零开销）。
enum GameBackdrop {

    static func sprite(named name: String, opacity: CGFloat) -> SKSpriteNode? {
        guard let texture = texture(named: name) else { return nil }
        let node = SKSpriteNode(texture: texture)
        node.zPosition = -10
        node.alpha = opacity
        node.name = "backdrop"
        return node
    }

    /// cover 式铺满：按纹理宽高比放大到盖住场景，居中裁切（didChangeSize 时重调）
    static func layoutCover(_ node: SKSpriteNode, in size: CGSize) {
        guard let texture = node.texture, size.width > 1, size.height > 1 else { return }
        let texSize = texture.size()
        let scale = max(size.width / texSize.width, size.height / texSize.height)
        node.size = CGSize(width: texSize.width * scale, height: texSize.height * scale)
        node.position = CGPoint(x: size.width / 2, y: size.height / 2)
    }

    private static var cache: [String: SKTexture] = [:]

    private static func texture(named name: String) -> SKTexture? {
        if let hit = cache[name] { return hit }
        // SwiftPM bundle 与 XcodeGen 资源阶段的目录结构不同，多路径兜底
        for sub in ["Resources/GameArt", "GameArt", nil] {
            if let url = Bundle.module.url(forResource: name, withExtension: "jpg", subdirectory: sub),
               let image = NSImage(contentsOf: url),
               let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let texture = SKTexture(cgImage: cg)
                cache[name] = texture
                return texture
            }
        }
        return nil
    }
}

// MARK: - 星乐场瓦片封面（与场景底图同源：瓦片即游戏预告）

extension GameBackdrop {

    /// 游戏 id → 水彩底图名（与各 Scene 里 GameBackdrop.sprite(named:) 一一对应；
    /// nightSky 被多个夜空场景共用，封面也共用）
    static let coverNames: [String: String] = [
        "appleCatch": "orchardSky",
        "whackMoles": "meadowSky",
        "sword": "dojoSky",
        "balloons": "balloonSky",
        "growGarden": "gardenSky",
        "starMemory": "nightSky",
        "cometTrain": "duskSky",
        "rocketHop": "rocketSky",
        "meteorGuard": "nightSky",
        "starMaze": "nightSky",
        "starFlap": "canyonSky",
        "risingWords": "deepSeaSky",
        "keyMemory": "constellationSky",
        "starDefense": "nebulaSky",
    ]

    /// 瓦片封面（SwiftUI 用）；缺素材返回 nil，调用方回退纯图标瓦片
    static func cover(for game: GameKind) -> NSImage? {
        guard let name = coverNames[game.rawValue] else { return nil }
        return image(named: name)
    }

    /// SwiftUI 侧封面同样进程内缓存：网格每次 body 求值都会取封面，
    /// 不缓存的话 14 张 1264×848 的 jpg 会反复走磁盘解码
    private static var imageCache: [String: NSImage] = [:]

    private static func image(named name: String) -> NSImage? {
        if let hit = imageCache[name] { return hit }
        for sub in ["Resources/GameArt", "GameArt", nil] {
            if let url = Bundle.module.url(forResource: name, withExtension: "jpg", subdirectory: sub),
               let image = NSImage(contentsOf: url) {
                imageCache[name] = image
                return image
            }
        }
        return nil
    }
}
