import XCTest
@testable import TypeStarCore

final class MetricsAndPlannerTests: XCTestCase {

    private func record(date: Date, bigrams: [String: BigramHit]) -> SessionRecord {
        SessionRecord(date: date, mode: .freePractice, stageId: nil, stageTitle: nil,
                      duration: 60, keystrokes: 60, correct: 60, wrong: 0,
                      accuracy: 1, cpm: 60, wpm: 12, stars: 1,
                      bigramHistogram: bigrams)
    }

    // MARK: - Metrics

    func testConsistencyUniformIsPerfect() {
        XCTAssertEqual(Metrics.kogasa(0), 100, accuracy: 0.001)
        XCTAssertEqual(Metrics.consistency(perSecondCPM: [120, 120, 120, 120]), 100, accuracy: 0.5)
    }

    func testConsistencyWildFluctuationScoresLow() {
        let wild = Metrics.consistency(perSecondCPM: [300, 10, 280, 20])
        XCTAssertLessThan(wild, 40)
    }

    func testConsistencyInsufficientDataIsZero() {
        XCTAssertEqual(Metrics.consistency(perSecondCPM: []), 0)
        XCTAssertEqual(Metrics.consistency(perSecondCPM: [60]), 0)
    }

    func testBinBySecond() {
        XCTAssertEqual(Metrics.binBySecond(offsets: [0.5, 1.2, 1.9, 3.1], totalSeconds: 4),
                       [1, 2, 0, 1])
    }

    func testEngineFinishSettlesEarly() {
        var tick = 0.0
        let clock = { tick += 10; return Date(timeIntervalSince1970: tick) }
        let engine = TypingEngine(units: ["aaaa", "bbbb", "cccc"], clock: clock)
        XCTAssertNil(engine.finish(), "未开始时 finish 无效")
        _ = engine.input("a")
        _ = engine.input("a")
        _ = engine.input("a")
        _ = engine.input("a")
        guard case .sessionCompleted(let r)? = engine.finish() else {
            return XCTFail("finish 应结算")
        }
        XCTAssertEqual(r.correct, 4)
        XCTAssertTrue(engine.isFinished)
        XCTAssertNil(engine.input("b"), "结算后不再接受输入")
    }

    // MARK: - AdaptivePlanner

    /// targets = ["第二字符": (均毫秒, 命中数)]；同时写 "aX"/"Xa" 两方向让 a 入池
    private func drillRecord(_ targets: [Character: (ms: Double, hits: Int)]) -> SessionRecord {
        var histogram: [String: BigramHit] = [:]
        for (ch, spec) in targets {
            histogram["a\(String(ch))"] = BigramHit(hitCount: spec.hits, missCount: 0,
                                                    timeToType: spec.ms)
            if ch != "a" {
                histogram["\(String(ch))a"] = BigramHit(hitCount: spec.hits, missCount: 0,
                                                        timeToType: spec.ms)
            }
        }
        return record(date: Date(timeIntervalSince1970: 100), bigrams: histogram)
    }

    func testPlannerReturnsNilWithInsufficientData() {
        let r = drillRecord(["q": (5000, 9)])
        XCTAssertNil(AdaptivePlanner.plan(records: [r], wordPool: ["qa"]))
    }

    func testPlannerFocusesWeakestKeyAndStaysInPracticedPool() throws {
        let r = drillRecord(["q": (5000, 9), "j": (300, 9), "k": (300, 9), "l": (400, 9)])
        let pool = ["aqq", "qa", "jak", "zzz", "aql", "jakl"]
        let plan = try XCTUnwrap(AdaptivePlanner.plan(records: [r], wordPool: pool))
        XCTAssertEqual(plan.focusKeys, ["q"])
        XCTAssertEqual(plan.includedKeys, Set("aqjkl"))
        XCTAssertEqual(plan.units.first, "aqq", "重点键出现最多的词排最前")
        for word in plan.units {
            XCTAssertTrue(word.lowercased().allSatisfy { plan.includedKeys.contains($0) },
                          "不得引入未练过的键：\(word)")
        }
        // 确定性：同输入同输出（字典无序背景下必须稳定）
        let again = AdaptivePlanner.plan(records: [r], wordPool: pool)
        XCTAssertEqual(plan, again)
    }

    func testPlannerPadsWithFocusPairsWhenPoolSmall() throws {
        let r = drillRecord(["q": (5000, 9), "j": (300, 9), "k": (300, 9), "l": (400, 9)])
        let plan = try XCTUnwrap(AdaptivePlanner.plan(records: [r], wordPool: ["jak"]))
        XCTAssertEqual(plan.units.count, 15)
        XCTAssertEqual(plan.units[0], "jak")
        XCTAssertTrue(plan.units.contains { $0 == "qj" || $0 == "jq" },
                      "补齐组合应覆盖重点键")
    }

    // MARK: - 错键特训（结算页「去特训」）

    func testSessionDrillFocusesGivenKeysAndStaysInContextPool() throws {
        // "dog"/"xyz" 含池外字母，必须被过滤；含错键 t 的词排前
        let pool = ["cat", "act", "tac", "dog", "xyz"]
        let drill = try XCTUnwrap(AdaptivePlanner.sessionDrill(
            focus: ["t", "h"], context: Set("catoth"), wordPool: pool))
        XCTAssertEqual(drill.focusKeys, ["t", "h"])
        XCTAssertEqual(drill.includedKeys, Set("catoth"))
        XCTAssertEqual(drill.units.first, "act", "同分词按字母序，确定性优先")
        for word in drill.units {
            XCTAssertTrue(word.lowercased().allSatisfy { drill.includedKeys.contains($0) },
                          "不得引入本局没打过的键：\(word)")
        }
        XCTAssertEqual(drill.subtitle, "错键特训 · 重点 t·h")
    }

    func testSessionDrillPadsWithCombosWhenPoolTooSmall() throws {
        let drill = try XCTUnwrap(AdaptivePlanner.sessionDrill(
            focus: ["t"], context: ["j"], wordPool: []))
        XCTAssertEqual(drill.units.count, 15)
        XCTAssertTrue(drill.units.contains { $0 == "tj" || $0 == "jt" },
                      "词表不够时用错键×上下文组合补足")
        // 确定性：同输入同输出
        XCTAssertEqual(drill, AdaptivePlanner.sessionDrill(
            focus: ["t"], context: ["j"], wordPool: []))
    }

    func testSessionDrillReturnsNilWithoutValidFocus() {
        XCTAssertNil(AdaptivePlanner.sessionDrill(focus: [], context: ["a"], wordPool: ["aa"]))
        // 非字母键（数字/符号）不算错键——特训课文是字母词与组合
        XCTAssertNil(AdaptivePlanner.sessionDrill(focus: ["1"], context: ["a"], wordPool: ["aa"]))
    }
}
