import Foundation

// MARK: - 家长周报（v1.2 成果证明系统 N1 · L0 模板引擎）
// 「家长要看见效果」是转化证据链的核心（advisory N1 P0）。数据全部来自
// sessionHistory 既有字段，零新增存储、零联网——周报是「本地照出来的」，
// 不是「云端发来的」。归因叙事是 v1.3 AI 之章的 L0 基线。

/// 一周的练习汇总
public struct WeeklySummary: Equatable, Sendable {
    public let correctKeys: Int        // 正确键总数
    public let sessions: Int           // 局数
    public let minutes: Int            // 练习分钟（向下取整）
    public let activeDays: Int         // 有练习的天数
    public let avgCPM: Double          // 按局时长加权的平均速度
    public let bestCPM: Double         // 最快一局
    public let avgAccuracy: Double     // 按键数加权平均准确率

    public init(correctKeys: Int, sessions: Int, minutes: Int, activeDays: Int,
                avgCPM: Double, bestCPM: Double, avgAccuracy: Double) {
        self.correctKeys = correctKeys
        self.sessions = sessions
        self.minutes = minutes
        self.activeDays = activeDays
        self.avgCPM = avgCPM
        self.bestCPM = bestCPM
        self.avgAccuracy = avgAccuracy
    }
}

public enum WeeklyReport {

    /// 组两周汇总：本周（now 起往前 7 天）与上周（7-14 天）。
    /// 无上周记录时 lastWeek 为 nil（首份周报，叙事分支不同）。
    /// 回退用日历日（date(byAdding:)）而非固定 86400 秒——夏令时时区
    /// 的"7 天前"会整体偏移 1 小时，早晚练习会跨错日界
    public static func summarize(history: [SessionRecord], now: Date = Date())
        -> (thisWeek: WeeklySummary, lastWeek: WeeklySummary?) {
        let startOfToday = Calendar.current.startOfDay(for: now)
        let boundary = Calendar.current.date(byAdding: .day, value: -7, to: startOfToday) ?? startOfToday
        let lastBoundary = Calendar.current.date(byAdding: .day, value: -7, to: boundary) ?? boundary
        let this = records(history, from: boundary, to: now)
        let last = records(history, from: lastBoundary, to: boundary)
        return (summarize(this), last.isEmpty ? nil : summarize(last))
    }

    /// 周报头行：归因叙事（模板规则引擎——数据说话，不给空洞表扬）
    public static func headline(this: WeeklySummary, last: WeeklySummary?) -> String {
        // 零练习周先于一切对比：此时 avgCPM/准确率都是 0，照常对比会产出
        // "速度回落了 N WPM · 准确率略降"的失真归因——断练的孩子不该被报"退步"
        if this.sessions == 0 {
            return last != nil
                ? "本周休息了——之前的努力都在账上，随时可以接着练"
                : "这是第一份周报——坚持一周，下周就能看到变化"
        }
        guard let last, last.sessions > 0 else {
            return "这是第一份周报——坚持一周，下周就能看到变化"
        }
        var parts: [String] = []
        let cpmDelta = this.avgCPM - last.avgCPM
        // 周报页速度主口径是 WPM（与大数三格/达标线一致），叙事同步用 WPM
        if cpmDelta >= 3 {
            parts.append("比上周快 \(Int((cpmDelta / 5).rounded())) WPM")
        } else if cpmDelta <= -3 {
            parts.append("速度回落了 \(Int((-cpmDelta / 5).rounded())) WPM")
        }
        let accDelta = this.avgAccuracy - last.avgAccuracy
        if accDelta >= 0.02 {
            parts.append("准确率提升 \(Int((accDelta * 100).rounded())) 个百分点")
        } else if accDelta <= -0.02 {
            // 提速期准确率微降是正常现象（速度-准确率权衡），归因要专业不指责
            parts.append("准确率略降（提速期的正常现象，可用「弱点特训」稳一稳）")
        }
        if this.activeDays >= 5 {
            parts.append("本周坚持了 \(this.activeDays) 天")
        }
        if parts.isEmpty {
            return "与上周持平——稳定本身就是进步的土壤"
        }
        return parts.prefix(2).joined(separator: "；")
    }

