import SwiftUI
import TypeStarCore

/// 主界面：课程（世界地图）/ 指法训练 / 背单词 / 成长
struct MainView: View {
    @Environment(AppModel.self) private var appModel
    let onSwitchProfile: () -> Void

    /// Tab 用稳定英文 id 持久化（AppPreferences.lastTab），显示名与 id 解耦；
    /// 旧版直接存中文名，migrated(rawValue:) 做一次性迁移
    enum Tab: String, CaseIterable, Identifiable {
        case map = "map"
        case training = "training"
        case books = "books"
        case stats = "stats"
        var id: String { rawValue }

        var label: String {
            switch self {
            case .map: return "课程"
            case .training: return "指法训练"
            case .books: return "背单词"
            case .stats: return "小星"
            }
        }

        var icon: String {
            switch self {
            case .map: return "map.fill"
            case .training: return "keyboard"
            case .books: return "books.vertical.fill"
            case .stats: return "chart.bar.fill"
            }
        }

        /// 旧版中文 rawValue → 新 id（无法识别返回 nil，调用方按档案学习目标落点）
        static func migrated(rawValue: String?) -> Tab? {
            if let tab = Tab(rawValue: rawValue ?? "") { return tab }
            switch rawValue {
            case "世界地图": return .map
            case "自由练习": return .training
            case "词书馆": return .books
            case "成长记录": return .stats
            default: return nil
            }
        }

        /// 学习目标 → 启动落点（功能不隔离，只定默认页面）
        static func defaultTab(for goal: LearningGoal) -> Tab {
            switch goal {
            case .typing: return .map
            case .vocab: return .books
            case .speed: return .training
            }
        }
    }

