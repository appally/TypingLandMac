import XCTest
@testable import TypeStarCore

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

    /// 收尾键的对错必须可查：最后一词直接以 sessionCompleted 返回、不经过
    /// .correct/.unitCompleted——游戏场景靠 lastKeyWasCorrect 把收尾键照常
    /// 入账（键分/连击），否则每局最后一键与最后一词永远丢失
    func testFinalKeyCorrectnessIsQueryable() {
        let engine = TypingEngine(units: ["hi", "ok"])
        _ = engine.input("h")
        _ = engine.input("i")       // unitCompleted（词内最后键，非收尾键）
        XCTAssertEqual(engine.lastKeyWasCorrect, true)
        _ = engine.input("o")
        guard case .sessionCompleted = engine.input("k")! else { return XCTFail("应结束会话") }
        XCTAssertEqual(engine.lastKeyWasCorrect, true, "收尾键打对应可查")

        let loose = TypingEngine(units: ["ab"], mode: .freeTyping)
        _ = loose.input("z")        // 宽松模式打错推进
        guard case .sessionCompleted = loose.input("x")! else { return XCTFail("应结束会话") }
        XCTAssertEqual(loose.lastKeyWasCorrect, false, "宽松模式收尾键打错也可查")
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

    // MARK: 同键重复节流

    func testKeyRepeatThrottled() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["aab"], clock: clock.closure)
        XCTAssertEqual(engine.input("a"), .correct)
        // 按住不放的自动重复（同字符、间隔 < 阈值）应被忽略，不计 keystrokes
        XCTAssertNil(engine.input("a"))
        XCTAssertEqual(engine.keystrokes, 1)
        clock.advance(0.15)
        // 超过节流阈值的同键输入恢复正常
        XCTAssertEqual(engine.input("a"), .correct)
        XCTAssertEqual(engine.keystrokes, 2)
    }

    func testDifferentKeysNotThrottled() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["abc"], clock: clock.closure)
        XCTAssertEqual(engine.input("a"), .correct)
        XCTAssertEqual(engine.input("b"), .correct, "不同键不受节流（零间隔也放行）")
        XCTAssertEqual(engine.keystrokes, 2)
    }

    // MARK: 退格（宽松模式改错）

    func testBackspaceUndoesWrongCharInFreeTyping() {
        let engine = TypingEngine(units: ["arrive"], mode: .freeTyping)
        _ = type(engine, "arx")   // x 打错：标红推进
        XCTAssertEqual(engine.typedChars.map(\.char), ["a", "r", "x"])
        XCTAssertTrue(engine.backspace())
        XCTAssertEqual(engine.typedChars.map(\.char), ["a", "r"])
        XCTAssertEqual(engine.expected, "r")
        // 重打后这一词能以正确拼写收尾
        XCTAssertEqual(engine.input("r"), .correct)
        XCTAssertEqual(engine.expected, "i")
    }

    func testBackspaceDoesNotRollBackStats() {
        // 用长词避免第二个错字把单元打满自动推进（末键打错也会收词，宽松模式的设计）
        let engine = TypingEngine(units: ["abcd"], mode: .freeTyping)
        _ = type(engine, "xz")   // 两次打错
        XCTAssertTrue(engine.backspace())
        // 错误已入账不回滚：退格只是改写词面，洗不掉发生过的误击
        XCTAssertEqual(engine.keystrokes, 2)
        XCTAssertEqual(engine.wrongCount, 2)
        XCTAssertEqual(engine.mistypes["a"], 1)
        XCTAssertEqual(engine.mistypes["b"], 1)
    }

    func testBackspaceCannotCrossUnitBoundary() {
        let engine = TypingEngine(units: ["hi", "ok"], mode: .freeTyping)
        _ = type(engine, "hi")
        XCTAssertEqual(engine.unitIndex, 1)
        // 打完的词不可反悔
        XCTAssertFalse(engine.backspace())
        _ = type(engine, "o")
        XCTAssertTrue(engine.backspace())
        XCTAssertFalse(engine.backspace())
        XCTAssertEqual(engine.expected, "o")
    }

    func testBackspaceNoopInStrictMode() {
        let engine = TypingEngine(units: ["ab"])   // 默认严格：打错不推进
        _ = type(engine, "a")
        XCTAssertFalse(engine.backspace())
        XCTAssertEqual(engine.expected, "b", "严格模式屏上永远是正确前缀，无可回退")
    }

    func testBackspaceFrozenWhilePaused() {
        let engine = TypingEngine(units: ["ab"], mode: .freeTyping)
        _ = type(engine, "a")
        engine.pause()
        XCTAssertFalse(engine.backspace(), "暂停（失焦）时输入冻结")
        engine.resume()
        XCTAssertTrue(engine.backspace())
        XCTAssertEqual(engine.expected, "a")
    }

    func testBackspaceAfterFinishNoop() {
        let engine = TypingEngine(units: ["ab"], mode: .freeTyping)
        _ = type(engine, "ab")
        XCTAssertTrue(engine.isFinished)
        XCTAssertFalse(engine.backspace())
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
        // 交错不同字符（真实时钟下同字符零间隔连打会被节流吞掉）
        _ = type(engine, "xazybc")   // x 错 a 1 次；z、y 错 b 各 1 次
        let stats = engine.liveStats()
        XCTAssertEqual(stats.keystrokes, 6)
        XCTAssertEqual(engine.mistypes["a"], 1)
        XCTAssertEqual(engine.mistypes["b"], 2)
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

    // MARK: 双字转移计时

    func testBigramTimingWithinUnit() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["ab", "cd"], clock: clock.closure)
        _ = engine.input("a")
        clock.advance(0.5)
        _ = engine.input("b")
        clock.advance(0.02)   // 跨单元不计
        _ = engine.input("c")
        clock.advance(0.8)
        _ = engine.input("d")
        XCTAssertEqual(engine.bigramTallies.count, 2)
        XCTAssertEqual(engine.bigramTallies["ab"]!.meanMs!, 500, accuracy: 0.001)
        XCTAssertEqual(engine.bigramTallies["cd"]!.meanMs!, 800, accuracy: 0.001)
    }

    func testBigramOutliersExcludedFromTiming() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["abc"], clock: clock.closure)
        _ = engine.input("a")
        clock.advance(0.01)   // 10ms：过快
        _ = engine.input("b")
        clock.advance(99)     // 99s：过慢
        _ = engine.input("c")
        XCTAssertNil(engine.bigramTallies["ab"]!.meanMs)
        XCTAssertNil(engine.bigramTallies["bc"]!.meanMs)
        XCTAssertEqual(engine.bigramTallies["ab"]!.hitCount, 1, "异常样本仍计入命中")
    }

    func testBigramMissCountedOnWrongKey() {
        let engine = TypingEngine(units: ["ab"])
        _ = engine.input("a")
        _ = engine.input("y")
        XCTAssertEqual(engine.bigramTallies["ab"]!.missCount, 1)
        XCTAssertEqual(engine.bigramTallies["ab"]!.hitCount, 0)
    }

    func testBigramTimingCutAcrossPause() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["ab"], clock: clock.closure)
        _ = engine.input("a")
        engine.pause()
        clock.advance(3600)
        engine.resume()
        clock.advance(0.4)
        _ = engine.input("b")
        XCTAssertEqual(engine.bigramTallies["ab"]!.hitCount, 1)
        XCTAssertNil(engine.bigramTallies["ab"]!.meanMs, "跨暂停的间隔整段丢弃，不进均时")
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
        // 末键 t=29.25s：CPM = 40/29.25*60 ≈ 82.05 → 越过突破速度线（cpm3=80）得 4★，
        // 但未到白金速度线（cpm4=90），且白金星还需近零错
        let engine = TypingEngine(units: [String(repeating: "a", count: 40)], clock: clock.closure)
        for _ in 0..<40 {
            engine.input("a")
            clock.advance(0.75)
        }
        guard case .sessionCompleted(let r) = engine.result.map({ KeyResult.sessionCompleted($0) })! else {
            return XCTFail()
        }
        XCTAssertEqual(r.stars, 4)
        XCTAssertEqual(r.accuracy, 1, accuracy: 0.001)
        XCTAssertEqual(r.cpm, 82.05, accuracy: 0.5)
    }

    /// 暂停不得污染统计口径：击键偏移与 elapsed 同用净时（扣暂停），否则
    /// 恢复后的键越过逐秒桶界（全挤进最后一桶、稳定性失真）、滚动窗口
    /// 把暂停前的旧键算进「最近 10 秒」
    func testPauseDoesNotDistortPerSecondCurve() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["ab", "cd"], clock: clock.closure)
        _ = engine.input("a")
        clock.advance(1)
        _ = engine.input("b")       // 单元 1 完成
        engine.pause()
        clock.advance(30)
        engine.resume()
        _ = engine.input("c")
        clock.advance(1)
        guard case .sessionCompleted = engine.input("d")! else { return XCTFail("应结束会话") }
        // 净 elapsed = 2s；击键偏移全部落在曲线范围内
        XCTAssertLessThanOrEqual(engine.elapsed, 2.01)
        // 单元 2 的词距 = 恢复后净流逝（1s），不被暂停时间稀释
        let second = engine.unitTimings.last
        XCTAssertEqual(second?.duration ?? -1, 1.0, accuracy: 0.01)
        // 逐秒曲线总键数不变（4 键都在桶内）
        XCTAssertEqual(engine.cpmSeries().reduce(0, +) / 60.0, 4.0, accuracy: 0.01)
    }

    // MARK: 键盘布局

    func testLoadUSLayout() throws {
        let layout = try KeyboardLayout.load(named: "KeyboardUS")
        XCTAssertEqual(layout.rows.count, 5)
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

    /// 手指的落座锚键：食指取物理 F/J 凸点位（不是行内同手指首个键——
    /// US 右食指的锚是 J 不是 H），其余手指标准基准位优先
    func testHomeAnchorAcrossLayouts() throws {
        let us = try KeyboardLayout.load(named: "KeyboardUS")
        XCTAssertEqual(us.homeAnchor(for: .leftIndex)?.character, "f")
        XCTAssertEqual(us.homeAnchor(for: .rightIndex)?.character, "j")
        XCTAssertEqual(us.homeAnchor(for: .leftPinky)?.character, "a")
        XCTAssertEqual(us.homeAnchor(for: .leftRing)?.character, "s")
        XCTAssertEqual(us.homeAnchor(for: .rightPinky)?.character, ";")

        // Colemak/Dvorak：字符变了但凸点位不变（主键行第 5/8 键）
        let colemak = try KeyboardLayout.load(named: "KeyboardCOLEMAK")
        XCTAssertEqual(colemak.homeAnchor(for: .leftIndex)?.character, "t")
        XCTAssertEqual(colemak.homeAnchor(for: .rightIndex)?.character, "n")
        let dvorak = try KeyboardLayout.load(named: "KeyboardDVORAK")
        XCTAssertEqual(dvorak.homeAnchor(for: .leftIndex)?.character, "u")
        XCTAssertEqual(dvorak.homeAnchor(for: .rightIndex)?.character, "h")
    }

    // MARK: 课程数据

    func testCurriculumWordSets() throws {
        let curriculum = try CurriculumStore(vocabPacksDirectory: nil)
        let homeRow = curriculum.wordSets["homeShort"] ?? []
        let common = curriculum.wordSets["commonBasic"] ?? []
        XCTAssertFalse(homeRow.isEmpty)
        XCTAssertFalse(common.isEmpty)
        // 主键行词表只允许使用主键行字符（分号不出现在英文词里，此处放宽）
        let allowed = Set("asdfghjkl")
        XCTAssertTrue(homeRow.allSatisfy { Set($0).isSubset(of: allowed) })
        let session = CurriculumStore.session(from: common, count: 10)
        XCTAssertEqual(session.count, 10)
        XCTAssertEqual(Set(session).count, 10)   // 不重复

        // 上排词表不越级：世界 2 只教过上排（+世界 1 主键行），下排字母
        // （c/m/n/v…）世界 3 才教——曾混入 typical/supreme/quick/sprint
        let homeOrTop = Set("asdfghjklqwertyuiop")
        for setId in ["topShort", "topMix"] {
            let words = curriculum.wordSets[setId] ?? []
            XCTAssertFalse(words.isEmpty)
            XCTAssertTrue(words.allSatisfy { Set($0.lowercased()).isSubset(of: homeOrTop) },
                          "\(setId) 含世界 2 未教的下排字母")
        }
        // 毕业测验课按 10 句抽取，句子集至少 10 句才能不重复
        XCTAssertGreaterThanOrEqual((curriculum.wordSets["sentences"] ?? []).count, 10)
    }

    /// 世界 2/3 的首关带新键介绍课（与 W1/W5 的教学节奏对齐）
    func testTopAndBottomWorldsHaveKeyIntro() throws {
        let curriculum = try CurriculumStore(vocabPacksDirectory: nil)
        for stageId in [201, 301] {
            let stage = try XCTUnwrap(curriculum.stage(id: stageId))
            XCTAssertTrue(stage.lessons.contains { lesson in
                if case .keyIntro = lesson.content { return true }
                return false
            }, "关卡 \(stageId) 缺少新键介绍课")
        }
    }

    func testBasePairs() throws {
        let curriculum = try CurriculumStore(vocabPacksDirectory: nil)
        let lesson = LessonData(id: "test-pairs", title: "基准键对", game: nil,
                                content: .pairs(count: 20))
        let pairs = curriculum.makeUnits(for: lesson)
        XCTAssertEqual(pairs.count, 20)
        XCTAssertTrue(pairs.allSatisfy { $0.count == 2 })
        XCTAssertTrue(pairs.allSatisfy { !$0.isEmpty })
    }

    // MARK: WPM

    func testWPMCalculation() {
        let clock = FakeClock()
        // 40 correct keys, 29.25s → WPM = 40 / 5 / (29.25/60) ≈ 16.41
        let engine = TypingEngine(units: [String(repeating: "a", count: 40)], clock: clock.closure)
        for _ in 0..<40 {
            engine.input("a")
            clock.advance(0.75)
        }
        guard case .sessionCompleted(let r) = engine.result.map({ KeyResult.sessionCompleted($0) })! else {
            return XCTFail()
        }
        let expectedWPM = Double(40) / 5.0 / (29.25 / 60.0)
        XCTAssertEqual(r.wpm, expectedWPM, accuracy: 0.5)
        // WPM = CPM / 5
        XCTAssertEqual(r.wpm, r.cpm / 5.0, accuracy: 0.01)
    }

    func testLiveStatsWPM() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["abcd"], clock: clock.closure)
        for c in "abcd" {
            engine.input(c)
            clock.advance(2.5)
        }
        let stats = engine.liveStats()
        XCTAssertEqual(stats.overallWPM, stats.overallCPM / 5.0, accuracy: 0.01)
        XCTAssertEqual(stats.rollingWPM, stats.rollingCPM / 5.0, accuracy: 0.01)
    }

    // MARK: 击键时序

    func testCharTimingsRecorded() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["abcde"], clock: clock.closure)
        // 时序只在「正确击键」上记录（打错的键不进时序）
        for ch in "abcde" {
            engine.input(ch)
            clock.advance(1.0)
        }
        // 第一个正确键没有间隔，后续 4 个键各有 1.0s 间隔
        XCTAssertEqual(engine.charTimings.count, 4)
        XCTAssertTrue(engine.charTimings.allSatisfy { $0 == 1.0 })
    }

    func testCharTimingsEmptyForSingleChar() {
        let engine = TypingEngine(units: ["a"])
        engine.input("a")
        XCTAssertEqual(engine.charTimings.count, 0)
    }

    func testCharTimingsNotAffectedByWrongKeys() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["ab"], clock: clock.closure)
        // 打错两次再打对
        engine.input("x")  // wrong
        clock.advance(0.5)
        engine.input("y")  // wrong
        clock.advance(0.5)
        engine.input("a")  // correct (first correct)
        clock.advance(1.0)
        engine.input("b")  // correct (second correct)
        // 只有一个间隔（a→b）
        XCTAssertEqual(engine.charTimings.count, 1)
        XCTAssertEqual(engine.charTimings[0], 1.0, accuracy: 0.01)
    }

    // MARK: 键盘布局 — COLEMAK

    func testLoadCOLEMAKLayout() throws {
        let layout = try KeyboardLayout.load(named: "KeyboardCOLEMAK")
        XCTAssertEqual(layout.rows.count, 6)
        XCTAssertEqual(layout.name, "COLEMAK")
        // COLEMAK: 'f' 在 'e' 的物理位置（leftMiddle, finger 2）
        let f = layout.physicalKey(for: "f")
        XCTAssertEqual(f?.key.character, "f")
        XCTAssertEqual(f?.key.fingerKind, .leftMiddle)
        // COLEMAK: 'e' 在 'k' 的物理位置（rightMiddle, finger 5）
        let e = layout.physicalKey(for: "e")
        XCTAssertEqual(e?.key.character, "e")
        XCTAssertEqual(e?.key.fingerKind, .rightMiddle)
    }

    // MARK: 键盘布局 — DVORAK

    func testLoadDVORAKLayout() throws {
        let layout = try KeyboardLayout.load(named: "KeyboardDVORAK")
        XCTAssertEqual(layout.rows.count, 6)
        XCTAssertEqual(layout.name, "DVORAK")
        // DVORAK: 'a' 仍在左小指位置
        let a = layout.physicalKey(for: "a")
        XCTAssertEqual(a?.key.character, "a")
        XCTAssertEqual(a?.key.fingerKind, .leftPinky)
        // DVORAK: 'o' 在 's' 的物理位置（leftRing, finger 1）
        let o = layout.physicalKey(for: "o")
        XCTAssertEqual(o?.key.character, "o")
        XCTAssertEqual(o?.key.fingerKind, .leftRing)
    }

    // MARK: 布局列表

    func testAvailableLayouts() {
        XCTAssertEqual(KeyboardLayout.availableLayouts.count, 3)
        XCTAssertTrue(KeyboardLayout.availableLayouts.contains("KeyboardUS"))
        XCTAssertTrue(KeyboardLayout.availableLayouts.contains("KeyboardCOLEMAK"))
        XCTAssertTrue(KeyboardLayout.availableLayouts.contains("KeyboardDVORAK"))
    }

    // MARK: 逐词节奏（UnitTiming / unitTimings）

    func testUnitTimingsRecordPacePerUnit() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["ab", "cd", "efg"], clock: clock.closure)
        // 首键立基线（开始前的犹豫不算进第一个词）
        clock.advance(10)
        engine.input("a")
        clock.advance(1)
        engine.input("b")            // 词1：基线后 1s
        clock.advance(4)             // 词间停顿 4s（计入词2的词距）
        engine.input("c")
        clock.advance(3)
        engine.input("d")            // 词2：距词1完成 7s
        XCTAssertEqual(engine.unitTimings.count, 2)
        XCTAssertEqual(engine.unitTimings[0].index, 0)
        XCTAssertEqual(engine.unitTimings[0].charCount, 2)
        XCTAssertEqual(engine.unitTimings[0].duration, 1.0, accuracy: 0.001)
        XCTAssertEqual(engine.unitTimings[1].index, 1)
        XCTAssertEqual(engine.unitTimings[1].duration, 7.0, accuracy: 0.001)
        // 词速 CPM：2 字符 / 1s = 120
        XCTAssertEqual(engine.unitTimings[0].cpm, 120, accuracy: 0.001)
    }

    func testUnitTimingsExcludePausedTime() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["ab"], clock: clock.closure)
        engine.input("a")
        clock.advance(1)
        engine.pause()
        clock.advance(30)            // 暂停期间不计时
        engine.resume()
        engine.input("b")
        XCTAssertEqual(engine.unitTimings.count, 1)
        XCTAssertEqual(engine.unitTimings[0].duration, 1.0, accuracy: 0.001)
    }

    func testUnitTimingsCoverAllUnitsOnFinish() {
        let clock = FakeClock()
        let engine = TypingEngine(units: ["a", "b"], clock: clock.closure)
        engine.input("a")            // 词1 完成（duration 0：首键即完成）
        clock.advance(2)
        engine.input("b")            // 词2 完成并结束会话
        XCTAssertTrue(engine.isFinished)
        XCTAssertEqual(engine.unitTimings.count, 2)
        XCTAssertEqual(engine.unitTimings[0].duration, 0.0, accuracy: 0.001)
        XCTAssertEqual(engine.unitTimings[1].duration, 2.0, accuracy: 0.001)
        XCTAssertEqual(engine.unitTimings[1].charCount, 1)
    }

    func testUnitTimingsEmptyBeforeAnyUnitCompletes() {
        let engine = TypingEngine(units: ["abc"])
        engine.input("a")
        XCTAssertTrue(engine.unitTimings.isEmpty)
    }

    // MARK: 严格模式容错档（wrongTolerance）

    func testZeroToleranceBlocksImmediately() {
        let engine = TypingEngine.make(units: ["ab"], mode: .blockOnError, wrongTolerance: 0)
        XCTAssertEqual(engine.input("x"), .wrong(expected: "a"))
        // 阻断：光标未推进、屏上无红字
        XCTAssertEqual(engine.charIndex, 0)
        XCTAssertTrue(engine.typedChars.isEmpty)
    }

    func testToleranceAdvancesThenBlocks() {
        // 容错 1 键：第 1 次打错标红推进，连续第 2 次打错阻断
        let engine = TypingEngine.make(units: ["abc", "de"], mode: .blockOnError, wrongTolerance: 1)
        XCTAssertEqual(engine.input("x"), .wrong(expected: "a"))
        XCTAssertEqual(engine.charIndex, 1)          // 容错推进
        XCTAssertFalse(engine.typedChars[0].correct) // 红字标记
        XCTAssertEqual(engine.input("y"), .wrong(expected: "b"))
        XCTAssertEqual(engine.charIndex, 1)          // 连续第 2 错 → 阻断
        // 打对后连错计数清零，容错额度恢复
        XCTAssertEqual(engine.input("b"), .correct)
        // "z" 是 "c" 位上的容错错键：推进即打满一词 → 词完成（unitIndex 前进）
        guard case .unitCompleted = engine.input("z")! else {
            return XCTFail("应完成一词")
        }
        XCTAssertEqual(engine.unitIndex, 1)
        XCTAssertEqual(engine.mistypes["a"], 1)
        XCTAssertEqual(engine.mistypes["b"], 1)
        XCTAssertEqual(engine.mistypes["c"], 1)
        // 跨词后连错计数延续（z 仍是错键）：新词首次打错即阻断
        XCTAssertEqual(engine.input("f"), .wrong(expected: "d"))
        XCTAssertEqual(engine.charIndex, 0)
        XCTAssertEqual(engine.input("d"), .correct)
        guard case .sessionCompleted = engine.input("e")! else {
            return XCTFail("应结束会话")
        }
        XCTAssertTrue(engine.isFinished)
    }

    func testToleranceBackspaceRestoresQuota() {
        let engine = TypingEngine.make(units: ["abc"], mode: .blockOnError, wrongTolerance: 1)
        _ = engine.input("x")              // 容错推进（红）
        XCTAssertEqual(engine.charIndex, 1)
        _ = engine.backspace()             // 退掉红字 → 连错计数回退
        XCTAssertEqual(engine.charIndex, 0)
        // 额度恢复：可以再次容错推进
        _ = engine.input("y")
        XCTAssertEqual(engine.charIndex, 1)
    }

    // MARK: 新键介绍课内容（keyIntro）

    func testKeyIntroContentDecodesAndMakesSingleCharUnits() throws {
        let json = #"{"keyIntro": {"chars": "fj", "count": 8}}"#.data(using: .utf8)!
        let content = try JSONDecoder().decode(LessonContent.self, from: json)
        guard case .keyIntro(let chars, let count) = content else {
            return XCTFail("应解出 keyIntro")
        }
        XCTAssertEqual(chars, "fj")
        XCTAssertEqual(count, 8)
        // 往返编码保持形态
        let data = try JSONEncoder().encode(content)
        let again = try JSONDecoder().decode(LessonContent.self, from: data)
        XCTAssertEqual(again, content)
    }
}
