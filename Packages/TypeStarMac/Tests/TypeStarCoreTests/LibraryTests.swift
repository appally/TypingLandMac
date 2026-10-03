import XCTest
@testable import TypeStarCore

/// 文库馆核心逻辑：长文切片（切句/分页/分章）与整本书导入落包
final class LibraryTests: XCTestCase {

    // MARK: ProseChunker 切句

    func testSentencesSplitsOnTerminatorsKeepingPunctuation() {
        let result = ProseChunker.sentences(in: "Alice was beginning to get very tired. Her sister had nothing to do! Was it really a book? Of course it was.")
        XCTAssertEqual(result.count, 4)
        XCTAssertEqual(result[0], "Alice was beginning to get very tired.")
        XCTAssertEqual(result[3], "Of course it was.")
    }

    // MARK: 打字归一化

    /// Gutenberg 原文的弯引号/破折号/重音字母在 US 键盘上打不出来（引擎按字面
    /// 比较，每个此类字符 100% 记误击）——归一化必须把它们全部换成可打等价物
    func testNormalizeForTypingProducesTypeableASCII() {
        let raw = "“Curly ‘quotes’” and an em—dash… café œufs, £5 and ½ a loaf, naïve façade, straight ' and \" stay."
        let out = ProseChunker.normalizeForTyping(raw)
        let typeable = out.allSatisfy { char in
            char.unicodeScalars.allSatisfy { (0x20...0x7E).contains($0.value) }
        }
        XCTAssertTrue(typeable, "归一化后不得残留键盘外字符：\(out)")
        XCTAssertEqual(out, "\"Curly 'quotes'\" and an em-dash... cafe oeufs, $5 and 1/2 a loaf, naive facade, straight ' and \" stay.")
    }

