import XCTest
@testable import TypingLandCore

final class SessionRecordTests: XCTestCase {

    func testSessionRecordCreation() {
        let record = SessionRecord(
            mode: .stage,
            stageId: 101,
            stageTitle: "食指安家 F·J",
            duration: 30,
            keystrokes: 50,
            correct: 45,
            wrong: 5,
            accuracy: 0.9,
            cpm: 90,
            wpm: 18,
            stars: 2,
            keyMistypes: ["a": 3, "f": 2],
            fingerErrorCounts: [0: 5],
            fingerHitCounts: [0: 45]
        )
        XCTAssertEqual(record.mode, .stage)
        XCTAssertEqual(record.stageId, 101)
        XCTAssertEqual(record.correct, 45)
        XCTAssertEqual(record.wpm, 18)
        XCTAssertEqual(record.keyMistypes["a"], 3)
        XCTAssertEqual(record.fingerErrorCounts[0], 5)
    }

    func testSessionRecordCodable() throws {
        let record = SessionRecord(
            mode: .freePractice,
            stageId: nil,
            stageTitle: nil,
            duration: 15,
            keystrokes: 20,
            correct: 18,
            wrong: 2,
            accuracy: 0.9,
            cpm: 72,
            wpm: 14.4,
            stars: 1
        )
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(SessionRecord.self, from: data)
        XCTAssertEqual(decoded.id, record.id)
        XCTAssertEqual(decoded.mode, .freePractice)
        XCTAssertNil(decoded.stageId)
        XCTAssertEqual(decoded.wpm, 14.4, accuracy: 0.01)
    }

    func testPracticeModeRawValues() {
        XCTAssertEqual(PracticeMode.stage.rawValue, "stage")
        XCTAssertEqual(PracticeMode.freePractice.rawValue, "freePractice")
        XCTAssertEqual(PracticeMode.adaptive.rawValue, "adaptive")
        XCTAssertEqual(PracticeMode.benchmark.rawValue, "benchmark")
    }
}
