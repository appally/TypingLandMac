import Foundation
import TypeStarCore

// MARK: - 统一游戏记分协议（源自 Typesy 20 游戏逆向，report/games-deep-analysis.md）
//
// Typesy 全部游戏共用一族同构结算公式，本文件把它移植成一套配置驱动的记分板：
//
//   每键    score += 10 × 连击倍率          （ztype：score += multiplier）
//   每词    score += 10 × 词长 + 10 × 连击   （speed-builder：10×len + 10×streak）
//   倍率    连击 ≥15 → ×2，≥35 → ×3，打错归 1（ztype 阶梯按局长归一，见下）
//   技能点  SP = min(50, ceil(1.5 × ceil(score / K)))，K 按游戏分档
//   纪录    局分超个人纪录 → 纪录刷新 + SP 奖励 +3（Typesy 破纪录 bonus）
//
// 与星尘经济的关系：星尘仍按「正确键 × 准确率」在结算层入账（产品红线，
// 见 StardustLedger 注释），技能点是游戏内的表现分，两者并行不互相换算。

/// 游戏记分板：基类 `TypingGameScene` 在事件流里喂数，所有场景共享同一套
/// 计分语义；HUD（分数胶囊 + 倍率角标）由基类统一绘制，顶部中央不被任何
/// 现有场景占用（各场景自己的计数胶囊在左右两角）。
final class GameScoreboard {

    let kind: GameKind

    /// 本局的档案作用域（档案 UUID 字符串；nil = 未指定，结算时回退当前档案）。
    /// 一局游戏从开始到结算可能跨过档案切换（多窗口/多孩共机）——纪录基线与
    /// 结算入账都必须记给「开始这一局的人」，与打字统计（recordFree.forProfile）同口径
    private(set) var ownerScope: String?

    /// 本局分数
    private(set) var score: Int = 0
    /// 当前连击数（与基类 streak 同源，这里独立维护以免改基类语义）
    private(set) var combo = 0
    /// 局前个人纪录（SessionPlan 单位下历史最高局分）
    private(set) var previousRecord: Int

    /// 连击倍率：≥35 → ×3，≥15 → ×2，否则 ×1
    var multiplier: Int { Self.multiplier(forCombo: combo) }

    /// 倍率阶梯唯一出处——记分板 HUD、连击 chip、comboShout 播报、场景连击条
    /// 都从这里取，防止展示层与计分层的阈值各自漂移。
    /// 旧版沿用 ztype 的 20/50，但本项目一局只有 12 词 ≈ 54 键：×3 需要全程
    /// 零失误，对孩子等于不存在。归一到 15/35——×2 是强孩子当局能摸到的目标，
    /// ×3 仍是近乎全程零失误的荣耀档（各游戏的表现层火力档应从这里派生）
    static let comboTier2 = 15
    static let comboTier3 = 35

    static func multiplier(forCombo combo: Int) -> Int {
        if combo >= comboTier3 { return 3 }
        if combo >= comboTier2 { return 2 }
        return 1
    }

    /// 技能点：Typesy 公式族，封顶 50（letter-train 的 min(SP,50) 上限）
    var skillPoints: Int {
        min(50, Int((1.5 * Double((Double(score) / Double(kind.scoreDivisor)).rounded(.up))).rounded(.up)))
    }

    init(kind: GameKind, ownerScope: String? = nil) {
        self.kind = kind
        self.ownerScope = ownerScope
        self.previousRecord = Self.record(for: kind, scope: ownerScope)
    }

    // MARK: 事件喂数（由 TypingGameScene.handle 调用）

    /// 打对一个键
    func registerKey() {
        combo += 1
        score += 10 * multiplier
    }

    /// 打完一个词（词长按字符数）。返回本次入账的增量——场景拿它做「+N」
    /// 飞行飘字，把「敲词 → 涨分」的因果讲给孩子看（此前打完一个词分数一次
    /// 跳几百，屏上却没有任何数字呈现）
    @discardableResult
    func registerWord(length: Int) -> Int {
        let delta = 10 * max(length, 1) + 10 * combo
        score += delta
        return delta
    }

    /// 打错：连击清零（分数不倒扣——负反馈由各场景的视觉惩罚承担）
    func registerMiss() {
        combo = 0
    }

    /// 场景额外的表现分（如词堆上浮的「越高越值钱」加成、Simon 的耗时公式）
    func bonus(_ points: Int) {
        guard points > 0 else { return }
        score += points
    }

    /// 重开一局：分数连击归零，纪录基线保持（bootstrap 调用）。
    /// ownerScope 逐次传入：重开只换局不换人，纪录基线仍按本局所有者读
    func resetForSession(ownerScope: String? = nil) {
        score = 0
        combo = 0
        if let ownerScope { self.ownerScope = ownerScope }
        previousRecord = Self.record(for: kind, scope: self.ownerScope)
    }

