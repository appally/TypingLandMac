import Foundation
import TypeStarCore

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
it("结算星数（四星速度线回落）") {
    let clock = FakeClock()
    let engine = TypingEngine(units: [String(repeating: "a", count: 40)], clock: clock.closure)
    for _ in 0..<40 { engine.input("a"); clock.advance(0.75) }
    guard case .sessionCompleted(let r) = engine.result.map(KeyResult.sessionCompleted) else {
        throw SpecError("缺少结算结果")
    }
    // 末键 t=29.25s：CPM = 40/29.25*60 ≈ 82.05 → 达标 3 星（≥cpmMax 70），
    // 且 ≥ 回落速度线 cpm3 = cpmMax+10 = 80 → 五档制下 4 星（旧词包无 cpm3 字段）
    try expectEqual(r.stars, 4)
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
    try expectEqual(curriculum.visibleWorlds.count, 7)      // 儿童主线 7 世界（数字群岛、标点海湾、拼音大陆）
    try expectEqual(curriculum.vocabWorlds.count, 33)       // 内置词书 33 本（词汇 3 + 诗词小书 10 + 文库 20）
    try expectEqual(curriculum.visibleStages.count, 101)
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
it("G/H 介绍课与数字群岛") {
    // W1 关 105：G/H 介绍课在前，合练覆盖十个主键行键
    let s105 = try curriculum.stage(id: 105) ?? { throw SpecError("关卡 105 缺失") }()
    guard case .keyIntro(let gh, _) = s105.lessons.first?.content else {
        throw SpecError("105 首课时应为 G/H 介绍课")
    }
    try expect(gh == "gh")
    try expectEqual(s105.lessons.count, 2)
    // 数字群岛：主线第 5 世界，词城毕业考后解锁，9 关与既有世界同构
    let w5 = curriculum.visibleWorlds.first { $0.id == 5 }
    try expect(w5 != nil, "数字群岛（id 5）应可见")
    try expectEqual(w5?.stages.count ?? 0, 14)
    try expectEqual(curriculum.stage(id: 501)?.requires ?? [], [409])
    // 数字介绍课：5/6 轮流单键热身（keyIntro 单元规律可断言）
    let s501 = try curriculum.stage(id: 501) ?? { throw SpecError("关卡 501 缺失") }()
    let units = curriculum.makeUnits(for: s501.lessons[0])
    try expectEqual(units, ["5", "6", "5", "6", "5", "6", "5", "6"])
    try expectEqual(curriculum.stage(id: 509)?.lessons.first?.game, "plain")
}
it("课时绑定的游戏 id 全部合法") {
    // 与 GameKit.GameKind 的 rawValue 全集保持一致（11 种）
    let validGames: Set<String> = ["plain", "appleCatch", "whackMoles", "sword", "balloons",
                                   "growGarden", "starMemory", "cometTrain",
                                   "rocketHop", "meteorGuard", "starMaze"]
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
    // 抽查：首关新键介绍课不绑游戏（介绍屏专用），正式课时绑打地鼠、毕业测验用标准
    try expectEqual(curriculum.stage(id: 101)?.lessons.first?.game, nil)
    try expectEqual(curriculum.stage(id: 101)?.lessons.dropFirst().first?.game, "whackMoles")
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

    let charsLesson = curriculum.stage(id: 101)!.lessons[0]   // 新键介绍课：fj 轮流单键
    let chars = curriculum.makeUnits(for: charsLesson)
    try expectEqual(chars.count, 8)
    try expect(chars.allSatisfy { $0.count == 1 && !$0.isEmpty })
    try expect(chars.allSatisfy { Set($0).isSubset(of: Set("fj")) })

    let fjPairsLesson = curriculum.stage(id: 101)!.lessons[1]   // 正式课：fj 随机对
    let fjPairs = curriculum.makeUnits(for: fjPairsLesson)
    try expectEqual(fjPairs.count, 14)
    try expect(fjPairs.allSatisfy { $0.count == 2 && !$0.isEmpty })
    try expect(fjPairs.allSatisfy { Set($0).isSubset(of: Set("fj")) })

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
    try expectEqual(store.lastLoadResult, .createdFresh)   // 无存档
    let p1 = store.addProfile(name: "Alice")
    store.addProfile(name: "Bob")
    store.activeId = p1.id
    try store.save()

    let reloaded = ProgressStore(directory: dir)
    try expectEqual(reloaded.lastLoadResult, .loaded)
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

print("存档健壮性")
/// 建临时档案目录（用后手动删除）
func makeProfileDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("profiles-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}
it("损坏存档：报 corrupt + 原件备份，不静默清档") {
    let dir = try makeProfileDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let broken = #"{"profiles": [{"name": "Alice", "totalCorre"#
    try broken.write(to: dir.appendingPathComponent("profiles.json"),
                     atomically: true, encoding: .utf8)

    let store = ProgressStore(directory: dir)
    guard case .corrupt(let reason) = store.lastLoadResult else {
        throw SpecError("应报 corrupt，实际 \(store.lastLoadResult)")
    }
    try expect(reason.contains("无法解析"), "原因应说明解析失败: \(reason)")
    try expectEqual(store.profiles.count, 0)
    // 原件必须被备份，且内容完整保留
    let backup = try store.corruptBackupURL ?? { throw SpecError("缺少备份文件") }()
    try expect(backup.lastPathComponent.hasPrefix("profiles.corrupt-"))
    try expectEqual(try String(contentsOf: backup, encoding: .utf8), broken)
}
it("旧版 v1 存档（无版本号）：自动迁移到当前版本") {
    let dir = try makeProfileDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let v1 = """
    {"profiles": [{"id": "00000000-0000-0000-0000-0000000000AA", "name": "老玩家",
      "createdAt": "2025-01-01T00:00:00Z", "totalCorrect": 10, "totalKeystrokes": 12,
      "totalWrong": 2, "totalSeconds": 30.0, "stageStars": {}, "badges": []}],
     "activeId": "00000000-0000-0000-0000-0000000000AA"}
    """
    try v1.write(to: dir.appendingPathComponent("profiles.json"),
                 atomically: true, encoding: .utf8)

    let store = ProgressStore(directory: dir)
    try expectEqual(store.lastLoadResult, .loaded)
    try expectEqual(store.profiles.map(\.name), ["老玩家"])
    try expectEqual(store.profiles[0].totalCorrect, 10)
    // 重新保存后应带上当前版本号，读档不再走迁移
    var store2 = store
    try store2.save()
    let data = try String(contentsOf: dir.appendingPathComponent("profiles.json"), encoding: .utf8)
    try expect(data.contains(#""schemaVersion""#), "存档应包含版本号")
}
it("未来版本存档：报 corrupt 不降级覆盖") {
    let dir = try makeProfileDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let future = """
    {"schemaVersion": 999, "profiles": [], "activeId": null}
    """
    try future.write(to: dir.appendingPathComponent("profiles.json"),
                     atomically: true, encoding: .utf8)

    let store = ProgressStore(directory: dir)
    guard case .corrupt(let reason) = store.lastLoadResult else {
        throw SpecError("未来版本应报 corrupt")
    }
    try expect(reason.contains("升级应用"), "原因应指引升级: \(reason)")
    try expect(store.corruptBackupURL != nil, "原件应有备份")
}
it("缺 profiles 字段的存档：报 corrupt") {
    let dir = try makeProfileDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    try #"{"schemaVersion": 2, "activeId": null}"#
        .write(to: dir.appendingPathComponent("profiles.json"),
               atomically: true, encoding: .utf8)

    let store = ProgressStore(directory: dir)
    guard case .corrupt = store.lastLoadResult else {
        throw SpecError("缺档案数据的存档应报 corrupt")
    }
}
it("导入旧版存档数据：走同一迁移入口") {
    let dir = try makeProfileDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    var store = ProgressStore(directory: dir)
    let v1 = """
    {"profiles": [{"id": "00000000-0000-0000-0000-0000000000BB", "name": "导入者",
      "createdAt": "2025-01-01T00:00:00Z", "totalCorrect": 5, "totalKeystrokes": 5,
      "totalWrong": 0, "totalSeconds": 10.0, "stageStars": {}, "badges": []}],
     "activeId": "00000000-0000-0000-0000-0000000000BB"}
    """
    let data = v1.data(using: .utf8)!
    try store.importData(from: data, merge: false)
    try expectEqual(store.profiles.map(\.name), ["导入者"])
    // 导入坏数据必须抛错而不是清空
    var threw = false
    do {
        try store.importData(from: Data("{not json".utf8), merge: false)
    } catch {
        threw = true
        guard let cocoa = error as? CocoaError else {
            throw SpecError("应抛 CocoaError，实际 \(error)")
        }
        try expect(cocoa.code == .coderReadCorrupt, "错误码应为 coderReadCorrupt")
    }
    try expect(threw, "导入损坏数据应抛错")
    try expectEqual(store.profiles.map(\.name), ["导入者"])   // 原数据不被破坏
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

print("双字转移计时")
it("双字计时：同单元相邻字符记录均时") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["ab", "cd"], clock: clock.closure)
    _ = engine.input("a")            // 首字符无前驱，不计
    clock.advance(0.5)               // 500ms → ab 有效样本
    _ = engine.input("b")
    clock.advance(0.02)              // 20ms → 跨单元边界，不计
    _ = engine.input("c")
    clock.advance(0.8)               // 800ms → cd 有效样本
    guard case .sessionCompleted = engine.input("d") else { throw SpecError("应结束") }
    try expectEqual(engine.bigramTallies.count, 2)
    try expectNear(engine.bigramTallies["ab"]!.meanMs!, 500, 0.001)
    try expectNear(engine.bigramTallies["cd"]!.meanMs!, 800, 0.001)
    try expectEqual(engine.bigramTallies["ab"]!.hitCount, 1)
}
it("双字计时：异常快/慢样本计入命中但不计入均时") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["abc"], clock: clock.closure)
    _ = engine.input("a")
    clock.advance(0.01)              // 10ms < 40ms 下限
    _ = engine.input("b")
    clock.advance(99)                // 99s > 12s 上限
    guard case .sessionCompleted = engine.input("c") else { throw SpecError("应结束") }
    let ab = engine.bigramTallies["ab"]!
    try expectEqual(ab.hitCount, 1)
    try expect(ab.meanMs == nil, "过快样本不应进均时")
    let bc = engine.bigramTallies["bc"]!
    try expectEqual(bc.hitCount, 1)
    try expect(bc.meanMs == nil, "过慢样本不应进均时")
}
it("双字计时：误击计入对应转移的 miss（含两种验证模式）") {
    let strict = TypingEngine(units: ["ab"])
    _ = strict.input("x")            // 对 ab 的误击
    try expectEqual(strict.bigramTallies.count, 0, "单元首字符的误击无前驱，不计")
    _ = strict.input("a")
    _ = strict.input("y")            // 对 b 的误击 → "ab" miss+1
    try expectEqual(strict.bigramTallies["ab"]!.missCount, 1)
    try expectEqual(strict.bigramTallies["ab"]!.hitCount, 0)

    let loose = TypingEngine(units: ["abc"], mode: .freeTyping)
    _ = loose.input("a")
    _ = loose.input("x")             // 对 b 的 miss，宽松模式继续推进
    guard case .sessionCompleted = loose.input("c") else { throw SpecError("应结束") }
    try expectEqual(loose.bigramTallies["ab"]!.missCount, 1)
    try expectEqual(loose.bigramTallies["bc"]!.hitCount, 1, "miss 后的推进形成下一个转移")
}
it("双字计时：暂停后不与暂停前构成计时样本") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["abc"], clock: clock.closure)
    _ = engine.input("a")
    clock.advance(0.3)
    _ = engine.input("b")
    engine.pause()
    clock.advance(3600)              // 挂机一小时
    engine.resume()
    clock.advance(0.4)
    guard case .sessionCompleted = engine.input("c") else { throw SpecError("应结束") }
    // 被暂停污染的间隔整段丢弃：bc 计入命中但没有计时样本
    let bc = engine.bigramTallies["bc"]!
    try expectEqual(bc.hitCount, 1)
    try expect(bc.meanMs == nil, "跨暂停的间隔不应进均时")
    try expectNear(engine.bigramTallies["ab"]!.meanMs!, 300, 0.001)
}
it("双字计时：可持久化并回放为 EMA / 最佳 / 单键掌握度") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["th"], clock: clock.closure)
    _ = engine.input("t")
    clock.advance(0.6)
    guard case .sessionCompleted = engine.input("h") else { throw SpecError("应结束") }
    let hit = engine.bigramTallies["th"]!.persisted
    try expectNear(hit.timeToType, 600, 0.001)

    // 两局回放：EMA(600, 400) = 600 + 0.1×(400-600) = 580；最佳 = 580
    let day = Date(timeIntervalSince1970: 100)
    let r1 = SessionRecord(date: day, mode: .freePractice, stageId: nil, stageTitle: nil,
                           duration: 1, keystrokes: 2, correct: 2, wrong: 0,
                           accuracy: 1, cpm: 100, wpm: 20, stars: 1,
                           bigramHistogram: ["th": hit])
    let r2 = SessionRecord(date: day.addingTimeInterval(3600), mode: .freePractice,
                           stageId: nil, stageTitle: nil,
                           duration: 1, keystrokes: 2, correct: 2, wrong: 0,
                           accuracy: 1, cpm: 120, wpm: 24, stars: 2,
                           bigramHistogram: ["th": BigramHit(hitCount: 2, missCount: 0, timeToType: 400)])
    let stats = MasteryModel.replay([r2, r1])          // 乱序传入也应按日期升序回放
    let th = try stats["th"] ?? { throw SpecError("缺少 th 统计") }()
    try expectEqual(th.hitCount, 3)
    try expectNear(th.timeToType!, 580, 0.001)
    try expectNear(th.bestTimeToType!, 580, 0.001)

    let mastery = MasteryModel.keyMastery(from: stats)
    let h = try mastery["h"] ?? { throw SpecError("缺少 h 的掌握度") }()
    try expectEqual(h.hitCount, 3)
    try expectNear(h.avgMs!, 580, 0.001)
    // 置信度 = 目标(60000/60=1000ms) ÷ 580
    try expectNear(h.confidence(targetCPM: 60)!, 1000.0 / 580.0, 0.001)
    try expectEqual(MasteryLevel(confidence: h.confidence(targetCPM: 60)), .mastered)
    // 慢键分级：2000ms → 置信度 0.5 → warming 边界以下
    try expectEqual(MasteryLevel(confidence: 0.49), .weak)
    try expectEqual(MasteryLevel(confidence: 0.6), .warming)
}

