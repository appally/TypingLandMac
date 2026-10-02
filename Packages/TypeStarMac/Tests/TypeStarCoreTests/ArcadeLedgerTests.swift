import XCTest
@testable import TypeStarCore

/// 星乐场档案账本：高分/技能点/局数/破纪录随档案存取（GameScoreboard 注入侧见 App 测试）
final class ArcadeLedgerTests: XCTestCase {

    private func tmpDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArcadeLedger-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func test账本默认值与存档往返() throws {
        let dir = tmpDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = ProgressStore(directory: dir)
        _ = store.addProfile(name: "小明", learningGoal: .typing,
                             audience: .child, grade: 3)
        if var profile = store.profiles.first {
            profile.gameRecords = ["appleCatch": 1560]
            profile.gameSP = 34
            profile.gameSessions = 11
            profile.gameRecordBreaks = 4
            store.update(profile)
        }
        try store.save()

        // 新档案默认零账本
        let fresh = PlayerProfile(name: "新玩家")
        XCTAssertTrue(fresh.gameRecords.isEmpty)
        XCTAssertEqual(fresh.gameSP, 0)
        XCTAssertEqual(fresh.gameSessions, 0)
        XCTAssertEqual(fresh.gameRecordBreaks, 0)

        // 落账后往返不丢
        let reloaded = ProgressStore(directory: dir)
        let profile = try XCTUnwrap(reloaded.profiles.first)
        XCTAssertEqual(profile.gameRecords["appleCatch"], 1560)
        XCTAssertEqual(profile.gameSP, 34)
        XCTAssertEqual(profile.gameSessions, 11)
        XCTAssertEqual(profile.gameRecordBreaks, 4)
    }

    func test旧档缺账本字段解码为零值() throws {
        let json = """
        {"id":"11111111-1111-1111-1111-111111111111","name":"旧档案","createdAt":0,
         "totalCorrect":5,"totalKeystrokes":5,"totalWrong":0,"totalSeconds":3.0,
         "stageStars":{},"badges":[]}
        """
        let profile = try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
        XCTAssertTrue(profile.gameRecords.isEmpty)
        XCTAssertEqual(profile.gameSP, 0)
        XCTAssertEqual(profile.gameSessions, 0)
        XCTAssertEqual(profile.gameRecordBreaks, 0)
    }

    func test游戏徽章条件() {
        var profile = PlayerProfile(name: "测试")
        func earnedIds() -> Set<String> {
            Set(BadgeEngine.earned(context: .init(profile: profile, session: nil,
                                                  stageId: nil, curriculum: nil))
                .map(\.id))
        }
        var ids = earnedIds()
        XCTAssertFalse(ids.contains("arcade-first"))
        // 首局 → 乐场首秀
        profile.gameSessions = 1
        ids = earnedIds()
        XCTAssertTrue(ids.contains("arcade-first"))
        XCTAssertFalse(ids.contains("arcade-record-5"))
        XCTAssertFalse(ids.contains("arcade-sp-200"))
        // 破纪录 5 次
        profile.gameRecordBreaks = 5
        XCTAssertTrue(earnedIds().contains("arcade-record-5"))
        // 累计技能点 200
        profile.gameSP = 200
        XCTAssertTrue(earnedIds().contains("arcade-sp-200"))
    }
}
