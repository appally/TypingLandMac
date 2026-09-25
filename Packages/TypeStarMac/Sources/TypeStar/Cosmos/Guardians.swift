import SwiftUI
import TypeStarCore

// MARK: - 世界守护兽图鉴（v2 §4.4）
// 五只伙伴对应五个世界，解锁条件 = 对应世界毕业测验 ★★（词汇大陆任一课 ★★）。
// 全部 Canvas 程序化绘制，工艺沿用 StarMascot 的墨色勾线平涂；锁定态 = 同一绘制的
// 单色剪影（mono），零额外美术、零图片资产。

enum GuardianKind: Int, CaseIterable, Identifiable {
    case mole = 0            // 起步草原 · 咕噜鼹鼠
    case cloudSheep = 1      // 上排山丘 · 云朵羊
    case lighthouseCrab = 2  // 下排海岸 · 灯塔蟹
    case wordDragon = 3      // 词语之城 · 词龙
    case bookWorm = 4        // 词汇大陆 · 书虫

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .mole: return "咕噜鼹鼠"
        case .cloudSheep: return "云朵羊"
        case .lighthouseCrab: return "灯塔蟹"
        case .wordDragon: return "词龙"
        case .bookWorm: return "书虫"
        }
    }

    /// 卡片底色点缀（解锁态）
    var tint: Color {
        switch self {
        case .mole: return Color(hex: "#8B5E3C")
        case .cloudSheep: return Duo.blue
        case .lighthouseCrab: return Color(hex: "#FF6B6B")
        case .wordDragon: return Duo.green
        case .bookWorm: return Color(hex: "#8EE000")
        }
    }

    var unlockHint: String {
        switch self {
        case .mole: return "起步草原 · 毕业测验 ★★"
        case .cloudSheep: return "上排山丘 · 毕业测验 ★★"
        case .lighthouseCrab: return "下排海岸 · 毕业测验 ★★"
        case .wordDragon: return "词语之城 · 毕业测验 ★★"
        case .bookWorm: return "词汇大陆 · 任一课 ★★"
        }
    }

    /// 解锁判定：内置世界看毕业测验（isBoss）星级，词汇大陆看 901+ 任一关
    static func unlockedSet(stageStars: [Int: Int], worlds: [WorldData]) -> Set<GuardianKind> {
        var set = Set<GuardianKind>()
        for kind in allCases {
            switch kind {
            case .bookWorm:
                if stageStars.contains(where: { $0.key >= 901 && $0.value >= 2 }) {
                    set.insert(kind)
                }
            default:
                guard let world = worlds.first(where: { $0.id == kind.rawValue + 1 }) else { continue }
                let boss = world.stages.first(where: \.isBoss) ?? world.stages.last
                if let boss, (stageStars[boss.id] ?? 0) >= 2 { set.insert(kind) }
            }
        }
        return set
    }
}

/// 守护兽绘制（100×100 视口等比缩放）
struct GuardianCreatureView: View {
    var kind: GuardianKind
    /// 锁定剪影：所有填充/描边换单色
    var mono = false

