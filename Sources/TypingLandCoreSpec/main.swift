import Foundation
import TypingLandCore

// MARK: - 迷你测试执行器
// Command Line Tools 没有 XCTest/swift-testing（需要完整版 Xcode），
// M1 阶段用这个零依赖执行器跑核心逻辑断言；Tests/ 目录保留了等价的
// XCTest 版本，装好 Xcode 后 `swift test` 即可切换。

var passed = 0
var failed = 0
var failures: [String] = []

func it(_ name: String, _ body: () throws -> Void) {
    do {
        try body()
        passed += 1
        print("  ✅ \(name)")
    } catch {
        failed += 1
        failures.append("\(name): \(error)")
        print("  ❌ \(name)\n     \(error)")
    }
}

func expect(_ condition: Bool, _ message: String = "断言失败",
            file: StaticString = #fileID, line: UInt = #line) throws {
    guard condition else { throw SpecError("\(message) [\(file):\(line)]") }
}

func expectEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "",
                               file: StaticString = #fileID, line: UInt = #line) throws {
    guard a == b else { throw SpecError("\(message) 期望 \(b)，实际 \(a) [\(file):\(line)]") }
}

func expectNear(_ a: Double, _ b: Double, _ tolerance: Double,
                _ message: String = "", file: StaticString = #fileID, line: UInt = #line) throws {
    guard abs(a - b) <= tolerance else { throw SpecError("\(message) 期望 \(b)±\(tolerance)，实际 \(a) [\(file):\(line)]") }
}

struct SpecError: Error, CustomStringConvertible {
    let description: String
    init(_ msg: String) { description = msg }
}

/// 可手动推进的假时钟
final class FakeClock {
    var now = Date(timeIntervalSince1970: 0)
    var closure: () -> Date { { [weak self] in self!.now } }
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

func type(_ engine: TypingEngine, _ text: String) -> [KeyResult?] { text.map { engine.input($0) } }

// MARK: - 用例

print("TypingEngine 基本流程")
it("正确输入打完整局") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["ab"], clock: clock.closure)
    let results = type(engine, "ab")
    try expectEqual(results, [.correct, .sessionCompleted(.init(
        duration: 0, keystrokes: 2, correct: 2, wrong: 0, accuracy: 1, cpm: 0, stars: 0))])
    try expect(engine.isFinished)
    try expect(engine.expected == nil)
}
it("多单元推进") {
    let engine = TypingEngine(units: ["hi", "ok"])
    try expectEqual(engine.input("h"), .correct)
    try expectEqual(engine.input("i"), .unitCompleted)
    try expectEqual(engine.input("o"), .correct)
    guard case .sessionCompleted = engine.input("k") else { throw SpecError("应结束会话") }
    try expectEqual(engine.keystrokes, 4)
}
it("打错不推进且计入误击") {
    let engine = TypingEngine(units: ["ab"])
    try expectEqual(engine.input("x"), .wrong(expected: "a"))
    try expectEqual(engine.input("y"), .wrong(expected: "a"))
    try expectEqual(engine.mistypes["a"] ?? 0, 2)
    try expectEqual(engine.expected, "a")
    try expectEqual(engine.input("a"), .correct)
    try expectEqual(engine.expected, "b")
}
it("空单元被过滤") {
    let engine = TypingEngine(units: ["", "a", ""])
    try expectEqual(engine.units, ["a"])
}
it("结束后输入返回 nil") {
    let engine = TypingEngine(units: ["a"])
    _ = type(engine, "a")
    try expect(engine.input("a") == nil)
}

