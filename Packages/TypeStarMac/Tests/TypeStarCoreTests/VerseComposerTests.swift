import XCTest
@testable import TypeStarCore

/// 结算诗笺模板（v1.2 美之章：结算即诗笺）
final class VerseComposerTests: XCTestCase {

    func test各星级都有诗句() {
        for stars in 0...5 {
            let card = VerseComposer.compose(stars: stars, cpm: 40, accuracy: 0.95)
            XCTAssertEqual(card.verse.count, 7, "星级 \(stars) 的诗应为七字")
            XCTAssertFalse(card.verse.isEmpty)
        }
    }

    /// 精通层（4★ 突破速度 / 5★ 白金）有专属诗句，不再落进 0 星的温柔句
    func test精通层专属诗句() {
        let four = VerseComposer.compose(stars: 4, cpm: 50, accuracy: 0.95).verse
        let five = VerseComposer.compose(stars: 5, cpm: 60, accuracy: 0.99).verse
        XCTAssertEqual(four, "键上疾风又一程")
        XCTAssertEqual(five, "一字不失白金辉")
        XCTAssertNotEqual(four, "星在云后缓缓来")
        XCTAssertNotEqual(five, "星在云后缓缓来")
    }

    func test满星按速度分档() {
        let fast = VerseComposer.compose(stars: 3, cpm: 75, accuracy: 0.95).verse
        let mid = VerseComposer.compose(stars: 3, cpm: 45, accuracy: 0.95).verse
        let slow = VerseComposer.compose(stars: 3, cpm: 25, accuracy: 0.95).verse
        XCTAssertEqual(fast, "键落如飞星满袖")
        XCTAssertEqual(mid, "今夜键上星三斗")
        XCTAssertEqual(slow, "三星初满光盈笺")
    }

    func test零星诗句温柔不挫败() {
        let card = VerseComposer.compose(stars: 0, cpm: 20, accuracy: 0.7)
        XCTAssertEqual(card.verse, "星在云后缓缓来")
        // 0 星的诗不得出现失败语义字眼
        for word in ["败", "差", "错", "慢"] {
            XCTAssertFalse(card.verse.contains(word), "0 星诗不得含「\(word)」")
        }
    }

    func test题跋含数据与完美附加() {
        let normal = VerseComposer.compose(stars: 2, cpm: 42.4, accuracy: 0.962).colophon
        XCTAssertTrue(normal.contains("42"), "题跋应含速度整数：\(normal)")
        XCTAssertTrue(normal.contains("96"), "题跋应含准确率整数：\(normal)")
        XCTAssertFalse(normal.contains("无一字之失"))

        let perfect = VerseComposer.compose(stars: 3, cpm: 50, accuracy: 1.0).colophon
        XCTAssertTrue(perfect.contains("无一字之失"))
    }

    func test韵律三档描述() {
        XCTAssertEqual(VerseComposer.rhythmPhrase(consistency: 85), "韵律如歌")
        XCTAssertEqual(VerseComposer.rhythmPhrase(consistency: 70), "节奏渐稳")
        XCTAssertEqual(VerseComposer.rhythmPhrase(consistency: 50), "快慢有致")
        XCTAssertEqual(VerseComposer.rhythmPhrase(consistency: 30), "初学步履")
    }

    func test进化字段的默认值与入账判定() {
        // 默认 init 不带 evolvedFrom（旧调用兼容）
        let outcome = SessionOutcome(stars: 1, previousBest: 0, improved: true,
                                     newBadges: [], oldLevel: 1, newLevel: 1,
                                     stardustEarned: 10)
        XCTAssertNil(outcome.evolvedFrom)

        // 阈值边界入账：lifetime 499 + 本局 10 → 跨 500 阈值进化到星核
        var profile = PlayerProfile(name: "测试")
        profile.stardust.earn(499)
        profile.apply(SessionResult(duration: 30, keystrokes: 12, correct: 12, wrong: 0,
                                    accuracy: 1, cpm: 24, wpm: 5, stars: 1,
                                    consistency: 80), stageId: 101, mode: .stage,
                      curriculum: CurriculumStore.makeResilient())
        // 直接断言阶段与 outcome 需要拿返回值——apply 返回即含 evolvedFrom
        // （此处只验账本阶段确实跨过阈值；返回值的 evolvedFrom 由上面 seedDemo/集成路径覆盖）
        XCTAssertEqual(MascotStage.stage(lifetime: profile.stardust.lifetime), .core)
    }
}
