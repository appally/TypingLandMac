import XCTest
@testable import TypeStarCore

/// 家长周报与年级达标线（v1.2 成果证明 N1）
final class WeeklyReportTests: XCTestCase {

    private func record(daysAgo: Int, cpm: Double, accuracy: Double,
                        duration: TimeInterval = 120, keystrokes: Int = 200) -> SessionRecord {
        let correct = Int(Double(keystrokes) * accuracy)
        return SessionRecord(date: Date().addingTimeInterval(-Double(daysAgo) * 86_400),
                             mode: .stage, stageId: 101, stageTitle: nil,
                             duration: duration, keystrokes: keystrokes,
                             correct: correct, wrong: keystrokes - correct,
                             accuracy: accuracy, cpm: cpm, wpm: cpm / 5, stars: 2,
                             keyMistypes: [:], fingerErrorCounts: [:], fingerHitCounts: [:],
                             confusionPairs: [:], bigramHistogram: [:], consistency: 70,
                             wordMistakes: [:])
    }

    func test两周分组与加权汇总() {
        // 本周两局（速度 30/50，等时长加权应得 40）；上周一局（速度 30）
        let history = [
            record(daysAgo: 1, cpm: 30, accuracy: 0.95),
            record(daysAgo: 3, cpm: 50, accuracy: 0.99),
            record(daysAgo: 10, cpm: 30, accuracy: 0.90),
        ]
        let (this, last) = WeeklyReport.summarize(history: history)
        XCTAssertEqual(this.sessions, 2)
        XCTAssertEqual(this.activeDays, 2)
        XCTAssertEqual(this.avgCPM, 40, accuracy: 0.5)
        XCTAssertEqual(this.avgAccuracy, 0.97, accuracy: 0.005)
        XCTAssertEqual(last?.sessions, 1)
    }

    func test无上周记录() {
        let (this, last) = WeeklyReport.summarize(history: [record(daysAgo: 2, cpm: 40, accuracy: 0.9)])
        XCTAssertEqual(this.sessions, 1)
        XCTAssertNil(last)
    }

    func test归因叙事分档() {
        let base = WeeklySummary(correctKeys: 1000, sessions: 5, minutes: 20,
                                 activeDays: 4, avgCPM: 40, bestCPM: 55, avgAccuracy: 0.95)
        // 首周
        XCTAssertTrue(WeeklyReport.headline(this: base, last: nil).contains("第一份周报"))
        // 提速显著（叙事速度口径是 WPM：CPM 差 10 → 快 2 WPM）
        let slower = WeeklySummary(correctKeys: 900, sessions: 5, minutes: 20,
                                   activeDays: 4, avgCPM: 30, bestCPM: 45, avgAccuracy: 0.95)
        XCTAssertTrue(WeeklyReport.headline(this: base, last: slower).contains("快 2 WPM"))
        // 准确率下降的归因是「正常现象」而非指责
        let accurate = WeeklySummary(correctKeys: 900, sessions: 5, minutes: 20,
                                     activeDays: 4, avgCPM: 40, bestCPM: 45, avgAccuracy: 0.99)
        XCTAssertTrue(WeeklyReport.headline(this: base, last: accurate)
                      .contains("正常现象"))
        // 持平
        let same = WeeklySummary(correctKeys: 900, sessions: 5, minutes: 20,
                                 activeDays: 4, avgCPM: 41, bestCPM: 45, avgAccuracy: 0.951)
        XCTAssertTrue(WeeklyReport.headline(this: base, last: same).contains("持平"))
    }

    /// 零练习周不得产出失真归因：avgCPM=0 照常对比会报「速度回落 N WPM ·
    /// 准确率略降」——断练的孩子不该被报"退步"
    func test零练习周叙事() {
        let lastWeek = WeeklySummary(correctKeys: 1000, sessions: 5, minutes: 20,
                                     activeDays: 4, avgCPM: 40, bestCPM: 55, avgAccuracy: 0.95)
        let empty = WeeklySummary(correctKeys: 0, sessions: 0, minutes: 0,
                                  activeDays: 0, avgCPM: 0, bestCPM: 0, avgAccuracy: 0)
        let text = WeeklyReport.headline(this: empty, last: lastWeek)
        XCTAssertTrue(text.contains("休息"), "零练习周应是温和的休息叙事：\(text)")
        XCTAssertFalse(text.contains("回落"), "不得产生速度回落的失真归因：\(text)")
        XCTAssertFalse(text.contains("略降"), "不得产生准确率下降的失真归因：\(text)")
        // 首周且零练习：仍是第一份周报的引导
        XCTAssertTrue(WeeklyReport.headline(this: empty, last: nil).contains("第一份周报"))
    }

