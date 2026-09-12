import SwiftUI
import TypingLandCore

/// 设置页面：音效开关 + 键盘布局选择
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedLayout: String
    @State private var soundOn = SoundEngine.shared.isEnabled

    init() {
        _selectedLayout = State(initialValue: UserDefaults.standard.string(forKey: "TypingLand.keyboardLayout") ?? "KeyboardUS")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Duo.dim)
                }
                .buttonStyle(.plain)
                .help("关闭 (Esc)")
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 20)

            VStack(alignment: .leading, spacing: 16) {
                // 音效开关
                Text("音效".uppercased())
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.dim)
                Toggle(isOn: $soundOn) {
                    Text("练习音效（按键反馈、连击升调、通关号角）")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(Duo.text)
                }
                .toggleStyle(.switch)
                .tint(Duo.green)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Duo.snow))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Duo.border, lineWidth: 2))
                .onChange(of: soundOn) { _, on in
                    SoundEngine.shared.isEnabled = on
                    if on { SoundEngine.shared.play(.correct(streak: 6)) }
                }

                // 键盘布局
                Text("键盘布局".uppercased())
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.dim)
                    .padding(.top, 8)

                VStack(spacing: 8) {
                    ForEach(KeyboardLayout.availableLayouts, id: \.self) { layoutName in
                        let displayName = KeyboardLayout.displayNames[layoutName] ?? layoutName
                        let isSelected = selectedLayout == layoutName
                        Button {
                            selectedLayout = layoutName
                            UserDefaults.standard.set(layoutName, forKey: "TypingLand.keyboardLayout")
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? Duo.green : Duo.lockedIcon)
                                    .font(.system(size: 16, weight: .bold))
                                Text(displayName)
                                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Duo.text)
                                Spacer()
                                // 预览：显示主键行字母
                                Text(previewKeys(for: layoutName))
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Duo.dim)
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(isSelected ? Duo.green.opacity(0.1) : Duo.snow)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(isSelected ? Duo.green : Duo.border, lineWidth: 2)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("切换布局后，从下一次练习开始生效")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: 480, alignment: .leading)

            Spacer()
        }
        .background(Duo.bg)
    }

    /// 显示主键行字母预览
    private func previewKeys(for layoutName: String) -> String {
        switch layoutName {
        case "KeyboardUS": return "ASDF JKL;"
        case "KeyboardCOLEMAK": return "ARST NEOF"
        case "KeyboardDVORAK": return "AOE UID HTNS"
        default: return ""
        }
    }
}
