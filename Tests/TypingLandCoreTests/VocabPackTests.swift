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
    private func packJSON(stageId: Int = 901, setId: String = "t1", withSets: Bool = true,
                          count: Int = 2) -> String {
        let sets = withSets ? "\"sets\": [{\"id\": \"\(setId)\", \"words\": [\"cat\", \"dog\"]}]" : "\"sets\": []"
        return """
        {"format": 1, "name": "测试包",
         "worlds": [{"id": 5, "name": "词汇大陆", "subtitle": "测试", "colorHex": "#26A69A",
                      "goalDefaults": {"accuracy": 0.88, "cpm1": 15, "cpm2": 30, "cpmMax": 50},
                      "stages": [{"id": \(stageId), "index": 1, "x": 0.1, "y": 0.6, "title": "测试关",
                                  "requires": [],
                                  "lessons": [{"id": "l1", "title": "第1组", "game": "plain",
                                               "content": {"wordSet": {"id": "\(setId)", "count": \(count)}}}]}]}],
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

    func testMakeUnitsPadsWhenWordListShort() throws {
        // 词表只有 2 词、课时要 5 单元：应循环补齐而不是缩水到 2
        // （内置课程的 sentences 词表 8 句、课时要求 10 句，就是这个场景）
        let dir = try write([("pack.json", packJSON(count: 5))])
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try CurriculumStore(vocabPacksDirectory: dir)
        let stage = try XCTUnwrap(store.stage(id: 901))
        let units = store.makeUnits(for: stage.lessons[0])
        XCTAssertEqual(units.count, 5)
        // 补齐单元只来自词表本身，且 2 个词都至少出现一次
        XCTAssertTrue(units.allSatisfy { $0 == "cat" || $0 == "dog" })
        XCTAssertTrue(Set(units) == ["cat", "dog"])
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

    // MARK: 词书馆（hidden 世界 + 学习元数据）

    /// 带元数据与 hidden 标记的词书包
    private func bookPackJSON(worldId: Int = 82, stageId: Int = 82_001,
                              setId: String = "cet43_l01") -> String {
        return """
        {"format": 1, "name": "大学英语四级 · 新东方四级",
         "worlds": [{"id": \(worldId), "name": "新东方四级", "subtitle": "2602 词", "colorHex": "#66BB6A",
                      "hidden": true, "category": "cet4",
                      "goalDefaults": {"accuracy": 0.9, "cpm1": 8, "cpm2": 18, "cpmMax": 35},
                      "stages": [{"id": \(stageId), "index": 1, "x": 0.1, "y": 0.5, "title": "List 1",
                                  "requires": [],
                                  "lessons": [{"id": "l1", "title": "学词 A", "game": "plain",
                                               "content": {"wordSet": {"id": "\(setId)", "count": 2}}}]}]}],
         "sets": [{"id": "\(setId)", "words": ["cancel", "tragic"]}],
         "translations": {"Cancel": "vt. 取消，撤销"},
         "phonetics": {"cancel": "'kænsl"},
         "sentences": {"cancel": "Our flight was cancelled."},
         "sentenceCns": {"cancel": "我们的航班取消了。"}
        }
        """
    }

    func testBookPackDecodesMetaAndHiddenWorld() throws {
        let dir = try write([("cet43.json", bookPackJSON())])
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.worlds.count, 5)               // 全量仍在（索引/结算要用）
        XCTAssertEqual(store.visibleWorlds.count, 4)        // 地图不出现词书世界
        XCTAssertEqual(store.vocabWorlds.map(\.name), ["新东方四级"])
        XCTAssertEqual(store.vocabWorlds.first?.category, "cet4")

        // 元数据：键大小写不敏感、按字段合并
        let meta = try XCTUnwrap(store.meta(for: "cancel"))
        XCTAssertEqual(meta.translation, "vt. 取消，撤销")
        XCTAssertEqual(meta.phonetic, "'kænsl")
        XCTAssertEqual(meta.sentence, "Our flight was cancelled.")
        XCTAssertEqual(meta.sentenceCn, "我们的航班取消了。")
        XCTAssertNil(store.meta(for: "tragic"))
        XCTAssertNil(store.meta(for: "nonexistent"))

        // 词书统计与进度接口
        let book = try XCTUnwrap(store.vocabWorlds.first)
        XCTAssertEqual(store.wordCount(of: book), 2)
        XCTAssertEqual(store.bookProgress(of: book, stars: [:]).done, 0)
        XCTAssertEqual(store.bookProgress(of: book, stars: [82_001: 2]).done, 1)
    }

    func testPartialMetaOnlyFillsEmptyFieldsAcrossPacks() throws {
        let dir = try write([
            ("a.json", bookPackJSON(worldId: 82, stageId: 82_001, setId: "cet43_l01")),
            ("b.json", bookPackJSON(worldId: 88, stageId: 88_001, setId: "kaoyan3_l01")),
        ])
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.vocabWorlds.count, 2)
        // 同词跨包：字段值相同，合并后仍完整
        XCTAssertEqual(store.meta(for: "cancel")?.translation, "vt. 取消，撤销")
        XCTAssertEqual(store.wordSets["kaoyan3_l01"], ["cancel", "tragic"])
    }

    func testBuiltInCurriculumUnaffectedByHiddenFields() throws {
        // 内置课程 JSON 没有 hidden/category 键 → nil；进度徽章判定只数可见世界
        let store = try CurriculumStore(vocabPacksDirectory: nil)
        XCTAssertEqual(store.worlds.count, 4)
        XCTAssertTrue(store.vocabWorlds.isEmpty)
        XCTAssertEqual(store.visibleStages.count, 36)
        XCTAssertEqual(store.wordMeta.count, 0)
    }
}