    var body: some View {
        Canvas { ctx, size in
            var ctx = ctx
            ctx.scaleBy(x: size.width / 100, y: size.height / 100)
            switch kind {
            case .mole: drawMole(&ctx, mono: mono)
            case .cloudSheep: drawCloudSheep(&ctx, mono: mono)
            case .lighthouseCrab: drawLighthouseCrab(&ctx, mono: mono)
            case .wordDragon: drawWordDragon(&ctx, mono: mono)
            case .bookWorm: drawBookWorm(&ctx, mono: mono)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel(kind.name)
    }

    private static let inkHex = "#14203B"
    private static let silhouetteHex = "#C9CBD6"

    // MARK: 咕噜鼹鼠（棕色圆身 + 金铲子）

    private func drawMole(_ ctx: inout GraphicsContext, mono: Bool) {
        let ink = Color(hex: mono ? Self.silhouetteHex : Self.inkHex)
        let body = Color(hex: mono ? Self.silhouetteHex : "#8B5E3C")
        let belly = Color(hex: mono ? Self.silhouetteHex : "#C69B7B")
        let stroke = StrokeStyle(lineWidth: 2.6, lineCap: .round)

        // 铲子（举在身侧）
        var handle = Path()
        handle.move(to: CGPoint(x: 76, y: 48))
        handle.addLine(to: CGPoint(x: 84, y: 28))
        ctx.stroke(handle, with: .color(ink), lineWidth: 3.4)
        ctx.fill(ellipse((84, 24), 7, 5.5), with: .color(mono ? ink : Duo.yellow))
        if !mono { ctx.stroke(ellipse((84, 24), 7, 5.5), with: .color(ink), lineWidth: 2.2) }

        // 身体与肚皮
        ctx.fill(ellipse((46, 58), 26, 22), with: .color(body))
        ctx.stroke(ellipse((46, 58), 26, 22), with: .color(ink), lineWidth: stroke.lineWidth)
        ctx.fill(ellipse((46, 65), 15, 12), with: .color(belly))
        // 耳朵
        for x in [CGFloat(30), 62] {
            ctx.fill(circle((x, 38), 5), with: .color(body))
            ctx.stroke(circle((x, 38), 5), with: .color(ink), lineWidth: 2.2)
        }
        // 眼睛 + 鼻子 + 胡须
        if !mono {
            for x in [CGFloat(38), 54] {
                ctx.fill(circle((x, 52), 2.6), with: .color(ink))
                ctx.fill(circle((x + 1, 51), 0.9), with: .color(.white))
            }
            ctx.fill(ellipse((46, 59), 4.4, 3.4), with: .color(Color(hex: "#FF9FBA")))
        let whiskers: [(CGFloat, CGFloat, CGFloat, CGFloat)] =
            [(28, 58, 38, 60), (28, 64, 38, 63), (64, 58, 54, 60), (64, 64, 54, 63)]
        for (x1, y1, x2, y2) in whiskers {
                var w = Path(); w.move(to: CGPoint(x: x1, y: y1)); w.addLine(to: CGPoint(x: x2, y: y2))
                ctx.stroke(w, with: .color(ink.opacity(0.7)), lineWidth: 1.2)
            }
        }
        // 前爪
        for x in [CGFloat(34), 58] {
            ctx.fill(ellipse((x, 76), 7, 5), with: .color(body))
            ctx.stroke(ellipse((x, 76), 7, 5), with: .color(ink), lineWidth: 2.2)
        }
    }

    // MARK: 云朵羊（蓬松云团 + 淡蓝脸）

    private func drawCloudSheep(_ ctx: inout GraphicsContext, mono: Bool) {
        let ink = Color(hex: mono ? Self.silhouetteHex : Self.inkHex)
        let wool = Color(hex: mono ? Self.silhouetteHex : "#FFFFFF")
        let face = Color(hex: mono ? Self.silhouetteHex : "#C7E3F8")
        let stroke = StrokeStyle(lineWidth: 2.6, lineCap: .round)

        // 腿
        for x in [CGFloat(44), 58] {
            ctx.fill(ellipse((x, 78), 3.4, 6), with: .color(ink))
        }
        // 云团（错位圆互相叠出蓬松感）
        let puffs: [(CGFloat, CGFloat, CGFloat)] = [(36, 54, 13), (50, 46, 16), (64, 54, 12), (43, 62, 11), (58, 63, 11)]
        for c in puffs {
            ctx.fill(circle((c.0, c.1), c.2), with: .color(wool))
            ctx.stroke(circle((c.0, c.1), c.2), with: .color(ink), lineWidth: stroke.lineWidth)
        }
        // 脸与耳朵
        ctx.fill(ellipse((43, 50), 10, 9), with: .color(face))
        ctx.stroke(ellipse((43, 50), 10, 9), with: .color(ink), lineWidth: 2.2)
        for (x, y) in [(CGFloat(33), CGFloat(46)), (CGFloat(53), CGFloat(46))] {
            ctx.fill(ellipse((x, y), 4, 2.6), with: .color(face))
            ctx.stroke(ellipse((x, y), 4, 2.6), with: .color(ink), lineWidth: 1.8)
        }
        if !mono {
            for x in [CGFloat(40), 47] { ctx.fill(circle((x, 49), 1.7), with: .color(ink)) }
            var smile = Path()
            smile.addArc(center: CGPoint(x: 43.5, y: 52.5), radius: 2.6,
                         startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false)
            ctx.stroke(smile, with: .color(ink), lineWidth: 1.8)
        }
    }

    // MARK: 灯塔蟹（珊瑚红蟹身 + 壳上小灯塔）

    private func drawLighthouseCrab(_ ctx: inout GraphicsContext, mono: Bool) {
        let ink = Color(hex: mono ? Self.silhouetteHex : Self.inkHex)
        let shell = Color(hex: mono ? Self.silhouetteHex : "#FF6B6B")
        let stroke = StrokeStyle(lineWidth: 2.6, lineCap: .round)

        // 螯（左右大圆 + 缺口线）
        for (x, flip) in [(CGFloat(20), CGFloat(-1)), (CGFloat(80), CGFloat(1))] {
            ctx.fill(circle((x, 52), 9), with: .color(shell))
            ctx.stroke(circle((x, 52), 9), with: .color(ink), lineWidth: stroke.lineWidth)
            var notch = Path()
            notch.move(to: CGPoint(x: x, y: 52))
            notch.addLine(to: CGPoint(x: x + 9 * flip, y: 45))
            ctx.stroke(notch, with: .color(ink), lineWidth: 2)
        }
        // 腿
        let legs: [(CGFloat, CGFloat, CGFloat, CGFloat)] =
            [(36, 72, 30, 82), (46, 75, 42, 85), (54, 75, 58, 85), (64, 72, 70, 82)]
        for (x1, y1, x2, y2) in legs {
            var leg = Path()
            leg.move(to: CGPoint(x: x1, y: y1)); leg.addLine(to: CGPoint(x: x2, y: y2))
            ctx.stroke(leg, with: .color(ink), lineWidth: 3)
        }
        // 身体
        ctx.fill(ellipse((50, 64), 24, 16), with: .color(shell))
        ctx.stroke(ellipse((50, 64), 24, 16), with: .color(ink), lineWidth: stroke.lineWidth)
        // 壳上小灯塔（白塔身 + 红条纹 + 红顶）
        ctx.fill(rrect((44, 38, 12, 18), 2.5), with: .color(mono ? ink : .white))
        if !mono {
            ctx.fill(rrect((44, 41, 12, 3.4), 1), with: .color(shell))
            ctx.fill(rrect((44, 48, 12, 3.4), 1), with: .color(shell))
        }
        if !mono { ctx.stroke(rrect((44, 38, 12, 18), 2.5), with: .color(ink), lineWidth: 2) }
        ctx.fill(circle((50, 35), 4), with: .color(mono ? ink : shell))
        if !mono {
            ctx.stroke(circle((50, 35), 4), with: .color(ink), lineWidth: 1.8)
            ctx.fill(circle((50, 34.4), 1.3), with: .color(Duo.yellow))
        }
        // 眼睛（触角举起）
        for x in [CGFloat(40), 60] {
            var stalk = Path()
            stalk.move(to: CGPoint(x: x, y: 54)); stalk.addLine(to: CGPoint(x: x, y: 46))
            ctx.stroke(stalk, with: .color(ink), lineWidth: 2.2)
            ctx.fill(circle((x, 43), 3.6), with: .color(mono ? ink : .white))
            if !mono {
                ctx.stroke(circle((x, 43), 3.6), with: .color(ink), lineWidth: 1.6)
                ctx.fill(circle((x, 43), 1.5), with: .color(ink))
            }
        }
    }

    // MARK: 词龙（绿龙 + 举字母瓦片）

    private func drawWordDragon(_ ctx: inout GraphicsContext, mono: Bool) {
        let ink = Color(hex: mono ? Self.silhouetteHex : Self.inkHex)
        let body = Color(hex: mono ? Self.silhouetteHex : "#58CC02")
        let belly = Color(hex: mono ? Self.silhouetteHex : "#B6E388")
        let stroke = StrokeStyle(lineWidth: 2.6, lineCap: .round)

        // 尾巴
        var tail = Path()
        tail.move(to: CGPoint(x: 30, y: 62))
        tail.addLine(to: CGPoint(x: 16, y: 54))
        tail.addLine(to: CGPoint(x: 28, y: 72))
        tail.closeSubpath()
        ctx.fill(tail, with: .color(body))
        ctx.stroke(tail, with: .color(ink), lineWidth: 2.2)
        // 身体与肚皮
        ctx.fill(ellipse((46, 62), 20, 16), with: .color(body))
        ctx.stroke(ellipse((46, 62), 20, 16), with: .color(ink), lineWidth: stroke.lineWidth)
        if !mono { ctx.fill(ellipse((46, 67), 11, 8), with: .color(belly)) }
        // 头 + 吻部 + 角
        ctx.fill(circle((64, 42), 13), with: .color(body))
        ctx.stroke(circle((64, 42), 13), with: .color(ink), lineWidth: stroke.lineWidth)
        ctx.fill(ellipse((74, 48), 8, 6), with: .color(body))
        ctx.stroke(ellipse((74, 48), 8, 6), with: .color(ink), lineWidth: 2.2)
        for (x1, y1) in [(CGFloat(60), CGFloat(30)), (CGFloat(68), CGFloat(29))] {
            var horn = Path()
            horn.move(to: CGPoint(x: x1 - 3, y: y1 + 4))
            horn.addLine(to: CGPoint(x: x1, y: y1 - 4))
            horn.addLine(to: CGPoint(x: x1 + 3, y: y1 + 4))
            horn.closeSubpath()
            ctx.fill(horn, with: .color(mono ? ink : belly))
            if !mono { ctx.stroke(horn, with: .color(ink), lineWidth: 1.8) }
        }
        if !mono {
            ctx.fill(circle((61, 39), 3.2), with: .color(.white))
            ctx.fill(circle((62, 39.4), 1.6), with: .color(ink))
            ctx.fill(circle((78, 50), 1.2), with: .color(ink))
        }
        // 前爪举字母瓦片
        ctx.fill(rrect((20, 40, 17, 17), 3.5), with: .color(mono ? ink : .white))
        if !mono {
            ctx.stroke(rrect((20, 40, 17, 17), 3.5), with: .color(ink), lineWidth: 2.4)
            let letter = ctx.resolve(
                Text("A").font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.green))
            ctx.draw(letter, at: CGPoint(x: 28.5, y: 48.5))
        }
    }

    // MARK: 书虫（绿虫伏在蓝书上）

    private func drawBookWorm(_ ctx: inout GraphicsContext, mono: Bool) {
        let ink = Color(hex: mono ? Self.silhouetteHex : Self.inkHex)
        let worm = Color(hex: mono ? Self.silhouetteHex : "#8EE000")
        let book = Color(hex: mono ? Self.silhouetteHex : "#1CB0F6")
        let stroke = StrokeStyle(lineWidth: 2.6, lineCap: .round)

        // 书（封底 + 页口）
        ctx.fill(rrect((24, 62, 52, 20), 4), with: .color(book))
        ctx.stroke(rrect((24, 62, 52, 20), 4), with: .color(ink), lineWidth: stroke.lineWidth)
        if !mono {
            ctx.fill(rrect((27, 65, 46, 4), 2), with: .color(.white.opacity(0.85)))
            var spine = Path()
            spine.move(to: CGPoint(x: 50, y: 62)); spine.addLine(to: CGPoint(x: 50, y: 82))
            ctx.stroke(spine, with: .color(ink.opacity(0.5)), lineWidth: 1.6)
        }
        // 虫身（三节圆从书里拱起）
        let segments: [(CGFloat, CGFloat, CGFloat)] = [(40, 54, 9), (53, 45, 10), (65, 52, 8.4)]
        for c in segments {
            ctx.fill(circle((c.0, c.1), c.2), with: .color(worm))
            ctx.stroke(circle((c.0, c.1), c.2), with: .color(ink), lineWidth: stroke.lineWidth)
        }
        // 触角
        if !mono {
            for (x, y) in [(CGFloat(62), CGFloat(44)), (CGFloat(68), CGFloat(45))] {
                var a = Path()
                a.move(to: CGPoint(x: x, y: y)); a.addLine(to: CGPoint(x: x + 3, y: y - 6))
                ctx.stroke(a, with: .color(ink), lineWidth: 1.8)
                ctx.fill(circle((x + 3, y - 7), 1.5), with: .color(ink))
            }
            // 脸：眼睛 + 笑
            for x in [CGFloat(63), 69] { ctx.fill(circle((x, 50), 1.8), with: .color(ink)) }
            var smile = Path()
            smile.addArc(center: CGPoint(x: 66, y: 54), radius: 3,
                         startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false)
            ctx.stroke(smile, with: .color(ink), lineWidth: 1.8)
        }
    }

    // MARK: 几何工具

    private func circle(_ c: (CGFloat, CGFloat), _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.0 - r, y: c.1 - r, width: r * 2, height: r * 2))
    }

    private func ellipse(_ c: (CGFloat, CGFloat), _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.0 - rx, y: c.1 - ry, width: rx * 2, height: ry * 2))
    }

    private func rrect(_ rect: (CGFloat, CGFloat, CGFloat, CGFloat), _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: rect.0, y: rect.1, width: rect.2, height: rect.3), cornerRadius: r)
    }
}
