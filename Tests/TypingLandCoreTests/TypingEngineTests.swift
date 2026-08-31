import XCTest
@testable import TypingLandCore

final class TypingEngineTests: XCTestCase {

    /// 可手动推进的假时钟
    private final class FakeClock {
        var now = Date(timeIntervalSince1970: 0)
        var closure: () -> Date { { [weak self] in self!.now } }
        func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
    }

    private func type(_ engine: TypingEngine, _ text: String) -> [KeyResult?] {
        text.map { engine.input($0) }
    }

    // MARK: 基本流程

    func testCorrectTypingCompletesSession() {
        let clock = FakeClock()   // 假时钟保证 duration 精确为 0
        let engine = TypingEngine(units: ["ab"], clock: clock.closure)
        let results = type(engine, "ab")
        XCTAssertEqual(results, [.correct, .sessionCompleted(.init(
            duration: 0, keystrokes: 2, correct: 2, wrong: 0, accuracy: 1, cpm: 0, stars: 0
        ))])
        XCTAssertTrue(engine.isFinished)
        XCTAssertNil(engine.expected)
    }

    func testMultiUnitFlow() {
        let engine = TypingEngine(units: ["hi", "ok"])
        XCTAssertEqual(engine.input("h"), .correct)
        XCTAssertEqual(engine.input("i"), .unitCompleted)
        XCTAssertEqual(engine.input("o"), .correct)
        guard case .sessionCompleted = engine.input("k")! else {
            return XCTFail("应结束会话")
        }
        XCTAssertEqual(engine.keystrokes, 4)
    }

    func testWrongKeyDoesNotAdvance() {
        let engine = TypingEngine(units: ["ab"])
        XCTAssertEqual(engine.input("x"), .wrong(expected: "a"))
        XCTAssertEqual(engine.input("y"), .wrong(expected: "a"))
        XCTAssertEqual(engine.mistypes["a"], 2)
        XCTAssertEqual(engine.expected, "a")
        // 打对后正常推进
        XCTAssertEqual(engine.input("a"), .correct)
        XCTAssertEqual(engine.expected, "b")
    }

    func testEmptyUnitsIgnored() {
        let engine = TypingEngine(units: ["", "a", ""])
        XCTAssertEqual(engine.units, ["a"])
    }

    func testInputAfterFinishReturnsNil() {
        let engine = TypingEngine(units: ["a"])
        _ = type(engine, "a")
        XCTAssertNil(engine.input("a"))
    }

    // MARK: 统计与计时

