import Foundation
import StoreKit
import TypeStarCore

// MARK: - 书店（StoreKit 2 非消耗型内购）
// v1.1 开放商业化的唯一变现通道：书房付费书单本解锁 + 书房全览 Pass。
// 铁律（monetization-plan §1-4 沿用）：非消耗型、家庭共享、无订阅无消耗型；
// 本地校验（Transaction.currentEntitlements）无服务端无账号；价格一律
// Product.displayPrice 真实本地货币，加载失败宁可不卖也不显示猜测价；
// 退款自动降级（revocationDate 过滤）。
// 诊断：TYPESTAR_STORE_UNLOCK=1（仅 DEBUG）预填全部权益，无头截图/自动
// 回归不需要沙盒账号（与 TYPESTAR_* 诊断体系同一套玩法）。

@Observable
final class BookStore {

    /// 产品表（id → Product）；加载失败/未配置时为空，UI 显示占位并禁购
    private(set) var products: [String: Product] = [:]
    /// 已生效权益（currentEntitlements 的产品 id 集合）；BookCatalog 的唯一输入
    private(set) var entitlements: Set<String> = []
    /// 购买进行中（按钮防重）
    private(set) var purchasing = false
    /// 最近一次操作错误（nil = 正常）；购买页/设置页展示
    private(set) var lastError: String?
    /// 非错误的状态反馈（Ask to Buy 等待批准、恢复购买结果）：
    /// 与 lastError 分开——等待批准不是失败，不该用红色警示吓孩子
    private(set) var lastNotice: String?

    private let catalog = BookCatalog.shared
    private var updatesTask: Task<Void, Never>?
    /// 诊断模式：权益预填后不再被空收据覆盖
    private let diagUnlocked: Bool

    init() {
        #if DEBUG
        diagUnlocked = ProcessInfo.processInfo
            .environment[AppDiagnostics.storeUnlock] == "1"
        #else
        diagUnlocked = false
        #endif
        if diagUnlocked {
            entitlements = Set(catalog.allProductIds)
        } else {
            // 交易监听先起：购买/家庭共享/退款在别处发生时权益实时跟进
            updatesTask = Task { [weak self] in
                for await update in Transaction.updates {
                    self?.handle(update)
                }
            }
            Task { [weak self] in
                await self?.refresh()
            }
        }
    }

    deinit { updatesTask?.cancel() }

    /// 重载权益与产品表（启动、购买后、恢复后调用）
    func refresh() async {
        guard !diagUnlocked else { return }
        var owned: Set<String> = []
        for await entitlement in Transaction.currentEntitlements {
            handle(entitlement, into: &owned)
        }
        entitlements = owned
        // 产品加载失败不视为错误态（本地直跑/无网常见）：UI 按占位处理
        if let loaded = try? await Product.products(for: catalog.allProductIds) {
            products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        }
    }

    /// 购买一个产品（单本或 Pass）。成功即 finish 并刷新权益。
    func purchase(_ productId: String) async {
        guard !purchasing else { return }
        guard let product = products[productId] else {
            lastError = "暂时无法获取商店信息，请稍后再试或恢复购买"
            return
        }
        purchasing = true
        lastError = nil
        lastNotice = nil
        defer { purchasing = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refresh()
                } else {
                    // 未验证交易静默丢弃会让孩子/家长以为"点了没反应"
                    lastError = "交易校验未通过，未完成购买；如反复出现请恢复购买"
                }
            case .pending:
                // Ask to Buy：儿童账号的购买要等家长批准——当场零反馈会被
                // 理解为失败而反复点击。交易监听会在批准后自动刷新权益
                lastNotice = "已发起购买请求：等待家长在 App Store 批准后自动解锁"
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            lastError = "购买未完成：\(error.localizedDescription)"
        }
    }

    /// 恢复购买：重装/换机后的排查路径（AppStore.sync 要求登录）
    func restore() async {
        lastError = nil
        lastNotice = nil
        do {
            try await AppStore.sync()
            await refresh()
            if entitlements.isEmpty {
                lastError = "没有找到可恢复的购买记录"
            } else {
                lastNotice = "已恢复 \(entitlements.count) 项购买记录"
            }
        } catch {
            lastError = "恢复购买未完成：\(error.localizedDescription)"
        }
    }

    /// 产品展示价；未加载到时返回 nil（调用方显示占位，绝不显示猜测价）
    func displayPrice(_ productId: String) -> String? {
        products[productId]?.displayPrice
    }

    private func handle(_ result: VerificationResult<Transaction>,
                        into owned: inout Set<String>) {
        guard case .verified(let transaction) = result,
              transaction.revocationDate == nil else { return }
        owned.insert(transaction.productID)
    }

    private func handle(_ result: VerificationResult<Transaction>) {
        guard case .verified(let transaction) = result else { return }
        Task { await refresh() }
        // finish 交由 refresh 路径外的原始监听者：Transaction.updates 里的
        // 交易必须 finish，否则会重复出现
        Task { await transaction.finish() }
    }
}
