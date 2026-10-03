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
        // 必须严格夹在回退渐变天空（-20）与最早的程序化布景（太阳 -18）之间：
        // 之前用 -10 与草地/墙面等同层，平级 z 的绘制次序在实机与离屏渲染器上
        // 不一致，实机水彩盖住了不透明草地，只剩草尖亮边悬空成一条绿线
        node.zPosition = -19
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

// MARK: - 星乐场瓦片封面（场景定格照优先，水彩底图退为缺图回退）

extension GameBackdrop {

    /// 游戏 id → 水彩底图名（与各 Scene 里 GameBackdrop.sprite(named:) 一一对应；
    /// nightSky 被多个夜空场景共用，底图也共用——仅作封面回退用）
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

    /// 瓦片封面（SwiftUI 用）：优先 Resources/GameCovers/<gameId>.jpg——
    /// 各游戏场景 applyCoverPose 摆出的「封面定格照」（Scripts/make-game-covers.sh
    /// 离屏生成），苹果/地鼠/火箭……封面即玩法，不再是读名字猜氛围；
    /// 缺图回退水彩底图，再缺回退调用方的纯图标瓦片
    static func cover(for game: GameKind) -> NSImage? {
        if let still = coverImage(named: game.rawValue) { return still }
        guard let name = coverNames[game.rawValue] else { return nil }
        return backdropImage(named: name)
    }

    /// SwiftUI 侧封面进程内缓存：网格每次 body 求值都会取封面，
    /// 不缓存的话 14 张大图会反复走磁盘解码
    private static var imageCache: [String: NSImage] = [:]

    private static func coverImage(named name: String) -> NSImage? {
        if let hit = imageCache["cover/\(name)"] { return hit }
        // SwiftPM bundle 与 XcodeGen 资源阶段的目录结构不同，多路径兜底
        // （Xcode 把素材平铺进应用主包根目录，同 backdropImage 的第三档）
        for sub in ["Resources/GameCovers", "GameCovers", nil] {
            if let url = Bundle.module.url(forResource: name, withExtension: "jpg", subdirectory: sub),
               let image = NSImage(contentsOf: url) {
                imageCache["cover/\(name)"] = image
                return image
            }
        }
        return nil
    }

    private static func backdropImage(named name: String) -> NSImage? {
        if let hit = imageCache["art/\(name)"] { return hit }
        for sub in ["Resources/GameArt", "GameArt", nil] {
            if let url = Bundle.module.url(forResource: name, withExtension: "jpg", subdirectory: sub),
               let image = NSImage(contentsOf: url) {
                imageCache["art/\(name)"] = image
                return image
            }
        }
        return nil
    }
}