    /// 本周指法提示（诊断数据的人话转译）：家长看不懂 CPM，但看得懂
    /// "左手小指失误最多"。从本周记录聚合手指失误与混淆键，生成一句可读的话；
    /// 本周无记录或无诊断数据时返回 nil（周报卡片整块隐藏，不出空卡）。
    /// 口径与成长页指法诊断一致：拇指（空格）与功能键（-1）的失误不计。
    public static func fingerAdvice(history: [SessionRecord], now: Date = Date()) -> String? {
        let boundary = Calendar.current.startOfDay(for: now).addingTimeInterval(-7 * 86_400)
        let records = records(history, from: boundary, to: now)
        guard !records.isEmpty else { return nil }
        var fingerErrors: [Int: Int] = [:]
        var confusion: [String: Int] = [:]
        var hasDiagnostics = false
        for record in records {
            for (finger, count) in record.fingerErrorCounts
            where finger >= 0 && finger != Finger.thumb.rawValue {
                fingerErrors[finger, default: 0] += count
            }
            for (pair, count) in record.confusionPairs {
                confusion[pair, default: 0] += count
            }
            if !record.fingerErrorCounts.isEmpty || !record.confusionPairs.isEmpty {
                hasDiagnostics = true
            }
        }
        guard hasDiagnostics else { return nil }

        var parts: [String] = []
        if let worst = fingerErrors.max(by: { $0.value < $1.value }),
           worst.value >= 3, let finger = Finger(rawValue: worst.key) {
            parts.append("本周「\(finger.displayName)」失误最多（\(worst.value) 次），用「弱点特训」练一练")
        }
        if let topPair = confusion.max(by: { $0.value < $1.value }), topPair.value >= 3 {
            let keys = topPair.key.split(separator: "→").map(String.init)
            if keys.count == 2 {
                parts.append("最常打混的键是 \(keys[0]) 和 \(keys[1])（想打 \(keys[0]) 打成 \(keys[1])）")
            } else {
                parts.append("最常打混的键位是 \(topPair.key)")
            }
        }
        // 有诊断数据但失误很少：给一句有出处的正向反馈，而不是硬挑毛病
        return parts.isEmpty ? "本周指法失误很少，键位越来越稳了"
            : parts.prefix(2).joined(separator: "；")
    }

    private static func records(_ history: [SessionRecord], from: Date, to: Date)
        -> [SessionRecord] {
        history.filter { $0.date >= from && $0.date < to }
    }

    private static func summarize(_ records: [SessionRecord]) -> WeeklySummary {
        guard !records.isEmpty else {
            return WeeklySummary(correctKeys: 0, sessions: 0, minutes: 0, activeDays: 0,
                                 avgCPM: 0, bestCPM: 0, avgAccuracy: 0)
        }
        let totalSeconds = records.reduce(0.0) { $0 + $1.duration }
        // CPM 按时长加权（长局更有代表性）；准确率按击键加权
        let weightedCPM = records.reduce(0.0) { $0 + $1.cpm * $1.duration } / max(totalSeconds, 1)
        let keystrokes = records.reduce(0) { $0 + $1.keystrokes }
        let correct = records.reduce(0) { $0 + $1.correct }
        let accuracy = keystrokes > 0 ? Double(correct) / Double(keystrokes) : 0
        let days = Set(records.map { Calendar.current.startOfDay(for: $0.date) }).count
        return WeeklySummary(correctKeys: correct,
                             sessions: records.count,
                             minutes: Int(totalSeconds / 60),
                             activeDays: days,
                             avgCPM: weightedCPM,
                             bestCPM: records.map(\.cpm).max() ?? 0,
                             avgAccuracy: accuracy)
    }
}

// MARK: - 年级达标线（教学参考口径）
// 口径来源（竞品调研 §3-4）：G3≈20 WPM、G4-6≈25、G6-8 25-35、高中 40+
// （Utah 州将键盘熟练度纳入 5 年级统考；每升一年级约 +2-5 WPM）。
// WPM = CPM / 5。达标线只做「看得见的进步锚点」，不做压力测验——
// 未达标显示差距，达标显示 ✓，超标显示超出幅度。

public enum GradeBenchmark {

    /// 年级 → 目标 WPM（1-2 年级不设线：先爱上打字再谈速度）
    public static func wpmTarget(grade: Int) -> Int? {
        switch grade {
        case 1...2: return nil
        case 3: return 20
        case 4...6: return 25
        case 7...8: return 30
        case 9...12: return 40
        default: return nil
        }
    }

    /// 达标状态：nil = 该年级不设线
    public static func assess(wpm: Double, grade: Int) -> (target: Int, met: Bool)? {
        guard let target = wpmTarget(grade: grade) else { return nil }
        return (target, wpm >= Double(target))
    }
}