    func testAccuracyAndCPMWithFakeClock() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["abcd"], clock: clock.closure)
        // 末键即终局：4 键用时 7.5s（首键 t=0）→ CPM = 32，准确率 100%
        for c in "abcd" {
            engine.input(c)
            clock.advance(2.5)
        }
        let stats = engine.liveStats()
        XCTAssertEqual(stats.correct, 4)
        XCTAssertEqual(stats.wrong, 0)
        XCTAssertEqual(stats.accuracy, 1, accuracy: 0.001)
        XCTAssertEqual(stats.overallCPM, 32, accuracy: 0.5)
        XCTAssertEqual(stats.elapsed, 7.5, accuracy: 0.001)
    }

    func testAccuracyWithMistypes() {
        let engine = TypingEngine(units: ["ab"])
        _ = type(engine, "xayb")   // 2 错 2 对
        let stats = engine.liveStats()
        XCTAssertEqual(stats.accuracy, 0.5, accuracy: 0.001)
        XCTAssertEqual(engine.keystrokes, 4)
        // a、b 各被误击一次
        XCTAssertEqual(engine.mistypes["a"], 1)
        XCTAssertEqual(engine.mistypes["b"], 1)
    }

    func testMistypesSortedDescending() {
        let engine = TypingEngine(units: ["abc"])
        _ = type(engine, "xxaybbc")   // a 误 2 次，b 误 2 次... a:2 b:1? 计算：x,a→a错1? 见下
        // 序列: x(错a) x(错a) a(对) y(错b) y(错b) b(对) b? c 尚未打
        let stats = engine.liveStats()
        XCTAssertFalse(stats.mistypes.isEmpty)
        XCTAssertTrue(stats.mistypes[0].1 >= stats.mistypes.last!.1)
    }

    func testRollingCPMUsesRecentWindowOnly() {
        let clock = FakeClock()
        let engine = TypingEngine(units: [String(repeating: "a", count: 20)], clock: clock.closure)
        // 前 10 秒打 5 键，随后停 30 秒：滑动 CPM 应接近 0，全程 CPM ≈ 5/40*60=7.5
        for _ in 0..<5 {
            engine.input("a")
            clock.advance(2)
        }
        clock.advance(30)
        let stats = engine.liveStats()
        XCTAssertLessThan(stats.rollingCPM, 5)
        XCTAssertEqual(stats.overallCPM, 7.5, accuracy: 0.5)
    }

    func testProgressFraction() {
        let engine = TypingEngine(units: ["ab", "cd"])
        _ = type(engine, "a")
        XCTAssertEqual(engine.progressFraction, 0.25, accuracy: 0.001)
        _ = type(engine, "b")
        XCTAssertEqual(engine.progressFraction, 0.5, accuracy: 0.001)
    }

    // MARK: 星级结算

    func testStarsByGoals() {
        let goals = StageGoals(accuracy: 0.9, cpm1: 20, cpm2: 40, cpmMax: 70)
        XCTAssertEqual(goals.stars(accuracy: 0.5, cpm: 100), 0)   // 准确率不够，速度再快也 0 星
        XCTAssertEqual(goals.stars(accuracy: 0.95, cpm: 15), 0)
        XCTAssertEqual(goals.stars(accuracy: 0.95, cpm: 20), 1)
        XCTAssertEqual(goals.stars(accuracy: 0.9, cpm: 40), 2)
        XCTAssertEqual(goals.stars(accuracy: 1.0, cpm: 75), 3)
    }

    func testSessionResultStars() {
        let clock = FakeClock()
        // 末键 t=29.25s：CPM = 40/29.25*60 ≈ 82.05 → 3 星
        let engine = TypingEngine(units: [String(repeating: "a", count: 40)], clock: clock.closure)
        for _ in 0..<40 {
            engine.input("a")
            clock.advance(0.75)
        }
        guard case .sessionCompleted(let r) = engine.result.map({ KeyResult.sessionCompleted($0) })! else {
            return XCTFail()
        }
        XCTAssertEqual(r.stars, 3)
        XCTAssertEqual(r.accuracy, 1, accuracy: 0.001)
        XCTAssertEqual(r.cpm, 82.05, accuracy: 0.5)
    }

    // MARK: 键盘布局

    func testLoadUSLayout() throws {
        let layout = try KeyboardLayout.load(named: "KeyboardUS")
        XCTAssertEqual(layout.rows.count, 6)
        // 字母键查找
        let f = layout.physicalKey(for: "f")
        XCTAssertEqual(f?.key.character, "f")
        XCTAssertEqual(f?.key.fingerKind, .leftIndex)
        XCTAssertEqual(f?.needsShift, false)
        // Shift 变体
        let upperA = layout.physicalKey(for: "A")
        XCTAssertEqual(upperA?.key.character, "a")
        XCTAssertEqual(upperA?.needsShift, true)
        // 符号 Shift 变体
        XCTAssertEqual(layout.physicalKey(for: "!")?.key.character, "1")
        // 空格
        XCTAssertEqual(layout.physicalKey(for: " ")?.key.character, " ")
        XCTAssertEqual(layout.physicalKey(for: " ")?.key.fingerKind, .thumb)
        // 不存在的字符
        XCTAssertNil(layout.physicalKey(for: "字"))
    }

    func testFingerAssignmentsUS() throws {
        let layout = try KeyboardLayout.load(named: "KeyboardUS")
        XCTAssertEqual(layout.physicalKey(for: "q")?.key.fingerKind, .leftPinky)
        XCTAssertEqual(layout.physicalKey(for: "j")?.key.fingerKind, .rightIndex)
        XCTAssertEqual(layout.physicalKey(for: "p")?.key.fingerKind, .rightPinky)
        XCTAssertEqual(layout.physicalKey(for: ";")?.key.fingerKind, .rightPinky)
    }

    // MARK: 课程数据

    func testCurriculumWordSets() {
        XCTAssertFalse(Curriculum.homeRowWords.isEmpty)
        XCTAssertFalse(Curriculum.commonWords.isEmpty)
        // 主键行词表只允许使用主键行字符（分号不出现在英文词里，此处放宽）
        let allowed = Set("asdfghjkl")
        XCTAssertTrue(Curriculum.homeRowWords.allSatisfy { Set($0).isSubset(of: allowed) })
        let session = Curriculum.session(from: Curriculum.commonWords, count: 10)
        XCTAssertEqual(session.count, 10)
        XCTAssertEqual(Set(session).count, 10)   // 不重复
    }

    func testBasePairs() {
        let pairs = Curriculum.basePairs(count: 20)
        XCTAssertEqual(pairs.count, 20)
        XCTAssertTrue(pairs.allSatisfy { $0.count == 2 })
        XCTAssertTrue(pairs.allSatisfy { !$0.isEmpty })
    }
}