    /// 结算：刷新个人纪录。返回是否破了纪录（调用方据此加 +3 与庆祝文案）
    @discardableResult
    func finishSession() -> Bool {
        let record = Self.record(for: kind, scope: ownerScope)
        guard score > record else {
            previousRecord = record
            return false
        }
        Self.saveRecord(score, for: kind, scope: ownerScope)
        previousRecord = score
        return true
    }

    /// 破纪录的技能点加成（Typesy 破纪录 +3）
    var recordBonus: Int { 3 }

    // MARK: 纪录存取（档案账本优先，UserDefaults 兜底迁移）

    /// 高分读取（AppModel 注入档案存取；nil = UserDefaults 兜底，测试/诊断态）。
    /// 注入后旧 UserDefaults 纪录仍作只读兜底：老用户升级后瓦片先显示历史纪录，
    /// 首次破纪录入账即迁进档案（profiles.json 从此带得走游戏进度）。
    /// scope = 本局所有者（档案 UUID 串）；nil = 当前档案（历史行为）
    static var recordProvider: ((GameKind, _ scope: String?) -> Int?)?
    /// 高分写入（档案账本）；nil = 写 UserDefaults
    static var recordSaver: ((GameKind, Int, _ scope: String?) -> Void)?
    /// 结算上报（AppModel 注入）：每完成一局上报局分/技能点/是否破纪录 → 档案账本。
    /// 技能点此前只在结算飘字里出现一次就蒸发，现在累计进 profile.gameSP。
    /// owner = 本局所有者（档案 UUID 串）；结算记给开始这一局的人，而非结算时的当前档案
    static var settlementSink: ((GameKind, _ score: Int, _ sp: Int,
                                 _ brokeRecord: Bool, _ owner: String?) -> Void)?

    /// 纪录的档案作用域。由 AppModel 启动时注入当前档案 id——纪录曾按设备全局
    /// 存（TypeStar.GameRecord.<kind>），多孩共机时二宝永远在挑战大宝的分数。
    /// nil（未注入/诊断态）回退 shared 桶。仅 UserDefaults 兜底路径使用
    static var scoreScopeProvider: (() -> String?)?

    private static func defaultsKey(for kind: GameKind, scope: String? = nil) -> String {
        let resolved = scope ?? scoreScopeProvider?() ?? "shared"
        return "TypeStar.GameRecord.\(resolved).\(kind.rawValue)"
    }

    /// 旧版无档案作用域的全局纪录键（只作基线回退，不再写入）
    private static func legacyKey(for kind: GameKind) -> String {
        "TypeStar.GameRecord.\(kind.rawValue)"
    }

    static func record(for kind: GameKind, scope: String? = nil) -> Int {
        if let archived = recordProvider?(kind, scope) { return archived }
        let key = defaultsKey(for: kind, scope: scope)
        if let stored = UserDefaults.standard.object(forKey: key) as? Int { return stored }
        // 档案键还没落过账时回退旧全局纪录做基线（只读）：老用户升级后
        // 各档案以全家历史最佳起步，破纪录时才写进自己的档案键
        return UserDefaults.standard.integer(forKey: legacyKey(for: kind))
    }

    static func saveRecord(_ value: Int, for kind: GameKind, scope: String? = nil) {
        if let saver = recordSaver {
            saver(kind, value, scope)
            return
        }
        UserDefaults.standard.set(value, forKey: defaultsKey(for: kind, scope: scope))
    }
}

// MARK: - 首字母桶（Typesy ztype targets[letter] 的移植，P3）
//
// ztype 用 `targets[首字母] = [敌人]` 把击键匹配降到 O(1)，锁定后 expectedKeys
// 收敛为单字符。本项目引擎按单元顺序推进（不支持乱序选词），这个结构的用武之地
// 是「多词同屏」的场景：把可见的后续词按首字母建桶，当前期望键落在某桶里时，
// 该桶的词做视觉提示（同首字母的教学联想：下一个要打的键也是它的开头）。

/// 首字母倒排索引：注册一列可见词，按首字母 O(1) 查询。
struct FirstLetterIndex {

    /// 首字母（小写）→ 词下标列表（按注册顺序）
    private var buckets: [Character: [Int]] = [:]
    /// 注册的词数（桶里存的下标上界）
    var count: Int { buckets.values.reduce(0) { $0 + $1.count } }

    /// 批量重建（换词/换局后整表重建，词数 ≤ 十几，重建比增删更简单可靠）
    mutating func rebuild(words: [String]) {
        buckets.removeAll(keepingCapacity: true)
        for (i, word) in words.enumerated() {
            guard let first = word.lowercased().first, first.isLetter else { continue }
            buckets[first, default: []].append(i)
        }
    }

    /// 期望键命中的词下标（空桶返回空数组）
    func indices(matching expected: Character?) -> [Int] {
        guard let c = expected?.lowercased().first, c.isLetter else { return [] }
        return buckets[c] ?? []
    }
}
