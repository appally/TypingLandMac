import SpriteKit

/// 小游戏共享美术工厂：渐变天空、贴纸风形状、云朵山丘、词卡。
/// 目标是把「单色平涂 + 几何拼块」的教程感升级为统一的绘本贴纸风：
/// 每个形状都有深色描边和高光层次，天空有渐变和光晕，词挂在奶油色圆角卡上。
/// 全部程序化生成（渐变走 CG 光栅化缓存），零素材、零授权负担。
enum GameArt {

    // MARK: 调色

    /// 提亮 / 压暗（factor > 1 提亮）
    static func shade(_ color: SKColor, _ factor: CGFloat) -> SKColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func clamped(_ v: CGFloat) -> CGFloat { min(max(factor > 1 ? v + (1 - v) * (factor - 1) : v * factor, 0), 1) }
        return SKColor(red: clamped(r), green: clamped(g), blue: clamped(b), alpha: a)
    }

    /// 描边色：同色系加深（贴纸风的「外圈」永远比填充深两档）
    static func outline(_ fill: SKColor) -> SKColor { shade(fill, 0.62) }

    // MARK: 字体

    private static let roundedName = "Arial Rounded MT Bold"
    private static var roundedAvailable: Bool? = nil

    /// 拉丁词/数字用圆体（儿童友好的胖圆字），缺字体回退 HelveticaNeue-Bold
    static func latinFont(_ size: CGFloat) -> NSFont {
        if roundedAvailable != false, let f = NSFont(name: roundedName, size: size) {
            roundedAvailable = true
            return f
        }
        roundedAvailable = false
        return NSFont.systemFont(ofSize: size, weight: .bold)
    }

    /// 圆体字体名（_SKLabelNode.fontName 用）：缺 Arial Rounded 时回退
    static var roundedFontName: String {
        if roundedAvailable != false, NSFont(name: roundedName, size: 16) != nil {
            roundedAvailable = true
            return roundedName
        }
        roundedAvailable = false
        return "HelveticaNeue-Bold"
    }

    /// 中文标签用系统自带的粗圆黑（Arial Rounded 无 CJK 字形，混排会出豆腐块）
    static func cjkFont(_ size: CGFloat) -> NSFont {
        NSFont(name: "HiraginoSans-W6", size: size) ?? NSFont.systemFont(ofSize: size, weight: .bold)
    }

    // MARK: 天空

    private static var gradientCache: [String: SKTexture] = [:]

    /// 垂直渐变纹理（1×256 光栅化，按 key 缓存）
    private static func gradientTexture(top: SKColor, bottom: SKColor) -> SKTexture {
        let key = "\(top.description)-\(bottom.description)"
        if let hit = gradientCache[key] { return hit }
        let height = 256
        guard let ctx = CGContext(data: nil, width: 1, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return SKTexture()
        }
        let topCG = top.usingColorSpace(.sRGB) ?? .white
        let botCG = bottom.usingColorSpace(.sRGB) ?? .white
        let colors = [topCG.cgColor, botCG.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(height)),
                                   end: CGPoint(x: 0, y: 0), options: [])
        }
        let texture = SKTexture(cgImage: ctx.makeImage()!)
        gradientCache[key] = texture
        return texture
    }

    /// 渐变天空：全场景铺底的 SKSpriteNode（name = "sky"）。
    /// 场景 didChangeSize 时调 layoutSky 重铺。zPosition -20 垫底。
    @discardableResult
    static func sky(in size: CGSize, top: SKColor, bottom: SKColor, parent: SKNode) -> SKSpriteNode {
        let node = SKSpriteNode(texture: gradientTexture(top: top, bottom: bottom))
        node.name = "sky"
        node.zPosition = -20
        parent.addChild(node)
        layoutSky(node, in: size)
        return node
    }

    static func layoutSky(_ node: SKSpriteNode, in size: CGSize) {
        guard size.width > 1, size.height > 1 else { return }
        node.size = size
        node.position = CGPoint(x: size.width / 2, y: size.height / 2)
    }

    /// didChangeSize 时重铺天空。天空精灵的尺寸在构建时按初始场景尺寸定死，而
    /// 场景以 780×360 设计稿创建、以实际视口呈现（resizeFill）：不重铺的话宽出
    /// 的部分露出未铺底画布，表现为贯穿全高的竖向色带（光晕类元素跨在接缝上
    /// 会像「方形发光」）。各场景的 didChangeSize 里调一行即可
    static func relayoutSky(in scene: SKScene) {
        if let sky = scene.childNode(withName: "sky") as? SKSpriteNode {
            layoutSky(sky, in: scene.size)
        }
    }

    /// 太阳：双层光晕 + 亮核（纯色圆没有「发光」的空气感）
    static func sunNode(radius: CGFloat, core: SKColor = SKColor(red: 1.0, green: 0.84, blue: 0.36, alpha: 1)) -> SKNode {
        let sun = SKNode()
        sun.name = "sun"
        let haloColors: [(CGFloat, CGFloat)] = [(2.1, 0.10), (1.5, 0.16)]
        for (scale, alpha) in haloColors {
            let halo = SKShapeNode(circleOfRadius: radius * scale)
            halo.fillColor = core.withAlphaComponent(alpha)
            halo.strokeColor = .clear
            sun.addChild(halo)
        }
        let coreShape = SKShapeNode(circleOfRadius: radius)
        coreShape.fillColor = core
        coreShape.strokeColor = .clear
        sun.addChild(coreShape)
        return sun
    }

    /// 星空（夜空主题用）：随机散布的闪烁小星。星星自身带 repeatForever 闪烁，
    /// 属纯装饰，挂进场景前父节点须已定位。
    static func starField(in size: CGSize, count: Int, parent: SKNode, seed: UInt64 = 7) -> SKNode {
        let field = SKNode()
        field.name = "starfield"
        var rng = SeededRandom(seed: seed)
        for _ in 0..<count {
            let r = CGFloat.random(in: 0.8...2.0, using: &rng)
            let star = SKShapeNode(circleOfRadius: r)
            star.fillColor = SKColor(white: 1, alpha: CGFloat.random(in: 0.5...0.95, using: &rng))
            star.strokeColor = .clear
            star.position = CGPoint(x: CGFloat.random(in: 0...size.width, using: &rng),
                                    y: CGFloat.random(in: 0...size.height, using: &rng))
            field.addChild(star)
            let twinkle = SKAction.sequence([
                .fadeAlpha(to: 0.25, duration: TimeInterval.random(in: 0.8...2.0)),
                .fadeAlpha(to: 1, duration: TimeInterval.random(in: 0.8...2.0)),
            ])
            star.run(.repeatForever(twinkle))
        }
        parent.addChild(field)
        return field
    }

    /// 可复现随机数（星空布局跨帧稳定，resize 重排不跳变）
    struct SeededRandom: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed &* 2862933555777941757 &+ 3037000493 }
        mutating func next() -> UInt64 {
            state = state &* 2862933555777941757 &+ 3037000493
            return state
        }
    }

    // MARK: 贴纸风形状

    /// 贴纸风圆形：填充 + 深描边
    static func stickerCircle(radius: CGFloat, fill: SKColor, lineWidth: CGFloat = 3) -> SKShapeNode {
        let node = SKShapeNode(circleOfRadius: radius)
        node.fillColor = fill
        node.strokeColor = outline(fill)
        node.lineWidth = lineWidth
        return node
    }

    /// 贴纸风圆角矩形
    static func stickerRect(size: CGSize, corner: CGFloat, fill: SKColor, lineWidth: CGFloat = 3) -> SKShapeNode {
        let node = SKShapeNode(rectOf: size, cornerRadius: corner)
        node.fillColor = fill
        node.strokeColor = outline(fill)
        node.lineWidth = lineWidth
        return node
    }

    /// 地面椭圆投影（角色脚下的「落地感」）
    static func groundShadow(width: CGFloat, height: CGFloat, alpha: CGFloat = 0.14) -> SKShapeNode {
        let node = SKShapeNode(ellipseOf: CGSize(width: width, height: height))
        node.fillColor = SKColor(white: 0.05, alpha: alpha)
        node.strokeColor = .clear
        return node
    }

    /// 贴纸云：双层剪影拼出统一外描边（单层圆拼云会露出交叠缝，
    /// 每圆各自描边更是雪花片；后层放大 + 深色、前层白色 = 一整朵带轮廓的云）
    static func cloudNode(scale: CGFloat = 1, tint: SKColor = SKColor(white: 1, alpha: 0.97),
                          outlineTint: SKColor? = nil) -> SKNode {
        let cloud = SKNode()
        cloud.name = "cloud"
        let puffs: [(CGFloat, CGFloat, CGFloat)] = [(-24, 2, 15), (-2, 9, 21), (21, 2, 15), (0, -4, 16)]
        let back = outlineTint ?? SKColor(red: 0.72, green: 0.80, blue: 0.88, alpha: 1)
        for (dx, dy, r) in puffs {
            let shadow = SKShapeNode(circleOfRadius: r * scale + 2.6)
            shadow.fillColor = back
            shadow.strokeColor = .clear
            shadow.position = CGPoint(x: dx * scale, y: dy * scale)
            cloud.addChild(shadow)
        }
        for (dx, dy, r) in puffs {
            let puff = SKShapeNode(circleOfRadius: r * scale)
            puff.fillColor = tint
            puff.strokeColor = .clear
            puff.position = CGPoint(x: dx * scale, y: dy * scale)
            cloud.addChild(puff)
        }
        // 顶部一小块高光，给云一点体积
        let glint = SKShapeNode(ellipseOf: CGSize(width: 14 * scale, height: 6 * scale))
        glint.fillColor = SKColor(white: 1, alpha: 0.9)
        glint.strokeColor = .clear
        glint.position = CGPoint(x: -8 * scale, y: 14 * scale)
        glint.zRotation = -0.3
        cloud.addChild(glint)
        return cloud
    }

    /// 山丘：超宽椭圆只露顶部弧线（两层叠出远近层次）
    static func hillNode(width: CGFloat, height: CGFloat, fill: SKColor) -> SKShapeNode {
        let node = SKShapeNode(ellipseOf: CGSize(width: width, height: height))
        node.fillColor = fill
        node.strokeColor = .clear
        return node
    }

    // MARK: 词卡

    /// 词卡（奶油底 + 暖边）——挂在角色身上的「当前词」统一载体，
    /// 取代原来各游戏自画的深色胶囊（暗底白字像终端，绘本世界里的异物）。
    /// 返回（容器，卡，文字）；文字配色走 TypingGameScene.styled 的浅底方案。
    static func makeWordCard() -> (container: SKNode, card: SKShapeNode, label: SKLabelNode) {
        let container = SKNode()
        let card = SKShapeNode(rectOf: CGSize(width: 10, height: 10), cornerRadius: 5)
        card.fillColor = Self.cardFill
        card.strokeColor = Self.cardBorder
        card.lineWidth = 2
        container.addChild(card)
        let label = SKLabelNode()
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.zPosition = 1
        container.addChild(label)
        return (container, card, label)
    }

    static let cardFill = SKColor(red: 1.0, green: 0.975, blue: 0.93, alpha: 0.97)
    static let cardBorder = SKColor(red: 0.88, green: 0.80, blue: 0.65, alpha: 1)

    /// 按词长自适应词卡尺寸与字号；typed 用于配色渲染。
    /// 例句级长词自动缩字号，卡片宽度给文字留呼吸空间。
    static func layoutWordCard(_ card: SKShapeNode, label: SKLabelNode,
                               unit: String, typed: Int, fontSize: CGFloat,
                               height: CGFloat = 36, minWidth: CGFloat = 84) {
        let text = TypingGameScene.styledText(unit: unit, typed: typed, fontSize: fontSize)
        label.attributedText = text
        let charW = fontSize * 0.66
        let width = max(minWidth, CGFloat(unit.count) * charW + 30)
        let rect = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
        card.path = CGPath(roundedRect: rect, cornerWidth: height / 2.4, cornerHeight: height / 2.4, transform: nil)
    }
}
