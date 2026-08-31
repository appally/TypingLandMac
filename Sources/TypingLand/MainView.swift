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
        .background(Theme.background.ignoresSafeArea())
    }

    private var topBar: some View {
        HStack(spacing: 18) {
            HStack(spacing: 6) {
                Image(systemName: "keyboard")
                    .foregroundStyle(Theme.accent)
                Text("Typing Land")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            }

            Picker("模块", selection: $tab) {
                ForEach(Tab.allCases) { t in
                    Label(t.rawValue, systemImage: t.icon).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 360)

            Spacer()

            // 音效开关
            Button {
                SoundEngine.shared.isEnabled.toggle()
                soundOn = SoundEngine.shared.isEnabled
                // 反馈一下当前状态
                if soundOn { SoundEngine.shared.play(.correct(streak: 6)) }
            } label: {
                Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .foregroundStyle(soundOn ? Theme.accent : Theme.textDim)
            }
            .buttonStyle(.borderless)
            .help(soundOn ? "关闭音效" : "开启音效")

            if let profile = appModel.current {
                Menu {
                    ForEach(appModel.profiles) { p in
                        Button(p.id == profile.id ? "✓ \(p.name)" : p.name) {
                            appModel.select(p.id)
                        }
                    }
                    Divider()
                    Button("管理玩家档案…", action: onSwitchProfile)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.fill")
                        Text(profile.name)
                        Text("Lv.\(LevelCurve.level(forCorrect: profile.totalCorrect))")
                            .foregroundStyle(Theme.accent)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }
}