    /// 导入整本书：含弯引号的正文切出的每一句都可直接打（无键盘外字符）
    func testImportedBookPagesAreTypeable() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("TypeStarLibTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let summary = try LibraryImporter.importBook(
            title: "测试书", author: "某人", audience: .child,
            text: "“It was a bright cold day,” she said—twice. Alice’s sister nodded. The café had œuvre and £3 bread.",
            worldID: 40, directory: dir)
        XCTAssertEqual(summary.pageCount, 1)
        let pack = try JSONDecoder().decode(CurriculumStore.PackFile.self,
                                            from: Data(contentsOf: dir.appendingPathComponent("library_40.json")))
        for set in pack.sets ?? [] {
            for word in set.words {
                XCTAssertTrue(word.allSatisfy { (0x20...0x7E).contains($0.unicodeScalars.first!.value) && $0.unicodeScalars.count == 1 },
                              "导入页含键盘外字符：\(word)")
            }
        }
    }

    func testSentencesDoNotSplitOnAbbreviations() {
        let text = "Mr. Smith met Dr. Brown at 3.45 p.m. in London. They talked for hours."
        let result = ProseChunker.sentences(in: text)
        XCTAssertEqual(result.count, 2, "Mr./Dr./小数点后小写都不该断句；p.m. 后大写 L 开头才是真句界")
    }

    func testSentencesDoNotSplitOnSingleLetterInitials() {
        let result = ProseChunker.sentences(in: "L. M. Montgomery wrote the book. It became famous.")
        XCTAssertEqual(result.count, 2)
    }

    func testSentencesKeepQuotationTerminators() {
        let result = ProseChunker.sentences(in: "She said, \"Follow me!\" Then they ran away.")
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0], "She said, \"Follow me!\"")
    }

    /// 对话引语未闭合时，句内叹问号不断句（"Oh dear! I shall be late!" 不腰斩）
    func testSentencesKeepUnclosedDialogueIntact() {
        let text = "hear the Rabbit say to itself, “Oh dear! Oh dear! I shall be late!” (when she thought it over afterwards); but the Rab-bit happened to..."
        let result = ProseChunker.sentences(in: text)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0], "hear the Rabbit say to itself, “Oh dear! Oh dear! I shall be late!”")
        XCTAssertTrue(result[1].hasPrefix("(when"))
    }

    /// 对话 + 归因短语合为一句（"Very true," said the Caterpillar.）
    func testSentencesMergeAttributionAfterQuote() {
        let result = ProseChunker.sentences(in: "“You did!” said the Queen. Then she frowned.")
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0], "“You did!” said the Queen.")
    }

    // MARK: 超长句软切

    func testOverlongSentenceSoftSplitsAtSemicolon() {
        let clause = "the fog covered everything in the harbour town with its grey shroud"
        let sentence = Array(repeating: clause, count: 5).joined(separator: "; ")
        XCTAssertGreaterThan(sentence.count, ProseChunker.maxSegmentChars)
        let pieces = ProseChunker.sentences(in: sentence)
        XCTAssertGreaterThan(pieces.count, 1)
        for piece in pieces {
            XCTAssertLessThanOrEqual(piece.count, ProseChunker.maxSegmentChars)
        }
        // 软切不丢字符：片段拼回（去分隔空格）= 原句
        let rejoined = pieces.joined().replacingOccurrences(of: "  ", with: " ")
        XCTAssertEqual(rejoined.filter { !$0.isWhitespace },
                       sentence.filter { !$0.isWhitespace })
    }

    func testShortSentencesNeverSoftSplit() {
        let result = ProseChunker.sentences(in: "Short sentence here. Another one follows!")
        XCTAssertEqual(result.count, 2)
    }

    func testSentencesLowercaseContinuationIsNotBoundary() {
        // 句点后小写 = 句子没完（换行未换段的排版残余）——整段合为一句
        let result = ProseChunker.sentences(in: "It was no use. the door was locked anyway.")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0], "It was no use. the door was locked anyway.")
    }

    func testSentencesChineseSplitsDirectly() {
        let result = ProseChunker.sentences(in: "床前明月光。疑是地上霜！举头望明月？")
        XCTAssertEqual(result, ["床前明月光。", "疑是地上霜！", "举头望明月？"])
    }

    func testSentencesEmptyAndWhitespaceOnly() {
        XCTAssertEqual(ProseChunker.sentences(in: ""), [])
        XCTAssertEqual(ProseChunker.sentences(in: "  \n\t "), [])
    }

    // MARK: ProseChunker 分页

    func testPagesRespectTargetAndNeverSplitSentences() {
        let sentence = String(repeating: "word ", count: 12).trimmingCharacters(in: .whitespaces) + "." // ~60 字
        let sentences = Array(repeating: sentence, count: 30)
        let pages = ProseChunker.pages(sentences: sentences)
        XCTAssertGreaterThan(pages.count, 1)
        // 每页拼回 = 句子原样（不拆句），页目标以内
        for page in pages.dropLast() {
            XCTAssertGreaterThanOrEqual(page.reduce(0) { $0 + $1.count }, ProseChunker.targetPageChars)
            XCTAssertLessThanOrEqual(page.reduce(0) { $0 + $1.count }, ProseChunker.maxPageChars)
        }
        XCTAssertTrue(pages.flatMap { $0 }.elementsEqual(sentences))
    }

    func testPageOverlongSentenceGetsOwnPage() {
        let monster = String(repeating: "a", count: 2_000)
        let pages = ProseChunker.pages(sentences: [monster, "Short.", "Also short."])
        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(pages[0].count, 1)
        XCTAssertEqual(pages[1].count, 2)
    }

    // MARK: ProseChunker 章节与 Gutenberg 剥离

    func testChaptersDetectEnglishHeadings() {
        let text = """
        Once upon a time.
        CHAPTER I. Down the Rabbit-Hole
        Alice was falling slowly.
        CHAPTER II. The Pool of Tears
        She swam around.
        """
        let chapters = ProseChunker.chapters(in: text)
        XCTAssertEqual(chapters.count, 3)
        XCTAssertEqual(chapters[1].title, "CHAPTER I. Down the Rabbit-Hole")
        XCTAssertEqual(chapters[1].body, "Alice was falling slowly.")
    }

    /// 以 Introduction/letter 起头的正文行不算章标题（曾把整行正文吞成章名）
    func testChapterHeadingRejectsProseLookalikes() {
        let prose = [
            "introduction to the Mole. “How kind of you!” he went on, dancing",
            "introduction that I had brought with me, addressed to the most",
            "letter of introduction that I had brought with me, addressed to him",
        ]
        for line in prose {
            XCTAssertEqual(ProseChunker.chapters(in: line).first?.title, "",
                           "正文行被误判为章标题：\(line)")
        }
        // 真章名不受影响
        XCTAssertEqual(ProseChunker.chapters(in: "INTRODUCTION\nIt begins here.")[0].title,
                       "INTRODUCTION")
        XCTAssertEqual(ProseChunker.chapters(in: "CHAPTER XII. The End\nBody text.")[0].title,
                       "CHAPTER XII. The End")
        XCTAssertEqual(ProseChunker.chapters(in: "Letter 1\nBody text.")[0].title, "Letter 1")
    }

    /// 全大写章名（格林童话/柳林风声式），缩写句点不算终止符
    func testChapterHeadingDetectsAllCapsTitles() {
        let text = """
        THE GOLDEN BIRD
        A king had a son.
        MR. BADGER
        They waited in the snow.
        """
        let chapters = ProseChunker.chapters(in: text)
        XCTAssertEqual(chapters.count, 2)
        XCTAssertEqual(chapters[0].title, "THE GOLDEN BIRD")
        XCTAssertEqual(chapters[1].title, "MR. BADGER")
    }

    func testChineseChapterHeadings() {
        let text = "第一回 楔子\n开篇文字。\n第二回 正传\n正文继续。"
        let chapters = ProseChunker.chapters(in: text)
        XCTAssertEqual(chapters.count, 2)
        XCTAssertEqual(chapters[0].title, "第一回 楔子")
    }

    func testStripGutenbergMarkers() {
        let text = """
        The Project Gutenberg eBook of X
        *** START OF THE PROJECT GUTENBERG EBOOK X ***
        Title: X
        Author: Y

        It was the best of times.
        *** END OF THE PROJECT GUTENBERG EBOOK X ***
        """
        let stripped = ProseChunker.stripGutenbergMarkers(text)
        XCTAssertTrue(stripped.hasPrefix("It was the best of times."))
        XCTAssertFalse(stripped.contains("Gutenberg"))
    }

    // MARK: LibraryImporter 整本导入

    private func tmpDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TypingLandLibrary-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private let sampleBook = """
    *** START OF THE PROJECT GUTENBERG EBOOK DEMO ***

    CHAPTER I. The Beginning
    Tom ran fast. The dog barked loudly! Where was mother? She was not home yet.

    CHAPTER II. The Middle
    Night fell quietly. Nothing moved at all. Tom waited by the door.

    *** END OF THE PROJECT GUTENBERG EBOOK DEMO ***
    """

    func testImportBookWritesMergablePack() throws {
        let dir = tmpDir()
        let summary = try LibraryImporter.importBook(
            title: "Demo Book", author: "A. Writer", audience: .child,
            text: sampleBook, worldID: 40, directory: dir)

        XCTAssertEqual(summary.worldId, 40)
        XCTAssertEqual(summary.chapterCount, 2)
        XCTAssertEqual(summary.sentenceCount, 7)

        // 产出的包必须能被课程库整体合并（世界隐藏 + kind = library + 页 id 不撞）
        let store = try CurriculumStore(bundle: .module, vocabPacksDirectory: nil,
                                        libraryPacksDirectory: dir)
        let world = store.libraryWorlds.first { $0.id == 40 }
        XCTAssertNotNil(world)
        XCTAssertEqual(world?.name, "Demo Book")
        XCTAssertEqual(world?.stages.count, summary.pageCount)
        XCTAssertEqual(world?.contentKind, .library)
        XCTAssertFalse(world?.isAdultOnly ?? true)
        // 页序即章序即阅读序：页 1 的第一句是正文首句
        let firstPage = world?.stages[0]
        let firstSetId = firstPage?.lessons.first.flatMap { lesson -> String? in
            if case .wordSet(let id, _) = lesson.content { return id }
            return nil
        }
        XCTAssertEqual(store.wordSets[firstSetId ?? ""]?.first, "Tom ran fast.")
        // 解锁链：页 N 要求页 N-1（首页除外）
        XCTAssertEqual(firstPage?.requires, [])
        XCTAssertEqual(world?.stages[1].requires, [world?.stages[0].id ?? -1])
    }

    func testImportBookNextWorldIDAvoidsCollisions() {
        var worlds: [WorldData] = []
        let make = { (id: Int) -> WorldData in
            WorldData(id: id, name: "W\(id)", subtitle: "", colorHex: "#000000",
                      goalDefaults: nil, stages: [])
        }
        // 用户导入段从 100 起（内置书 20-47 含诗词 32-35，撞号会整包被弃）
        worlds = [make(100), make(101)]
        XCTAssertEqual(LibraryImporter.nextWorldID(usedIn: worlds), 102)
        worlds = [make(99), make(101)]
        XCTAssertEqual(LibraryImporter.nextWorldID(usedIn: worlds), 100)
    }

    func testImportEmptyTextThrows() {
        XCTAssertThrowsError(try LibraryImporter.importBook(
            title: "X", author: "", audience: .child,
            text: "   \n\n  ", worldID: 40, directory: tmpDir()))
    }

    func testImportTooManyPagesThrows() {
        // 9050 句 × 每句 501 字（单句达标即独占一页）：超过 9000 页上限
        let monster = "A" + String(repeating: "a", count: 500) + "."
        let text = Array(repeating: monster, count: 9_050).joined(separator: " ")
        XCTAssertThrowsError(try LibraryImporter.importBook(
            title: "Too Long", author: "", audience: .child,
            text: text, worldID: 40, directory: tmpDir()))
    }

    // MARK: 徽章

    func testLibraryBadgesNeedCurriculumAndStars() throws {
        let dir = tmpDir()
        _ = try LibraryImporter.importBook(
            title: "Badge Book", author: "", audience: .child,
            text: sampleBook, worldID: 40, directory: dir)
        let curriculum = try CurriculumStore(bundle: .module, vocabPacksDirectory: nil,
                                             libraryPacksDirectory: dir)
        let world = try XCTUnwrap(curriculum.libraryWorlds.first { $0.id == 40 })

        var profile = PlayerProfile(name: "t")
        func outcome(_ stars: [Int: Int]) -> Bool {
            profile.stageStars = stars
            return BadgeEngine.earned(context: .init(profile: profile, session: nil,
                                                     stageId: nil, curriculum: curriculum))
                .contains { $0.id == "library-first-page" }
        }
        XCTAssertFalse(outcome([:]))
        XCTAssertTrue(outcome([world.stages[0].id: 1]))
    }
}
