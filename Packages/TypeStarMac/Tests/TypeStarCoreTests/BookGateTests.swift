import XCTest
@testable import TypeStarCore

/// 书本付费边界（v1.1 开放商业化：课程与功能全免费，仅书房付费书收费）
final class BookGateTests: XCTestCase {

    /// 商业化开关（v1.0 关闭）下 shared 为空目录；付费边界逻辑用显式构造的
    /// "商业化目录"测试，与生产开关解耦
    private let catalog = BookCatalog(
        passProductId: "pro.toai.keyboardplanet.book.studypass",
        paidBooks: [12: "pro.toai.keyboardplanet.book.cet4",
                    13: "pro.toai.keyboardplanet.book.kaoyan"])
    private let cet4 = 12, kaoyan = 13, junior = 11, poems = 14

    private func stage(index: Int, id: Int = 9_000) -> StageData {
        StageData(id: id, index: index, x: 0, y: 0, title: "L\(index)",
                  requires: [], lessons: [])
    }

    func test免费书始终开放() {
        for owned in [Set<String>(), ["pro.toai.keyboardplanet.book.studypass"]] {
            XCTAssertEqual(catalog.access(forWorld: junior, owned: owned), .open)
            XCTAssertEqual(catalog.access(forWorld: poems, owned: owned), .open)
        }
        XCTAssertNil(catalog.productId(forWorld: junior))
    }

    func test付费书未购为试读() {
        XCTAssertEqual(catalog.access(forWorld: cet4, owned: []),
                       .trial(freeStages: catalog.trialStages))
        XCTAssertEqual(catalog.productId(forWorld: cet4),
                       "pro.toai.keyboardplanet.book.cet4")
    }

    func test单本购买只解锁该书() {
        let owned: Set<String> = ["pro.toai.keyboardplanet.book.cet4"]
        XCTAssertEqual(catalog.access(forWorld: cet4, owned: owned), .open)
        XCTAssertEqual(catalog.access(forWorld: kaoyan, owned: owned),
                       .trial(freeStages: catalog.trialStages))
    }

    func testPass解锁全部付费书() {
        let owned: Set<String> = ["pro.toai.keyboardplanet.book.studypass"]
        XCTAssertEqual(catalog.access(forWorld: cet4, owned: owned), .open)
        XCTAssertEqual(catalog.access(forWorld: kaoyan, owned: owned), .open)
    }

    func test试读章节边界() {
        let owned = Set<String>()
        let t = catalog.trialStages
        XCTAssertTrue(catalog.isStageAccessible(stage(index: 1), worldId: cet4, owned: owned))
        XCTAssertTrue(catalog.isStageAccessible(stage(index: t), worldId: cet4, owned: owned))
        XCTAssertFalse(catalog.isStageAccessible(stage(index: t + 1), worldId: cet4, owned: owned))
        // 免费书不受章节边界限制
        XCTAssertTrue(catalog.isStageAccessible(stage(index: 99), worldId: junior, owned: owned))
        // 已购（Pass）后全书放开
        let paid: Set<String> = ["pro.toai.keyboardplanet.book.studypass"]
        XCTAssertTrue(catalog.isStageAccessible(stage(index: 99), worldId: cet4, owned: paid))
    }

    func test产品目录完整() {
        XCTAssertEqual(Set(catalog.allProductIds),
                       ["pro.toai.keyboardplanet.book.cet4",
                        "pro.toai.keyboardplanet.book.kaoyan",
                        "pro.toai.keyboardplanet.book.studypass"])
    }
}