print("稳定性指标与提前结算")
it("consistency：均匀节奏满分，剧烈波动低分，数据不足为 0") {
    try expectNear(Metrics.kogasa(0), 100, 0.001)
    try expectNear(Metrics.consistency(perSecondCPM: [120, 120, 120, 120]), 100, 0.5)
    let wild = Metrics.consistency(perSecondCPM: [300, 10, 280, 20])
    try expect(wild < 40, "剧烈波动应低分，实际 \(wild)")
    try expectEqual(Metrics.consistency(perSecondCPM: []), 0)
    try expectEqual(Metrics.consistency(perSecondCPM: [60]), 0)
}
it("binBySecond：按秒分桶") {
    let bins = Metrics.binBySecond(offsets: [0.5, 1.2, 1.9, 3.1], totalSeconds: 4)
    try expectEqual(bins, [1, 2, 0, 1])
}
it("引擎结算含稳定性 + 每秒 CPM 序列") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["abcdefgh"], clock: clock.closure)
    for (i, ch) in "abcdefgh".enumerated() {
        if i > 0 { clock.advance(0.5) }
        _ = engine.input(ch)
    }
    let series = engine.cpmSeries()
    try expectEqual(series.count, 4)
    try expectEqual(series, [120, 120, 120, 120])          // 每秒 2 键
    guard case .sessionCompleted(let r) = engine.result.map { KeyResult.sessionCompleted($0) } ?? nil,
          let result = engine.result else { throw SpecError("应已结算") }
    try expectNear(result.consistency, 100, 0.5)
}
it("finish()：提前结算（基准测试到点场景）") {
    let clock = FakeClock()
    let engine = TypingEngine(units: ["aaaa", "bbbb", "cccc"], clock: clock.closure)
    try expect(engine.finish() == nil, "未开始时 finish 无效")
    _ = engine.input("a")
    clock.advance(10)
    _ = engine.input("a")
    clock.advance(0.2)
    _ = engine.input("a")
    clock.advance(0.2)
    _ = engine.input("a")            // 第一个词打完
    clock.advance(9.6)
    guard case .sessionCompleted(let r) = engine.finish() else { throw SpecError("finish 应结算") }
    try expectEqual(r.correct, 4)
    try expectNear(r.duration, 20, 0.001)
    try expect(engine.isFinished)
    try expect(engine.input("b") == nil, "结算后不再接受输入")
}

