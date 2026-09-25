import XCTest
@testable import TypeStarCore

/// 星尘账本与小星进化（纯挣取红线见 StardustLedger 文档注释）
final class StardustTests: XCTestCase {

    private func makeResult(correct: Int, wrong: Int) -> SessionResult {
        SessionResult(duration: 60, keystrokes: correct + wrong, correct: correct,
                      wrong: wrong, accuracy: Double(correct) / Double(correct + wrong),
                      cpm: 60, stars: 3)
    }

    func testAwardFormula() {
        XCTAssertEqual(StardustLedger.award(correct: 28, keystrokes: 28), 28)
        XCTAssertEqual(StardustLedger.award(correct: 20, keystrokes: 25), 16)   // 20 × 0.8
        XCTAssertEqual(StardustLedger.award(correct: 0, keystrokes: 10), 0)
        XCTAssertEqual(StardustLedger.award(correct: 5, keystrokes: 0), 0)
        XCTAssertEqual(StardustLedger.award(correct: 10, keystrokes: 10, multiplier: 2), 20)
        XCTAssertEqual(StardustLedger.award(correct: 10, keystrokes: 10, multiplier: 0), 10)
    }

    func testLedgerEarnOnly() {
        var ledger = StardustLedger()
        ledger.earn(10)
        ledger.earn(0)
        ledger.earn(-5)   // 没有支出方向
        XCTAssertEqual(ledger.balance, 10)
        XCTAssertEqual(ledger.lifetime, 10)
        XCTAssertEqual(ledger.entries.count, 1)
    }

    func testLedgerEntryCapAndOrder() {
        var ledger = StardustLedger()
        for i in 1...40 { ledger.earn(i) }
        XCTAssertEqual(ledger.entries.count, StardustLedger.maxEntries)
        XCTAssertEqual(ledger.entries[0].amount, 40)   // 新记录在前
        XCTAssertEqual(ledger.lifetime, 40 * 41 / 2)
    }

    func testCodableRoundtrip() throws {
        var ledger = StardustLedger()
        ledger.earn(123, dailyWish: true)
        ledger.earn(7)
        let back = try JSONDecoder().decode(
            StardustLedger.self, from: JSONEncoder().encode(ledger))
        XCTAssertEqual(back, ledger)
    }

    func testMascotStageThresholds() {
        XCTAssertEqual(MascotStage.stage(lifetime: 0), .meteor)
        XCTAssertEqual(MascotStage.stage(lifetime: 499), .meteor)
        XCTAssertEqual(MascotStage.stage(lifetime: 500), .core)
        XCTAssertEqual(MascotStage.stage(lifetime: 2_000), .star)
        XCTAssertEqual(MascotStage.stage(lifetime: 14_999), .astronaut)
        XCTAssertEqual(MascotStage.stage(lifetime: 15_000), .guardian)
        XCTAssertEqual(MascotStage.stage(lifetime: 999_999), .guardian)
    }

    func testMascotStageProgressClamp() {
        XCTAssertEqual(MascotStage.meteor.progress(lifetime: 0), 0, accuracy: 0.0001)
        XCTAssertEqual(MascotStage.core.progress(lifetime: 1_250), 0.5, accuracy: 0.0001)
        XCTAssertEqual(MascotStage.meteor.progress(lifetime: -10), 0, accuracy: 0.0001)
        XCTAssertEqual(MascotStage.guardian.progress(lifetime: 99_999), 1, accuracy: 0.0001)
    }

    func testApplyEarnsStardustAndOutcomeCarriesIt() {
        var profile = PlayerProfile(name: "星尘")
        let outcome = profile.apply(makeResult(correct: 30, wrong: 0),
                                    stageId: 101)
        XCTAssertEqual(outcome.stardustEarned, 30)
        XCTAssertEqual(profile.stardust.balance, 30)
        XCTAssertEqual(profile.stardust.lifetime, 30)
    }

    func testLegacyArchiveWithoutStardustDecodesEmpty() throws {
        let json = """
        {"id":"11111111-1111-1111-1111-111111111111","name":"旧档案","createdAt":0,
         "totalCorrect":5,"totalKeystrokes":5,"totalWrong":0,"totalSeconds":3.0,
         "stageStars":{},"badges":[]}
        """
        let profile = try JSONDecoder().decode(PlayerProfile.self, from: Data(json.utf8))
        XCTAssertEqual(profile.stardust.balance, 0)
        XCTAssertEqual(MascotStage.stage(lifetime: profile.stardust.lifetime), .meteor)
    }
}
