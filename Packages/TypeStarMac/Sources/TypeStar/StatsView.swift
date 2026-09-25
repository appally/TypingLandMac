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
                                Text("小星之家")
                                    .font(.system(size: 23, weight: .semibold))
                                    .tracking(-0.4)
                                    .foregroundStyle(Duo.text)
                                Text("小星、伙伴和徽章都在这里")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Duo.dim)
                            }
                            Spacer()
                            reportEntry
                        }
                        mascotSceneCard(profile)
                        guardiansCard(profile)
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
            .background(CourseStyle.canvas)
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
        // 诊断钩子：TYPESTAR_DIAG_PUSH=report 直达报告页（配合 TYPESTAR_DIAG 自截
        // 验证布局；无沙盒点击环境下的无头验证用）。release 不参与编译。
        .task {
            if ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "report" {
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
                .font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(DuoSecondaryButtonStyle())
        .frame(width: 150)
        .help(isKidProfile ? "指法诊断与练习数据（家长查看）" : "指法诊断与练习数据")
    }

    // MARK: 小星场景卡（v2 §4.4，晨空版）：淡晨空 + 进化环 + 阶段进度

    private func mascotSceneCard(_ profile: PlayerProfile) -> some View {
        let lifetime = profile.stardust.lifetime
        let stage = MascotStage.stage(lifetime: lifetime)
        let progress = stage.progress(lifetime: lifetime)
        let nextHint: String
        if stage == .guardian {
            nextHint = "已是星球守护者，谢谢你陪小星走到这里"
        } else if let next = MascotStage(rawValue: stage.rawValue + 1) {
            let need = MascotStage.thresholds[stage.rawValue + 1] - lifetime
            nextHint = "再攒 \(need) 星尘，进化成「\(next.displayName)」"
        } else {
            nextHint = ""
        }
        let streak = profile.dailyStreak
        return SkyHeroBand(height: 136, seed: 9) {
            HStack(spacing: 20) {
                ZStack {
                    EvolutionProgressRing(progress: progress, size: 108,
                                          track: Color.black.opacity(0.08))
                    StarMascotView(expression: streak >= 3 ? .happy : .gentle)
                        .frame(width: 72, height: 72)
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text("小星 · \(stage.displayName)")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(Duo.text)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.black.opacity(0.08))
                            Capsule().fill(Cosmos.starGold)
                                .frame(width: geo.size.width * progress)
                        }
                    }
                    .frame(height: 7)
                    .frame(maxWidth: 210)
                    Text("累计 \(lifetime) 星尘")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Duo.dim)
                    Text(nextHint)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Duo.dim.opacity(0.85))
                }
                Spacer()
                StardustChip(count: profile.stardust.balance)
            }
        }
    }

    // MARK: 伙伴图鉴（v2 §4.4）：五世界守护兽，毕业测验 ★★ 解锁；锁定为单色剪影

    private func guardiansCard(_ profile: PlayerProfile) -> some View {
        let unlocked = GuardianKind.unlockedSet(stageStars: profile.stageStars,
                                                worlds: appModel.curriculum.worlds)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("伙伴图鉴")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Duo.dim)
                Spacer()
                Text("\(unlocked.count) / \(GuardianKind.allCases.count)")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Duo.dim)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 12)], spacing: 12) {
                ForEach(GuardianKind.allCases) { kind in
                    let has = unlocked.contains(kind)
                    VStack(spacing: 7) {
                        ZStack(alignment: .bottomTrailing) {
                            Circle()
                                .fill(has ? kind.tint.opacity(0.14) : Color.black.opacity(0.035))
                                .frame(width: 52, height: 52)
                            GuardianCreatureView(kind: kind, mono: !has)
                                .frame(width: 58, height: 58)
                            if !has {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Duo.lockedIcon)
                                    .padding(4)
                                    .background(Circle().fill(Duo.snow))
                                    .offset(x: 4, y: 3)
                            }
                        }
                        Text(kind.name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(has ? Duo.text : Duo.lockedIcon)
                        Text(kind.unlockHint)
                            .font(.system(size: 10))
                            .foregroundStyle(Duo.dim.opacity(0.85))
                            .multilineTextAlignment(.center)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
                    .shadow(color: .black.opacity(0.035), radius: 8, x: 0, y: 2)
                    .help(has ? "\(kind.name)已在你身边" : "解锁条件：\(kind.unlockHint)")
                }
            }
        }
        .padding(18)
        .courseCard()
    }

    // MARK: 等级

    private func levelCard(_ profile: PlayerProfile) -> some View {
        let progress = LevelCurve.progress(forCorrect: profile.totalCorrect)
        return HStack(spacing: 22) {
            ZStack {
                Circle().fill(Duo.yellow)
                    .frame(width: 88, height: 88)
                    .shadow(color: Duo.yellow.opacity(0.35), radius: 14, x: 0, y: 5)
                VStack(spacing: -2) {
                    Text("\(progress.level)")
                        .font(.system(size: 32, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Duo.text)
                    Text("LV").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Duo.text.opacity(0.7))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(profile.name)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Duo.text)
                if progress.needed > 0 {
                    Text("再正确 \(progress.needed - progress.current) 键升到 LV \(progress.level + 1)")
                        .font(.system(size: 13))
                        .foregroundStyle(Duo.dim)
                } else {
                    Text("已达最高等级 🎉")
                        .font(.system(size: 13))
                        .foregroundStyle(Duo.green)
                }
                DuoProgress(value: fraction(progress), color: Duo.yellow, height: 8)
            }
            Spacer()
        }
        .padding(20)
        .courseCard(strong: true)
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
            Text("世界进度")
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.8)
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
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Duo.text)
                        .frame(width: 90, alignment: .leading)
                    DuoProgress(value: total > 0 ? Double(earned) / Double(total) : 0,
                                color: palette.color, height: 6)
                    Text("\(cleared)/\(world.stages.count)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Duo.dim)
                        .frame(width: 52, alignment: .trailing)
                }
            }
        }
        .padding(18)
        .courseCard()
    }

    // MARK: 徽章图鉴

    @State private var selectedBadge: Badge?

    private func badgesCard(_ profile: PlayerProfile) -> some View {
        let owned = Set(profile.badges)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("徽章图鉴")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Duo.dim)
                Spacer()
                Text("\(owned.count) / \(BadgeEngine.catalog.count)")
                    .font(.system(size: 12, weight: .medium))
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
                                    .fill(has ? Duo.yellow.opacity(0.18) : Color.black.opacity(0.035))
                                    .frame(width: 44, height: 44)
                                Image(systemName: badge.icon)
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(has ? Duo.orange : Duo.lockedIcon)
                            }
                            Text(badge.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(has ? Duo.text : Duo.lockedIcon)
                            Text(badge.detail)
                                .font(.system(size: 10))
                                .foregroundStyle(Duo.dim.opacity(0.85))
                                .multilineTextAlignment(.center)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Duo.snow))
                        .shadow(color: .black.opacity(0.035), radius: 8, x: 0, y: 2)
                    }
                    .buttonStyle(.plain)
                    .cursor(.pointingHand)
                    .help("点击查看「\(badge.name)」详情")
                }
            }
        }
        .padding(18)
        .courseCard()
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
