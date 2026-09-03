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

    @State private var tab: Tab = .map
    @State private var soundOn = SoundEngine.shared.isEnabled
    @State private var showSettings = false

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
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }

    private var topBar: some View {
        HStack(spacing: 16) {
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
            }
            .buttonStyle(.plain)
            .help(soundOn ? "关闭音效" : "开启音效")

            if let profile = appModel.current {
                Menu {
                    ForEach(appModel.profiles) { p in
                        Button(p.id == profile.id ? "✓ \(p.name)" : p.name) {
                            appModel.select(p.id)
                        }
                    }
                    Divider()
                    Button("设置…") { showSettings = true }
                    Button("管理玩家档案…", action: onSwitchProfile)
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
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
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
