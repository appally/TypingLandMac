import SwiftUI
import TypeStarCore

/// 全 App 统一导航路由：四个模块共用一个 NavigationStack（挂在 MainView），
/// 推入状态因此可被页头观察——path 非空时页头切换为「返回 + 标题」推入态。
/// 路由载荷携带全部上下文（计划/记档模式），目的地按 case 组装记档闭包。
enum AppRoute: Hashable {
    case course(SessionPlan)                  // 课程关卡（世界地图 → 练习场）
    case training(SessionPlan, PracticeMode)  // 指法训练（意图卡 → 练习场，带记档模式）
    case book(Int)                            // 词书详情
    case bookLesson(SessionPlan)              // 词书课时练习
    case vocabReview(SessionPlan)             // 生词本复习局
    case weeklyReport                         // 家长周报（本周 vs 上周 + 年级达标线）

    /// 练习类路由：推入时页头让位给练习场的会话页头（专注模式，
    /// 模块药丸一并隐藏——练习中不允许顺手切模块丢掉整局）
    var isPractice: Bool {
        switch self {
        case .course, .training, .bookLesson, .vocabReview: return true
        case .book, .weeklyReport: return false
        }
    }
}

/// 主界面：练习（课程 + 自由练）/ 星乐场 / 书房 / 成长
struct MainView: View {
    @Environment(AppModel.self) private var appModel
    let onSwitchProfile: () -> Void

    /// Tab 用稳定英文 id 持久化（AppPreferences.lastTab），显示名与 id 解耦；
    /// 旧版直接存中文名，migrated(rawValue:) 做一次性迁移。
    /// v5 IA 收敛：原「指法训练」并入练习页的自由练分段（training → map）；
    /// v6 IA：星乐场从练习页分段升为一级入口（arcade，排在书房前）——
    /// 游戏是孩子回访的高频动机，值得一枚顶栏药丸
    enum Tab: String, CaseIterable, Identifiable {
        case map = "map"
        case arcade = "arcade"
        case books = "books"
        case stats = "stats"
        var id: String { rawValue }

        var label: String {
            switch self {
            case .map: return "练习"
            case .arcade: return "星乐场"
            case .books: return "书房"
            case .stats: return "成长"
            }
        }

        /// 旧版 rawValue（含已并入的 training）→ 现 id（无法识别返回 nil，调用方按档案学习目标落点）
        static func migrated(rawValue: String?) -> Tab? {
            if let tab = Tab(rawValue: rawValue ?? "") { return tab }
            switch rawValue {
            case "世界地图", "自由练习", "training": return .map
            case "星乐场": return .arcade
            case "词书馆": return .books
            case "成长记录", "小星": return .stats
            default: return nil
            }
        }

        /// 学习目标 → 启动落点（功能不隔离，只定默认页面）
        static func defaultTab(for goal: LearningGoal) -> Tab {
            switch goal {
            case .typing, .speed: return .map
            case .vocab: return .books
            }
        }
    }

