import XCTest
@testable import TypeStar

/// 统一游戏记分协议（GameScoreKit）：倍率阶梯、计分事件、技能点公式、纪录存取。
/// 这是 13 个游戏共用的结算底座，纯逻辑，必须钉死。
final class GameScoreKitTests: XCTestCase {

    private func cleanRecords(kind: GameKind) {
        UserDefaults.standard.removeObject(forKey: "TypeStar.GameRecord.shared.\(kind.rawValue)")
        UserDefaults.standard.removeObject(forKey: "TypeStar.GameRecord.\(kind.rawValue)")
    }

    /// 宿主 App 运行（xcodebuild test）时 AppModel 会注入档案账本闭包，record(for:)
    /// 优先读档案（本机真实高分），测试清 UserDefaults 不再生效；本类钉纯逻辑，
    /// 必须摘除注入回到 UserDefaults 路径（swift test 无宿主、注入本就是 nil）
    private func resetInjections() {
        GameScoreboard.recordProvider = nil
        GameScoreboard.recordSaver = nil
        GameScoreboard.settlementSink = nil
        GameScoreboard.scoreScopeProvider = nil
    }

    override func setUp() {
        super.setUp()
        resetInjections()
    }

    override func tearDown() {
        resetInjections()
        for kind in GameKind.allCases { cleanRecords(kind: kind) }
        super.tearDown()
    }

    // MARK: 倍率阶梯（ztype 阶梯按局长归一：≥15 → ×2，≥35 → ×3）

    func test倍率阶梯() {
        XCTAssertEqual(GameScoreboard.multiplier(forCombo: 0), 1)
        XCTAssertEqual(GameScoreboard.multiplier(forCombo: 14), 1)
        XCTAssertEqual(GameScoreboard.multiplier(forCombo: GameScoreboard.comboTier2), 2)
        XCTAssertEqual(GameScoreboard.multiplier(forCombo: GameScoreboard.comboTier3 - 1), 2)
        XCTAssertEqual(GameScoreboard.multiplier(forCombo: GameScoreboard.comboTier3), 3)
        XCTAssertEqual(GameScoreboard.multiplier(forCombo: 500), 3)
    }

    // MARK: 计分事件

    func test按键计分与连击倍率() {
        let board = GameScoreboard(kind: .appleCatch)
        // 前 14 键 ×1：每次 +10
        for _ in 0..<14 { board.registerKey() }
        XCTAssertEqual(board.score, 140)
        XCTAssertEqual(board.combo, 14)
        // 第 15 键起 ×2
        board.registerKey()
        XCTAssertEqual(board.score, 140 + 20)
        // 第 35 键起 ×3
        for _ in 0..<20 { board.registerKey() }
        XCTAssertEqual(board.combo, 35)
        let before = board.score
        board.registerKey()
        XCTAssertEqual(board.score, before + 30)
    }

    func test词计分与失误清零() {
        let board = GameScoreboard(kind: .sword)
        for _ in 0..<5 { board.registerKey() }
        // 词分 = 10×词长 + 10×连击（combo 5、4 字词 → 40 + 50 = 90）
        let delta = board.registerWord(length: 4)
        XCTAssertEqual(delta, 90)
        XCTAssertEqual(board.score, 50 + 90)
        // 失误：连击清零、分数不倒扣
        board.registerMiss()
        XCTAssertEqual(board.combo, 0)
        XCTAssertEqual(board.score, 140)
        // 清零后词分基线回落（combo 0、3 字词 → 30 + 0）
        XCTAssertEqual(board.registerWord(length: 3), 30)
    }

    func test额外表现分只加不减() {
        let board = GameScoreboard(kind: .starFlap)
        board.bonus(25)
        XCTAssertEqual(board.score, 25)
        board.bonus(0)
        board.bonus(-5)
        XCTAssertEqual(board.score, 25, "非正数 bonus 不入账")
    }

    // MARK: 技能点公式 SP = min(50, 1.5×ceil(score/K))

    func test技能点分档与封顶() {
        // K=400：score 1600 → ceil=4 → 6
        let normal = GameScoreboard(kind: .appleCatch)
        normal.bonus(1600)
        XCTAssertEqual(normal.skillPoints, 6)
        // 不足一档：score 399 → ceil=1 → 2
        let low = GameScoreboard(kind: .appleCatch)
        low.bonus(399)
        XCTAssertEqual(low.skillPoints, 2)
        // K=120（记忆类）：score 600 → ceil=5 → 8
        let memory = GameScoreboard(kind: .keyMemory)
        memory.bonus(600)
        XCTAssertEqual(memory.skillPoints, 8)
        // 封顶 50
        let huge = GameScoreboard(kind: .appleCatch)
        huge.bonus(10_000_000)
        XCTAssertEqual(huge.skillPoints, 50)
        // 零分零技能点
        XCTAssertEqual(GameScoreboard(kind: .appleCatch).skillPoints, 0)
    }

    // MARK: 纪录存取（shared 兜底作用域）

    func test纪录刷新与破纪录回报() {
        cleanRecords(kind: .starFlap)
        let first = GameScoreboard(kind: .starFlap)
        XCTAssertEqual(first.previousRecord, 0, "干净环境下无纪录")
        first.bonus(300)
        XCTAssertTrue(first.finishSession(), "首次入账即破纪录")
        XCTAssertEqual(GameScoreboard.record(for: .starFlap), 300)

        // 低于纪录：不刷新、返回 false
        let second = GameScoreboard(kind: .starFlap)
        XCTAssertEqual(second.previousRecord, 300)
        second.bonus(299)
        XCTAssertFalse(second.finishSession())
        XCTAssertEqual(GameScoreboard.record(for: .starFlap), 300)

        // 超过纪录：刷新
        second.resetForSession()
        second.bonus(500)
        XCTAssertTrue(second.finishSession())
        XCTAssertEqual(GameScoreboard.record(for: .starFlap), 500)
    }

    func test重开局保持纪录基线() {
        cleanRecords(kind: .balloons)
        let board = GameScoreboard(kind: .balloons)
        board.bonus(100)
        XCTAssertTrue(board.finishSession())
        // 重开：分数连击清零，纪录基线保留
        board.resetForSession()
        XCTAssertEqual(board.score, 0)
        XCTAssertEqual(board.combo, 0)
        XCTAssertEqual(board.previousRecord, 100)
    }
}
