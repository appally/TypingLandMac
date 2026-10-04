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
    private static let cjkRoundedName = "Yuanti SC Bold"
    private static let cjkFallbackName = "HiraginoSans-W6"
    private static var roundedAvailable: Bool? = nil
    private static var cjkRoundedAvailable: Bool? = nil

    /// 拉丁词/数字用圆体（儿童友好的胖圆字），缺字体回退 HelveticaNeue-Bold
    static func latinFont(_ size: CGFloat) -> NSFont {
        if roundedAvailable != false, let f = NSFont(name: roundedName, size: size) {
            roundedAvailable = true
            return f
        }
        roundedAvailable = false
        return NSFont.systemFont(ofSize: size, weight: .bold)
    }

    /// 纯拉丁文本的圆体字体名（_SKLabelNode.fontName 用）：缺 Arial Rounded 时回退
    static var roundedFontName: String {
        if roundedAvailable != false, NSFont(name: roundedName, size: 16) != nil {
            roundedAvailable = true
            return roundedName
        }
        roundedAvailable = false
        return "HelveticaNeue-Bold"
    }

    /// 含中文的标签字体名：macOS 自带圆体-简（Yuanti SC Bold），胖圆笔画与
    /// Arial Rounded 同一气质；低版本缺字体退 HiraginoSans-W6 粗黑。
    /// 中文绝不能走 roundedFontName——Arial Rounded 无 CJK 字形，cascade 会
    /// 把汉字回退成系统常规体，混出「系统文档感」
    static var cjkRoundedFontName: String {
        if cjkRoundedAvailable != false, NSFont(name: cjkRoundedName, size: 16) != nil {
            cjkRoundedAvailable = true
            return cjkRoundedName
        }
        cjkRoundedAvailable = false
        return cjkFallbackName
    }

    /// 中文标签字体：圆体-简优先，回退 HiraginoSans-W6 粗黑
    static func cjkFont(_ size: CGFloat) -> NSFont {
        NSFont(name: cjkRoundedFontName, size: size)
            ?? NSFont(name: cjkFallbackName, size: size)
            ?? NSFont.systemFont(ofSize: size, weight: .bold)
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

    /// 星空（夜空主题用）：随机散布的闪烁小星，`sparkles` 颗四角星芒点缀其中
    /// （默认 0 颗——不传就与旧观感完全一致）。星星自身带 repeatForever 闪烁，
    /// 属纯装饰，挂进场景前父节点须已定位。
    static func starField(in size: CGSize, count: Int, parent: SKNode, seed: UInt64 = 7,
                          sparkles: Int = 0) -> SKNode {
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
        for _ in 0..<sparkles {
            let sparkle = SKShapeNode(path: twinklePath(radius: CGFloat.random(in: 3...5.5, using: &rng)))
            sparkle.fillColor = SKColor(white: 1, alpha: CGFloat.random(in: 0.55...0.9, using: &rng))
            sparkle.strokeColor = .clear
            sparkle.position = CGPoint(x: CGFloat.random(in: 0...size.width, using: &rng),
                                       y: CGFloat.random(in: 0...size.height, using: &rng))
            sparkle.zRotation = CGFloat.random(in: 0...(.pi), using: &rng)
            field.addChild(sparkle)
            let breathe = SKAction.sequence([
                .scale(to: 0.55, duration: TimeInterval.random(in: 1.0...2.2)),
                .scale(to: 1.1, duration: TimeInterval.random(in: 1.0...2.2)),
            ])
            sparkle.run(.repeatForever(breathe))
        }
        parent.addChild(field)
        return field
    }

    /// 四角星芒路径（内半径 0.3 的细长闪烁星，比五角星更像「眨眼」的光点）
    static func twinklePath(radius: CGFloat) -> CGPath {
        let p = CGMutablePath()
        for i in 0..<4 {
            let out = CGFloat(i) / 4 * .pi * 2
            let inner = out + .pi / 4
            if i == 0 { p.move(to: CGPoint(x: cos(out) * radius, y: sin(out) * radius)) }
            else { p.addLine(to: CGPoint(x: cos(out) * radius, y: sin(out) * radius)) }
            p.addLine(to: CGPoint(x: cos(inner) * radius * 0.3, y: sin(inner) * radius * 0.3))
        }
        p.closeSubpath()
        return p
    }

    // MARK: 光效贴图

    private static var radialCache: [String: SKTexture] = [:]

    /// 径向发光贴图（中心实、边缘透明，128²光栅化，按色缓存）。
    /// 星云、命中光斑、能量墙光晕、危险预告光的统一载体——纯色圆没有「发光」的空气感
    private static func radialTexture(color: SKColor) -> SKTexture {
        let key = color.description
        if let hit = radialCache[key] { return hit }
        let dim = 128
        guard let ctx = CGContext(data: nil, width: dim, height: dim, bitsPerComponent: 8,
                                  bytesPerRow: 4 * dim, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return SKTexture()
        }
        let core = color.usingColorSpace(.sRGB) ?? .white
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        core.getRed(&r, green: &g, blue: &b, alpha: &a)
        let stops: [CGFloat] = [a, a * 0.45, 0]
        let colors = stops.map { SKColor(red: r, green: g, blue: b, alpha: $0).cgColor } as CFArray
        let center = CGPoint(x: CGFloat(dim) / 2, y: CGFloat(dim) / 2)
        if let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 colors: colors, locations: [0, 0.42, 1]) {
            ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: CGFloat(dim) / 2, options: [])
        }
        let texture = SKTexture(cgImage: ctx.makeImage()!)
        radialCache[key] = texture
        return texture
    }

    /// 柔光圆盘精灵：给直径即得一张中心亮四周化开的光斑（z 排在内容之下）
    static func glowSprite(diameter: CGFloat, color: SKColor) -> SKSpriteNode {
        let node = SKSpriteNode(texture: radialTexture(color: color))
        node.size = CGSize(width: diameter, height: diameter)
        return node
    }

    /// 竖向渐隐贴图（上→下从 alphaTop 渐到 alphaBottom 的同色雾）。
    /// 防线力场墙、地面光带这类「贴着一条线往上化开」的体积感都用它
    static func fadeWallSprite(width: CGFloat, height: CGFloat, color: SKColor,
                               topAlpha: CGFloat, bottomAlpha: CGFloat) -> SKSpriteNode {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let node = SKSpriteNode(texture: gradientTexture(
            top: SKColor(red: r, green: g, blue: b, alpha: topAlpha),
            bottom: SKColor(red: r, green: g, blue: b, alpha: bottomAlpha)))
        node.size = CGSize(width: width, height: height)
        return node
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

    /// 词卡（奶油底 + 暖边 + 贴纸投影）——挂在角色身上的「当前词」统一载体，
    /// 取代原来各游戏自画的深色胶囊（暗底白字像终端，绘本世界里的异物）。
    /// 返回（容器，卡，文字）；文字配色走 TypingGameScene.styled 的浅底方案。
    /// 投影是卡的子节点（name = "cardShadow"），layoutWordCard 改路径时同步跟随——
    /// 词卡掠过浅色云层时没有投影边界就消失，贴纸风的「厚度」也全靠它
    static func makeWordCard() -> (container: SKNode, card: SKShapeNode, label: SKLabelNode) {
        let container = SKNode()
        let card = SKShapeNode(rectOf: CGSize(width: 10, height: 10), cornerRadius: 5)
        card.fillColor = Self.cardFill
        card.strokeColor = Self.cardBorder
        card.lineWidth = 2
        let shadow = SKShapeNode(rectOf: CGSize(width: 10, height: 10), cornerRadius: 5)
        shadow.name = "cardShadow"
        shadow.fillColor = SKColor(white: 0.10, alpha: 0.16)
        shadow.strokeColor = .clear
        shadow.position = CGPoint(x: 0, y: -3)
        card.addChild(shadow)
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
        let corner = height / 2.4
        card.path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        if let shadow = card.childNode(withName: "cardShadow") as? SKShapeNode {
            shadow.path = CGPath(roundedRect: rect.offsetBy(dx: 0, dy: -3),
                                 cornerWidth: corner, cornerHeight: corner, transform: nil)
        }
    }
}