print("统计与计时")
it("假时钟下的 CPM 与准确率") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["abcd"], clock: clock.closure)
    for c in "abcd" { engine.input(c); clock.advance(2.5) }
    let s = engine.liveStats()
    try expectEqual(s.correct, 4)
    try expectEqual(s.wrong, 0)
    try expectNear(s.accuracy, 1, 0.001)
    // 末键即终局：4 键用时 7.5s（首键 t=0），CPM = 4/7.5*60 = 32
    try expectNear(s.overallCPM, 32, 0.5)
    try expectNear(s.elapsed, 7.5, 0.001)
}
it("含误击的准确率") {
    let engine = TypingEngine(units: ["ab"])
    _ = type(engine, "xayb")
    let s = engine.liveStats()
    try expectNear(s.accuracy, 0.5, 0.001)
    try expectEqual(engine.keystrokes, 4)
    // a、b 各被误击一次（计数相同时排序不保证，按键断言）
    try expectEqual(engine.mistypes["a"] ?? 0, 1)
    try expectEqual(engine.mistypes["b"] ?? 0, 1)
}
it("误击列表降序") {
    let engine = TypingEngine(units: ["abc"])
    _ = type(engine, "xxayybb")
    let s = engine.liveStats()
    try expect(!s.mistypes.isEmpty)
    try expect(s.mistypes[0].1 >= s.mistypes.last!.1)
}
it("滑动 CPM 只看最近窗口") {
    let clock = FakeClock()
    let engine = TypingEngine(units: [String(repeating: "a", count: 20)], clock: clock.closure)
    for _ in 0..<5 { engine.input("a"); clock.advance(2) }
    clock.advance(30)
    let s = engine.liveStats()
    try expect(s.rollingCPM < 5)
    try expectNear(s.overallCPM, 7.5, 0.5)
}
it("暂停冻结计时，恢复后继续") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["abcd"], clock: clock.closure)
    _ = engine.input("a"); clock.advance(2)
    _ = engine.input("b"); clock.advance(2)          // 4s，2 键
    engine.pause()
    try expect(engine.isPaused)
    clock.advance(100)                               // 离开 100 秒
    let frozen = engine.liveStats()
    try expectNear(frozen.elapsed, 4, 0.001)         // 计时冻结在 4s
    try expectNear(frozen.overallCPM, 30, 0.5)       // 2/4*60，不被离开稀释
    engine.resume()
    try expect(!engine.isPaused)
    clock.advance(2)
    _ = engine.input("c")
    // 暂停中输入被忽略
    engine.pause()
    try expect(engine.input("d") == nil)
    engine.resume()
    _ = type(engine, "d")                            // 完成
    guard case .sessionCompleted(let r) = engine.result.map(KeyResult.sessionCompleted) else {
        throw SpecError("缺少结算")
    }
    try expectNear(r.duration, 6, 0.001)             // 100s 暂停被扣除
    try expectNear(r.cpm, 40, 0.5)                   // 4 键 / 6s
}
it("未开始时 pause 无效") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["ab"], clock: clock.closure)
    engine.pause()
    try expect(!engine.isPaused)
    try expectEqual(engine.input("a"), .correct)     // 仍可正常开始
}
it("进度比例") {
    let engine = TypingEngine(units: ["ab", "cd"])
    _ = type(engine, "a")
    try expectNear(engine.progressFraction, 0.25, 0.001)
    _ = type(engine, "b")
    try expectNear(engine.progressFraction, 0.5, 0.001)
}

print("星级结算")
it("门槛分级") {
    let goals = StageGoals(accuracy: 0.9, cpm1: 20, cpm2: 40, cpmMax: 70)
    try expectEqual(goals.stars(accuracy: 0.5, cpm: 100), 0)
    try expectEqual(goals.stars(accuracy: 0.95, cpm: 15), 0)
    try expectEqual(goals.stars(accuracy: 0.95, cpm: 20), 1)
    try expectEqual(goals.stars(accuracy: 0.9, cpm: 40), 2)
    try expectEqual(goals.stars(accuracy: 1.0, cpm: 75), 3)
}
it("结算三颗星") {
    let clock = FakeClock()
    let engine = TypingEngine(units: [String(repeating: "a", count: 40)], clock: clock.closure)
    for _ in 0..<40 { engine.input("a"); clock.advance(0.75) }
    guard case .sessionCompleted(let r) = engine.result.map(KeyResult.sessionCompleted) else {
        throw SpecError("缺少结算结果")
    }
    // 末键 t=29.25s：CPM = 40/29.25*60 ≈ 82.05 → 三星（≥70）
    try expectEqual(r.stars, 3)
    try expectNear(r.accuracy, 1, 0.001)
    try expectNear(r.cpm, 82.05, 0.5)
}

