import XCTest
@testable import TypingLandCore

/// 外部词汇包叠加加载（与 TypingLandCoreSpec 的"外部词汇包"一节等价）
final class VocabPackTests: XCTestCase {

    private func tmpDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TypingLandVocabPack-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 最小合法词包：世界 5 + 词表 t1 + 一个引用 t1 的课时
    private func packJSON(stageId: Int = 901, setId: String = "t1", withSets: Bool = true) -> String {
        let sets = withSets ? "\"sets\": [{\"id\": \"\(setId)\", \"words\": [\"cat\", \"dog\"]}]" : "\"sets\": []"
        return """
        {"format": 1, "name": "测试包",
         "worlds": [{"id": 5, "name": "词汇大陆", "subtitle": "测试", "colorHex": "#26A69A",
                      "goalDefaults": {"accuracy": 0.88, "cpm1": 15, "cpm2": 30, "cpmMax": 50},
                      "stages": [{"id": \(stageId), "index": 1, "x": 0.1, "y": 0.6, "title": "测试关",
                                  "requires": [],
                                  "lessons": [{"id": "l1", "title": "第1组", "game": "plain",
                                               "content": {"wordSet": {"id": "\(setId)", "count": 2}}}]}]}],
         \(sets),
         "translations": {"cat": "猫"}}
        """
    }

    private func write(_ files: [(name: String, content: String)]) throws -> URL {
        let dir = tmpDir()
        for file in files {
            try file.content.write(to: dir.appendingPathComponent(file.name), atomically: true,
                                   encoding: .utf8)
        }
        return dir
    }

    func testPackMergesWorldsAndSets() throws {
        let dir = try write([("pack.json", packJSON())])
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.worlds.count, 5)                       // 内置 4 + 词包 1
        XCTAssertEqual(store.wordSets["t1"], ["cat", "dog"])
        let stage = try XCTUnwrap(store.stage(id: 901))
        XCTAssertEqual(store.world(of: 901)?.name, "词汇大陆")
        XCTAssertTrue(store.isUnlocked(stage, stars: [:]))
        XCTAssertEqual(Set(store.makeUnits(for: stage.lessons[0])), Set(["cat", "dog"]))
        XCTAssertEqual(store.resolvedGoals(for: stage).cpmMax, 50)
    }

    func testCorruptPackIsSkipped() throws {
        let dir = try write([("bad.json", "{not json"),
                             ("wrong-format.json", #"{"format": 99}"#)])
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.worlds.count, 4)
        XCTAssertEqual(store.allStages.count, 36)
    }

    func testConflictingPackIsSkippedEntirely() throws {
        // b.json 与 a.json 撞关卡 id；与内置关卡撞 id 的 c.json 同理
        let dir = try write([("a.json", packJSON()),
                             ("b.json", packJSON(stageId: 901, setId: "t2"))])
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.worlds.count, 5)                       // 只有 a.json 生效
        XCTAssertNil(store.wordSets["t2"])

        let dir2 = try write([("c.json", packJSON(stageId: 101, setId: "t3"))])
        defer { try? FileManager.default.removeItem(at: dir2) }
        store = try CurriculumStore(vocabPacksDirectory: dir2)
        XCTAssertEqual(store.worlds.count, 4)
        XCTAssertNil(store.wordSets["t3"])
    }

    func testDanglingReferenceIsSkipped() throws {
        let dir = try write([("dangling.json", packJSON(withSets: false))])
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.worlds.count, 4)
    }

    func testMissingDirectoryIsNotAnError() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("no-such-vocabpack-\(UUID().uuidString)")
        let store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.worlds.count, 4)
    }
}
