import SwiftUI
import TypeStarCore

// MARK: - 书店解锁页（v1.1 开放商业化的付费墙）
// 入口链路：触点（试读章节/读完试读/设置）→ 家长门 → 本页。
// 内容铁律（monetization-plan §4 沿用）：真实本地货币价格（Product.displayPrice，
// 加载失败显示占位并禁购，绝不显示猜测价）；恢复购买常驻；无倒计时/闪烁/划线虚价；
// 声明「一次买断 · 家庭共享 · 无订阅无广告 · 数据不出设备」。

struct BookPaywallSheet: View {
    let world: WorldData

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    private var store: BookStore { appModel.bookStore }
    private var catalog: BookCatalog { .shared }

    private var singleProductId: String? {
        catalog.productId(forWorld: world.id)
    }

    var body: some View {
        VStack(spacing: 16) {
            header

            offerCard(
                title: "解锁整本书",
                subtitle: "\(world.name) · 共 \(world.stages.count) \(world.contentKind.stageNoun) · \(appModel.curriculum.wordCount(of: world)) \(world.contentKind.unitNoun)",
                productId: singleProductId,
                prominent: false)

            offerCard(
                title: "书房全览",
                subtitle: "全部付费书 + 未来新增的书，一次全含",
                productId: catalog.passProductId,
                prominent: true)

            declarations

            if let error = store.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Duo.red)
                    .multilineTextAlignment(.center)
            }
            if let notice = store.lastNotice, !notice.isEmpty {
                Text(notice)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Duo.green)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 12) {
                Button("恢复购买") {
                    Task { await store.restore() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Duo.dim)
                .disabled(store.purchasing)

                Button("完成") { dismiss() }
                    .buttonStyle(DuoButtonStyle())
                    .frame(width: 150)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 460)
        .background(Duo.bg)
        // 进页先刷新一次商店信息与权益：从家长门/试读绕一圈回来时产品表
        // 可能还没加载（否则按钮永远"暂不可购"，无重试路径）
        .task { await store.refresh() }
        // 购买成功（本书变 open）自动收起，回到详情页继续打
        .onChange(of: store.entitlements) { _, _ in
            if appModel.bookAccess(world).isOpen { dismiss() }
        }
    }

    // MARK: 头部：小书封 + 书名 + 试读说明

    private var header: some View {
        HStack(spacing: 16) {
            BookCoverView(title: world.name,
                          worldId: world.id,
                          icon: Duo.categoryIcon(world.category),
                          colorHex: world.colorHex,
                          seed: world.id,
                          kind: world.contentKind,
                          displayHeight: 96)
            VStack(alignment: .leading, spacing: 6) {
                Text("解锁这本书")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Duo.text)
                Text("前 \(catalog.trialStages) \(world.contentKind.stageNoun)免费试读已开放，解锁后\(unlockedBenefit)。")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Duo.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 解锁承诺按书的内容类型如实陈述（练法集合见 VocabDrill.modes(for:)；
    /// 诗词与文库的练习不进生词本，不得写「生词本与复习全部可用」）
    private var unlockedBenefit: String {
        switch world.contentKind {
        case .vocab: return "看词、看义、听写、例句四种练法与生词本复习全部可用"
        case .poem: return "跟练、默写、填空、整篇四种练法全部可用"
        case .library: return "逐页、整章两种连打方式全部开放"
        case .chinese: return "看词、看义两种练法全部可用"
        }
    }

    // MARK: 购买卡（单本 / Pass 同一副骨架，Pass 描金为推荐位）

    private func offerCard(title: String, subtitle: String, productId: String?,
                           prominent: Bool) -> some View {
        let price = productId.flatMap { store.displayPrice($0) }
        let buyable = productId != nil && price != nil && !store.purchasing
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if prominent {
                        Text("最划算")
                            .font(.system(size: 10, weight: .bold))
                            // 促销章不走 gold（奖励专属语义）：warning 暖琥珀压 onFill，
                            // 纸面白字 5.3:1 / 星空墨字 7.6:1 双档达标
                            .foregroundStyle(DS.onFill)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(DS.warning))
                    }
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Duo.text)
                }
                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Duo.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Button {
                    guard let productId else { return }
                    Task { await store.purchase(productId) }
                } label: {
                    Text(buttonLabel(price: price))
                        .frame(minWidth: 86)
                }
                .buttonStyle(DuoButtonStyle(color: prominent ? DS.gold : Star.aurora))
                .disabled(!buyable)
                .help("一次买断解锁；商店信息暂不可用时可先试读，稍后再来")
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(prominent ? DS.gold.opacity(0.6) : CourseStyle.hairline,
                              lineWidth: prominent ? 1.5 : 1)
        )
    }

    /// 价格在按钮上（真实本地货币）；未加载到时按钮给诚实的占位并禁用
    private func buttonLabel(price: String?) -> String {
        if store.purchasing { return "处理中…" }
        guard let price else { return "暂不可购" }
        return price
    }

    private var declarations: some View {
        Text("一次买断 · 全家共享 · 无订阅 · 无广告 · 数据不出设备")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Duo.dim)
    }
}
