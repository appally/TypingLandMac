import Foundation

// MARK: - 长文切片器（文库馆的文本 → 页 管线）
// 整本书打字（借鉴 TypeLit 的「重打整本书」玩法）的数据基础：
// 散文按句切分 → 按序聚合成 500 字左右的「页」，页 = 一个课时（SessionPlan.units
// = 页内句子序列，整章连打 = 同章各页句子拼接）。纯逻辑零依赖，切分规则见各方法。

public enum ProseChunker {

    /// 页目标字符量（含标点空格）：约 8~10 句，打完约 2 分钟
    public static let targetPageChars = 500
    /// 页硬上限：整页超过该值对儿童过长；单句超长时独占一页允许越界
    public static let maxPageChars = 750
    /// 单个可打片段上限：超长句在分号/冒号/逗号切点软切（文本不丢字符）
    public static let maxSegmentChars = 320
    /// 软切最早切点：切出的片段不短于此
    public static let minSegmentCut = 120

    // MARK: 打字归一化

    /// 把散文规整成「US 键盘可打」的文本：弯引号→直引号、破折号→连字符、
    /// 重音拉丁字母剥声调、连字/分数/货币符号换成可打等价物。
    /// Gutenberg 原文大量弯引号（“”‘’—…），引擎按字面比较——每个此类字符
    /// 100% 记误击且键位定位为 nil（键帽不亮、准确率天花板被压死），所以
    /// 一切进入切句管线的文本都必须先过这一道（导入 txt 与内置书同规）。
    public static func normalizeForTyping(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "“", "”", "″", "„": out.append("\"")
            case "‘", "’", "‚", "′", "`": out.append("'")
            case "—", "–", "―": out.append("-")
            case "…": out.append("...")
            case "½": out.append("1/2")
            case "¼": out.append("1/4")
            case "¾": out.append("3/4")
            case "£": out.append("$")   // US 键盘无英镑符；打字练习取语义最近的可打符号
            default: out.append(String(scalar))
            }
        }
        // 连字与重音：œ/æ 不参与 NFKD 分解，先映射；é è ê à … 交给音调折叠
        return out
            .replacingOccurrences(of: "œ", with: "oe")
            .replacingOccurrences(of: "Œ", with: "OE")
            .replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "Æ", with: "AE")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en"))
    }

    /// 把整本文本切分成可打片段（句子原貌；超长句软切）。保留标点与大小写；
    /// 跨段落连排。英文按 .!?… 判界 + 缩写保护；中文按 。！？；… 直切。空句丢弃。
    /// 空白规整：句内换行/多空格折叠成单空格——打字单元必须是一行可打的纯文本
    /// （用户导入的 txt 段内硬换行会被并回一句，而不是产出含 \n 的怪句）。
    ///
    /// 弯引号深度：对话引语（"…! …?"）没闭合时句内叹问号不断句——
    /// "Oh dear! I shall be late!" 中间的 ! 不再把对话腰斩。安全阀：源文件
    /// 引语真未闭合时，缓冲超 900 字符强制断句兜底。
    public static func sentences(in text: String) -> [String] {
        var result: [String] = []
        var buffer = ""
        var hasCJK = false
        var quoteDepth = 0     // “ +1 / ” -1（钳到 0）；直引号 " 翻转
        var bufferCount = 0

        func count(_ ch: Character) {
            bufferCount += 1
            if ch == "“" {
                quoteDepth += 1
            } else if ch == "”" {
                quoteDepth = max(0, quoteDepth - 1)
            } else if ch == "\"" {
                quoteDepth = 1 - quoteDepth
            }
        }

        func flush() {
            let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { result.append(trimmed) }
            buffer = ""
            bufferCount = 0
        }

        let chars = Array(text)
        var i = 0
        var lastWasSpace = true   // 首部空白不进句面
        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace {
                // 任意空白串折叠成单空格（换行/制表/多空格同权）
                if !lastWasSpace { buffer.append(" ") }
                lastWasSpace = true
                i += 1
                continue
            }
            if ch.isCJK { hasCJK = true }
            buffer.append(ch)
            count(ch)
            lastWasSpace = false

            if isTerminator(ch) {
                // 吞掉紧随的收尾引号/括号（引号属于上一句）
                var j = i + 1
                while j < chars.count, chars[j].isClosingPunct {
                    buffer.append(chars[j])
                    count(chars[j])
                    j += 1
                }
                // 边界确认：英文要求后随词首为大写/数字（小写续句 = 换行没换段）；
                // 缩写（Mr. / e.g. / 单字母人名）、小数点（3.14）与序号点永不判界；
                // 引语未闭合（引号深度 >0）时句内叹问号不是句界。中文直切。
                let boundary: Bool
                if hasCJK {
                    boundary = true
                } else if quoteDepth > 0, bufferCount < 900 {
                    boundary = false
                } else if let next = chars[j...].first(where: { !$0.isWhitespace }) {
                    // 小数点：句点前一位与后一位都是数字（buffer 末位是刚追加的句点，
                    // 前一位要从 dropLast 里取）
                    let decimal = ch == "." && buffer.dropLast().last?.isNumber == true
                        && next.isNumber
                    boundary = !decimal && isSentenceStart(next) && !isAbbreviation(buffer)
                } else {
                    boundary = true   // 文件结尾
                }
                if boundary {
                    flush()
                    i = j
                    continue
                }
                // 未判界：closing-punct 循环已吞过的收尾引号不能再进主循环
                // （二次追加会产出 “Hooray!”” 这类双引号）——i 直接跳过已吞字符
                i = j
                continue
            }
            i += 1
        }
        flush()
        return result.flatMap { splitOverlong($0) }
    }

    /// 句子按序聚合成分页：攒到 targetPageChars 即成一页；再加一句会超
    /// maxPageChars 时提前断页。单句超长者独占一页（宁越界不拆句）。
    public static func pages(sentences: [String],
                             targetChars: Int = ProseChunker.targetPageChars,
                             maxChars: Int = ProseChunker.maxPageChars) -> [[String]] {
        var result: [[String]] = []
        var current: [String] = []
        var length = 0
        for sentence in sentences {
            let count = sentence.count
            if !current.isEmpty, length + count > maxChars {
                result.append(current)
                current = []
                length = 0
            }
            current.append(sentence)
            length += count
            if length >= targetChars {   // 达标即断页：下一句哪怕很短也不再搭车
                result.append(current)
                current = []
                length = 0
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// 超长「句」软切成可打片段：在句点之后的 ; : , 切点（优先引号外）取
    /// ≤limit 的最后一切点，递归到全部达标。文本字符不增不减，只动边界。
    /// 与 Scripts/import-library.py 的 split_overlong 同规则。
    static func splitOverlong(_ sentence: String,
                              limit: Int = ProseChunker.maxSegmentChars,
                              minCut: Int = ProseChunker.minSegmentCut) -> [String] {
        guard sentence.count > limit else { return [sentence] }
        // 切点顺序与 Python 一致：分号/冒号/逗号各先试引号外、再不拘深度
        let seps: [(String, Bool)] = [("; ", true), (": ", true), (", ", true),
                                      ("; ", false), (", ", false)]
        for (sep, balanced) in seps {
            var searchEnd = min(limit + 1, sentence.count - 1)
            while searchEnd > minCut {
                let from = sentence.index(sentence.startIndex,
                                          offsetBy: minCut,
                                          limitedBy: sentence.endIndex) ?? sentence.endIndex
                let to = sentence.index(sentence.startIndex,
                                        offsetBy: searchEnd,
                                        limitedBy: sentence.endIndex) ?? sentence.endIndex
                guard from < to,
                      let range = sentence.range(of: sep, options: .backwards,
                                                 range: from..<to) else { break }
                if !balanced || isQuoteDepthZero(sentence, upTo: range.lowerBound) {
                    let head = String(sentence[...range.lowerBound])
                        .trimmingCharacters(in: .whitespaces)
                    let tail = String(sentence[range.upperBound...])
                        .trimmingCharacters(in: .whitespaces)
                    if !head.isEmpty && !tail.isEmpty {
                        return splitOverlong(head, limit: limit, minCut: minCut)
                            + splitOverlong(tail, limit: limit, minCut: minCut)
                    }
                }
                searchEnd = sentence.distance(from: sentence.startIndex,
                                              to: range.lowerBound) - 1
            }
        }
        return [sentence]
    }

    /// 切点处弯引号须闭合（引号内分号/逗号切开会产出失衡片段）
    private static func isQuoteDepthZero(_ sentence: String, upTo index: String.Index) -> Bool {
        var depth = 0
        for ch in sentence[..<index] {
            if ch == "“" {
                depth += 1
            } else if ch == "”" {
                depth = max(0, depth - 1)
            } else if ch == "\"" {
                depth = 1 - depth
            }
        }
        return depth == 0
    }

    // MARK: 切句判定

    private static func isTerminator(_ ch: Character) -> Bool {
        switch ch {
        case ".", "!", "?", "…", "。", "！", "？", "；", "∶": return true
        default: return false
        }
    }

    /// 句界后随词首（英文判界用）：大写字母/数字/引号/破折号——
    /// 小写续词 = 句子没完（"Mr. smith went" 的 smith 不是新句）
    private static func isSentenceStart(_ ch: Character) -> Bool {
        if let scalar = ch.unicodeScalars.first,
           scalar.properties.isUppercase || scalar.properties.numericType != nil {
            return true
        }
        return "\"'“”‘’“”—–([" .contains(ch)
    }

    /// 句尾 token 是否缩写/不宜断句：称谓（Mr./Dr.）、拉丁缩写（e.g./etc.）、
    /// 单字母（人名首字母 "L."、中名缩写）。buffer 取句点前的最后一个词判断。
    private static func isAbbreviation(_ buffer: String) -> Bool {
        let word = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace }).last.map(String.init) ?? ""
        guard !word.isEmpty else { return false }
        let letters = word.filter { $0.isLetter }
        // 单字母缩写（J. K. Rowling 的 J.）；I. 除外——那是代词/罗马数字，是真句点
        if letters.count == 1, letters.lowercased() != "i" { return true }
        let known = ["mr", "mrs", "ms", "dr", "prof", "st", "sr", "jr", "mt", "ft",
                     "capt", "gen", "col", "sgt", "lieut", "rev", "hon", "pres",
                     "gov", "sen", "no", "vs", "etc", "eg", "ie", "approx",
                     "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept",
                     "oct", "nov", "dec"]
        return known.contains(letters.lowercased())
    }

    // MARK: Gutenberg 头尾剥离

    /// 剥掉 Project Gutenberg 头尾（*** START OF … *** 与 *** END … *** 之间才是正文）。
    /// 用户导入的 txt 可能直接来自 Gutenberg——标记在里头时正文夹在中间，
    /// 不剥掉会产出「打 LICENSE 头」的怪页。无 START 标记时原文返回。
    public static func stripGutenbergMarkers(_ text: String) -> String {
        guard let startRange = text.range(of: "*** START OF") else { return text }
        var body = Substring(text[startRange.upperBound...])
        // 先跳到 START 行行尾（标记本身只是行首片段，正文从下一行起）
        if let lineEnd = body.firstIndex(of: "\n") {
            body = body[body.index(after: lineEnd)...]
        }
        guard let endRange = body.range(of: "*** END OF") else {
            return body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        body = body[..<endRange.lowerBound]
        // START 行之后还有元数据块（Title: / Author: / Release date: …）直到无冒号行
        var lines = body.split(separator: "\n", omittingEmptySubsequences: false)
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).contains(":") {
            lines.removeFirst()
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 章节检测

    /// 章节列表（title = 标题行，body = 章内正文）。标题行识别英文
    /// CHAPTER/PART/BOOK/ACT/STAVE/LETTER + 编号 与中文「第X章/回/节/卷/篇」；
    /// 无任何标题时返回单章（title 空 = 无章节结构，详情页平铺）。
    public static func chapters(in text: String) -> [(title: String, body: String)] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        struct Chapter { var title: String?; var body: [String] = [] }
        var chapters: [Chapter] = [Chapter(title: nil)]
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if Self.isChapterHeading(trimmed) {
                chapters.append(Chapter(title: trimmed))
            } else {
                chapters[chapters.count - 1].body.append(trimmed)
            }
        }
        return chapters.compactMap { chapter in
            let body = chapter.body.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return nil }   // 空章（连续标题行）丢弃
            return (title: chapter.title ?? "", body: body)
        }
    }

    /// 章节标题行判定。关键词行必须「长得像标题」：后半无引号/逗号/叹问号、
    /// 句点只允许紧跟编号（"introduction to the Mole. "How kind of you!"…"
    /// 这类以 Introduction 起头的正文行在此被拒——否则整行正文会被吞成章名）；
    /// part/book/act/letter 必须后随编号。全大写行（THE GOLDEN BIRD / MR. BADGER）
    /// 也算章名，缩写句点不算终止符。
    private static func isChapterHeading(_ line: String) -> Bool {
        guard (2...80).contains(line.count) else { return false }
        let lowered = line.lowercased()
        let keywordPrefixes = ["chapter", "stave", "preface", "prologue", "epilogue",
                               "introduction"]
        let numberedPrefixes = ["part ", "book ", "act ", "letter "]
        for prefix in keywordPrefixes where lowered.hasPrefix(prefix) {
            return keywordTailIsTitlelike(line, keywordLength: prefix.count)
        }
        for prefix in numberedPrefixes where lowered.hasPrefix(prefix) {
            // part/book/act/letter 必须后随编号（"letter of introduction" 不是章）
            let rest = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            let token = rest.prefix { $0.isLetter || $0.isNumber }
            guard token.count == 1 || token.allSatisfy({ $0.isNumber }) else { return false }
            return keywordTailIsTitlelike(line, keywordLength: prefix.count)
        }
        // 中文：第 X 章/回/节/卷/篇
        if line.hasPrefix("第"), line.count <= 30,
           ["章", "回", "节", "卷", "篇"].contains(where: { line.contains($0) }) {
            return true
        }
        // 全大写篇名（THE GOLDEN BIRD / MR. BADGER）；缩写句点不算终止符
        let alpha = line.filter { $0.isLetter }
        if alpha.count >= 4, line.count <= 60,
           line == line.uppercased(), line != line.lowercased() {
            let withoutAbbrDots = line.replacingOccurrences(
                of: #"\b(MR|MRS|DR|ST)\."#, with: "$1", options: .regularExpression)
            return !withoutAbbrDots.contains(where: { ".!?…；".contains($0) })
        }
        return false
    }

    /// 关键词行后半必须像标题：无引号/逗号/叹问号/分号，句点只允许紧跟编号
    /// （CHAPTER I. Title 的 I. / XII. —— 罗马数字与阿拉伯数字都算编号）
    private static let romanNumerals: Set<Character> = ["I", "V", "X", "L", "C",
                                                        "i", "v", "x", "l", "c"]
    private static func keywordTailIsTitlelike(_ line: String, keywordLength: Int) -> Bool {
        let chars = Array(line)
        guard keywordLength <= chars.count else { return false }
        let rest = chars[keywordLength...]
        if rest.contains(where: { "\"“”‘’,!?；".contains($0) }) { return false }
        for (offset, ch) in rest.enumerated() where ch == "." {
            let before = String(rest[rest.startIndex..<rest.startIndex + offset])
                .trimmingCharacters(in: .whitespaces)
            let token = before.reversed().prefix { $0.isLetter || $0.isNumber }
            guard !token.isEmpty,
                  token.allSatisfy({ romanNumerals.contains($0) || $0.isNumber }) else {
                return false
            }
        }
        return true
    }
}

// MARK: - Character 辅助

private extension Character {
    /// 是否 CJK 表意字符（中文明细判界用；中文句号必然成句）
    var isCJK: Bool {
        guard let scalar = unicodeScalars.first, unicodeScalars.count == 1 else { return false }
        switch scalar.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF: return true
        default: return false
        }
    }

    /// 收尾引号/括号：属于上一句，判界后随吞
    var isClosingPunct: Bool {
        "\"'”’）》」』】]".contains(self)
    }
}
