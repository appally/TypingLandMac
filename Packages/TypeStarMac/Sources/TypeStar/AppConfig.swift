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
    /// 书房分馆 TAB（ShelfHall.rawValue：英语/诗词/文学，跨启动记忆停留的馆）
    static let shelfHall = key("shelfHall")
    static let vocabDrill = key("vocabDrill")
    /// 诗词馆学法偏好（跟练/默写按馆记忆，不与词汇馆互相带跑）
    static let poemDrill = key("poemDrill")
    /// 文库馆学法偏好（逐页/整章，独立记忆）
    static let libraryDrill = key("libraryDrill")
    static let soundEnabled = key("soundEnabled")
    static let soundVolume = key("soundVolume")
    /// 击键音色（SoundEngine.Timbre.rawValue；v1.2 音色工坊）
    static let soundTimbre = key("soundTimbre")
    /// 外观模式（AppAppearance.rawValue：system/paper/starry；v1.2 星空模式）
    static let appearance = key("appearance")
    /// 护眼休息提醒（默认开：连续练习 20 分钟温和提示一次）
    static let restReminder = key("restReminder")
    /// 「我的句子」AI 增强（默认关 = L0 模板已完整；开启 = macOS 26 端上 FM 渐进增强）
    static let aiSentencesEnabled = key("aiSentencesEnabled")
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
    /// 诊断钩子：书房分馆 TAB 直达（english/poem/library，无头截图用；
    /// 旧的 TYPESTAR_DIAG_SCROLL=词汇馆/诗词馆/文库馆 也会顺带切馆，脚本免改）
    static let diagHall = "TYPESTAR_DIAG_HALL"
    static let diagProfile = "TYPESTAR_DIAG_PROFILE"
    static let diagSettings = "TYPESTAR_DIAG_SETTINGS"
    /// 与 diagSettings=1 搭配：设置打开时落定的分组（learning|general|data|about，无头截图用）
    static let diagSettingsTab = "TYPESTAR_DIAG_SETTINGS_TAB"
    /// 启动即弹「新建玩家」弹层（受众/年级选择的无头截图机位）
    static let diagNewProfile = "TYPESTAR_DIAG_NEW_PROFILE"
    static let diagTab = "TYPESTAR_DIAG_TAB"
    static let diagIME = "TYPESTAR_DIAG_IME"
    static let diagWindow = "TYPESTAR_DIAG_WINDOW"
    static let diagAutoplay = "TYPESTAR_DIAG_AUTOPLAY"
    /// 与 diagPush=training 搭配：=benchmark 直达「基准测试」练习场（限时测速，
    /// 结算面的无头截图机位）；缺省仍是键位练习
    static let diagTraining = "TYPESTAR_DIAG_TRAINING"
    /// 配合 TYPESTAR_DIAG=1：=1 时在常规五拍之后补一拍 ~72s 的长等待自截
    /// （基准测试最短 1 分钟，常规拍全部落在开局前 22s，截不到结算面）
    static let diagLate = "TYPESTAR_DIAG_LATE"
    /// 进练习场打几个键后直接拉起退出确认弹窗（弹窗的无头截图机位，配 TYPESTAR_DIAG=1 自截）
    static let diagExitDialog = "TYPESTAR_DIAG_EXIT_DIALOG"
    static let diagMap = "TYPESTAR_DIAG_MAP"
    static let diagGame = "TYPESTAR_DIAG_GAME"
    /// 灌入演示进度与练习记录（成长页/报告页/热力图的无头截图种子）
    static let diagSeed = "TYPESTAR_DIAG_SEED"
    /// 配合 diagSeed：=child 把种子切成儿童档（星乐场 3/14 解锁机位，仅 DEBUG）
    static let diagAudience = "TYPESTAR_DIAG_AUDIENCE"
    static let snap = "TYPESTAR_SNAP"
    static let snapOut = "TYPESTAR_SNAP_OUT"
    /// 配合 snap：拍 1-mid 前先让场景空转 N 秒再拍——词云升空的「到顶悬停
    /// 示警」「气泡耗尽」是爬升数秒后的稳态，默认键节拍（0.11s/键）到不了
    static let snapHold = "TYPESTAR_SNAP_HOLD"
    /// 星乐场瓦片封面生成：=输出目录，离屏渲染 14 个场景的封面定格照
    /// （Scripts/make-game-covers.sh 的内核，仅 DEBUG）
    static let coverSnap = "TYPESTAR_COVERSNAP"
    static let snapResult = "TYPESTAR_SNAP_RESULT"
    static let snapMascot = "TYPESTAR_SNAP_MASCOT"
    /// CosmosKit 六原语套件机位（第 1 周验收 + 回归基准）
    static let snapCosmos = "TYPESTAR_SNAP_COSMOS"
    /// 成绩分享卡机位（§4.5 布局回归基准）
    static let snapShare = "TYPESTAR_SNAP_SHARE"
    static let stress = "TYPESTAR_STRESS"
    /// 存档目录隔离（测试/自动打分专用，避免污染真实进度）
    static let store = "TYPESTAR_STORE"
    /// 书店诊断：=1 预填全部内购权益（无头截图/自动回归不需沙盒账号，仅 DEBUG）
    static let storeUnlock = "TYPESTAR_STORE_UNLOCK"
    /// 外观诊断：paper|starry|system 强制指定外观（星空模式的截图回归机位，仅 DEBUG）
    static let diagAppearance = "TYPESTAR_DIAG_APPEARANCE"
}
