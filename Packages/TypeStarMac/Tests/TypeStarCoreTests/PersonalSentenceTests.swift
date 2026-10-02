import XCTest
@testable import TypeStarCore

/// 「我的句子」L0 模板引擎（v1.3 AI 之章）
final class PersonalSentenceTests: XCTestCase {

    private let profile = InterestProfile(name: "Lily", pet: "a cat named mango",
                                          hobby: "playing soccer", favorite: "very cool")

    func test空档案返回nil() {
        XCTAssertNil(PersonalSentenceEngine.sentence(for: "apple", interest: nil, meaning: "苹果"))
        XCTAssertNil(PersonalSentenceEngine.sentence(
            for: "apple", interest: InterestProfile(), meaning: "苹果"))
    }

    func test生成的句子包含目标词与档案元素() {
        let result = PersonalSentenceEngine.sentence(for: "Apple", interest: profile,
                                                     meaning: "苹果")
        XCTAssertNotNil(result)
        XCTAssertTrue(result!.en.contains("apple"), "应含小写目标词：\(result!.en)")
        // 句子只含孩子打得动的字符（字母/空格；句首与独立的 i 按英文规范大写，
        // 见 polishEnglish——句子会原样展示并被逐字打出）
        XCTAssertTrue(result!.en.allSatisfy { $0.isLetter || $0 == " " },
                      "L0 句应只含字母与空格：\(result!.en)")
        XCTAssertTrue(result!.en == result!.en.trimmingCharacters(in: .whitespaces),
                      "句子首尾不应有空白：\(result!.en)")
        // 中文翻译含词义
        XCTAssertTrue(result!.zh.contains("苹果"), result!.zh)
    }

    func test只有名字时也能生成() {
        let onlyName = InterestProfile(name: "kai", pet: "", hobby: "", favorite: "")
        let result = PersonalSentenceEngine.sentence(for: "rain", interest: onlyName,
                                                     meaning: "雨")
        XCTAssertNotNil(result)
        // 句首名字按英文规范大写（polishEnglish），匹配不区分大小写
        XCTAssertTrue(result!.en.lowercased().contains("kai"))
    }

    func test同一词恒定同一句() {
        let a = PersonalSentenceEngine.sentence(for: "ocean", interest: profile, meaning: "海")
        let b = PersonalSentenceEngine.sentence(for: "ocean", interest: profile, meaning: "海")
        XCTAssertEqual(a?.en, b?.en, "复习语境一致本身利于记忆")
    }

    func test槽位清洗与meaning缺省() {
        let messy = InterestProfile(name: "  Lily ", pet: "", hobby: "Soccer", favorite: "")
        let result = PersonalSentenceEngine.sentence(for: "word", interest: messy, meaning: nil)
        // meaning 缺省回落目标词本身
        XCTAssertTrue(result!.zh.contains("word"))
    }

    func test兴趣档案的存档往返() throws {
        var profile = PlayerProfile(name: "测试")
        XCTAssertNil(profile.interests)
        profile.interests = InterestProfile(name: "lily", pet: "cat", hobby: "chess",
                                            favorite: "cool")
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(PlayerProfile.self, from: data)
        XCTAssertEqual(decoded.interests, profile.interests)
    }

    func testWordMeta的isPersonal标记() {
        let meta = WordMeta(translation: "翻译", isPersonal: true)
        XCTAssertEqual(meta.isPersonal, true)
        let plain = WordMeta(translation: "翻译")
        XCTAssertNil(plain.isPersonal)
    }
}
