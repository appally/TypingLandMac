import Foundation

/// 练习历史导出（CSV）：给练习者本人/教师看的成绩单，也是数据自主权的底线能力。
public enum HistoryExporter {

    /// 导出整个档案的练习历史为 CSV 文本（UTF-8，不含 BOM——写文件时由调用方加）。
    /// 日期用本地时区（这份 CSV 是给家长/老师看的成绩单，UTC 会让早上练习
    /// 显示成前一天）
    public static func csv(profile: PlayerProfile) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.locale = Locale(identifier: "zh_CN")
        var lines = ["日期,模式,关卡ID,关卡,时长秒,键数,正确,误击,准确率%,CPM,WPM,星级"]
        for r in profile.sessionHistory {   // 新记录在前
            let stageID = r.stageId.map(String.init) ?? ""
            let title = (r.stageTitle ?? "").replacingOccurrences(of: "\"", with: "\"\"")
            lines.append([
                formatter.string(from: r.date),
                r.mode.rawValue,
                stageID,
                "\"\(title)\"",
                String(Int(r.duration)),
                String(r.keystrokes),
                String(r.correct),
                String(r.wrong),
                String(Int((r.accuracy * 100).rounded())),
                String(Int(r.cpm.rounded())),
                String(Int(r.wpm.rounded())),
                String(r.stars),
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }
}
