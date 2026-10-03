import XCTest
import TypeStarCore
@testable import TypeStar

/// 文库馆初版真封面资产齐备性：docs/book-covers.md 清单里的 20 本公版书
/// 各有一张 cover_lib<id>.jpg，展示比例钳在书形区间、非文库书不消费真封面。
/// 新增文库书时同步补图与清单，再扩展 libraryWorldIds。
final class BookCoverAssetTests: XCTestCase {

    static let libraryWorldIds = [20, 21, 22, 23, 24, 25, 26, 27, 28, 29,
                                  30, 31, 36, 37, 38, 39, 44, 45, 46, 47]

    func testBuiltinLibraryBooksHaveFirstEditionCovers() {
        for id in Self.libraryWorldIds {
            XCTAssertNotNil(BookCoverAssets.cover(worldId: id),
                            "文库世界 \(id) 缺内置封面 cover_lib\(id).jpg")
        }
    }

    func testDisplayAspectClampedToBookShape() {
        for id in Self.libraryWorldIds {
            let aspect = BookCoverAssets.displayAspect(worldId: id, kind: .library)
            XCTAssertGreaterThanOrEqual(aspect, 0.55)
            XCTAssertLessThanOrEqual(aspect, 0.95)
        }
    }

    /// 非文库馆不消费真封面（外部词包 world id 与文库撞车时也不会错配书封）
    func testNonLibraryKindAlwaysFallsBackProcedural() {
        for id in Self.libraryWorldIds {
            XCTAssertEqual(BookCoverAssets.displayAspect(worldId: id, kind: .vocab),
                           0.74, accuracy: 0.0001)
        }
    }

    func testMissingCoverFallsBackProcedural() {
        XCTAssertNil(BookCoverAssets.cover(worldId: 9999))
        XCTAssertEqual(BookCoverAssets.displayAspect(worldId: 9999, kind: .library),
                       0.74, accuracy: 0.0001)
    }
}
