import XCTest
@testable import TypeStarCore

/// 星乐场分层词池：词池随主线世界推进展开（游戏不打未学过的键）
final class ArcadePoolTests: XCTestCase {

    /// 空词包目录 + 内置资源 = 真实 WordSets（与 VocabPackTests 同构造）
    private func freshStore() throws -> CurriculumStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArcadePool-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try CurriculumStore(vocabPacksDirectory: dir)
    }

    func test推进世界映射() {
        // 无进度 → 起步层
        XCTAssertEqual(CurriculumStore.arcadeReachedWorld(stars: [:]), 1)
        // 世界 1-4 的关卡（stageId = worldId×100 + 序号）
        XCTAssertEqual(CurriculumStore.arcadeReachedWorld(stars: [101: 1]), 1)
        XCTAssertEqual(CurriculumStore.arcadeReachedWorld(stars: [101: 3, 203: 2]), 2)
        XCTAssertEqual(CurriculumStore.arcadeReachedWorld(stars: [203: 1, 301: 1]), 3)
        XCTAssertEqual(CurriculumStore.arcadeReachedWorld(stars: [101: 3, 401: 1]), 4)
        // 词书世界（worldId×1000+List）只证明全键盘字母能力，不含数字层
        XCTAssertEqual(CurriculumStore.arcadeReachedWorld(stars: [12001: 3]), 4)
        // 世界 5（数字群岛）解锁数字层
        XCTAssertEqual(CurriculumStore.arcadeReachedWorld(stars: [501: 2]), 5)
        // 世界 6（标点海湾）在解锁链上必然已过世界 5，clamp 到 5
        XCTAssertEqual(CurriculumStore.arcadeReachedWorld(stars: [609: 3]), 5)
        // 有关卡 id 但 0 星不计入
        XCTAssertEqual(CurriculumStore.arcadeReachedWorld(stars: [401: 0]), 1)
    }

    func test分层词池随世界展开() throws {
        let store = try freshStore()
        // 第 1 层只有主键行词集
        let tier1 = store.arcadeWordPool(reachedWorld: 1)
        XCTAssertEqual(Set(tier1), Set(store.wordSets["homeShort"] ?? []))
        // 第 2 层 = 第 1 层 ∪ 上排词集，且严格扩集；commonBasic 混有下排字母
        // （can/man/now），只进全键盘层——孩子不打没学过的键
        let tier2 = store.arcadeWordPool(reachedWorld: 2)
        XCTAssertTrue(Set(tier1).isSubset(of: Set(tier2)))
        XCTAssertTrue(tier2.contains(store.wordSets["topShort"]?.first ?? "you"))
        XCTAssertFalse(tier2.contains(store.wordSets["commonBasic"]?.first ?? "the"))
        // 第 4 层 = 前 4 层词集（不含句子集），补进常用词与 Shift 词
        let tier4 = store.arcadeWordPool(reachedWorld: 4)
        let expected4 = Set(CurriculumStore.arcadeTiers.prefix(4).flatMap { $0 }
            .flatMap { store.wordSets[$0] ?? [] })
        XCTAssertEqual(Set(tier4), expected4)
        XCTAssertTrue(tier4.contains(store.wordSets["commonBasic"]?.first ?? "the"))
        // 第 5 层（数字群岛）补进字母数字词
        let tier5 = store.arcadeWordPool(reachedWorld: 5)
        XCTAssertTrue(Set(tier4).isSubset(of: Set(tier5)))
        XCTAssertTrue(tier5.contains(store.wordSets["numberWords"]?.first ?? "3d"))
        // 满层词池严格覆盖 1 层词池
        XCTAssertTrue(Set(tier1).isSubset(of: Set(tier5)))
    }

    /// 每一层的词都不允许出现该层世界尚未教到的字母（分层的教学承诺）
    func test分层词池不含未学键位() throws {
        let store = try freshStore()
        let homeRow = Set("asdfghjkl;")
        let topRow = Set("qwertyuiop")
        let bottomRow = Set("zxcvbnm")

        func poolLetters(_ reached: Int) -> Set<Character> {
            Set(store.arcadeWordPool(reachedWorld: reached).joined().lowercased())
        }
        // 第 1 层：只主键行
        XCTAssertTrue(poolLetters(1).isSubset(of: homeRow))
        // 第 2 层：主键行 + 上排
        XCTAssertTrue(poolLetters(2).isSubset(of: homeRow.union(topRow)))
        // 第 3 层：+ 下排（此时全字母已解锁）
        XCTAssertTrue(poolLetters(3).isSubset(of: homeRow.union(topRow).union(bottomRow)))
    }

    func test分层表覆盖全部可玩词集() {
        // 9 个分层词集 = 自由练综合词池的 7 集 + shiftWords + numberWords；
        // sentences/punct*/realSentences 是句子与标点集（课程/词书专用），不进游戏词池
        let tiered = Set(CurriculumStore.arcadeTiers.flatMap { $0 })
        XCTAssertEqual(tiered, ["homeShort", "topShort", "topMix", "bottomShort",
                                "bottomMix", "commonBasic", "commonMid", "shiftWords",
                                "numberWords"])
    }
}