print("键盘布局")
it("加载 US 布局与字符映射") {
    let layout = try KeyboardLayout.load(named: "KeyboardUS")
    // 5 行：数字 / QWERTY / 主键行 / 下排键 / 空格（13u 幽灵占位行已移除）
    try expectEqual(layout.rows.count, 5)
    let f = layout.physicalKey(for: "f")
    try expect(f?.key.character == "f")
    try expect(f?.key.fingerKind == .leftIndex)
    try expect(f?.needsShift == false)
    let upperA = layout.physicalKey(for: "A")
    try expect(upperA?.key.character == "a")
    try expect(upperA?.needsShift == true)
    try expect(layout.physicalKey(for: "!")?.key.character == "1")
    try expect(layout.physicalKey(for: " ")?.key.fingerKind == .thumb)
    try expect(layout.physicalKey(for: "字") == nil)
}
it("US 布局指法抽查") {
    let layout = try KeyboardLayout.load(named: "KeyboardUS")
    try expect(layout.physicalKey(for: "q")?.key.fingerKind == .leftPinky)
    try expect(layout.physicalKey(for: "j")?.key.fingerKind == .rightIndex)
    try expect(layout.physicalKey(for: "p")?.key.fingerKind == .rightPinky)
    try expect(layout.physicalKey(for: ";")?.key.fingerKind == .rightPinky)
}

print("课程库")
// nil 目录 = 只加载内置课程，不受本机 App Support 已装词包影响
let curriculum = try CurriculumStore(vocabPacksDirectory: nil)
it("课程结构完整") {
    try expectEqual(curriculum.worlds.count, 4)
    try expectEqual(curriculum.allStages.count, 36)
    try expect(curriculum.wordSets["homeShort"]?.contains("salad") == true)
    try expect((curriculum.wordSets["sentences"]?.count ?? 0) >= 8)
    // 所有课时引用的词表都存在
    for stage in curriculum.allStages {
        for lesson in stage.lessons {
            if case .wordSet(let id, _) = lesson.content {
                try expect(curriculum.wordSets[id] != nil, "关卡 \(stage.id) 引用了不存在的词表 \(id)")
            }
        }
    }
}
it("课时绑定的游戏 id 全部合法") {
    let validGames: Set<String> = ["plain", "appleCatch", "whackMoles", "sword", "balloons"]
    var bound = 0
    for stage in curriculum.allStages {
        for lesson in stage.lessons {
            if let game = lesson.game {
                try expect(validGames.contains(game), "关卡 \(stage.id) 课时 \(lesson.id) 引用了未知游戏 \(game)")
                if game != "plain" { bound += 1 }
            }
        }
    }
    try expect(bound >= 24, "应有足够课时绑定小游戏（实际 \(bound)）")
    // 抽查：首关绑定打地鼠、毕业测验用标准
    try expectEqual(curriculum.stage(id: 101)?.lessons.first?.game, "whackMoles")
    try expectEqual(curriculum.stage(id: 109)?.lessons.first?.game, "plain")
    try expectEqual(curriculum.stage(id: 409)?.lessons.first?.game, "plain")
}
it("解锁链") {
    let first = curriculum.stage(id: 101)!
    try expect(curriculum.isUnlocked(first, stars: [:]))          // 首关无前置
    let second = curriculum.stage(id: 102)!
    try expect(!curriculum.isUnlocked(second, stars: [:]))        // 无星 → 锁
    try expect(curriculum.isUnlocked(second, stars: [101: 1]))   // 前置 1 星 → 开
    // 跨世界：201 需要 109
    try expect(!curriculum.isUnlocked(curriculum.stage(id: 201)!, stars: [:]))
    // 世界门：世界 2 未解锁
    let world2 = curriculum.worlds[1]
    try expect(!curriculum.isWorldUnlocked(world2, stars: [:]))
}
it("目标解析：世界缺省与关卡覆盖") {
    let normal = curriculum.resolvedGoals(for: curriculum.stage(id: 101)!)
    try expectNear(normal.accuracy, 0.85, 0.0001)
    try expectEqual(normal.cpmMax, 35)
    let boss = curriculum.resolvedGoals(for: curriculum.stage(id: 109)!)
    try expectNear(boss.accuracy, 0.88, 0.0001)     // 覆盖生效
    try expectEqual(boss.cpm1, 12)
    // 未指定目标的关卡回落到世界缺省
    let w2 = curriculum.resolvedGoals(for: curriculum.stage(id: 201)!)
    try expectEqual(w2.cpm2, 30)
}
it("课时单元生成") {
    let stage = curriculum.stage(id: 106)!
    let lesson = stage.lessons[0]
    let units = curriculum.makeUnits(for: lesson)
    try expectEqual(units.count, 10)
    let allowedWords = Set(curriculum.wordSets["homeShort"] ?? [])
    try expect(units.allSatisfy { allowedWords.contains($0) })

    let charsLesson = curriculum.stage(id: 101)!.lessons[0]
    let chars = curriculum.makeUnits(for: charsLesson)
    try expectEqual(chars.count, 14)
    try expect(chars.allSatisfy { $0.count == 2 && !$0.isEmpty })
    try expect(chars.allSatisfy { Set($0).isSubset(of: Set("fj")) })

    let pairsLesson = curriculum.stage(id: 107)!.lessons[0]
    let pairs = curriculum.makeUnits(for: pairsLesson)
    try expectEqual(pairs.count, 15)
    try expect(pairs.allSatisfy { Set($0).isSubset(of: Set("asdfjkl;")) })
}
it("词表抽取：不足时补齐") {
    let few = ["a", "b", "c"]
    let out = CurriculumStore.session(from: few, count: 7)
    try expectEqual(out.count, 7)
    try expect(out.allSatisfy { few.contains($0) })
    let plenty = CurriculumStore.session(from: (1...50).map(String.init), count: 10)
    try expectEqual(plenty.count, 10)
    try expectEqual(Set(plenty).count, 10)
}