print("弱点特训规划器")
/// 造一条带双字计时的练习记录：targets = ["第二字符": (均毫秒, 命中数)]。
/// 同时写 "aX" 与 "Xa" 两个方向，保证 a 也在参训池里。
func drillRecord(_ targets: [Character: (ms: Double, hits: Int)],
                 date: Date = Date(timeIntervalSince1970: 100)) -> SessionRecord {
    var histogram: [String: BigramHit] = [:]
    for (ch, spec) in targets {
        histogram["a\(String(ch))"] = BigramHit(hitCount: spec.hits, missCount: 0,
                                                timeToType: spec.ms)
        if ch != "a" {
            histogram["\(String(ch))a"] = BigramHit(hitCount: spec.hits, missCount: 0,
                                                    timeToType: spec.ms)
        }
    }
    return SessionRecord(date: date, mode: .freePractice, stageId: nil, stageTitle: nil,
                         duration: 60, keystrokes: 60, correct: 60, wrong: 0,
                         accuracy: 1, cpm: 60, wpm: 12, stars: 1,
                         bigramHistogram: histogram)
}
it("数据不足（练过的键太少）返回 nil") {
    let r = drillRecord(["q": (5000, 9)])
    try expect(AdaptivePlanner.plan(records: [r], wordPool: ["qa"]) == nil,
               "只有 1 个键有数据，不足以特训")
}
it("从练过的键出发：重点最弱键、词全在参训池、确定性输出") {
    let r = drillRecord(["q": (5000, 9),        // q 最弱（1000/5000 = 0.2）
                         "j": (300, 9), "k": (300, 9), "l": (400, 9)])
    let plan = try AdaptivePlanner.plan(records: [r],
                                        wordPool: ["aqq", "qa", "jak", "zzz", "aql", "jakl"])
        ?? { throw SpecError("应能生成特训计划") }()
    try expectEqual(plan.focusKeys, ["q"])                 // 只有 1 个重点（5 键 ÷ 4）
    try expectEqual(plan.includedKeys, Set("aqjkl"))
    try expectEqual(plan.units.first, "aqq")               // 重点键出现最多 → 排最前
    try expect(plan.units.allSatisfy { word in
        word.lowercased().allSatisfy { plan.includedKeys.contains($0) }
    }, "特训词不得引入未练过的键（zzz 被排除）")
    try expect(plan.subtitle.contains("q"))
    // 确定性：同样输入产出同样计划
    let again = AdaptivePlanner.plan(records: [r],
                                     wordPool: ["aqq", "qa", "jak", "zzz", "aql", "jakl"])
    try expectEqual(plan, again)
}
it("词不够时用键位组合补齐且重点键优先") {
    let r = drillRecord(["q": (5000, 9), "j": (300, 9), "k": (300, 9), "l": (400, 9)])
    let plan = try AdaptivePlanner.plan(records: [r], wordPool: ["jak"])
        ?? { throw SpecError("应能生成特训计划") }()
    try expectEqual(plan.units.count, 15)
    try expectEqual(plan.units[0], "jak")
    try expect(plan.units.dropFirst().allSatisfy { $0.count == 2 },
               "补齐的键位组合都是双字符")
    try expect(plan.units.contains { $0 == "qj" || $0 == "jq" },
               "补齐组合应覆盖重点键")
}