    @State private var tab: Tab = Tab.migrated(rawValue: AppPreferences.string(forKey: AppPreferences.lastTab)) ?? .map
    @State private var soundOn = SoundEngine.shared.isEnabled
    @State private var showSettings = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 家长专区（聚合周报/设置/购买/数据的家长入口）及其设置的落点分组
    @State private var showParentZone = false
    @State private var parentZoneSettingsTab: SettingsTab = .general
    @State private var showProfileMenu = false
    /// 全 App 唯一导航栈路径（AppRoute），页头态由 path.last 驱动
    @State private var path: [AppRoute] = []
    /// 从课程练习场返回地图页时 +1：地图据此重新定位到推进后的当前关
    @State private var courseReturnTick = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            NavigationStack(path: $path) {
                Group {
                    switch tab {
                    case .map: WorldMapView(onPush: push, courseReturnTick: courseReturnTick)
                    case .arcade: ArcadeView(onPush: push)
                    case .books: BookshelfView(onPush: push)
                    case .stats: StatsView(onPush: push)
                    }
                }
                // 模块切换淡入淡出（此前是整页瞬切，全 App 面积最大的一次硬切）；
                // 减弱动效时直接落定
                .transition(.opacity)
                .animation(reduceMotion ? nil : Motion.smooth, value: tab)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // 页头全部自绘（Chrome 体系）：压掉 NavigationStack 在 macOS 上
                // 给推入页挂到窗口工具栏的系统圆形返回按钮——否则练习局顶上会
                // 同时出现系统返回 + 自绘「退出练习」两个返回入口
                .toolbar(.hidden, for: .windowToolbar)
                .navigationDestination(for: AppRoute.self) { route in
                    destination(route)
                        .toolbar(.hidden, for: .windowToolbar)
                }
            }
        }
        .background(CourseStyle.canvas.ignoresSafeArea())
        // 记住上次停留的模块，下次启动直达
        .onChange(of: tab) { _, newValue in
            AppPreferences.set(newValue.rawValue, forKey: AppPreferences.lastTab)
        }
        .onAppear {
            // 没有（或无法识别的）停留记录时，按当前档案的学习目标落点；
            // 切换档案同理——每位玩家回到自己的主页面
            if Tab.migrated(rawValue: AppPreferences.string(forKey: AppPreferences.lastTab)) == nil,
               let goal = appModel.current?.learningGoal {
                tab = Tab.defaultTab(for: goal)
            }
            #if DEBUG
            // 诊断钩子：TYPESTAR_DIAG_SETTINGS=1 启动即弹设置页（无头验证布局用），
            // TYPESTAR_DIAG_SETTINGS_TAB=learning|general|data|about 指定落定分组
            if ProcessInfo.processInfo.environment[AppDiagnostics.diagSettings] == "1" {
                showSettings = true
                if let name = ProcessInfo.processInfo.environment[AppDiagnostics.diagSettingsTab],
                   let target = SettingsTab(rawValue: name) {
                    parentZoneSettingsTab = target
                }
            }
            // 诊断钩子：TYPESTAR_DIAG_TAB=<map|training|arcade|books|stats> 直接落到目标 Tab。
            // training 已并入练习页：落 map，由 WorldMapView 读同名钩子切分段
            if let diagTab = ProcessInfo.processInfo.environment[AppDiagnostics.diagTab] {
                if diagTab == "training" {
                    tab = .map
                } else if let target = Tab(rawValue: diagTab) {
                    tab = target
                }
            }
            // 诊断钩子：TYPESTAR_DIAG_PUSH=training 启动落到练习页自由练分段，
            // 配合 FreePracticeSection 的同名钩子直达练习场（无头截图用）
            if ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "training" {
                tab = .map
            }
            // practice 的推入钩子在 WorldMapView 里：先切到练习页签，
            // 否则上次停留页签不是练习时（如书房）钩子所在视图不在屏上，永远不触发；
            // vocab / book 的推入钩子在 BookshelfView 里，同理先切到书房页签
            if let push = ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] {
                if push == "practice" || push == "training" {
                    tab = .map
                }
                if push == "vocab" || push == "book" || push == "review" {
                    tab = .books
                }
                // report 值保留：报告面已并入成长页，落到成长 Tab 即可见
                if push == "report" || push == "stats" || push == "weeklyReport" {
                    tab = .stats
                }
            }
            #endif
        }
        .onChange(of: appModel.current?.id) { _, _ in
            if let goal = appModel.current?.learningGoal {
                tab = Tab.defaultTab(for: goal)
            }
        }
        .onChange(of: path) { old, new in
            // 从课程练习场返回 → 通知地图重新定位到推进后的当前关
            if old.count == 1 && new.isEmpty, old.first?.isPractice == true {
                courseReturnTick += 1
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(initialTab: parentZoneSettingsTab)
        }
        .sheet(isPresented: $showParentZone) {
            ParentZoneSheet(
                onOpenReport: {
                    showParentZone = false
                    // 周报挂在成长 Tab 的同一导航栈上：先落 Tab 再推入，
                    // 返回时自然落在成长页
                    tab = .stats
                    path.append(.weeklyReport)
                },
                onOpenSettings: { target in
                    parentZoneSettingsTab = target
                    showParentZone = false
                    showSettings = true
                })
        }
        // 设置页里可能改了音效，回来时同步顶栏图标；顺带复位专区的设置落点
        .onChange(of: showSettings) { _, showing in
            if !showing {
                soundOn = SoundEngine.shared.isEnabled
                parentZoneSettingsTab = .general
            }
        }
        .background {
            // ⌘, 打开设置（macOS 经典标准快捷键）
            Button("") {
                showSettings = true
            }
            .keyboardShortcut(",", modifiers: .command)
            .opacity(0)
            .frame(width: 0, height: 0)
        }
    }

    // MARK: 页头（两态同高：根态 = 品牌导航；推入态 = 返回 + 页面标题）

    /// 推入态由 path.last 驱动；练习局页头让位给练习场自绘的会话页头
    /// （同 56pt 规格）——推入页一律不显示模块药丸，专注当前上下文，
    /// 也从机制上杜绝"练习中顺手切模块丢整局"。
    @ViewBuilder
    private var header: some View {
        if let route = path.last {
            switch route {
            case .book(let worldId):
                // 搜索框聚焦时 Esc 归编辑语义，返回键的 Esc 快捷键让位
                PageHeader(backLabel: "书架",
                           escHint: !TextInputPresence.shared.isActive,
                           onBack: { path.removeAll() },
                           title: bookName(worldId),
                           subtitle: bookSubtitle(worldId))
            case .weeklyReport:
                PageHeader(backLabel: "成长", onBack: { path.removeAll() },
                           title: "家长周报",
                           subtitle: "本周变化 · 年级达标线")
            case .course, .training, .bookLesson, .vocabReview:
                EmptyView()
            }
        } else {
            topBar
        }
    }

    private func bookName(_ id: Int) -> String {
        appModel.curriculum.vocabWorlds.first(where: { $0.id == id })?.name ?? "词书"
    }

    private func bookSubtitle(_ id: Int) -> String? {
        appModel.curriculum.vocabWorlds.first(where: { $0.id == id })?.subtitle
    }

    /// 推入一条路由（四个模块根页共用的唯一入口）。
    /// 双击防抖：孩子高频双击行/卡，重复推入会把两局叠进同一导航栈
    /// （退一次还落在另一局练习里，像"退出键坏了"）
    private func push(_ route: AppRoute) {
        guard path.last != route else { return }
        path.append(route)
    }

    /// 统一导航目的地：按路由组装练习场与对应的记档闭包（原四个栈的
    /// navigationDestination 收拢到这一处，记档语义与迁入前逐字一致）
    @ViewBuilder
    private func destination(_ route: AppRoute) -> some View {
        switch route {
        case .course(let plan):
            coursePractice(plan)
        case .training(let plan, let mode):
            PracticeView(plan: plan,
                         onDrill: drillRoute) { result, diagnostics in
                appModel.recordFree(result,
                                    diagnostics: diagnostics,
                                    mode: mode,
                                    forProfile: plan.profileId)
            }
        case .book(let worldId):
            if let world = appModel.curriculum.vocabWorlds.first(where: { $0.id == worldId }) {
                BookDetailView(world: world) { plan in
                    path.append(.bookLesson(plan))
                }
            } else {
                // 词包在浏览中被移除等极端情况：可读的空态兜底，不崩、不留黑屏
                VStack(spacing: 12) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(Duo.lockedIcon)
                    Text("这本书暂时打不开")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Duo.text)
                    Button("返回书架") { path.removeAll() }
                        .buttonStyle(DuoSecondaryButtonStyle())
                        .frame(width: 140)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(CourseStyle.canvas)
            }
        case .bookLesson(let plan):
            // .id：直达下一课时强制重建练习场（引擎/提示随新计划重来），
            // 防止同一路径槽位复用旧局 @State
            let next = appModel.nextVocabPlan(after: plan)
            let isPoem = plan.kind == .poem
            // 文库局直达文案随位置：同章 = 下一页，跨章 = 下一章
            let nextLabel: String? = {
                guard let next, plan.kind == .library, let currentStageId = plan.stageId else {
                    return next.map { _ in "下一课" }
                }
                let sameChapter = next.stageId != nil
                    && appModel.curriculum.stage(id: next.stageId!)?.genre
                        == appModel.curriculum.stage(id: currentStageId)?.genre
                return sameChapter ? "下一页" : "下一章"
            }()
            PracticeView(plan: plan,
                         nextLabel: nextLabel,
                         onNext: next.map { n in { path.replaceLast(with: .bookLesson(n)) } },
                         onDrill: drillRoute) { result, diagnostics in
                // 诗词馆隔离：拼音句不进英语生词本——逐词错误清空（键位/指法诊断照常），
                // FSRS 入账由 applyVocabSchedule 内部按 kind 跳过。
                // 文库局同口径：整句不是生词单位，wordMistakes 照常清空
                let sanitized = isPoem ? diagnostics.map { $0.isolatingWordMistakes }
                                       : diagnostics
                let outcome: SessionOutcome?
                if let stageId = plan.stageId {
                    outcome = appModel.record(result, stageId: stageId,
                                              mode: plan.kind == .library ? .library : .vocab,
                                              diagnostics: sanitized,
                                              forProfile: plan.profileId)
                } else {
                    outcome = appModel.recordFree(result, diagnostics: sanitized,
                                                  mode: plan.kind == .library ? .library : .vocab,
                                                  forProfile: plan.profileId)
                }
                // FSRS 记忆调度入账：打对的词记 good，错词按错次记 hard/again
                appModel.applyVocabSchedule(plan: plan, diagnostics: sanitized,
                                            forProfile: plan.profileId)
                return outcome
            }
            .id(plan.id)
        case .vocabReview(let plan):
            PracticeView(plan: plan,
                         onDrill: drillRoute) { result, diagnostics in
                let outcome = appModel.recordFree(result, diagnostics: diagnostics,
                                                  mode: .vocab,
                                                  forProfile: plan.profileId)
                // 复习局入 FSRS：这次回忆表现直接决定下次到期时间
                appModel.applyVocabSchedule(plan: plan, diagnostics: diagnostics,
                                            forProfile: plan.profileId)
                return outcome
            }
        case .weeklyReport:
            WeeklyReportView()
        }
    }

    /// 课程关卡练习场（原 WorldMapView 的目的地组装）：含「下一关/下一课」直达；
    /// 错键特训路由：结算层「去特训」把栈顶练习目的地**替换**为特训局——
    /// 与「下一关」同机制（replaceLast）：已结束的旧局留在栈底只会变成
    /// 无人接管的死局面；记档走 .adaptive（自适应练习口径）
    private var drillRoute: (SessionPlan) -> Void {
        { path.replaceLast(with: .training($0, .adaptive)) }
    }

    /// 0 星卡关时另给「回上一关复习」降级出口（前置关已解锁，重刷不降星）
    private func coursePractice(_ plan: SessionPlan) -> some View {
        let next = appModel.nextStagePlan(after: plan)
        // 上一关 = 本关前置链的第一环（主线单链）；首关无前置，不给出口
        let review: SessionPlan? = plan.stageId
            .flatMap { appModel.curriculum.stage(id: $0)?.requires.first }
            .flatMap { appModel.curriculum.stage(id: $0) }
            .flatMap { appModel.directStagePlan(stage: $0) }
        return PracticeView(plan: plan,
                            nextLabel: next.map { $0.stageId == plan.stageId ? "下一课" : "下一关" },
                            onNext: next.map { n in { path.replaceLast(with: .course(n)) } },
                            onReview: review.map { r in { path.replaceLast(with: .course(r)) } },
                            onDrill: drillRoute) { result, diagnostics in
            if let stageId = plan.stageId {
                appModel.record(result, stageId: stageId, diagnostics: diagnostics,
                                forProfile: plan.profileId)
            } else {
                appModel.recordFree(result, diagnostics: diagnostics,
                                    forProfile: plan.profileId)
            }
        }
        .id(plan.id)
    }

    /// 头像菜单弹层：切玩家 / 设置 / 档案管理
    private func profileMenu(_ profile: PlayerProfile) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(appModel.profiles) { p in
                Button {
                    appModel.select(p.id)
                    showProfileMenu = false
                } label: {
                    HStack {
                        Text(p.name)
                            .font(.system(size: 13, weight: p.id == profile.id ? .heavy : .medium))
                            .foregroundStyle(Duo.text)
                        Spacer()
                        if p.id == profile.id {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Duo.green)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .cursor(.pointingHand)
                .background(Capsule().fill(p.id == profile.id ? DS.accentSoft : .clear))
            }
            Divider().padding(.vertical, 4)
            Button {
                showProfileMenu = false
                showParentZone = true
            } label: {
                Label("家长专区…", systemImage: "lock.shield")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Duo.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .cursor(.pointingHand)
            Button {
                showProfileMenu = false
                showSettings = true
            } label: {
                HStack {
                    Label("设置…", systemImage: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Duo.text)
                    Spacer()
                    Text("⌘,")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Duo.dim)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .cursor(.pointingHand)
            Button {
                showProfileMenu = false
                onSwitchProfile()
            } label: {
                Label("管理玩家档案…", systemImage: "person.2")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Duo.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .cursor(.pointingHand)
        }
        .padding(10)
        .frame(width: 220)
    }

    /// 根态页头：Zen 纸面 —— 品牌 + 纯文字模块切换 + 音效 + 档案。
    /// 页头与内容同用一张暖纸（不垫白条），只以一道发丝线轻隔；
    /// 左侧留红绿灯安全区，背景即窗口拖拽区。
    private var topBar: some View {
        HStack(spacing: 20) {
            HStack(spacing: 7) {
                BrandPlanetView()
                    .frame(width: 22, height: 22)
                Text("键盘星球")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DS.ink)
            }

            // 纯文字模块切换：选中 = 墨色小药丸，未选中 = 墨灰文字
            HStack(spacing: 2) {
                ForEach(Tab.allCases) { t in
                    tabPill(t)
                }
            }

            Spacer()

            // 音效开关（悬停出浅灰圆底，与其他可点元素同一套指针反馈）
            SoundToggleButton(isOn: soundOn) {
                SoundEngine.shared.isEnabled.toggle()
                soundOn = SoundEngine.shared.isEnabled
                if soundOn { SoundEngine.shared.play(.correct(streak: 6)) }
            }

            if let profile = appModel.current {
                // macOS 的 Menu 只渲染 label 的第一个 Text（头像/等级胶囊会被吞），
                // 所以用 Button + popover 自绘菜单。等级不入顶栏——成长页承载
                let avatar = Duo.avatarColor(profile.name)
                Button {
                    showProfileMenu = true
                } label: {
                    HStack(spacing: 7) {
                        ZStack {
                            Circle().fill(avatar.color).frame(width: 26, height: 26)
                            Text(String(profile.name.prefix(1)).uppercased())
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        Text(profile.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DS.ink)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(DS.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .cursor(.pointingHand)
                .help("切换玩家 / 设置")
                .popover(isPresented: $showProfileMenu, arrowEdge: .bottom) {
                    profileMenu(profile)
                }
            }
        }
            .padding(.leading, Chrome.leadingInset)
            .padding(.trailing, 20)
            .frame(height: Chrome.headerHeight)
            .frame(maxWidth: .infinity)
            .background {
                // 纸面页头 + 一道发丝线；垫窗口拖拽热区
                DS.canvas
                    .overlay(alignment: .bottom) { Rectangle().fill(DS.line).frame(height: 1) }
                    .background(ChromeDragRegion())
            }
            .zIndex(1)
    }

    /// 音效开关按钮：悬停浅灰圆底 + 指针手势
    private struct SoundToggleButton: View {
        let isOn: Bool
        let action: () -> Void
        @State private var hovered = false

        var body: some View {
            Button(action: action) {
                Image(systemName: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(isOn ? Duo.green : Duo.lockedIcon)
                    .frame(width: 30, height: 30)   // 与右侧头像菜单等高，垂直对齐
                    .background(Circle().fill(hovered ? Duo.border.opacity(0.45) : .clear))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .cursor(.pointingHand)
            .onHover { hovered = $0 }
            .animation(Motion.hover, value: hovered)
            .help(isOn ? "关闭音效" : "开启音效")
        }
    }

    private func tabPill(_ t: Tab) -> some View {
        TabPill(tab: tab, target: t) { newTab in
            // 同一点击 = 回到该模块根页；切换 = 换模块。统一栈一并清空推入页
            // （推入页不显示药丸，此入口只存在于根态，不会打断进行中的练习局）
            if newTab != tab { self.tab = newTab }
            path.removeAll()
        }
    }
}

/// 「直达下一关/下一课」的换局语义：把导航栈顶的练习目的地整个替换为新计划，
/// 旧练习场（连同场景与引擎）随之销毁重建
private extension Array {
    mutating func replaceLast(with element: Element) {
        if !isEmpty { self[self.count - 1] = element }
    }
}

/// 诗词局的记账边界：拼音句不是英语词，逐词错误不进生词本；
/// 键位/指法/混淆键诊断照常保留（对诗词打字同样有价值）
private extension SessionDiagnostics {
    var isolatingWordMistakes: SessionDiagnostics {
        SessionDiagnostics(confusionPairs: confusionPairs,
                           keyMistypes: keyMistypes,
                           fingerErrors: fingerErrors,
                           fingerHits: fingerHits,
                           bigramHistogram: bigramHistogram,
                           wordMistakes: [:])
    }
}

/// 顶栏模块切换药丸：纯文字，选中实心墨色，悬停浅暖底（桌面端指针反馈）
private struct TabPill: View {
    let tab: MainView.Tab
    let target: MainView.Tab
    let onSelect: (MainView.Tab) -> Void

    @State private var hovered = false

    private var shortcut: (key: KeyEquivalent, num: String) {
        switch target {
        case .map: return ("1", "1")
        case .arcade: return ("2", "2")
        case .books: return ("3", "3")
        case .stats: return ("4", "4")
        }
    }

    var body: some View {
        let selected = tab == target
        Button {
            onSelect(target)
        } label: {
            Text(target.label)
                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? DS.onFill : DS.muted)
                .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(selected ? DS.ink : (hovered ? DS.hover : .clear))
            )
            .animation(Motion.press, value: tab)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(shortcut.key, modifiers: .command)
        .cursor(.pointingHand)
        .onHover { hovered = $0 }
        .animation(Motion.hover, value: hovered)
        .help("\(target.label) (⌘\(shortcut.num))")
    }
}
