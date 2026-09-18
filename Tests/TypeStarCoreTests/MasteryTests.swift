import XCTest
@testable import TypingLandCore

final class MasteryTests: XCTestCase {

    private func record(date: Date, bigrams: [String: BigramHit]) -> SessionRecord {
        SessionRecord(date: date, mode: .freePractice, stageId: nil, stageTitle: nil,
                      duration: 1, keystrokes: 2, correct: 2, wrong: 0,
                      accuracy: 1, cpm: 100, wpm: 20, stars: 1,
                      bigramHistogram: bigrams)
    }

    func testReplayComputesEMAAndBest() {
        let day = Date(timeIntervalSince1970: 100)
        let r1 = record(date: day, bigrams: ["th": BigramHit(hitCount: 1, missCount: 0, timeToType: 600)])
        let r2 = record(date: day.addingTimeInterval(60),
                        bigrams: ["th": BigramHit(hitCount: 2, missCount: 1, timeToType: 400)])

        // 乱序传入也按日期升序回放（EMA 依赖顺序）
        let stats = MasteryModel.replay([r2, r1])
        let th = stats["th"]!
        XCTAssertEqual(th.hitCount, 3)
        XCTAssertEqual(th.missCount, 1)
        // EMA(600, 400) = 600 + 0.1 × (400 − 600) = 580
        XCTAssertEqual(th.timeToType!, 580, accuracy: 0.001)
        XCTAssertEqual(th.bestTimeToType!, 580, accuracy: 0.001)
    }

    func testReplaySkipsUntimedHits() {
        let day = Date(timeIntervalSince1970: 0)
        let r = record(date: day, bigrams: ["th": BigramHit(hitCount: 4, missCount: 2, timeToType: 0)])
        let stats = MasteryModel.replay([r])
        let th = stats["th"]!
        XCTAssertEqual(th.hitCount, 4)
        XCTAssertNil(th.timeToType, "无计时样本不产生 EMA")
    }

    func testKeyMasteryProjectsBySecondCharacter() {
        let day = Date(timeIntervalSince1970: 0)
        let r = record(date: day, bigrams: [
            "th": BigramHit(hitCount: 3, missCount: 0, timeToType: 600),
            "sh": BigramHit(hitCount: 1, missCount: 0, timeToType: 200),
        ])
        let mastery = MasteryModel.keyMastery(from: MasteryModel.replay([r]))
        let h = mastery["h"]!
        XCTAssertEqual(h.hitCount, 4)
        // 命中数加权：(600×3 + 200×1) / 4 = 500
        XCTAssertEqual(h.avgMs!, 500, accuracy: 0.001)
        XCTAssertNil(mastery["t"], "t 只作为首字符出现，不投影到 t")
    }

    func testConfidenceAndLevels() {
        // 目标 60 CPM → 1000ms/键
        XCTAssertEqual(KeyMastery.confidence(avgMs: 500, targetCPM: 60)!, 2.0, accuracy: 0.001)
        XCTAssertNil(KeyMastery.confidence(avgMs: nil, targetCPM: 60))
        XCTAssertNil(KeyMastery.confidence(avgMs: 500, targetCPM: 0))

        XCTAssertEqual(MasteryLevel(confidence: 0.9), .mastered)
        XCTAssertEqual(MasteryLevel(confidence: 0.85), .mastered)
        XCTAssertEqual(MasteryLevel(confidence: 0.6), .warming)
        XCTAssertEqual(MasteryLevel(confidence: 0.2), .weak)
        XCTAssertEqual(MasteryLevel(confidence: nil), .weak)
    }

    func testBackwardCompatibleDecodeWithoutBigrams() throws {
        // 旧格式记录没有 bigramHistogram 字段
        let json = """
        {"id": "00000000-0000-0000-0000-00000000000A",
         "date": "2025-01-01T00:00:00Z", "mode": "stage", "stageId": 1,
         "duration": 10, "keystrokes": 20, "correct": 18, "wrong": 2,
         "accuracy": 0.9, "cpm": 108, "wpm": 21.6, "stars": 2}
        """
        // 与生产读档一致（ProgressStore 用 .iso8601 解码日期）
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let record = try decoder.decode(SessionRecord.self, from: Data(json.utf8))
        XCTAssertTrue(record.bigramHistogram.isEmpty)
    }

    func testRecordRoundTripsBigrams() throws {
        let record = record(date: Date(), bigrams: ["th": BigramHit(hitCount: 2, missCount: 1, timeToType: 480)])
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(SessionRecord.self, from: data)
        XCTAssertEqual(decoded.bigramHistogram["th"], BigramHit(hitCount: 2, missCount: 1, timeToType: 480))
    }
}