print("外部词汇包")
/// 生成一个最小合法词包（世界 9 + 词表 t1；不得用主线 1-7/内置书已占 id，会整包被拒），
/// 可自定义 stageId/setId
func makePackJSON(stageId: Int = 901, setId: String = "t1") -> String {
    """
    {"format": 1, "name": "测试包",
     "worlds": [{"id": 9, "name": "词汇大陆", "subtitle": "测试", "colorHex": "#26A69A",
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
    try expectEqual(store.visibleWorlds.count, 8)                // 内置主线 7 + 词包世界 1（非 hidden）
    try expectEqual(store.vocabWorlds.count, 33)                  // 内置词书 33（诗词小书群；书包 hidden；外部词包世界不计入）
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
    try expectEqual(store.visibleWorlds.count, 7)
    try expectEqual(store.visibleStages.count, 101)
}
it("id 冲突的词包整包跳过") {
    // 关卡 id 901 与前一文件撞车；目录内按文件名排序，a.json 先加载
    let dir = try makePackDir([("a.json", makePackJSON()),
                               ("b.json", makePackJSON(stageId: 901, setId: "t2"))])
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = try CurriculumStore(vocabPacksDirectory: dir)
    try expectEqual(store.visibleWorlds.filter { $0.name == "词汇大陆" }.count, 1)  // 只有 a.json 生效
    try expect(store.wordSets["t2"] == nil)
    // 与内置关卡撞 id 同样整包跳过
    let dir2 = try makePackDir([("c.json", makePackJSON(stageId: 101, setId: "t3"))])
    defer { try? FileManager.default.removeItem(at: dir2) }
    let store2 = try CurriculumStore(vocabPacksDirectory: dir2)
    try expect(store2.wordSets["t3"] == nil)
}
it("课时引用悬空的词包跳过") {
    var json = makePackJSON()
    json = json.replacingOccurrences(of: "\"sets\": [{\"id\": \"t1\", \"words\": [\"cat\", \"dog\"]}]",
                                     with: "\"sets\": []")        // 词表没了，课时还引用 t1
    let dir = try makePackDir([("dangling.json", json)])
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = try CurriculumStore(vocabPacksDirectory: dir)
    try expect(!store.vocabWorlds.contains { $0.name == "词汇大陆" })
}
it("不存在的词包目录不报错") {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("no-such-vocabpack-\(UUID().uuidString)", isDirectory: true)
    let store = try CurriculumStore(vocabPacksDirectory: dir)
    try expectEqual(store.visibleWorlds.count, 7)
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
it("档案解码：缺 learningGoal 默认学打字，带值正常解出") {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    // 旧版存档没有 learningGoal 字段 → 回落 .typing
    let legacy = """
    {"id":"\(UUID().uuidString)","name":"小明","createdAt":"2026-09-01T10:00:00Z",
     "totalCorrect":10,"totalKeystrokes":12,"totalWrong":2,"totalSeconds":30,
     "stageStars":{"101":2},"badges":[]}
    """
    let legacyProfile = try decoder.decode(PlayerProfile.self, from: Data(legacy.utf8))
    try expectEqual(legacyProfile.learningGoal, .typing)
    // 新版存档带学习目标
    let modern = """
    {"id":"\(UUID().uuidString)","name":"考研党","createdAt":"2026-09-01T10:00:00Z",
     "totalCorrect":10,"totalKeystrokes":12,"totalWrong":2,"totalSeconds":30,
     "stageStars":{},"badges":[],"learningGoal":"vocab"}
    """
    let modernProfile = try decoder.decode(PlayerProfile.self, from: Data(modern.utf8))
    try expectEqual(modernProfile.learningGoal, .vocab)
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

// MARK: - 星尘账本与小星进化

it("星尘产出：正确键 × 准确率，四舍五入，加成下限 1") {
    try expectEqual(StardustLedger.award(correct: 28, keystrokes: 28), 28)   // 满准确率
    try expectEqual(StardustLedger.award(correct: 20, keystrokes: 25), 16)   // 20 × 0.8
    try expectEqual(StardustLedger.award(correct: 0, keystrokes: 10), 0)     // 全错不入账
    try expectEqual(StardustLedger.award(correct: 5, keystrokes: 0), 0)      // 空局
    try expectEqual(StardustLedger.award(correct: 10, keystrokes: 10, multiplier: 2), 20)
    try expectEqual(StardustLedger.award(correct: 10, keystrokes: 10, multiplier: 0), 10)
}
it("星尘账本：只增不减，非正数忽略，入账记录封顶且新记录在前") {
    var ledger = StardustLedger()
    ledger.earn(10)
    ledger.earn(0)       // 非正忽略
    ledger.earn(-5)      // 没有支出方向
    try expectEqual(ledger.balance, 10)
    try expectEqual(ledger.lifetime, 10)
    try expectEqual(ledger.entries.count, 1)
    for i in 1...40 { ledger.earn(i) }
    try expectEqual(ledger.entries.count, StardustLedger.maxEntries)
    try expectEqual(ledger.entries[0].amount, 40)
}
it("星尘账本：Codable 往返一致") {
    var ledger = StardustLedger()
    ledger.earn(123, dailyWish: true)
    ledger.earn(7)
    let data = try JSONEncoder().encode(ledger)
    let back = try JSONDecoder().decode(StardustLedger.self, from: data)
    try expectEqual(back, ledger)
}
it("小星进化：按累计星尘分五段，边界与封顶") {
    try expectEqual(MascotStage.stage(lifetime: 0), .meteor)
    try expectEqual(MascotStage.stage(lifetime: 499), .meteor)
    try expectEqual(MascotStage.stage(lifetime: 500), .core)
    try expectEqual(MascotStage.stage(lifetime: 2_000), .star)
    try expectEqual(MascotStage.stage(lifetime: 14_999), .astronaut)
    try expectEqual(MascotStage.stage(lifetime: 15_000), .guardian)
    try expectEqual(MascotStage.stage(lifetime: 999_999), .guardian) // 满段封顶
}
it("小星进化：阶段进度钳制在 0-1，满段恒 1") {
    try expectNear(MascotStage.meteor.progress(lifetime: 0), 0, 0.0001)
    try expectNear(MascotStage.core.progress(lifetime: 1_250), 0.5, 0.0001)
    try expectNear(MascotStage.meteor.progress(lifetime: -10), 0, 0.0001)
    try expectNear(MascotStage.guardian.progress(lifetime: 99_999), 1, 0.0001)
}
it("结算入账：apply 后星尘进档案，outcome 带出本局产出") {
    var profile = PlayerProfile(name: "星尘")
    let outcome = profile.apply(makeResult(correct: 30, wrong: 0, cpm: 60, stars: 3),
                                stageId: 101, curriculum: curriculum)
    try expectEqual(outcome.stardustEarned, 30)
    try expectEqual(profile.stardust.balance, 30)
    try expectEqual(profile.stardust.lifetime, 30)
}
it("旧存档兼容：缺 stardust 字段解码为空账本") {
    let json = """
    {"id":"11111111-1111-1111-1111-111111111111","name":"旧档案","createdAt":0,
     "totalCorrect":5,"totalKeystrokes":5,"totalWrong":0,"totalSeconds":3.0,
     "stageStars":{},"badges":[]}
    """
    let profile = try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
    try expectEqual(profile.stardust.balance, 0)
    try expectEqual(MascotStage.stage(lifetime: profile.stardust.lifetime), .meteor)
}

// MARK: - FSRS-6 调度器（黄金值对齐官方 py-fsrs，enable_fuzzing=false、零学习步骤）

let fsrs = FSRSScheduler()
let day: TimeInterval = 86_400
let t0 = Date(timeIntervalSince1970: 1_800_000_000)

func fsrsDate(_ days: TimeInterval) -> Date { t0.addingTimeInterval(days * day) }

it("FSRS：新卡四档初始稳定性/难度/间隔（官方权重）") {
    // py-fsrs 黄金值：Again(0.212, 6.4133, 1d) Hard(1.2931, 5.112171, 1d)
    //               Good(2.3065, 2.118104, 2d) Easy(8.2956, 1.0, 8d)
    let golden: [(FSRSRating, Double, Double, Int)] = [
        (.again, 0.212, 6.4133, 1), (.hard, 1.2931, 5.112171, 1),
        (.good, 2.3065, 2.118104, 2), (.easy, 8.2956, 1.0, 8),
    ]
    for (rating, s, d, interval) in golden {
        let state = fsrs.review(nil, rating: rating, now: t0)
        try expectNear(state.stability, s, 1e-6, "\(rating) 稳定性")
        try expectNear(state.difficulty, d, 1e-6, "\(rating) 难度")
        try expectEqual(Int(state.due.timeIntervalSince(t0) / day), interval, "\(rating) 间隔")
    }
}

it("FSRS：8 步复习序列逐值对齐 py-fsrs") {
    var card: FSRSState?
    card = fsrs.review(card, rating: .good, now: fsrsDate(0))            // 1. 新卡 Good
    try expectNear(card!.stability, 2.3065, 1e-6)
    try expectNear(card!.difficulty, 2.118104, 1e-6)
    try expectEqual(Int(card!.due.timeIntervalSince(t0) / day), 2)
    card = fsrs.review(card, rating: .good, now: fsrsDate(1))            // 2. +1d Good
    try expectNear(card!.stability, 7.315301, 1e-6)
    try expectNear(card!.difficulty, 2.111214, 1e-6)
    try expectEqual(Int(card!.due.timeIntervalSince(t0) / day), 8)
    card = fsrs.review(card, rating: .good, now: fsrsDate(4))            // 3. +4d Good
    try expectNear(card!.stability, 19.833473, 1e-6)
    try expectEqual(Int(card!.due.timeIntervalSince(t0) / day), 24)
    card = fsrs.review(card, rating: .again, now: fsrsDate(9))           // 4. +9d Again
    try expectNear(card!.stability, 1.829837, 1e-6)
    try expectNear(card!.difficulty, 7.389976, 1e-6)
    try expectEqual(Int(card!.due.timeIntervalSince(t0) / day), 11)
    card = fsrs.review(card, rating: .good, now: fsrsDate(9.0035))       // 5. 同日 Good（短期公式）
    try expectNear(card!.stability, 1.847706, 1e-6)
    try expectNear(card!.difficulty, 7.377814, 1e-6)
    try expectNear(card!.due.timeIntervalSince(t0) / day, 11.0035, 0.001)
    card = fsrs.review(card, rating: .good, now: fsrsDate(14))           // 6. +5d Good
    try expectNear(card!.stability, 7.220358, 1e-6)
    try expectEqual(Int(card!.due.timeIntervalSince(t0) / day), 21)
    card = fsrs.review(card, rating: .again, now: fsrsDate(104))         // 7. +90d Again（遗忘公式）
    try expectNear(card!.stability, 1.668411, 1e-6)
    try expectNear(card!.difficulty, 9.119340, 1e-6)
    card = fsrs.review(card, rating: .hard, now: fsrsDate(114))          // 8. +10d Hard
    try expectNear(card!.stability, 4.228112, 1e-6)
    try expectNear(card!.difficulty, 9.400605, 1e-6)
    try expectEqual(Int(card!.due.timeIntervalSince(t0) / day), 118)
}

it("FSRS：可提取性语义（幂遗忘曲线、新词无数据）") {
    let state = fsrs.review(nil, rating: .good, now: fsrsDate(0))
    // 黄金值：Good 新卡 S=2.3065；elapsed 按整天取 floor（py-fsrs 同款），
    // R(2d)=(1+FACTOR·2/S)^decay=0.9094932…（独立按公式计算）
    try expectNear(fsrs.retrievability(of: state, at: fsrsDate(2)) ?? 0,
                   0.9094932559773545, 1e-6)
    try expectNear(fsrs.retrievability(of: state, at: fsrsDate(1)) ?? 0,
                   0.9468474993825461, 1e-6)
    // 刚复习完 R=1；新词（无 lastReview）返回 nil
    try expectNear(fsrs.retrievability(of: state, at: fsrsDate(0)) ?? 0, 1.0, 1e-9)
    let fresh = FSRSState(stability: 1, difficulty: 5, due: t0, lastReview: nil)
    try expect(fsrs.retrievability(of: fresh, at: t0) == nil)
    // 到期判定
    try expect(state.isDue(now: fsrsDate(0)) == false)
    try expect(state.isDue(now: fsrsDate(3)))
}

it("FSRS：档案入账与存档往返") {
    var profile = PlayerProfile(name: "测试")
    profile.applyVocabSchedule(["apple": .again, "pear": .good], now: fsrsDate(0))
    try expect(profile.vocabFSRS["apple"]!.difficulty > profile.vocabFSRS["pear"]!.difficulty,
               "打错的词难度更高")
    let data = try JSONEncoder().encode(profile)
    var decoded = try JSONDecoder().decode(PlayerProfile.self, from: data)
    try expectEqual(decoded.vocabFSRS.count, 2)
    // 间隔到期后再次入账：稳定性应增长（间隔效应）
    let before = decoded.vocabFSRS["pear"]!.stability
    decoded.applyVocabSchedule(["pear": .good], now: fsrsDate(10))
    try expect(decoded.vocabFSRS["pear"]!.stability > before, "复习后稳定性增长")
}

it("FSRS：旧存档兼容（缺 vocabFSRS 字段解码为空表）") {
    let json = """
    {"id":"11111111-1111-1111-1111-111111111111","name":"旧档案","createdAt":0,
     "totalCorrect":5,"totalKeystrokes":5,"totalWrong":0,"totalSeconds":3.0,
     "stageStars":{},"badges":[]}
    """
    let profile = try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
    try expect(profile.vocabFSRS.isEmpty)
}

it("词频：层级查询与表外词（wordfreq top12k 资源）") {
    let wf = WordFrequency.shared
    try expect(wf.zipf("the") ?? 0 > 7, "the 应为最高频段")
    try expect(wf.zipf("THE") ?? 0 > 7, "大小写归一")
    try expectEqual(wf.tier("the"), .core)
    try expectEqual(wf.tier("yankees"), .common)
    try expect(wf.tier("paddle") == nil, "top12k 之外的词无层级")
    try expect(wf.zipf("词典里根本不会有的一长串") == nil)
}

print("书本付费边界（商业化目录显式构造，与生产 monetizationEnabled 开关解耦）")
it("免费书始终开放；付费书未购为试读") {
    let catalog = BookCatalog(
        passProductId: "pro.toai.keyboardplanet.book.studypass",
        paidBooks: [12: "pro.toai.keyboardplanet.book.cet4",
                    13: "pro.toai.keyboardplanet.book.kaoyan"])
    try expectEqual(catalog.access(forWorld: 11, owned: []), .open)
    try expectEqual(catalog.access(forWorld: 14, owned: []), .open)
    try expectEqual(catalog.access(forWorld: 12, owned: []),
                    .trial(freeStages: catalog.trialStages))
}
it("单本只解锁该书；Pass 解锁全部") {
    let catalog = BookCatalog(
        passProductId: "pro.toai.keyboardplanet.book.studypass",
        paidBooks: [12: "pro.toai.keyboardplanet.book.cet4",
                    13: "pro.toai.keyboardplanet.book.kaoyan"])
    let cet4Only: Set<String> = ["pro.toai.keyboardplanet.book.cet4"]
    try expectEqual(catalog.access(forWorld: 12, owned: cet4Only), .open)
    try expectEqual(catalog.access(forWorld: 13, owned: cet4Only),
                    .trial(freeStages: catalog.trialStages))
    let pass: Set<String> = ["pro.toai.keyboardplanet.book.studypass"]
    try expectEqual(catalog.access(forWorld: 12, owned: pass), .open)
    try expectEqual(catalog.access(forWorld: 13, owned: pass), .open)
}
it("试读章节边界（trial 只放行前 N 章；免费书不受限）") {
    let catalog = BookCatalog(
        passProductId: "pro.toai.keyboardplanet.book.studypass",
        paidBooks: [12: "pro.toai.keyboardplanet.book.cet4",
                    13: "pro.toai.keyboardplanet.book.kaoyan"])
    let t = catalog.trialStages
    func stage(_ index: Int) -> StageData {
        StageData(id: 9000 + index, index: index, x: 0, y: 0,
                  title: "L\(index)", requires: [], lessons: [])
    }
    try expect(catalog.isStageAccessible(stage(1), worldId: 12, owned: []))
    try expect(catalog.isStageAccessible(stage(t), worldId: 12, owned: []))
    try expect(!catalog.isStageAccessible(stage(t + 1), worldId: 12, owned: []))
    try expect(catalog.isStageAccessible(stage(99), worldId: 11, owned: []))
}

print("结算诗笺（VerseComposer）")
it("各星级七字诗；满星分速度档；0 星温柔") {
    for stars in 0...3 {
        let card = VerseComposer.compose(stars: stars, cpm: 40, accuracy: 0.95)
        try expectEqual(card.verse.count, 7, "星级 \(stars)")
    }
    try expectEqual(VerseComposer.compose(stars: 3, cpm: 75, accuracy: 0.95).verse,
                    "键落如飞星满袖")
    try expectEqual(VerseComposer.compose(stars: 3, cpm: 45, accuracy: 0.95).verse,
                    "今夜键上星三斗")
    try expectEqual(VerseComposer.compose(stars: 0, cpm: 20, accuracy: 0.7).verse,
                    "星在云后缓缓来")
}
it("题跋含数据；满分附「无一字之失」；韵律三档") {
    let normal = VerseComposer.compose(stars: 2, cpm: 42.4, accuracy: 0.962).colophon
    try expect(normal.contains("42") && normal.contains("96"), normal)
    try expect(!normal.contains("无一字之失"))
    try expect(VerseComposer.compose(stars: 3, cpm: 50, accuracy: 1.0).colophon
               .contains("无一字之失"))
    try expectEqual(VerseComposer.rhythmPhrase(consistency: 85), "韵律如歌")
    try expectEqual(VerseComposer.rhythmPhrase(consistency: 50), "快慢有致")
}

print("家长周报与年级达标线")
it("两周分组与加权汇总") {
    func rec(_ daysAgo: Int, cpm: Double, acc: Double) -> SessionRecord {
        let ks = 200, c = Int(Double(ks) * acc)
        return SessionRecord(date: Date().addingTimeInterval(-Double(daysAgo) * 86_400),
                             mode: .stage, stageId: 101, stageTitle: nil,
                             duration: 120, keystrokes: ks, correct: c, wrong: ks - c,
                             accuracy: acc, cpm: cpm, wpm: cpm / 5, stars: 2,
                             keyMistypes: [:], fingerErrorCounts: [:], fingerHitCounts: [:],
                             confusionPairs: [:], bigramHistogram: [:], consistency: 70,
                             wordMistakes: [:])
    }
    let (this, last) = WeeklyReport.summarize(history: [
        rec(1, cpm: 30, acc: 0.95), rec(3, cpm: 50, acc: 0.99), rec(10, cpm: 30, acc: 0.90),
    ])
    try expectEqual(this.sessions, 2)
    try expectEqual(this.activeDays, 2)
    try expectNear(this.avgCPM, 40, 0.5)
    try expectEqual(last?.sessions, 1)
}
it("年级达标线口径") {
    try expect(GradeBenchmark.wpmTarget(grade: 1) == nil)
    try expectEqual(GradeBenchmark.wpmTarget(grade: 3), 20)
    try expectEqual(GradeBenchmark.wpmTarget(grade: 5), 25)
    try expectEqual(GradeBenchmark.wpmTarget(grade: 10), 40)
    try expect(GradeBenchmark.assess(wpm: 26, grade: 5)?.met == true)
    try expect(GradeBenchmark.assess(wpm: 22, grade: 5)?.met == false)
}

print("我的句子（L0 模板引擎）")
it("空档案 nil；生成句含目标词且大小写规范（句首与独立 i 大写）") {
    try expect(PersonalSentenceEngine.sentence(for: "apple", interest: nil, meaning: "苹果") == nil)
    try expect(PersonalSentenceEngine.sentence(for: "apple", interest: InterestProfile(),
                                               meaning: "苹果") == nil)
    let profile = InterestProfile(name: "Lily", pet: "a cat", hobby: "soccer", favorite: "cool")
    let r = PersonalSentenceEngine.sentence(for: "Apple", interest: profile, meaning: "苹果")
    try expect(r != nil)
    try expect(r!.en.contains("apple"))
    try expect(!r!.en.contains(" i "), r!.en)
    try expect(String(r!.en.prefix(1)) == String(r!.en.prefix(1)).uppercased(), r!.en)
    try expect(r!.zh.contains("苹果"))
}
it("同一词恒定同一句；只有名字也可生成") {
    let profile = InterestProfile(name: "kai", pet: "", hobby: "", favorite: "")
    let a = PersonalSentenceEngine.sentence(for: "rain", interest: profile, meaning: "雨")
    let b = PersonalSentenceEngine.sentence(for: "rain", interest: profile, meaning: "雨")
    try expect(a?.en == b?.en)
    try expect(a!.en.lowercased().contains("kai"))
}

// MARK: - 汇总

print("\n———————————————")
print("通过 \(passed) · 失败 \(failed)")
if failed > 0 {
    failures.forEach { print("  · \($0)") }
    exit(1)
}
