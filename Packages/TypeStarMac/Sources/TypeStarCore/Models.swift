import Foundation

// MARK: - 键定义

/// 手指编号（标准触打指法分工）
public enum Finger: Int, Codable, CaseIterable, Hashable {
    case leftPinky = 0
    case leftRing = 1
    case leftMiddle = 2
    case leftIndex = 3
    case rightIndex = 4
    case rightMiddle = 5
    case rightRing = 6
    case rightPinky = 7
    case thumb = 8        // 空格
    case none = -1        // 功能键（Shift/Tab 等）

    public var displayName: String {
        switch self {
        case .leftPinky: return "左小指"
        case .leftRing: return "左无名指"
        case .leftMiddle: return "左中指"
        case .leftIndex: return "左食指"
        case .rightIndex: return "右食指"
        case .rightMiddle: return "右中指"
        case .rightRing: return "右无名指"
        case .rightPinky: return "右小指"
        case .thumb: return "拇指"
        case .none: return ""
        }
    }

    /// 紧凑名（指法诊断卡片用）
    public var shortName: String {
        switch self {
        case .leftPinky: return "左小"
        case .leftRing: return "左环"
        case .leftMiddle: return "左中"
        case .leftIndex: return "左食"
        case .rightIndex: return "右食"
        case .rightMiddle: return "右中"
        case .rightRing: return "右环"
        case .rightPinky: return "右小"
        case .thumb: return "拇指"
        case .none: return ""
        }
    }
}

/// 单个物理按键。`character` 为空串时表示功能键（用 `label` 渲染）。
/// `width` 以 1u = 一个标准字母键宽为单位（含间隙）。
public struct KeyDef: Codable, Hashable, Identifiable {
    public let character: String      // 基础字符，如 "a"；功能键为 ""
    public let shift: String          // Shift 变体字符，如 "A"；无则与 character 相同
    public let finger: Int            // Finger 原始值
    public let width: Double
    public let label: String?         // 功能键文案：shift / delete / tab / caps / enter / space

    public var fingerKind: Finger { Finger(rawValue: finger) ?? .none }
    public var isSpecial: Bool { character.isEmpty }

    public init(character: String, shift: String, finger: Int, width: Double = 1, label: String? = nil) {
        self.character = character
        self.shift = shift
        self.finger = finger
        self.width = width
        self.label = label
    }

    enum CodingKeys: String, CodingKey {
        case character = "c"
        case shift = "s"
        case finger = "f"
        case width = "w"
        case label = "l"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        character = try c.decode(String.self, forKey: .character)
        shift = try c.decodeIfPresent(String.self, forKey: .shift) ?? character
        finger = try c.decode(Int.self, forKey: .finger)
        width = try c.decodeIfPresent(Double.self, forKey: .width) ?? 1
        label = try c.decodeIfPresent(String.self, forKey: .label)
    }

    /// 稳定 id：行内位置无关，用字符或标签
    public var id: String { character.isEmpty ? (label ?? "?") : character }
}

// MARK: - 键盘布局

/// 一个完整的物理键盘布局，按物理行组织。渲染与指法完全由数据驱动，
/// 后续新增 DVORAK / COLEMAK / JIS 只需增加 JSON 文件。
public struct KeyboardLayout: Codable, Hashable {
    public let name: String
    public let rows: [[KeyDef]]

    public init(name: String, rows: [[KeyDef]]) {
        self.name = name
        self.rows = rows
    }

    /// 字符 → (物理键, 是否需要 Shift)。空格映射到空格键。
    public func physicalKey(for char: Character) -> (key: KeyDef, needsShift: Bool)? {
        let s = String(char)
        if char == " " {
            for row in rows {
                for key in row where key.character == " " { return (key, false) }
            }
            return nil
        }
        for row in rows {
            for key in row {
                if key.character == s { return (key, false) }
                if !key.shift.isEmpty && key.shift == s { return (key, true) }
            }
        }
        return nil
    }

