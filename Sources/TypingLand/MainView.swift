import SwiftUI
import TypingLandCore

/// 主界面：课程（世界地图）/ 指法训练 / 背单词 / 成长
struct MainView: View {
    @Environment(AppModel.self) private var appModel
    let onSwitchProfile: () -> Void

    /// Tab 用稳定英文 id 持久化（"TypingLand.lastTab"），显示名与 id 解耦；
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
            case .stats: return "成长"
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

    @State private var tab: Tab = Tab.migrated(rawValue: UserDefaults.standard.string(forKey: "TypingLand.lastTab")) ?? .map
    @State private var soundOn = SoundEngine.shared.isEnabled
    @State private var showSettings = false
    @State private var showProfileMenu = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider().overlay(Theme.card)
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
        .background(Duo.bg.ignoresSafeArea())
        // 记住上次停留的模块，下次启动直达
        .onChange(of: tab) { _, newValue in
            UserDefaults.standard.set(newValue.rawValue, forKey: "TypingLand.lastTab")
        }
        .onAppear {
            // 没有（或无法识别的）停留记录时，按当前档案的学习目标落点；
            // 切换档案同理——每位玩家回到自己的主页面
            if Tab.migrated(rawValue: UserDefaults.standard.string(forKey: "TypingLand.lastTab")) == nil,
               let goal = appModel.current?.learningGoal {
                tab = Tab.defaultTab(for: goal)
            }
            #if DEBUG
            // 诊断钩子：TYPINGLAND_DIAG_PUSH=training 启动落到指法训练 Tab，
            // 配合 TrainingLauncherView 的同名钩子直达练习场（无头截图用）
            if ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_PUSH"] == "training" {
                tab = .training
            }
            // stage/practice 的推入钩子在 WorldMapView 里：先切到地图页签，
            // 否则上次停留页签不是地图时（如背单词）钩子所在视图不在屏上，永远不触发；
            // vocab 的推入钩子在 BookshelfView 里，同理先切到背单词页签
            if let push = ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_PUSH"] {
                if push == "stage" || push == "practice" {
                    tab = .map
                }
                if push == "vocab" {
                    tab = .books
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
                .background(Capsule().fill(p.id == profile.id ? Duo.green.opacity(0.12) : .clear))
            }
            Divider().padding(.vertical, 4)
            Button {
                showProfileMenu = false
                showSettings = true
            } label: {
                Label("设置…", systemImage: "gearshape")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Duo.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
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
        }
        .padding(10)
        .frame(width: 220)
    }

    private var topBar: some View {        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Image(systemName: "keyboard.fill")
                    .foregroundStyle(Duo.green)
                Text("Typing Land".uppercased())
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
            .overlay(Capsule().strokeBorder(Duo.border, lineWidth: 2))

            Spacer()

            // 音效开关
            Button {
                SoundEngine.shared.isEnabled.toggle()
                soundOn = SoundEngine.shared.isEnabled
                if soundOn { SoundEngine.shared.play(.correct(streak: 6)) }
            } label: {
                Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(soundOn ? Duo.green : Duo.lockedIcon)
                    .frame(width: 28, height: 28)   // 与右侧头像菜单等高，垂直对齐
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(soundOn ? "关闭音效" : "开启音效")

            if let profile = appModel.current {
                // macOS 的 Menu 只渲染 label 的第一个 Text（头像/等级胶囊会被吞），
                // 所以用 Button + popover 自绘菜单
                Button {
                    showProfileMenu = true
                } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle().fill(Duo.purple).frame(width: 26, height: 26)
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
                .help("切换玩家 / 设置")
                .popover(isPresented: $showProfileMenu, arrowEdge: .bottom) {
                    profileMenu(profile)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Duo.snow)
        .overlay(alignment: .bottom) { Rectangle().fill(Duo.border).frame(height: 2) }
    }

    /// 背单词 Tab 的待复习角标：生词本里的待复习词数（0 = 不显示）
    private var vocabReviewCount: Int {
        guard let profile = appModel.current else { return 0 }
        return VocabNotebook.mistakes(profile: profile).count
    }

    private func tabPill(_ t: Tab, badge: Int = 0) -> some View {
        let selected = tab == t
        return Button {
            tab = t
        } label: {
            HStack(spacing: 6) {
                Image(systemName: t.icon)
                    .font(.system(size: 12, weight: .bold))
                Text(t.label)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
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
                Capsule().fill(selected ? Duo.green : Duo.snow)
            )
        }
        .buttonStyle(.plain)
    }
}