    func test年级达标线() {
        XCTAssertNil(GradeBenchmark.wpmTarget(grade: 1))
        XCTAssertEqual(GradeBenchmark.wpmTarget(grade: 3), 20)
        XCTAssertEqual(GradeBenchmark.wpmTarget(grade: 5), 25)
        XCTAssertEqual(GradeBenchmark.wpmTarget(grade: 7), 30)
        XCTAssertEqual(GradeBenchmark.wpmTarget(grade: 10), 40)
        // WPM 26 的五年级：达标 ✓（target 25）
        let met = GradeBenchmark.assess(wpm: 26, grade: 5)
        XCTAssertEqual(met?.target, 25)
        XCTAssertEqual(met?.met, true)
        // WPM 22 的五年级：未达标
        XCTAssertEqual(GradeBenchmark.assess(wpm: 22, grade: 5)?.met, false)
        // 二年级不设线
        XCTAssertNil(GradeBenchmark.assess(wpm: 10, grade: 2))
    }

    func test档案年级字段的存档兼容() throws {
        // 旧档 JSON 无 grade 字段 → 解码为 nil
        let json = """
        {"id":"11111111-1111-1111-1111-111111111111","name":"旧档案","createdAt":0,
         "totalCorrect":5,"totalKeystrokes":5,"totalWrong":0,"totalSeconds":3.0,
         "stageStars":{},"badges":[]}
        """
        let profile = try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
        XCTAssertNil(profile.grade)
        // 往返
        var p2 = profile
        p2.grade = 4
        let data = try JSONEncoder().encode(p2)
        let p3 = try JSONDecoder().decode(PlayerProfile.self, from: data)
        XCTAssertEqual(p3.grade, 4)
    }

    // MARK: - 指法提示（诊断数据的人话转译）

    private func makeDiagRecord(daysAgo: Int, fingerErrors: [Int: Int],
                                confusion: [String: Int]) -> SessionRecord {
        let correct = 180
        return SessionRecord(date: Date().addingTimeInterval(-Double(daysAgo) * 86_400),
                             mode: .stage, stageId: 101, stageTitle: nil,
                             duration: 120, keystrokes: 200,
                             correct: correct, wrong: 20,
                             accuracy: 0.9, cpm: 90, wpm: 18, stars: 2,
                             keyMistypes: [:], fingerErrorCounts: fingerErrors,
                             fingerHitCounts: [:], confusionPairs: confusion,
                             bigramHistogram: [:], consistency: 70, wordMistakes: [:])
    }

    func test指法提示_弱指与混淆键() {
        // 左小指(0)失误最多 + r→e 混淆最多：两个维度都进叙事
        let history = [makeDiagRecord(daysAgo: 1,
                                      fingerErrors: [0: 5, 6: 2],
                                      confusion: ["r→e": 4, "o→i": 1])]
        let advice = WeeklyReport.fingerAdvice(history: history)
        XCTAssertNotNil(advice)
        XCTAssertTrue(advice!.contains("左小指"))
        XCTAssertTrue(advice!.contains("r 和 e"))
    }

    func test指法提示_无本周记录或无诊断数据时隐藏() {
        // 本周无记录 → nil
        XCTAssertNil(WeeklyReport.fingerAdvice(history: [makeDiagRecord(daysAgo: 10,
                                                                        fingerErrors: [0: 9],
                                                                        confusion: [:])]))
        // 有记录但无诊断数据 → nil（不出空卡）
        XCTAssertNil(WeeklyReport.fingerAdvice(history: [record(daysAgo: 1, cpm: 40, accuracy: 0.9)]))
    }

    func test指法提示_失误很少给正向反馈() {
        let history = [makeDiagRecord(daysAgo: 1,
                                      fingerErrors: [3: 1],
                                      confusion: ["r→e": 1])]
        let advice = WeeklyReport.fingerAdvice(history: history)
        XCTAssertNotNil(advice)
        XCTAssertTrue(advice!.contains("越来越稳"))
    }

    func test指法提示_拇指与功能键失误不计() {
        // 只有拇指(8)与功能键(-1)失误 → 视作"失误很少"而非挑出某根手指
        let history = [makeDiagRecord(daysAgo: 1,
                                      fingerErrors: [8: 6, -1: 4],
                                      confusion: [:])]
        let advice = WeeklyReport.fingerAdvice(history: history)
        XCTAssertNotNil(advice)
        XCTAssertFalse(advice!.contains("失误最多"))
    }
}
