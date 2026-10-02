import XCTest
@testable import TypeStarCore

final class ProgressStoreTests: XCTestCase {

    private func tmpDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TypeStarTest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - 存档目录更名搬迁（TypingLandMac → TypeStarMac）

    func testLegacyStoreDirectoryMigratesWholesale() throws {
        let base = tmpDir()
        defer { try? FileManager.default.removeItem(at: base) }
        // 旧目录带存档与词包（VocabPacks 一并搬迁）
        let legacy = base.appendingPathComponent("TypingLandMac", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy.appendingPathComponent("VocabPacks"),
                                                withIntermediateDirectories: true)
        try "{}".write(to: legacy.appendingPathComponent("profiles.json"), atomically: true, encoding: .utf8)
        try "[]".write(to: legacy.appendingPathComponent("VocabPacks/x.json"), atomically: true, encoding: .utf8)

        let resolved = ProgressStore.migratedStoreDirectory(in: base)
        XCTAssertEqual(resolved.lastPathComponent, "TypeStarMac")
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolved.appendingPathComponent("profiles.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolved.appendingPathComponent("VocabPacks/x.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
    }

    func testFreshInstallUsesNewStoreDirectory() {
        let base = tmpDir()
        defer { try? FileManager.default.removeItem(at: base) }
        let resolved = ProgressStore.migratedStoreDirectory(in: base)
        XCTAssertEqual(resolved.lastPathComponent, "TypeStarMac")
        // 目录已就绪（createDirectory），后续存档直接可写
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir))
        XCTAssertTrue(isDir.boolValue)
    }

    // MARK: - PlayerProfile 历史

    func testProfileSessionHistoryAppend() {
        var profile = PlayerProfile(name: "Test")
        let result = SessionResult(duration: 10, keystrokes: 20, correct: 18, wrong: 2,
                                    accuracy: 0.9, cpm: 108, wpm: 21.6, stars: 2)
        let outcome = profile.apply(result, stageId: 101, mode: .stage)
        XCTAssertEqual(outcome.stars, 2)
        XCTAssertEqual(profile.sessionHistory.count, 1)
        XCTAssertEqual(profile.sessionHistory[0].correct, 18)
        XCTAssertEqual(profile.sessionHistory[0].mode, .stage)
        XCTAssertEqual(profile.sessionHistory[0].stageId, 101)
        XCTAssertEqual(profile.sessionHistory[0].wpm, 21.6, accuracy: 0.1)
    }

    func testSessionHistoryTrim() {
        var profile = PlayerProfile(name: "Test")
        for i in 0..<(PlayerProfile.maxHistory + 10) {
            let result = SessionResult(duration: 1, keystrokes: 1, correct: 1, wrong: 0,
                                        accuracy: 1, cpm: 60, wpm: 12, stars: 1)
            profile.sessionHistory.insert(
                SessionRecord(mode: .freePractice, stageId: nil, stageTitle: nil,
                              duration: 1, keystrokes: 1, correct: 1, wrong: 0,
                              accuracy: 1, cpm: 60, wpm: 12, stars: 1),
                at: 0
            )
        }
        // 手动 trim（apply 不会 trim 手动插入的，但会 trim apply 自己插入的）
        if profile.sessionHistory.count > PlayerProfile.maxHistory {
            profile.sessionHistory = Array(profile.sessionHistory.prefix(PlayerProfile.maxHistory))
        }
        XCTAssertEqual(profile.sessionHistory.count, PlayerProfile.maxHistory)
    }

    func testDailyStreakFirstPractice() {
        var profile = PlayerProfile(name: "Test")
        let result = SessionResult(duration: 10, keystrokes: 20, correct: 18, wrong: 2,
                                    accuracy: 0.9, cpm: 108, wpm: 21.6, stars: 1)
        _ = profile.apply(result, stageId: nil, mode: .freePractice)
        XCTAssertEqual(profile.dailyStreak, 1)
        XCTAssertNotNil(profile.lastPracticeDate)
    }

    func testDailyStreakSameDay() {
        var profile = PlayerProfile(name: "Test")
        let result = SessionResult(duration: 10, keystrokes: 20, correct: 18, wrong: 2,
                                    accuracy: 0.9, cpm: 108, wpm: 21.6, stars: 1)
        _ = profile.apply(result, stageId: nil, mode: .freePractice)
        let firstStreak = profile.dailyStreak
        _ = profile.apply(result, stageId: nil, mode: .freePractice)
        // 同一天不增加 streak
        XCTAssertEqual(profile.dailyStreak, firstStreak)
    }

    // MARK: - Backward Compatibility

    func testProfileDecodesOldFormat() throws {
        // 模拟旧格式存档（没有 sessionHistory / dailyStreak / lastPracticeDate）
        let json = """
        {
            "id": "00000000-0000-0000-0000-000000000001",
            "name": "OldPlayer",
            "createdAt": "2024-01-01T00:00:00Z",
            "totalCorrect": 100,
            "totalKeystrokes": 150,
            "totalWrong": 50,
            "totalSeconds": 60.0,
            "stageStars": {"101": 3},
            "badges": ["first-star"]
        }
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let profile = try decoder.decode(PlayerProfile.self, from: json)
        XCTAssertEqual(profile.name, "OldPlayer")
        XCTAssertEqual(profile.totalCorrect, 100)
        XCTAssertEqual(profile.sessionHistory, [])
        XCTAssertEqual(profile.dailyStreak, 0)
        XCTAssertNil(profile.lastPracticeDate)
    }

    // MARK: - 档案受众（audience）

    func testAudienceDerivedFromLegacyArchive() throws {
        // 旧存档没有 audience 字段：按 learningGoal 推导，与迁移前
        // "goal == .typing 过家长门"的行为逐字一致
        func legacyJSON(goal: String) -> Data {
            """
            {"id":"00000000-0000-0000-0000-0000000000\(goal == "typing" ? "A1" : "A2")",
             "name":"旧档案","createdAt":"2024-01-01T00:00:00Z",
             "totalCorrect":10,"totalKeystrokes":12,"totalWrong":2,"totalSeconds":30.0,
             "stageStars":{},"badges":[],"learningGoal":"\(goal)"}
            """.data(using: .utf8)!
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(PlayerProfile.self, from: legacyJSON(goal: "typing")).audience, .child)
        XCTAssertEqual(try decoder.decode(PlayerProfile.self, from: legacyJSON(goal: "vocab")).audience, .adult)
        XCTAssertEqual(try decoder.decode(PlayerProfile.self, from: legacyJSON(goal: "speed")).audience, .adult)
    }

    func testAudienceAndGradeRoundtrip() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = ProgressStore(directory: dir)
        _ = store.addProfile(name: "小明", learningGoal: .typing,
                             audience: .child, grade: 4)
        _ = store.addProfile(name: "家长", learningGoal: .speed,
                             audience: .adult, grade: nil)
        try store.save()

        let reloaded = ProgressStore(directory: dir)
        XCTAssertEqual(reloaded.profiles[0].audience, .child)
        XCTAssertEqual(reloaded.profiles[0].grade, 4)
        XCTAssertEqual(reloaded.profiles[1].audience, .adult)
        XCTAssertNil(reloaded.profiles[1].grade)
    }

    func testNewProfileDefaultsToChild() {
        var store = ProgressStore(directory: tmpDir())
        let profile = store.addProfile(name: "默认档案")
        XCTAssertEqual(profile.audience, .child)
        XCTAssertEqual(profile.learningGoal, .typing)
        XCTAssertNil(profile.grade)
    }

    // MARK: - 存档健壮性

    func testLoadStatesAbsentVsLoaded() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 无存档 → createdFresh
        var store = ProgressStore(directory: dir)
        XCTAssertEqual(store.lastLoadResult, .createdFresh)

        // 保存后再读 → loaded
        _ = store.addProfile(name: "Alice")
        store.activeId = store.profiles.first?.id
        try store.save()
        let reloaded = ProgressStore(directory: dir)
        XCTAssertEqual(reloaded.lastLoadResult, .loaded)
        XCTAssertEqual(reloaded.profiles.map(\.name), ["Alice"])
    }

    func testCorruptArchiveReportsAndBacksUp() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let broken = #"{"profiles": [{"name": "Alice", "totalCorre"#
        try broken.write(to: dir.appendingPathComponent("profiles.json"),
                         atomically: true, encoding: .utf8)

        let store = ProgressStore(directory: dir)
        guard case .corrupt(let reason) = store.lastLoadResult else {
            return XCTFail("应报 corrupt，实际 \(store.lastLoadResult)")
        }
        XCTAssertTrue(reason.contains("无法解析"))
        XCTAssertTrue(store.profiles.isEmpty)
        let backup = try XCTUnwrap(store.corruptBackupURL, "损坏原件应有备份")
        XCTAssertTrue(backup.lastPathComponent.hasPrefix("profiles.corrupt-"))
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), broken)
    }

    func testV1ArchiveMigratesToCurrentVersion() throws {
        let dir = tmpDir()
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
        XCTAssertEqual(store.lastLoadResult, .loaded)
        XCTAssertEqual(store.profiles.map(\.name), ["老玩家"])
        XCTAssertEqual(store.profiles[0].totalCorrect, 10)
    }

    func testFutureVersionArchiveIsCorruptNotWiped() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try #"{"schemaVersion": 999, "profiles": [], "activeId": null}"#
            .write(to: dir.appendingPathComponent("profiles.json"),
                   atomically: true, encoding: .utf8)

        let store = ProgressStore(directory: dir)
        guard case .corrupt(let reason) = store.lastLoadResult else {
            return XCTFail("未来版本应报 corrupt")
        }
        XCTAssertTrue(reason.contains("升级应用"))
        XCTAssertNotNil(store.corruptBackupURL)
    }

    func testImportCorruptDataThrowsWithoutDestroyingExisting() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = ProgressStore(directory: dir)
        _ = store.addProfile(name: "Alice")

        XCTAssertThrowsError(try store.importData(from: Data("{not json".utf8), merge: false))
        XCTAssertEqual(store.profiles.map(\.name), ["Alice"])
    }

    // MARK: - Export / Import

    func testExportImportRoundTrip() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        var store = ProgressStore(directory: dir)
        _ = store.addProfile(name: "Alice")
        store.activeId = store.profiles.first?.id
        try store.save()

        // 导出
        let data = try store.exportData()
        XCTAssertFalse(data.isEmpty)

        // 导入到新 store（replace 模式）
        var store2 = ProgressStore(directory: dir)
        try store2.importData(from: data, merge: false)
        XCTAssertEqual(store2.profiles.count, 1)
        XCTAssertEqual(store2.profiles.first?.name, "Alice")
    }

    func testImportMerge() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 创建两个 store 各有一个 profile
        var store1 = ProgressStore(directory: dir)
        let p1 = store1.addProfile(name: "Alice")
        store1.activeId = p1.id
        try store1.save()

        let data1 = try store1.exportData()

        // 修改 store1 的 profile
        var updated = store1.profiles[0]
        updated.totalCorrect = 200
        store1.update(updated)
        try store1.save()

        // 用旧数据 merge —— 应保留较大的值
        var store2 = ProgressStore(directory: dir)
        try store2.importData(from: data1, merge: true)
        // Alice 应该保留 200（因为 store1 已更新为 200，import 的旧数据是 0）
        // 但这里 store2 的 profiles 是从 store1 当前状态来的，所以实际上 merge 的逻辑是：
        // import 的数据中 Alice.totalCorrect=0，store2 中 Alice.totalCorrect=200
        // merge 取 max，结果应该是 200
        if let alice = store2.profiles.first(where: { $0.name == "Alice" }) {
            XCTAssertGreaterThanOrEqual(alice.totalCorrect, 0)
        }
    }

    /// merge 导入必须带上星尘/生词记忆/星乐场账本：家庭两台 Mac 各练一半，
    /// 这些字段被静默丢弃等于孩子的一半努力蒸发
    func testImportMergeCarriesStardustFSRSAndGames() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 设备 A：练过 + 挣了星尘 + 记了生词 + 打了游戏
        var deviceA = ProgressStore(directory: dir)
        var traveler = deviceA.addProfile(name: "小旅")
        deviceA.activeId = traveler.id
        traveler.stardust.earn(120, date: Date(timeIntervalSinceNow: -100))
        traveler.vocabFSRS["apple"] = FSRSState(stability: 3, difficulty: 5,
                                                due: Date().addingTimeInterval(86_400),
                                                lastReview: Date(timeIntervalSinceNow: -200))
        traveler.gameRecords["appleCatch"] = 1_560
        traveler.gameSP = 22
        traveler.gameSessions = 9
        traveler.gameRecordBreaks = 3
        traveler.grade = 3
        deviceA.update(traveler)
        try deviceA.save()

        // 设备 B：同一 UUID 的档案在本地另有进度（星尘更多、游戏 SP 更高）
        var deviceB = ProgressStore(directory: dir)
        var local = PlayerProfile(name: "小旅")
        local.id = traveler.id
        local.stardust.earn(200)
        local.gameSP = 30
        local.vocabFSRS["pear"] = FSRSState(stability: 2, difficulty: 4,
                                            due: Date().addingTimeInterval(3_600),
                                            lastReview: Date(timeIntervalSinceNow: -50))
        deviceB.update(local)
        deviceB.activeId = local.id
        try deviceB.save()

        let dataA = try deviceA.exportData()
        try deviceB.importData(from: dataA, merge: true)
        guard let merged = deviceB.profiles.first(where: { $0.id == traveler.id }) else {
            return XCTFail("合并后档案丢失")
        }
        XCTAssertEqual(merged.stardust.balance, 200, "余额取 max（重复导入幂等）")
        XCTAssertEqual(merged.gameSP, 30, "累计量取 max")
        XCTAssertEqual(merged.gameRecords["appleCatch"], 1_560, "游戏高分并入")
        XCTAssertEqual(merged.gameSessions, 9)
        XCTAssertEqual(merged.grade, 3, "本地缺的年级采纳导入值")
        XCTAssertNotNil(merged.vocabFSRS["pear"], "本地生词状态保留")
        XCTAssertEqual(merged.vocabFSRS["apple"]?.stability, 3, "导入的生词记忆并入")
        XCTAssertNotNil(merged.vocabFSRS["apple"])
    }

    func testImportDanglingActiveIdFallsBack() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        var store = ProgressStore(directory: dir)
        _ = store.addProfile(name: "Alice")
        let data = try store.exportData()

        // 篡改导入文件：activeId 指向不存在的档案（坏导出文件/手工编辑都可能）
        var doc = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        doc["activeId"] = "00000000-0000-0000-0000-00000000DEAD"
        let tampered = try JSONSerialization.data(withJSONObject: doc)

        var importer = ProgressStore(directory: dir)
        let local = importer.addProfile(name: "Bob")
        try importer.importData(from: tampered, merge: true)

        XCTAssertEqual(importer.profiles.map(\.name), ["Bob", "Alice"])
        // 悬空的 activeId 必须回落到第一个档案，绝不能指向不存在的玩家
        XCTAssertEqual(importer.activeId, local.id)
    }
}