    /// 手指在主键行的落座键（"手指的家"，介绍屏锚位与键盘锚点高亮共用）。
    /// 食指取物理 F/J 凸点位——主键行第 5/8 键（三套内置布局行构一致：caps 起、
    /// 字母 10 键，Colemak/Dvorak 字符不同但凸点位不变，如 Colemak 右食指的家是
    /// N 不是 H）；其余手指优先标准基准字符（asdfjkl;），都不命中回退同手指首个键。
    public func homeAnchor(for finger: Finger) -> KeyDef? {
        guard rows.count > 2 else { return nil }
        let home = rows[2]
        if finger == .leftIndex || finger == .rightIndex {
            let slot = finger == .leftIndex ? 4 : 7
            if slot < home.count, home[slot].fingerKind == finger { return home[slot] }
        }
        let standards: Set<String> = ["a", "s", "d", "f", "j", "k", "l", ";"]
        return home.first { standards.contains($0.character) && $0.fingerKind == finger }
            ?? home.first { $0.fingerKind == finger }
    }

    // MARK: 资源加载

    /// 所有可用布局名称
    public static let availableLayouts = ["KeyboardUS", "KeyboardCOLEMAK", "KeyboardDVORAK"]

    /// 布局的显示名称映射
    public static let displayNames: [String: String] = [
        "KeyboardUS": "QWERTY",
        "KeyboardCOLEMAK": "Colemak",
        "KeyboardDVORAK": "Dvorak"
    ]

    /// 从 Core 资源包加载布局（不带扩展名），如 "KeyboardUS"
    public static func load(named name: String) throws -> KeyboardLayout {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: name])
        }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        return try decoder.decode(KeyboardLayout.self, from: data)
    }
}

// MARK: - 关卡目标

/// 星级结算门槛（准确率 + 五档 CPM）。
/// 一至三星与旧版语义逐档一致（旧档 0-3 星无需迁移）；四星/白金星是新增的
/// 精通层——「通过不是目标，白金星才是精通」（TypingClub 五星制的启示）：
/// 3★ = 满星（旧 cpmMax），4★ = 突破速度（cpm3），5★ 白金星 = 高速度且近乎零错。
public struct StageGoals: Codable, Hashable {
    public var accuracy: Double   // 0...1，达标线
    public var cpm1: Int          // ★
    public var cpm2: Int          // ★★
    public var cpmMax: Int        // ★★★（满星）
    /// ★★★★ 速度线。旧课程数据/词包缺省时回落 cpmMax + 10
    public var cpm3: Int?
    /// ★★★★★（白金星）速度线。缺省时回落 cpmMax + 20
    public var cpm4: Int?
    /// 白金星的准确率门槛（近乎零错才配白金）。缺省 0.97
    public var platinumAccuracy: Double?

    public init(accuracy: Double = 0.9, cpm1: Int = 20, cpm2: Int = 40, cpmMax: Int = 70,
                cpm3: Int? = nil, cpm4: Int? = nil, platinumAccuracy: Double? = nil) {
        self.accuracy = accuracy
        self.cpm1 = cpm1
        self.cpm2 = cpm2
        self.cpmMax = cpmMax
        self.cpm3 = cpm3
        self.cpm4 = cpm4
        self.platinumAccuracy = platinumAccuracy
    }

    /// 生效的四星/白金星速度线与白金准确率（缺省回落后四星/白金仍然可达，
    /// 旧词包不写新字段也有完整五档梯度）
    public var resolvedCpm3: Int { cpm3 ?? cpmMax + 10 }
    public var resolvedCpm4: Int { cpm4 ?? cpmMax + 20 }
    public var resolvedPlatinumAccuracy: Double { platinumAccuracy ?? 0.97 }

    /// 按准确率 + CPM 结算星级：准确率不达标一律 0 星；
    /// 4★ = 突破速度线（cpm3），白金星 = 白金速度线（cpm4）× 白金准确率双门槛
    public func stars(accuracy: Double, cpm: Double) -> Int {
        guard accuracy >= self.accuracy else { return 0 }
        if accuracy >= resolvedPlatinumAccuracy, cpm >= Double(resolvedCpm4) { return 5 }
        if cpm >= Double(resolvedCpm3) { return 4 }
        if cpm >= Double(cpmMax) { return 3 }
        if cpm >= Double(cpm2) { return 2 }
        if cpm >= Double(cpm1) { return 1 }
        return 0
    }
}
