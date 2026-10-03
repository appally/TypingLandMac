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

    /// 最小合法词包：世界 500（避开内置 1-7）+ 词表 t1 + 一个引用 t1 的课时
    private func packJSON(stageId: Int = 901, setId: String = "t1", withSets: Bool = true,
                          count: Int = 2, worldId: Int = 500) -> String {
        let sets = withSets ? "\"sets\": [{\"id\": \"\(setId)\", \"words\": [\"cat\", \"dog\"]}]" : "\"sets\": []"
        return """
        {"format": 1, "name": "测试包",
         "worlds": [{"id": \(worldId), "name": "词汇大陆", "subtitle": "测试", "colorHex": "#26A69A",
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
        XCTAssertEqual(store.visibleWorlds.count, 8)                // 内置主线 7 + 词包世界 1（非 hidden）
        XCTAssertEqual(store.vocabWorlds.count, 33)                 // 内置词汇 3 + 诗词小书 10 + 内置文库 20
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
        XCTAssertEqual(store.visibleWorlds.count, 7)
        XCTAssertEqual(store.visibleStages.count, 101)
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

    /// world id 撞车同样整包放弃：外部词包若声明内置付费书的 id（12/13），
    /// stage id 不撞也能合并成功 → 同 id 两个世界 + 免费书被 BookGate 误判成付费书
    func testWorldIdCollisionIsSkippedEntirely() throws {
        let dir = try write([("w.json", packJSON(worldId: 12))])
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try CurriculumStore(vocabPacksDirectory: dir)
        XCTAssertEqual(store.visibleWorlds.filter { $0.name == "词汇大陆" }.count, 0)
        XCTAssertNil(store.wordSets["t1"])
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
        XCTAssertEqual(store.visibleWorlds.count, 7)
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
        XCTAssertEqual(store.visibleWorlds.count, 7)        // 书包是 hidden 世界，不进地图
        let book = try XCTUnwrap(store.vocabWorlds.first { $0.name == "新东方四级" })
        XCTAssertEqual(store.vocabWorlds.count, 34)         // 内置词汇 3 + 诗词小书 10 + 内置文库 20 + 外部词书 1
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
        XCTAssertEqual(store.vocabWorlds.count, 35)                 // 内置 33 + 外部 2
        // 同词跨包：字段值相同，合并后仍完整
        XCTAssertEqual(store.meta(for: "cancel")?.translation, "vt. 取消，撤销")
        XCTAssertEqual(store.wordSets["kaoyan3_l01"], ["cancel", "tragic"])
    }

    func testBuiltInCurriculumUnaffectedByHiddenFields() throws {
        // 内置课程 JSON（Worlds.json）没有 hidden/category 键 → nil；
        // 进度徽章判定只数可见世界，内置词书不抬高儿童主线门槛
        let store = try CurriculumStore(vocabPacksDirectory: nil)
        XCTAssertEqual(store.visibleWorlds.count, 7)
        XCTAssertEqual(store.visibleStages.count, 101)
    }

    // MARK: 内置原创词书（BuiltinPacks 资源，首启即满书架）

    func testBuiltinPacksLoadOnFreshInstall() throws {
        // 全新安装（无任何外部词包）：内置书必须在书架上
        // （书按资源文件名排序：builtin_cet4core → builtin_junior500 →
        //   builtin_kaoyan → builtin_library_20…31/36…39/44…47 → builtin_poems）
        // 文库书不得占用诗词包的 32-35：撞号会让诗词包整包被弃（诗词馆消失）
        let store = try CurriculumStore(vocabPacksDirectory: nil)
        // 内置隐藏世界 = 词汇 3 + 诗词小书群 10（builtin_poems 一包十书）+ 文库 20
        XCTAssertEqual(store.vocabWorlds.count, 33)
        XCTAssertEqual(Set(store.vocabWorlds.map(\.id)),
                       Set([12, 11, 13] + [14, 15, 16, 17, 18, 19, 32, 33, 34, 35]
                           + (20...31).map { $0 }
                           + (36...39).map { $0 } + (44...47).map { $0 }))
        XCTAssertEqual(Set(store.vocabWorlds.map(\.category)),
                       ["primary", "cet4", "kaoyan", "poem", "library-kids", "library-classics"])
        // 分馆推断（书房 P0）：诗词分类 → 诗词馆，其余默认词汇馆
        XCTAssertEqual(store.vocabWorlds.first { $0.category == "poem" }?.contentKind, .poem)
        XCTAssertEqual(store.vocabWorlds.first { $0.category == "primary" }?.contentKind, .vocab)
        XCTAssertTrue(store.vocabWorlds.allSatisfy { $0.hidden == true })
        // 拆书不丢诗：十本小书的关卡并集仍是大书全量 14001…14352（进度记账键）
        let poemStageIds = Set(store.vocabWorlds.filter { $0.category == "poem" }
            .flatMap { $0.stages.map(\.id) })
        XCTAssertEqual(poemStageIds, Set(14001...14352))
        // 儿童主线不受影响
        XCTAssertEqual(store.visibleWorlds.count, 7)
        XCTAssertEqual(store.visibleStages.count, 101)
    }

    func testBuiltinPacksArePlayableEndToEnd() throws {
        // 每本内置书：首关可解锁、课时能出词、每词有完整学习元数据（四种练习模式的原料）。
        // 诗词书是拼音单元（词=无声调拼音、释义=汉字原句），词数下限与例句约束不同。
        let store = try CurriculumStore(vocabPacksDirectory: nil)
        XCTAssertFalse(store.loadError != nil)
        for book in store.vocabWorlds {
            let isPoem = book.category == "poem"
            let isLibrary = book.contentKind == .library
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
            if isLibrary {
                // 文库书：句子按序可打，不进生词本体系（无逐词元数据可查）
                let sentences = store.sentenceCount(of: book)
                XCTAssertGreaterThanOrEqual(sentences, 1_000, book.name)
                continue
            }
            // 诗词小书按体裁/学段拆分后单本体量小（最少一本 88 句）：下限 80，
            // 词汇书维持整本 500 词的体量门槛
            XCTAssertGreaterThanOrEqual(store.wordCount(of: book), isPoem ? 80 : 500, book.name)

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
        XCTAssertEqual(infos.count, 24)      // 3 词书 + 20 文库书 + 1 诗词包
        XCTAssertTrue(infos.allSatisfy(\.isBuiltin))
        XCTAssertTrue(infos.allSatisfy(\.isReadable))
        XCTAssertTrue(infos.allSatisfy { !$0.worldIds.isEmpty })
    }
}
