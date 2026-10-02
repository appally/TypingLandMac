import Foundation

// MARK: - 结算诗笺（v1.2 美之章 · L0 模板引擎）
// 「结算即诗笺」设计宪法的落点：每个结束都留下值得保存的一页纸物。
// 成绩 → 一句七字诗 + 题跋小字，纯模板、离线确定性（同一成绩同一句）——
// 这是 v1.3 AI 之章的 L0 基线：无任何模型能力时体验即完整。

/// 诗笺内容组合器
public enum VerseComposer {

    /// 组一张诗笺
    /// - Parameters:
    ///   - stars: 本局星级（0-5，4/5 为精通层：突破速度线/白金星）
    ///   - cpm: 每分钟正确键数
    ///   - accuracy: 准确率 0...1
    public static func compose(stars: Int, cpm: Double, accuracy: Double)
        -> (verse: String, colophon: String) {
        let verse: String
        switch stars {
        case 5:
            // 白金星：近乎零错 × 白金速度——完美值得专属的句子
            verse = "一字不失白金辉"
        case 4:
            // 突破速度线：快的体感不同于满星的"稳"
            verse = "键上疾风又一程"
        case 3:
            // 满星再按速度分档：快 = 飞，中 = 稳，慢 = 满（刚拿满星的孩子值得庆祝）
            if cpm >= 60 {
                verse = "键落如飞星满袖"
            } else if cpm >= 35 {
                verse = "今夜键上星三斗"
            } else {
                verse = "三星初满光盈笺"
            }
        case 2:
            verse = "两星入怀月半窗"
        case 1:
            verse = "一星既得再登楼"
        default:
            // 0 星的句子必须温柔（对齐结算页「就差一点」的情绪兜底，不写失败）
            verse = "星在云后缓缓来"
        }
        var colophon = "键 \(Int(cpm.rounded()))/分 · 准确 \(Int((accuracy * 100).rounded()))%"
        if accuracy >= 0.999 {
            colophon += " · 无一字之失"
        }
        return (verse, colophon)
    }

    /// 韵律描述（结算诗笺题跋用）：击键间隔的稳定性（0-100）→ 三档诗意。
    /// 节奏是打字的本质（「打字即演奏」），稳定性数字对家长太黑话，译成人话
    public static func rhythmPhrase(consistency: Double) -> String {
        switch consistency {
        case 80...: return "韵律如歌"
        case 65..<80: return "节奏渐稳"
        case 45..<65: return "快慢有致"
        default: return "初学步履"
        }
    }
}
