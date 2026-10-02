import XCTest
import TypeStarCore
@testable import TypeStar

/// 新键介绍屏的指法说明（KeyIntroArea.instruction）：
/// 锚键必须指向手指真正的落座位（右食指的锚是 J 不是行内首个 H），
/// 伸展键的方向文案随锚键推导。
final class KeyIntroInstructionTests: XCTestCase {

    func testUS伸展键G与H() throws {
        let layout = try KeyboardLayout.load(named: "KeyboardUS")
        // h：右食指从 J 向左伸展（旧行为把 H 自己当锚位，文案错成"落指即打"）
        let h = KeyIntroArea.instruction(for: "h", layout: layout)
        XCTAssertEqual(h?.finger, .rightIndex)
        XCTAssertEqual(h?.hand, "右手")
        XCTAssertEqual(h?.anchor, "j")
        XCTAssertTrue(h?.direction.contains("向左伸展") ?? false)
        // g：左食指从 F 向右伸展
        let g = KeyIntroArea.instruction(for: "g", layout: layout)
        XCTAssertEqual(g?.anchor, "f")
        XCTAssertTrue(g?.direction.contains("向右伸展") ?? false)
        // f / j 本身是基准位：无锚位行、落指即打
        let j = KeyIntroArea.instruction(for: "j", layout: layout)
        XCTAssertNil(j?.anchor)
        XCTAssertEqual(j?.direction, "它就在基准位上，落指即打")
        let f = KeyIntroArea.instruction(for: "f", layout: layout)
        XCTAssertNil(f?.anchor)
    }

    func testUS数字行食指锚位() throws {
        let layout = try KeyboardLayout.load(named: "KeyboardUS")
        // 数字世界的介绍课（认识 4/5/6/7）：锚位应是 F/J（旧行为错成 G/H）
        XCTAssertEqual(KeyIntroArea.instruction(for: "5", layout: layout)?.anchor, "f")
        XCTAssertEqual(KeyIntroArea.instruction(for: "4", layout: layout)?.anchor, "f")
        XCTAssertEqual(KeyIntroArea.instruction(for: "6", layout: layout)?.anchor, "j")
        XCTAssertEqual(KeyIntroArea.instruction(for: "7", layout: layout)?.anchor, "j")
    }

    func testUS上排与下排锚位() throws {
        let layout = try KeyboardLayout.load(named: "KeyboardUS")
        // 上排伸展（世界 2 介绍课）：食指上探 T/Y 的锚仍是 F/J
        XCTAssertEqual(KeyIntroArea.instruction(for: "t", layout: layout)?.anchor, "f")
        XCTAssertEqual(KeyIntroArea.instruction(for: "y", layout: layout)?.anchor, "j")
        XCTAssertEqual(KeyIntroArea.instruction(for: "q", layout: layout)?.anchor, "a")
        // 下排（世界 3 介绍课）
        XCTAssertEqual(KeyIntroArea.instruction(for: "z", layout: layout)?.anchor, "a")
        XCTAssertEqual(KeyIntroArea.instruction(for: "m", layout: layout)?.anchor, "j")
    }

    func testColemak伸展键用本布局锚位() throws {
        let layout = try KeyboardLayout.load(named: "KeyboardCOLEMAK")
        // Colemak 主键行 a r s t d h n e i o：右食指锚 N，H 是向左伸展
        XCTAssertEqual(KeyIntroArea.instruction(for: "n", layout: layout)?.anchor, nil)
        let h = KeyIntroArea.instruction(for: "h", layout: layout)
        XCTAssertEqual(h?.anchor, "n")
        XCTAssertTrue(h?.direction.contains("向左伸展") ?? false)
        let d = KeyIntroArea.instruction(for: "d", layout: layout)
        XCTAssertEqual(d?.anchor, "t")
        XCTAssertTrue(d?.direction.contains("向右伸展") ?? false)
    }
}
