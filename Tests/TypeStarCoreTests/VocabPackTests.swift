import XCTest
@testable import TypeStarCore

/// 外部词汇包叠加加载（与 TypeStarCoreSpec 的"外部词汇包"一节等价）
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
        XCTAssertEqual(store.visibleWorlds.count, 5)                // 内置主线 4 + 词包世界 1（非 hidden）
        XCTAssertEqual(store.vocabWorlds.count, 4)                  // 只有内置词书是 hidden
        XCTAssertTrue(store.visibleWorlds.contains { $0.name == "词汇大陆" })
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
        XCTAssertEqual(store.visibleWorlds.count, 4)
        XCTAssertEqual(store.visibleStages.count, 36)
    }

    func testConflictingPackIsSkippedEntirely() throws {
        // b.json 与 a.json 撞关卡 id；与内置关卡撞 id 的 c.json 同理
        let dir = try write([("a.json", packJSON()),
                             ("b.json", packJSON(stageId: 901, setId: "t2"))])
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.visibleWorlds.filter { $0.name == "词汇大陆" }.count, 1) // 只有 a.json 生效
        XCTAssertNotNil(store.wordSets["t1"])
        XCTAssertNil(store.wordSets["t2"])

        let dir2 = try write([("c.json", packJSON(stageId: 101, setId: "t3"))])
        defer { try? FileManager.default.removeItem(at: dir2) }
        store = try CurriculumStore(vocabPacksDirectory: dir2)
        XCTAssertNil(store.wordSets["t3"])
    }

    func testDanglingReferenceIsSkipped() throws {
        let dir = try write([("dangling.json", packJSON(withSets: false))])
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertFalse(store.visibleWorlds.contains { $0.name == "词汇大陆" })
    }

    func testMissingDirectoryIsNotAnError() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("no-such-vocabpack-\(UUID().uuidString)")
        let store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.visibleWorlds.count, 4)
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
        XCTAssertEqual(store.visibleWorlds.count, 4)        // 书包是 hidden 世界，不进地图
        let book = try XCTUnwrap(store.vocabWorlds.first { $0.name == "新东方四级" })
        XCTAssertEqual(store.vocabWorlds.count, 5)          // 内置词书 4 + 外部词书 1
        XCTAssertEqual(book.category, "cet4")

        // 元数据：键大小写不敏感、按字段合并
        let meta = try XCTUnwrap(store.meta(for: "cancel"))
        XCTAssertEqual(meta.translation, "vt. 取消，撤销")
        XCTAssertEqual(meta.phonetic, "'kænsl")
        XCTAssertEqual(meta.sentence, "Our flight was cancelled.")
        XCTAssertEqual(meta.sentenceCn, "我们的航班取消了。")
        XCTAssertNil(store.meta(for: "nonexistent"))

        // 词书统计与进度接口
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
        XCTAssertEqual(store.vocabWorlds.count, 6)                  // 内置 4 + 外部 2
        // 同词跨包：字段值相同，合并后仍完整
        XCTAssertEqual(store.meta(for: "cancel")?.translation, "vt. 取消，撤销")
        XCTAssertEqual(store.wordSets["kaoyan3_l01"], ["cancel", "tragic"])
    }

    func testBuiltInCurriculumUnaffectedByHiddenFields() throws {
        // 内置课程 JSON（Worlds.json）没有 hidden/category 键 → nil；
        // 进度徽章判定只数可见世界，内置词书不抬高儿童主线门槛
        let store = try CurriculumStore(vocabPacksDirectory: nil)
        XCTAssertEqual(store.visibleWorlds.count, 4)
        XCTAssertEqual(store.visibleStages.count, 36)
    }

    // MARK: 内置原创词书（BuiltinPacks 资源，首启即满书架）

    func testBuiltinPacksLoadOnFreshInstall() throws {
        // 全新安装（无任何外部词包）：四本内置书必须在书架上
        // （书按资源文件名排序：builtin_cet4core → builtin_junior500 →
        //   builtin_kaoyan → builtin_poems）
        let store = try CurriculumStore(vocabPacksDirectory: nil)
        XCTAssertEqual(store.vocabWorlds.map(\.id), [12, 11, 13, 14])
        XCTAssertEqual(store.vocabWorlds.map(\.name),
                       ["四级高频词汇", "小学核心词汇", "考研高频词汇", "古诗词经典"])
        XCTAssertEqual(Set(store.vocabWorlds.map(\.category)), ["junior", "cet4", "kaoyan", "poem"])
        XCTAssertTrue(store.vocabWorlds.allSatisfy { $0.hidden == true })
        // 儿童主线不受影响
        XCTAssertEqual(store.visibleWorlds.count, 4)
        XCTAssertEqual(store.visibleStages.count, 36)
    }

    func testBuiltinPacksArePlayableEndToEnd() throws {
        // 每本内置书：首关可解锁、课时能出词、每词有完整学习元数据（四种练习模式的原料）。
        // 诗词书是拼音单元（词=无声调拼音、释义=汉字原句），词数下限与例句约束不同。
        let store = try CurriculumStore(vocabPacksDirectory: nil)
        XCTAssertFalse(store.loadError != nil)
        for book in store.vocabWorlds {
            let isPoem = book.category == "poem"
            XCTAssertGreaterThanOrEqual(book.stages.count, 10, book.name)
            let first = try XCTUnwrap(book.stages.first, book.name)
            XCTAssertTrue(store.isUnlocked(first, stars: [:]), book.name)
            for lesson in first.lessons {
                guard case .wordSet(let id, let count) = lesson.content else {
                    XCTFail("\(book.name) 课时内容应为词表: \(lesson.id)")
                    continue
                }
                let units = store.makeUnits(for: lesson)
                XCTAssertEqual(units.count, count, book.name)
                XCTAssertTrue(units.allSatisfy { !$0.isEmpty }, book.name)
            }
            XCTAssertGreaterThanOrEqual(store.wordCount(of: book), isPoem ? 200 : 500, book.name)

            // 抽查首关前几个词的元数据完整性（看义打词/听写/例句模式依赖它们）
            guard case .wordSet(let firstSet, _) = first.lessons[0].content else { continue }
            let sample = Array((store.wordSets[firstSet] ?? []).prefix(5))
            XCTAssertFalse(sample.isEmpty, book.name)
            for word in sample {
                let meta = try XCTUnwrap(store.meta(for: word), "\(book.name) 缺 \(word) 元数据")
                XCTAssertFalse((meta.translation ?? "").isEmpty, "\(book.name) 缺 \(word) 释义")
                XCTAssertFalse((meta.phonetic ?? "").isEmpty, "\(book.name) 缺 \(word) 音标")
                if isPoem {
                    // 诗词不能进例句模式（sentence 会变成打字单元，等于让人打汉字）
                    XCTAssertNil(meta.sentence, "\(book.name) 不应带例句: \(word)")
                } else {
                    XCTAssertNotNil(meta.sentence, "\(book.name) 缺 \(word) 例句")
                }
            }
        }
    }

    func testBuiltinPackInfosForSettings() throws {
        let infos = CurriculumStore.builtinPackInfos()
        XCTAssertEqual(infos.count, 4)
        XCTAssertTrue(infos.allSatisfy(\.isBuiltin))
        XCTAssertTrue(infos.allSatisfy(\.isReadable))
        XCTAssertTrue(infos.allSatisfy { !$0.worldIds.isEmpty })
    }
}
