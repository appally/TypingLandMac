import Foundation

/// 自定义文本导入（借鉴 Open-Typer 的“从文本文件导入练习”）：
/// 把任意文本切分成练习单元，过滤掉键盘无法高亮的字符与超长词。
public enum TextImport {

    /// 解析文本为练习单元序列
    /// - Parameters:
    ///   - text: 原始文本（.txt/.md 均可）
    ///   - maxUnits: 最多保留的单元数
    ///   - maxUnitLength: 单个单元的最大字符数（超长词跳过）
    /// - Returns: 合法单元；为空表示文本不可用
    public static func parse(_ text: String,
                             maxUnits: Int = 60,
                             maxUnitLength: Int = 14) -> [String] {
        let words = text
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .map(String.init)
            .filter { word in
                (1...maxUnitLength).contains(word.count)
                && word.allSatisfy { $0.isASCII && !$0.isWhitespace }
            }
        return Array(words.prefix(maxUnits))
    }
}
