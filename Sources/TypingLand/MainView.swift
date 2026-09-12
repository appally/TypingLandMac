import SwiftUI
import TypingLandCore

/// 主界面：世界地图 / 自由练习 / 成长记录
struct MainView: View {
    @Environment(AppModel.self) private var appModel
    let onSwitchProfile: () -> Void

    enum Tab: String, CaseIterable, Identifiable {
        case map = "世界地图"
        case free = "自由练习"
        case stats = "成长记录"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .map: return "map.fill"
            case .free: return "keyboard"
            case .stats: return "chart.bar.fill"
            }
        }
    }

    @State private var tab: Tab = Tab(rawValue: UserDefaults.standard.string(forKey: "TypingLand.lastTab") ?? "") ?? .map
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
                case .free: FreePracticeView()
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
                    tabPill(t)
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

    private func tabPill(_ t: Tab) -> some View {
        let selected = tab == t
        return Button {
            tab = t
        } label: {
            HStack(spacing: 6) {
                Image(systemName: t.icon)
                    .font(.system(size: 12, weight: .bold))
                Text(t.rawValue)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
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
