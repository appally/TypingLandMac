import Foundation

// MARK: - 书本付费边界（v1.1 开放商业化）
// 商业模式：课程与全部功能免费，仅书房「付费书」收费（非消耗型内购）。
// 免费书 = 不在付费表内的书（含全部课程世界、用户导入的外部词包）；
// 付费书未购买时开放前 `trialStages` 章试读（完整体验该书可用的全部学法，不阉割模式）。
// 判定只看 entitlements（已购非消耗型产品 id 集合），UI 层禁止散落 if-else，
// 一律消费 BookCatalog / BookAccess——门控进 Core 是为了可单测（测试纪律同
// Stardust/FSRS：行为变化先在 TypeStarCoreSpec/XCTest 见红再改）。

/// 一本书的访问权
public enum BookAccess: Equatable, Sendable {
    /// 全书可练：免费书 / 单本已购 / 书房全览 Pass 已购
    case open
    /// 付费书未购买：世界内 index ≤ freeStages 的章节可练
    case trial(freeStages: Int)

    public var isOpen: Bool { self == .open }
}

/// 书店目录：world id ↔ 付费产品 id 的映射与访问判定。
/// 产品 id 需与 App Store Connect 配置一致（`pro.toai.keyboardplanet.*` 反域名格式）。
/// 注意：外部词包的 world id 若与付费表撞车（mergePack 不校验 world id），
/// 该书会按付费书处理——影响边界，遇到再收紧映射键。
public struct BookCatalog: Sendable {

    public static let shared = BookCatalog()

    /// 书房全览 Pass：现有 + 未来全部内置付费书，一次买断
    public let passProductId: String
    /// 付费书：world id → 单本产品 id（免费书不在表内）
    public let paidBooks: [Int: String]
    /// 付费书未购买时可免费试读的章节数（按世界内 index，1 起算）
    public let trialStages: Int

    public init(passProductId: String = "pro.toai.keyboardplanet.book.studypass",
                paidBooks: [Int: String] = [
                    12: "pro.toai.keyboardplanet.book.cet4",
                    13: "pro.toai.keyboardplanet.book.kaoyan",
                ],
                trialStages: Int = 2) {
        self.passProductId = passProductId
        self.paidBooks = paidBooks
        self.trialStages = trialStages
    }

    /// StoreKit 需要预载的全部产品 id（单本 + Pass）
    public var allProductIds: [String] {
        Array(paidBooks.values) + [passProductId]
    }

    /// 这本书是否付费书（与是否已购无关）
    public func productId(forWorld id: Int) -> String? {
        paidBooks[id]
    }

    /// 一本书的访问权
    public func access(forWorld id: Int, owned: Set<String>) -> BookAccess {
        guard let product = paidBooks[id] else { return .open }
        if owned.contains(product) || owned.contains(passProductId) {
            return .open
        }
        return .trial(freeStages: trialStages)
    }

    /// 章节当前是否可练：进度解锁链之外的付费墙判定。
    /// trial 时只放行世界内前 freeStages 章（index 1 起算）。
    public func isStageAccessible(_ stage: StageData, worldId: Int,
                                  owned: Set<String>) -> Bool {
        switch access(forWorld: worldId, owned: owned) {
        case .open:
            return true
        case .trial(let freeStages):
            return stage.index <= freeStages
        }
    }
}
