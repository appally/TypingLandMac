import SwiftUI
import TypeStarCore

/// 成长：多邻国个人页样式的激励面 —— 等级横幅 + 彩色统计瓦片 + 世界进度 + 徽章图鉴。
/// 数据面（指法诊断/词书进度/生词明细/CSV）拆到报告页：儿童档案过家长门进入，成人档案直达。
struct StatsView: View {
    @Environment(AppModel.self) private var appModel

    enum Route: Hashable { case report }
    @State private var path: [Route] = []
    @State private var showParentGate = false

    /// 学打字档案按儿童产品惯例把数据面锁在家长门后；背单词/提速档案视为本人直达
    private var isKidProfile: Bool { appModel.current?.learningGoal == .typing }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                if let profile = appModel.current {
                    VStack(spacing: 20) {
                        // 页面头：标题给这一页一个身份，报告入口收进同一行右缘
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("成长记录")
                                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Duo.text)
                                Text("星星、等级和徽章都在这里")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(Duo.dim)
                            }
                            Spacer()
                            reportEntry
                        }
                        levelCard(profile)
                        statTiles(profile)
                        worldsCard(profile)
                        badgesCard(profile)
                    }
                    .padding(28)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(Duo.bg)
            .onChange(of: appModel.tabResetTick["stats"]) { _, _ in
                path.removeAll()
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .report:
                    ReportView()
                }
            }
        }
        .sheet(isPresented: $showParentGate) {
            // 家长门通过时 sheet 正在收起，延迟呈现下一层（与档案管理同款处理）
            ParentGateSheet(purpose: "查看家长报告（指法诊断、词书进度与练习数据）") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    path.append(.report)
                }
            }
        }
        #if DEBUG
        // 诊断钩子：TYPINGLAND_DIAG_PUSH=report 直达报告页（配合 TYPINGLAND_DIAG 自截
        // 验证布局；无沙盒点击环境下的无头验证用）。release 不参与编译。
        .task {
            if ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_PUSH"] == "report" {
                path.append(.report)
            }
        }
        #endif
    }

    private var reportEntry: some View {
        Button {
            if isKidProfile {
                showParentGate = true
            } else {
                path.append(.report)
            }
        } label: {
            Label(isKidProfile ? "家长报告" : "数据报告",
                  systemImage: isKidProfile ? "lock.shield" : "doc.text.magnifyingglass")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
        }
        .buttonStyle(DuoSecondaryButtonStyle())
        .frame(width: 150)
        .help(isKidProfile ? "指法诊断与练习数据（家长查看）" : "指法诊断与练习数据")
    }

    // MARK: 等级

    private func levelCard(_ profile: PlayerProfile) -> some View {
        let progress = LevelCurve.progress(forCorrect: profile.totalCorrect)
        return HStack(spacing: 22) {
            ZStack {
                Circle().fill(Duo.yellow)
                    .frame(width: 92, height: 92)
                    .shadow(color: Duo.yellowEdge, radius: 0, x: 0, y: 5)
                Circle().strokeBorder(.white, lineWidth: 5).frame(width: 92, height: 92)
                VStack(spacing: -2) {
                    Text("\(progress.level)")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Duo.text)
                    Text("LV").font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(Duo.text.opacity(0.7))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(profile.name)
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                if progress.needed > 0 {
                    Text("再正确 \(progress.needed - progress.current) 键升到 LV \(progress.level + 1)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                } else {
                    Text("已达最高等级 🎉")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.green)
                }
                DuoProgress(value: fraction(progress), color: Duo.yellow)
            }
            Spacer()
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
    }

    private func fraction(_ p: (level: Int, current: Int, needed: Int)) -> Double {
        p.needed > 0 ? Double(p.current) / Double(p.needed) : 1
    }

    // MARK: 统计瓦片

    private func statTiles(_ profile: PlayerProfile) -> some View {
        let minutes = Int(profile.totalSeconds / 60)
        // 还没练过时显示 "—" 而不是 0 / 100%（accuracy 空数据语义上是 1，直接显示会误导）
        let practiced = profile.totalKeystrokes > 0 && profile.totalSeconds > 0
        let avgCPM = practiced ? Double(profile.totalCorrect) / (profile.totalSeconds / 60) : 0
        let avgWPM = avgCPM / 5.0
        let accText = practiced ? "\(Int((profile.accuracy * 100).rounded()))%" : "—"
        let cpmText = practiced ? "\(Int(avgCPM.rounded()))" : "—"
        let wpmText = practiced ? "\(Int(avgWPM.rounded()))" : "—"
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                DuoStatTile(icon: "checkmark.circle", value: "\(profile.totalCorrect)",
                            label: "累计正确", color: Duo.green)
                DuoStatTile(icon: "target", value: accText,
                            label: "总准确率", color: Duo.blue)
                DuoStatTile(icon: "clock", value: minutes > 0 ? "\(minutes) 分钟" : "<1 分钟",
                            label: "练习时长", color: Duo.orange)
                DuoStatTile(icon: "flag.checkered",
                            value: "\(profile.stageStars.values.filter { $0 >= 1 }.count)",
                            label: "通关关卡", color: Duo.purple)
            }
            HStack(spacing: 12) {
                DuoStatTile(icon: "speedometer", value: cpmText,
                            label: "平均 CPM", color: Duo.blue)
                DuoStatTile(icon: "character.cursor.ibeam", value: wpmText,
                            label: "平均 WPM", color: Duo.green)
                DuoStatTile(icon: "flame", value: "\(profile.dailyStreak)",
                            label: "连续天数", color: Duo.orange)
                DuoStatTile(icon: "list.number", value: "\(profile.sessionHistory.count)",
                            label: "练习次数", color: Duo.purple)
            }
        }
    }

    // MARK: 世界进度

    private func worldsCard(_ profile: PlayerProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("世界进度".uppercased())
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.dim)
            // 词书馆世界（hidden）不在这里：词书进度在报告页看
            ForEach(appModel.curriculum.visibleWorlds) { world in
                let stars = profile.stageStars
                let earned = world.stages.reduce(0) { $0 + (stars[$1.id] ?? 0) }
                let total = world.stages.count * 3
                let cleared = world.stages.filter { (stars[$0.id] ?? 0) >= 1 }.count
                let palette = Duo.worldPalette(world.colorHex)
                HStack(spacing: 14) {
                    Image(systemName: "globe.asia.australia.fill")
                        .foregroundStyle(palette.color)
                        .frame(width: 22)
                    Text(world.name)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.text)
                        .frame(width: 90, alignment: .leading)
                    DuoProgress(value: total > 0 ? Double(earned) / Double(total) : 0,
                                color: palette.color)
                    Text("\(cleared)/\(world.stages.count)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Duo.dim)
                        .frame(width: 52, alignment: .trailing)
                }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
    }

    // MARK: 徽章图鉴

    @State private var selectedBadge: Badge?

    private func badgesCard(_ profile: PlayerProfile) -> some View {
        let owned = Set(profile.badges)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("徽章图鉴".uppercased())
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.dim)
                Spacer()
                Text("\(owned.count) / \(BadgeEngine.catalog.count)")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Duo.dim)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(BadgeEngine.catalog) { badge in
                    let has = owned.contains(badge.id)
                    Button {
                        selectedBadge = badge
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(has ? Duo.yellow.opacity(0.2) : Color(hex: "#F1F1F5"))
                                    .frame(width: 46, height: 46)
                                Image(systemName: badge.icon)
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(has ? Duo.orange : Duo.lockedIcon)
                            }
                            Text(badge.name)
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                                .foregroundStyle(has ? Duo.text : Duo.lockedIcon)
                            Text(badge.detail)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Duo.dim.opacity(0.8))
                                .multilineTextAlignment(.center)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(has ? Duo.yellow : Duo.border, lineWidth: 2)
                        )
                    }
                    .buttonStyle(.plain)
                    .cursor(.pointingHand)
                    .help("点击查看「\(badge.name)」详情")
                }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
        .popover(item: $selectedBadge) { badge in
            badgeDetailPopover(badge, profile: profile)
        }
    }

    private func badgeDetailPopover(_ badge: Badge, profile: PlayerProfile) -> some View {
        let has = Set(profile.badges).contains(badge.id)
        return VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(has ? Duo.yellow.opacity(0.2) : Color(hex: "#F1F1F5"))
                    .frame(width: 56, height: 56)
                Image(systemName: badge.icon)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(has ? Duo.orange : Duo.lockedIcon)
            }
            VStack(spacing: 4) {
                Text(badge.name)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                Text(badge.detail)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 5) {
                Image(systemName: has ? "checkmark.seal.fill" : "lock.fill")
                    .font(.system(size: 11, weight: .heavy))
                Text(has ? "已解锁获得" : "尚未解锁")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
            }
            .foregroundStyle(has ? Duo.green : Duo.dim)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule().fill(has ? Duo.green.opacity(0.12) : Duo.border.opacity(0.3))
            )
        }
        .padding(16)
        .frame(width: 200)
    }
}