print("等级曲线")
it("门槛单调且公式正确") {
    try expectEqual(LevelCurve.threshold(for: 1), 0)
    try expectEqual(LevelCurve.threshold(for: 2), 50)
    try expectEqual(LevelCurve.threshold(for: 3), 140)
    var last = -1
    for lv in 1...99 {
        let t = LevelCurve.threshold(for: lv)
        try expect(t > last, "门槛应严格递增")
        last = t
    }
    try expectEqual(LevelCurve.level(forCorrect: 0), 1)
    try expectEqual(LevelCurve.level(forCorrect: 49), 1)
    try expectEqual(LevelCurve.level(forCorrect: 50), 2)
    try expectEqual(LevelCurve.level(forCorrect: 140), 3)
    try expectEqual(LevelCurve.level(forCorrect: 10_000_000), 99)   // 封顶
    let p = LevelCurve.progress(forCorrect: 60)
    try expectEqual(p.level, 2)
    try expectEqual(p.current, 10)
    try expectEqual(p.needed, 90)
}

print("档案与徽章")
func makeResult(correct: Int, wrong: Int, cpm: Double, stars: Int) -> SessionResult {
    SessionResult(duration: 60, keystrokes: correct + wrong, correct: correct,
                  wrong: wrong, accuracy: Double(correct) / Double(correct + wrong),
                  cpm: cpm, stars: stars)
}
it("结算入账：星级取最高、统计累计、徽章一次性") {
    var profile = PlayerProfile(name: "测试")
    let r1 = makeResult(correct: 100, wrong: 0, cpm: 45, stars: 2)
    let o1 = profile.apply(r1, stageId: 101, curriculum: curriculum)
    try expectEqual(o1.stars, 2)
    try expect(o1.improved)
    try expectEqual(profile.stageStars[101], 2)
    try expectEqual(profile.totalCorrect, 100)
    // first-star 徽章应已获得
    try expect(profile.badges.contains("first-star"))
    try expect(profile.badges.contains("flawless"))       // 0 误击
    try expect(profile.badges.contains("speed-40"))       // cpm 45

    // 更差的一局：星级保留历史最高
    let r2 = makeResult(correct: 30, wrong: 10, cpm: 20, stars: 0)
    let o2 = profile.apply(r2, stageId: 101, curriculum: curriculum)
    try expectEqual(o2.stars, 2)
    try expect(!o2.improved)
    try expectEqual(profile.stageStars[101], 2)
    try expectEqual(profile.totalCorrect, 130)

    // 徽章不重复
    let o3 = profile.apply(makeResult(correct: 200, wrong: 0, cpm: 60, stars: 3),
                           stageId: 102, curriculum: curriculum)
    try expect(!o3.newBadges.contains { $0.id == "first-star" })
    try expect(o3.newBadges.contains { $0.id == "three-stars" })
}
it("世界毕业徽章") {
    var profile = PlayerProfile(name: "通关者")
    for stage in curriculum.worlds[0].stages {
        _ = profile.apply(makeResult(correct: 20, wrong: 0, cpm: 30, stars: 1),
                          stageId: stage.id, curriculum: curriculum)
    }
    try expect(profile.badges.contains("world-1-clear"))
    try expect(!profile.badges.contains("world-2-clear"))
}
it("等级结算入档") {
    var profile = PlayerProfile(name: "升级者")
    let o = profile.apply(makeResult(correct: 60, wrong: 0, cpm: 60, stars: 2),
                          stageId: nil, curriculum: curriculum)
    try expectEqual(o.oldLevel, 1)
    try expectEqual(o.newLevel, 2)      // 60 ≥ 50
}
it("档案存档往返") {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("spec-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    var store = ProgressStore(directory: dir)
    try expectEqual(store.profiles.count, 0)
    let p1 = store.addProfile(name: "Alice")
    store.addProfile(name: "Bob")
    store.activeId = p1.id
    try store.save()

    let reloaded = ProgressStore(directory: dir)
    try expectEqual(reloaded.profiles.map(\.name), ["Alice", "Bob"])
    try expectEqual(reloaded.activeId, p1.id)
    try expect(reloaded.profiles.allSatisfy { $0.createdAt.timeIntervalSince1970 > 0 })

    var reloaded2 = ProgressStore(directory: dir)
    reloaded2.renameProfile(id: p1.id, to: "Alice2")
    reloaded2.deleteProfile(id: reloaded2.profiles[1].id)
    try reloaded2.save()
    let final = ProgressStore(directory: dir)
    try expectEqual(final.profiles.map(\.name), ["Alice2"])
    try expectEqual(final.activeId, p1.id)
}

print("宽松模式")
it("宽松模式：打错标红并推进") {
    let engine = TypingEngine(units: ["ab"], mode: .freeTyping)
    try expectEqual(engine.input("x"), .wrong(expected: "a"))
    try expectEqual(engine.typedChars, [TypedChar(char: "x", correct: false)])
    try expectEqual(engine.expected, "b")                 // 已推进到下一字符
    try expectEqual(engine.mistypedPairs["a→x"], 1)
    try expectEqual(engine.mistypes["a"], 1)
    guard case .sessionCompleted(let r) = engine.input("b") else {
        throw SpecError("两键应结束会话")
    }
    try expectEqual(engine.keystrokes, 2)
    try expectEqual(r.correct, 1)
    try expectEqual(r.wrong, 1)
    try expectNear(r.accuracy, 0.5, 0.001)
}
it("严格模式回归：打错不推进且 typedChars 只含正确键") {
    let engine = TypingEngine(units: ["ab"])              // 默认 blockOnError
    try expectEqual(engine.validationMode, .blockOnError)
    try expectEqual(engine.input("x"), .wrong(expected: "a"))
    try expectEqual(engine.typedChars, [])
    try expectEqual(engine.expected, "a")
    _ = type(engine, "ab")
    try expect(engine.isFinished)
}
it("宽松模式统计口径与严格一致") {
    let engine = TypingEngine(units: ["abcd"], mode: .freeTyping)
    _ = type(engine, "axcd")   // 3 对 1 错
    let s = engine.liveStats()
    try expectEqual(s.correct, 3)
    try expectEqual(s.wrong, 1)
    try expectNear(s.accuracy, 0.75, 0.001)
}

print("外部词汇包")
/// 生成一个最小合法词包（世界 5 + 词表 t1），可自定义 stageId/setId
func makePackJSON(stageId: Int = 901, setId: String = "t1") -> String {
    """
    {"format": 1, "name": "测试包",
     "worlds": [{"id": 5, "name": "词汇大陆", "subtitle": "测试", "colorHex": "#26A69A",
                  "goalDefaults": {"accuracy": 0.88, "cpm1": 15, "cpm2": 30, "cpmMax": 50},
                  "stages": [{"id": \(stageId), "index": 1, "x": 0.1, "y": 0.6, "title": "测试关",
                              "requires": [],
                              "lessons": [{"id": "l1", "title": "第1组", "game": "plain",
                                           "content": {"wordSet": {"id": "\(setId)", "count": 2}}}]}]}],
     "sets": [{"id": "\(setId)", "words": ["cat", "dog"]}],
     "translations": {"cat": "猫"}}
    """
}
/// 建临时词包目录并写入文件，返回目录 URL（用后手动删除）
func makePackDir(_ files: [(name: String, content: String)]) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("vocabpack-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for file in files {
        try file.content.write(to: dir.appendingPathComponent(file.name), atomically: true,
                               encoding: .utf8)
    }
    return dir
}
it("词包合并：世界 + 词表 + 课时单元 + 首关解锁") {
    let dir = try makePackDir([("pack.json", makePackJSON())])
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = try CurriculumStore(vocabPacksDirectory: dir)
    try expectEqual(store.worlds.count, 5)                       // 内置 4 + 词包 1
    try expectEqual(store.wordSets["t1"], ["cat", "dog"])
    let stage = try store.stage(id: 901) ?? { throw SpecError("词包关卡缺失") }()
    try expect(store.world(of: 901)?.name == "词汇大陆")
    try expect(store.isUnlocked(stage, stars: [:]))              // requires 为空 → 直接解锁
    let units = store.makeUnits(for: stage.lessons[0])
    try expectEqual(Set(units), Set(["cat", "dog"]))
    try expectEqual(store.resolvedGoals(for: stage).cpmMax, 50)  // 词包目标生效
}
it("损坏词包跳过，不影响启动") {
    let dir = try makePackDir([("bad.json", "{not json"),
                               ("wrong-format.json", #"{"format": 99}"#)])
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = try CurriculumStore(vocabPacksDirectory: dir)
    try expectEqual(store.worlds.count, 4)
    try expectEqual(store.allStages.count, 36)
}
it("id 冲突的词包整包跳过") {
    // 关卡 id 901 与前一文件撞车；目录内按文件名排序，a.json 先加载
    let dir = try makePackDir([("a.json", makePackJSON()),
                               ("b.json", makePackJSON(stageId: 901, setId: "t2"))])
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = try CurriculumStore(vocabPacksDirectory: dir)
    try expectEqual(store.worlds.count, 5)                       // 只有 a.json 生效
    try expect(store.wordSets["t2"] == nil)
    // 与内置关卡撞 id 同样整包跳过
    let dir2 = try makePackDir([("c.json", makePackJSON(stageId: 101, setId: "t3"))])
    defer { try? FileManager.default.removeItem(at: dir2) }
    let store2 = try CurriculumStore(vocabPacksDirectory: dir2)
    try expectEqual(store2.worlds.count, 4)
    try expect(store2.wordSets["t3"] == nil)
}
it("课时引用悬空的词包跳过") {
    var json = makePackJSON()
    json = json.replacingOccurrences(of: "\"sets\": [{\"id\": \"t1\", \"words\": [\"cat\", \"dog\"]}]",
                                     with: "\"sets\": []")        // 词表没了，课时还引用 t1
    let dir = try makePackDir([("dangling.json", json)])
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = try CurriculumStore(vocabPacksDirectory: dir)
    try expectEqual(store.worlds.count, 4)
}
it("不存在的词包目录不报错") {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("no-such-vocabpack-\(UUID().uuidString)", isDirectory: true)
    let store = try CurriculumStore(vocabPacksDirectory: dir)
    try expectEqual(store.worlds.count, 4)
}

print("文本导入")
it("解析：切分/过滤非 ASCII/长度上限") {
    let out = TextImport.parse("hello world 你好 supercalifragilistic ok2! done\tthe\tend")
    // 你好(非ASCII) 与 supercalifragilistic(17字符) 被过滤
    try expectEqual(out, ["hello", "world", "ok2!", "done", "the", "end"])
    let many = TextImport.parse((0..<100).map { _ in "a" }.joined(separator: " "), maxUnits: 10)
    try expectEqual(many.count, 10)
    try expectEqual(TextImport.parse("   \n\t \n"), [])
    try expectEqual(TextImport.parse(""), [])
}

print("指法诊断与导出")
it("correctByChar 按字符累计") {
    let engine = TypingEngine(units: ["ab"])
    _ = type(engine, "ab")
    try expectEqual(engine.correctByChar["a"], 1)
    try expectEqual(engine.correctByChar["b"], 1)
    _ = type(engine, "x")   // 错误不计入
    try expect(engine.correctByChar["a"] == 1)
}
it("诊断入档：enrichLastRecord 写入四类数据") {
    var profile = PlayerProfile(name: "诊断者")
    let result = makeResult(correct: 20, wrong: 2, cpm: 30, stars: 1)
    _ = profile.apply(result, stageId: 101, curriculum: curriculum)
    let diag = SessionDiagnostics(
        confusionPairs: ["s→d": 2],
        keyMistypes: ["s": 2],
        fingerErrors: [1: 2],
        fingerHits: [1: 20]
    )
    profile.enrichLastRecord(diag)
    let record = try profile.sessionHistory.first ?? { throw SpecError("应有记录") }()
    try expectEqual(record.confusionPairs, ["s→d": 2])
    try expectEqual(record.keyMistypes, ["s": 2])
    try expectEqual(record.fingerErrorCounts, [1: 2])
    try expectEqual(record.fingerHitCounts, [1: 20])
}
it("旧存档解码：缺少 confusionPairs 等新字段不崩") {
    let json = """
    {"id":"\(UUID().uuidString)","date":"2026-09-01T10:00:00Z","mode":"stage",
     "stageId":101,"stageTitle":"测试关","duration":60,"keystrokes":100,
     "correct":98,"wrong":2,"accuracy":0.98,"cpm":59,"wpm":11.8,"stars":2}
    """
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let record = try decoder.decode(SessionRecord.self, from: Data(json.utf8))
    try expectEqual(record.confusionPairs, [:])
    try expectEqual(record.keyMistypes, [:])
    try expectEqual(record.stageId, 101)
    try expectNear(record.wpm, 11.8, 0.001)
}
it("CSV 导出：表头 + 行数 + 字段") {
    var profile = PlayerProfile(name: "导出者")
    _ = profile.apply(makeResult(correct: 50, wrong: 5, cpm: 40, stars: 1),
                      stageId: 101, curriculum: curriculum)
    _ = profile.apply(makeResult(correct: 30, wrong: 0, cpm: 60, stars: 3),
                      stageId: nil, mode: .freePractice, curriculum: curriculum)
    let csv = HistoryExporter.csv(profile: profile)
    let lines = csv.split(separator: "\n").map(String.init)
    try expectEqual(lines.count, 3)                       // 表头 + 2 条记录
    try expect(lines[0].contains("准确率%") && lines[0].contains("CPM"))
    // 历史新记录在前：第二次 apply（自由练习）在第 1 行
    try expect(lines[1].contains("freePractice"))
    try expect(lines[1].contains("3"))                    // 星级
    try expect(lines[2].contains("stage") && lines[2].contains("101"))
}

// MARK: - 汇总

print("\n———————————————")
print("通过 \(passed) · 失败 \(failed)")
if failed > 0 {
    failures.forEach { print("  · \($0)") }
    exit(1)
}