    @State private var tab: Tab = Tab.migrated(rawValue: AppPreferences.string(forKey: AppPreferences.lastTab)) ?? .map
    @State private var soundOn = SoundEngine.shared.isEnabled
    @State private var showSettings = false
    @State private var showProfileMenu = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch tab {
                case .map: WorldMapView()
                case .training: TrainingLauncherView()
                case .books: BookshelfView()
                case .stats: StatsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            // 诊断钩子：TYPESTAR_DIAG_SETTINGS=1 启动即弹设置页（无头验证通用 tab 布局用）
            if ProcessInfo.processInfo.environment[AppDiagnostics.diagSettings] == "1" {
                showSettings = true
            }
            // 诊断钩子：TYPESTAR_DIAG_TAB=<map|training|books|stats> 直接落到目标 Tab 查看主界面
            if let diagTab = ProcessInfo.processInfo.environment[AppDiagnostics.diagTab],
               let target = Tab(rawValue: diagTab) {
                tab = target
            }
            // 诊断钩子：TYPESTAR_DIAG_PUSH=training 启动落到指法训练 Tab，
            // 配合 TrainingLauncherView 的同名钩子直达练习场（无头截图用）
            if ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "training" {
                tab = .training
            }
            // practice 的推入钩子在 WorldMapView 里：先切到地图页签，
            // 否则上次停留页签不是地图时（如背单词）钩子所在视图不在屏上，永远不触发；
            // vocab 的推入钩子在 BookshelfView 里，同理先切到背单词页签
            if let push = ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] {
                if push == "practice" {
                    tab = .map
                }
                if push == "vocab" {
                    tab = .books
                }
                if push == "report" || push == "stats" {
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
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        // 设置页里可能改了音效，回来时同步顶栏图标
        .onChange(of: showSettings) { _, showing in
            if !showing { soundOn = SoundEngine.shared.isEnabled }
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
                            .font(.system(size: 13, weight: p.id == profile.id ? .heavy : .medium, design: .rounded))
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
                .background(Capsule().fill(p.id == profile.id ? Duo.green.opacity(0.12) : .clear))
            }
            Divider().padding(.vertical, 4)
            Button {
                showProfileMenu = false
                showSettings = true
            } label: {
                HStack {
                    Label("设置…", systemImage: "gearshape")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Duo.text)
                    Spacer()
                    Text("⌘,")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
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
                    .font(.system(size: 13, weight: .medium, design: .rounded))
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

    private var topBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                BrandPlanetView()
                    .frame(width: 24, height: 24)
                Text("打字星球")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.green)
            }

            // 药丸式模块切换
            HStack(spacing: 8) {
                ForEach(Tab.allCases) { t in
                    tabPill(t, badge: t == .books ? vocabReviewCount : 0)
                }
            }
            .padding(4)
            .background(Capsule().fill(Duo.snow))
            .overlay(Capsule().strokeBorder(CourseStyle.hairline, lineWidth: 1))

            Spacer()

            // 音效开关（悬停出浅灰圆底，与其他可点元素同一套指针反馈）
            SoundToggleButton(isOn: soundOn) {
                SoundEngine.shared.isEnabled.toggle()
                soundOn = SoundEngine.shared.isEnabled
                if soundOn { SoundEngine.shared.play(.correct(streak: 6)) }
            }

            if let profile = appModel.current {
                // macOS 的 Menu 只渲染 label 的第一个 Text（头像/等级胶囊会被吞），
                // 所以用 Button + popover 自绘菜单
                let avatar = Duo.avatarColor(profile.name)
                Button {
                    showProfileMenu = true
                } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle().fill(avatar.color).frame(width: 26, height: 26)
                            Text(String(profile.name.prefix(1)).uppercased())
                                .font(.system(size: 13, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        Text(profile.name)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Duo.text)
                        Text("LV \(LevelCurve.level(forCorrect: profile.totalCorrect))")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.text)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Duo.yellow))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Duo.dim)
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
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(Duo.snow)
            .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 2)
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
            .animation(.easeOut(duration: 0.12), value: hovered)
            .help(isOn ? "关闭音效" : "开启音效")
        }
    }

    /// 背单词 Tab 的待复习角标：FSRS 复习队列（到期词 + 生词，0 = 不显示）
    private var vocabReviewCount: Int {
        guard let profile = appModel.current else { return 0 }
        return VocabNotebook.reviewCount(profile: profile)
    }

    private func tabShortcutKey(_ t: Tab) -> (key: KeyEquivalent, num: String) {
        switch t {
        case .map: return ("1", "1")
        case .training: return ("2", "2")
        case .books: return ("3", "3")
        case .stats: return ("4", "4")
        }
    }

    private func tabPill(_ t: Tab, badge: Int = 0) -> some View {
        TabPill(tab: tab, target: t, badge: badge) { newTab in
            if newTab == tab {
                appModel.popToRoot(tab: newTab.rawValue)
            } else {
                self.tab = newTab
            }
        }
    }
}

/// 顶栏模块切换药丸：选中实心绿，悬停浅灰底（桌面端指针反馈）
private struct TabPill: View {
    let tab: MainView.Tab
    let target: MainView.Tab
    let badge: Int
    let onSelect: (MainView.Tab) -> Void

    @State private var hovered = false

    private var shortcut: (key: KeyEquivalent, num: String) {
        switch target {
        case .map: return ("1", "1")
        case .training: return ("2", "2")
        case .books: return ("3", "3")
        case .stats: return ("4", "4")
        }
    }

    var body: some View {
        let selected = tab == target
        Button {
            onSelect(target)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: target.icon)
                    .font(.system(size: 12, weight: .bold))
                Text(target.label)
                    .font(.system(size: 13, weight: .semibold))
                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Duo.red))
                }
            }
            .foregroundStyle(selected ? .white : Duo.dim)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                ZStack {
                    if selected {
                        // 选中药丸 = 2.5D 小按键：顶面 + 3px 侧壁
                        Capsule().fill(Star.aurora.darkened(0.30)).offset(y: 3)
                        Capsule().fill(Star.aurora)
                    } else {
                        Capsule().fill(hovered ? Duo.border.opacity(0.45) : Duo.snow)
                    }
                }
            )
            .animation(.spring(response: 0.16, dampingFraction: 0.75), value: tab)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(shortcut.key, modifiers: .command)
        .cursor(.pointingHand)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .help("\(target.label) (⌘\(shortcut.num))")
    }
}
