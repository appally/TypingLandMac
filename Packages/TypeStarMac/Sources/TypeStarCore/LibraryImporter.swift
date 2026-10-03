import Foundation

// MARK: - 文库馆导入（「导入整本文本」免费功能）
// 用户拖进一份 .txt/.md（多半来自 Project Gutenberg），切句 → 分页 → 组章，
// 产出与词包同一 schema 的 PackFile JSON 落到 LibraryPacks/ 目录；
// 重启课程库后整本书出现在书房「文库馆」，进度/星级/结算与诗词馆同一套管线。
// 免费功能（红线：课程与功能全免，见 docs/monetization-plan.md）。

/// 一次导入的结果（UI 层展示用）
public struct LibraryImportSummary: Equatable, Sendable {
    public let worldId: Int
    public let fileName: String
    public let chapterCount: Int
    public let pageCount: Int
    public let sentenceCount: Int
}

public enum LibraryImporter {

    /// 导入失败的业务原因（文件太长等；IO 错误直接抛 CocoaError）
    public enum ImportError: LocalizedError, Equatable {
        case emptyText
        case tooManyPages(Int)

        public var errorDescription: String? {
            switch self {
            case .emptyText:
                return "没有切出任何句子：文件可能是空的，或全是图片/乱码。"
            case .tooManyPages(let count):
                return "这本书切出了 \(count) 页，超出单本上限（\(LibraryImporter.maxPages) 页）。请拆成几份分别导入。"
            }
        }
    }

    /// 单本页数上限：stage id 按 `worldId × 10000 + 页序` 编址，容量充足
    /// （整本长篇小说约 1300 页也能完整导入）
    public static let maxPages = 9000
    /// 文库包 world id 段：100 起（内置文库书用 20-31/36-47；32-35 被内置诗词书
    /// 占用，诗词包按文件名序最后合并，撞号会整包被弃 → 书房诗词馆整个消失）。
    /// 预留到 99 给后续内置批次，用户导入永不与内置书追尾
    static let firstWorldId = 100

    /// 文库包目录（与 ProgressStore 同根；CurriculumStore 启动时整体合并）
    public static func defaultDirectory() -> URL {
        ProgressStore.defaultDirectory().appendingPathComponent("LibraryPacks", isDirectory: true)
    }

    /// 下一个未占用的文库 world id（对现有课程做全量 id 回避）。
    /// world id 唯一 ⇒ stage/set id（`lib<world>_p<n>`）天然不撞库，重复导入同一本书
    /// 会得到世界 id 递增的两本独立书（用户可自行在设置里移除）
    public static func nextWorldID(usedIn worlds: [WorldData]) -> Int {
        let used = Set(worlds.map(\.id))
        var id = firstWorldId
        while used.contains(id) { id += 1 }
        return id
    }

    /// 切书并落盘：文本 → Gutenberg 头尾剥离 → 分章 → 切句 → 分页 → PackFile JSON。
    /// worldID 由调用方经 nextWorldID(usedIn:) 从当前课程分配（保证新页 id 不撞库）。
    /// 返回写入的文件名与摘要；文本为空或超页数上限时抛 ImportError。
    @discardableResult
    public static func importBook(title: String, author: String, audience: Audience,
                                  text: String, worldID: Int,
                                  directory: URL? = nil) throws -> LibraryImportSummary {
        // Gutenberg 原文的弯引号/破折号/重音字母键盘上打不出来（引擎按字面比较
        // 会永远标红），进切句管线前统一规整成可打字符
        let body = ProseChunker.normalizeForTyping(ProseChunker.stripGutenbergMarkers(text))
        let chapters = ProseChunker.chapters(in: body)
        guard !chapters.isEmpty else { throw ImportError.emptyText }

        // 章 → 页（stage）→ 句子集（wordSet）；无章节结构的书全部落进单章平铺
        let worldId = worldID
        var stages: [StageData] = []
        var sets: [SetEntry] = []
        var sentenceTotal = 0
        let hasChapters = chapters.count > 1 || !chapters[0].title.isEmpty

        for chapter in chapters {
            let sentences = ProseChunker.sentences(in: chapter.body)
            sentenceTotal += sentences.count
            let pages = ProseChunker.pages(sentences: sentences)
            for page in pages {
                let pageIndex = stages.count + 1
                guard pageIndex <= maxPages else { throw ImportError.tooManyPages(pageIndex) }
                let stageId = worldId * 10_000 + pageIndex
                let setId = "lib\(worldId)_p\(pageIndex)"
                stages.append(StageData(
                    id: stageId,
                    index: pageIndex,
                    x: 0.5, y: 0.5,
                    title: "第 \(pageIndex) 页",
                    requires: pageIndex == 1 ? [] : [stageId - 1],
                    genre: hasChapters ? normalizedChapterTitle(chapter.title, fallback: "正文") : nil,
                    lessons: [LessonData(
                        id: "lib\(worldId)_c\(pageIndex)",
                        title: "分段打字（\(page.count) 句）",
                        game: "plain",
                        content: .wordSet(id: setId, count: page.count))]))
                sets.append(SetEntry(id: setId, words: page))
            }
        }
        guard !sets.isEmpty, sentenceTotal > 0 else { throw ImportError.emptyText }

        let fileName = "library_\(worldId).json"
        let book = WorldData(
            id: worldId,
            name: title.trimmingCharacters(in: .whitespaces).isEmpty ? "我的整本书" : title,
            subtitle: subtitleText(author: author, chapters: hasChapters ? chapters.count : 0,
                                   sentences: sentenceTotal),
            colorHex: audience == .adult ? "#9A8FB4" : "#8FA6BC",
            goalDefaults: goalDefaults(audience),
            stages: stages,
            hidden: true,
            category: audience == .adult ? "library-classics" : "library-kids",
            kind: .library,
            audience: audience == .adult ? "adult" : nil)
        let pack = CurriculumStore.PackFile(format: 1, name: book.name,
                                            worlds: [book], sets: sets,
                                            translations: nil, phonetics: nil,
                                            sentences: nil, sentenceCns: nil)
        let data = try JSONEncoder().encode(pack)

        let dir = directory ?? defaultDirectory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(fileName)
        try data.write(to: url, options: .atomic)

        return LibraryImportSummary(
            worldId: worldId,
            fileName: fileName,
            chapterCount: hasChapters ? chapters.count : 0,
            pageCount: stages.count,
            sentenceCount: sentenceTotal)
    }

    /// 章节标题规整（过长截断；空标题回退「正文」）
    private static func normalizedChapterTitle(_ title: String, fallback: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        return trimmed.count > 40 ? String(trimmed.prefix(40)) + "…" : trimmed
    }

    private static func subtitleText(author: String, chapters: Int, sentences: Int) -> String {
        var parts: [String] = []
        let trimmedAuthor = author.trimmingCharacters(in: .whitespaces)
        if !trimmedAuthor.isEmpty { parts.append(trimmedAuthor) }
        if chapters > 1 { parts.append("共 \(chapters) 章") }
        parts.append("整本连打")
        return parts.joined(separator: " · ") + " · \(sentences) 句"
    }

    /// 页目标：儿童宽松（打字同时磨阅读），成人按常规英文速度
    static func goalDefaults(_ audience: Audience) -> StageGoals {
        audience == .adult
            ? StageGoals(accuracy: 0.92, cpm1: 60, cpm2: 120, cpmMax: 200)
            : StageGoals(accuracy: 0.90, cpm1: 30, cpm2: 60, cpmMax: 100)
    }
}
