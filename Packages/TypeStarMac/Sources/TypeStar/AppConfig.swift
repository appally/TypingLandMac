import Foundation

/// 应用偏好键与诊断环境变量的单一来源。
///
/// 2026-09 去旧品牌化：UserDefaults 键前缀从 `TypingLand.*` 迁到 `TypeStar.*`。
/// 旧键首次读取时自动搬运到新键并删除旧键（用户无感，键值不变）；
/// 之后写入只写新键。诊断环境变量同步改为 `TYPESTAR_*`（仅诊断/截图用）。
enum AppPreferences {
    private static let prefix = "TypeStar."
    private static let legacyPrefix = "TypingLand."

    // MARK: 偏好键（新增键一律定义在这里，禁止在调用点内联字符串）

    static let keyboardLayout = key("keyboardLayout")
    static let lastTab = key("lastTab")
    static let vocabDrill = key("vocabDrill")
    static let soundEnabled = key("soundEnabled")
    static let soundVolume = key("soundVolume")
    /// 练习页手型引导模式（HandGuideMode.rawValue）
    static let handGuide = key("handGuide")
    /// 练习字号（small/normal/large）
    static let practiceFontScale = key("practiceFontScale")
    /// 严格模式容错档（0=立即阻断 / 1=容错1键 / 2=容错2键）
    static let blockTolerance = key("blockTolerance")

    private static func key(_ name: String) -> String { prefix + name }

    private static func legacyName(of key: String) -> String? {
        guard key.hasPrefix(prefix) else { return nil }
        return legacyPrefix + key.dropFirst(prefix.count)
    }

    // MARK: 读取（旧键命中即迁移：写新删旧）

    static func object(forKey key: String) -> Any? {
        let d = UserDefaults.standard
        if let value = d.object(forKey: key) { return value }
        guard let legacyName = legacyName(of: key),
              let value = d.object(forKey: legacyName) else { return nil }
        d.set(value, forKey: key)
        d.removeObject(forKey: legacyName)
        return value
    }

    static func string(forKey key: String) -> String? {
        object(forKey: key) as? String
    }

    static func bool(forKey key: String) -> Bool? {
        object(forKey: key) as? Bool
    }

    static func int(forKey key: String) -> Int? {
        object(forKey: key) as? Int
    }

    // MARK: 写入（只写新键，顺带清掉可能残留的旧键）

    static func set(_ value: Any?, forKey key: String) {
        let d = UserDefaults.standard
        if let value {
            d.set(value, forKey: key)
        } else {
            d.removeObject(forKey: key)
        }
        if let legacyName = legacyName(of: key) {
            d.removeObject(forKey: legacyName)
        }
    }
}

/// 诊断/无头截图钩子的环境变量名（全部只在 DEBUG 诊断流程里读取）。
enum AppDiagnostics {
    static let diag = "TYPESTAR_DIAG"
    static let diagPush = "TYPESTAR_DIAG_PUSH"
    /// 与 diagPush=vocab 搭配：seeWord|seeMeaning|dictation|sentence（默认 seeMeaning）
    static let diagDrill = "TYPESTAR_DIAG_DRILL"
    static let diagScroll = "TYPESTAR_DIAG_SCROLL"
    static let diagProfile = "TYPESTAR_DIAG_PROFILE"
    static let diagSettings = "TYPESTAR_DIAG_SETTINGS"
    static let diagTab = "TYPESTAR_DIAG_TAB"
    static let diagIME = "TYPESTAR_DIAG_IME"
    static let diagWindow = "TYPESTAR_DIAG_WINDOW"
    static let diagAutoplay = "TYPESTAR_DIAG_AUTOPLAY"
    static let diagMap = "TYPESTAR_DIAG_MAP"
    static let diagGame = "TYPESTAR_DIAG_GAME"
    /// 灌入演示进度与练习记录（成长页/报告页/热力图的无头截图种子）
    static let diagSeed = "TYPESTAR_DIAG_SEED"
    static let snap = "TYPESTAR_SNAP"
    static let snapOut = "TYPESTAR_SNAP_OUT"
    static let snapResult = "TYPESTAR_SNAP_RESULT"
    static let snapMascot = "TYPESTAR_SNAP_MASCOT"
    /// CosmosKit 六原语套件机位（第 1 周验收 + 回归基准）
    static let snapCosmos = "TYPESTAR_SNAP_COSMOS"
    /// 成绩分享卡机位（§4.5 布局回归基准）
    static let snapShare = "TYPESTAR_SNAP_SHARE"
    static let stress = "TYPESTAR_STRESS"
    /// 存档目录隔离（测试/自动打分专用，避免污染真实进度）
    static let store = "TYPESTAR_STORE"
}
