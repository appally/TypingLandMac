import SwiftUI
import UniformTypeIdentifiers
import TypingLandCore

/// 设置页面：音效开关 + 键盘布局选择 + 词库管理
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @State private var selectedLayout: String
    @State private var soundOn = SoundEngine.shared.isEnabled
    @State private var packs: [VocabPackFileInfo] = []
    @State private var packMessage: String?
    @State private var packMessageIsError = false
    /// 存档导出/导入结果反馈
    @State private var archiveMessage: String?
    @State private var archiveMessageIsError = false
    /// 词书明细默认折叠：几十本词书会把设置页撑得很长
    @State private var showingAllPacks = false
    /// 隐私政策外链的家长门（儿童可达的出站链接须过家长验证）
    @State private var showingPrivacyGate = false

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
                .keyboardShortcut(.cancelAction)
                .help("关闭 (Esc)")
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 20)

            // 设置窗口高度固定，内容（尤其展开后的词书列表）比窗口高：整体可滚动
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                // 学习目标（当前档案）：决定启动落点与报告页家长门，功能不隔离
                if let profile = appModel.current {
                    Text("学习目标 · \(profile.name)".uppercased())
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(Duo.dim)
                    Picker("学习目标", selection: Binding(
                        get: { profile.learningGoal },
                        set: { appModel.setLearningGoal($0) })) {
                        ForEach(LearningGoal.allCases, id: \.self) { goal in
                            Text(goal.displayName).tag(goal)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text("决定启动时落在哪个页面；「学打字」档案的报告页需要家长门解锁")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                }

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
                    .padding(.bottom, 8)

                // 词库管理（词书馆的数据源：App Support 下的词包文件）
                Text("词库".uppercased())
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.dim)
                VStack(alignment: .leading, spacing: 8) {
                    if packs.isEmpty {
                        Text("还没有安装词书。点击下方「导入词包文件」即可，书架立即生效。")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Duo.dim)
                    } else {
                        // 摘要行：默认只显示汇总，展开才列出全部词书（几十本不撑爆设置页）
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { showingAllPacks.toggle() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "text.book.closed.fill")
                                    .foregroundStyle(Duo.blue)
                                    .font(.system(size: 14))
                                Text(summaryText)
                                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Duo.text)
                                Spacer()
                                Text(showingAllPacks ? "收起" : "管理")
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Duo.blue)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Duo.blue)
                                    .rotationEffect(.degrees(showingAllPacks ? 180 : 0))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showingAllPacks {
                            ScrollView {
                                VStack(spacing: 2) {
                                    ForEach(packs, id: \.url) { pack in
                                        packRow(pack)
                                    }
                                }
                            }
                            .frame(maxHeight: 280)
                            .padding(.horizontal, 2)
                        }
                    }
                    HStack(spacing: 12) {
                        Button {
                            importPack()
                        } label: {
                            Label("导入词包文件…", systemImage: "square.and.arrow.down")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                        }
                        .buttonStyle(.bordered)
                        if let packMessage {
                            Text(packMessage)
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(packMessageIsError ? Duo.red : Duo.green)
                                .lineLimit(2)
                        }
                    }
                    Text("词书数据只保存在本机（第三方版权内容，仅限私人学习），不随应用分发。")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Duo.snow))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Duo.border, lineWidth: 2))

                // 存档备份：数据自主权的底线能力（换机/防丢，全部玩家一起打包）
                Text("存档".uppercased())
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.dim)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Button {
                            exportArchive()
                        } label: {
                            Label("导出存档…", systemImage: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                        }
                        .buttonStyle(.bordered)
                        Button {
                            importArchive()
                        } label: {
                            Label("导入存档…", systemImage: "square.and.arrow.down")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                        }
                        .buttonStyle(.bordered)
                    }
                    if let archiveMessage {
                        Text(archiveMessage)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(archiveMessageIsError ? Duo.red : Duo.green)
                            .lineLimit(2)
                    }
                    Text("导出所有玩家的完整进度为 .json 备份文件；导入时与现有进度合并（同名档案取并集）。")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Duo.snow))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Duo.border, lineWidth: 2))

                // 关于 / 隐私：审核要求应用内可触达隐私声明；URL 在 Info.plist 配置
                Text("关于".uppercased())
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.dim)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Typing Land for Mac")
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.text)
                        Spacer()
                        Text("v\(Self.version)")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Duo.dim)
                    }
                    Text("完全离线：无网络、无追踪、不收集任何数据；练习进度只保存在本机。")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                    if Self.privacyPolicyURL != nil {
                        // 出站链接过家长门：避免儿童一键离开应用（儿童类目审核惯例）
                        Button {
                            showingPrivacyGate = true
                        } label: {
                            Text("隐私政策…")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                                .foregroundStyle(Duo.blue)
                        }
                        .buttonStyle(.plain)
                        .sheet(isPresented: $showingPrivacyGate) {
                            if let url = Self.privacyPolicyURL {
                                ParentGateSheet(purpose: "打开浏览器查看隐私政策（将离开应用）") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Duo.snow))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Duo.border, lineWidth: 2))
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 24)
                .frame(maxWidth: 480, alignment: .leading)
            }
        }
        .background(Duo.bg)
        .onAppear { reloadPacks() }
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

    // MARK: 词库管理

    private var packsDir: URL { CurriculumStore.defaultVocabPacksDirectory() }

    /// 摘要行文案："已安装 44 本词书 · 共 27 MB"（有无法识别的包时追加警示）
    private var summaryText: String {
        let unreadable = packs.filter { !$0.isReadable }.count
        let bytes = packs.reduce(0) { $0 + (fileBytes($1.url) ?? 0) }
        var text = "已安装 \(packs.count) 本词书 · 共 \(byteText(bytes))"
        if unreadable > 0 {
            text += " · \(unreadable) 个无法识别"
        }
        return text
    }

    private func packRow(_ pack: VocabPackFileInfo) -> some View {
        HStack(spacing: 10) {
            Image(systemName: pack.isReadable ? "text.book.closed.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(pack.isReadable ? Duo.blue : Duo.orange)
                .font(.system(size: 14))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(pack.name)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                    .lineLimit(1)
                Text("\(pack.url.lastPathComponent) · \(fileSize(pack.url))\(pack.isReadable ? "" : " · 无法识别")")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                removePack(pack)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Duo.red)
            }
            .buttonStyle(.plain)
            .help("移除词书（练习进度保留）")
        }
        .padding(.vertical, 3)
    }

    private func reloadPacks() {
        packs = CurriculumStore.installedPacks(in: packsDir)
    }

    private func importPack() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选择词包 .json 文件"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try FileManager.default.createDirectory(at: packsDir, withIntermediateDirectories: true)
            let dest = packsDir.appendingPathComponent(url.lastPathComponent)
            if FileManager.default.fileExists(atPath: dest.path) {
                packMessage = "已存在同名词包「\(url.lastPathComponent)」，先移除再导入。"
                return
            }
            try FileManager.default.copyItem(at: url, to: dest)
            appModel.reloadCurriculum()
            reloadPacks()
            packMessageIsError = false
            packMessage = "已导入，立即生效。"
        } catch {
            packMessageIsError = true
            packMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    private func removePack(_ pack: VocabPackFileInfo) {
        do {
            try CurriculumStore.removePack(at: pack.url)
            appModel.reloadCurriculum()
            reloadPacks()
            packMessageIsError = false
            packMessage = "已移除「\(pack.name)」。"
        } catch {
            packMessageIsError = true
            packMessage = "移除失败：\(error.localizedDescription)"
        }
    }

    // MARK: 存档备份（全部玩家进度 → 单个 .json）

    private func exportArchive() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "typingland-archive.json"
        panel.message = "导出全部玩家的完整进度备份"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try appModel.exportData().write(to: url, options: .atomic)
            archiveMessageIsError = false
            archiveMessage = "已导出到 \(url.lastPathComponent)"
        } catch {
            archiveMessageIsError = true
            archiveMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func importArchive() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选择此前导出的存档 .json（与现有进度合并）"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            try appModel.importData(from: data, merge: true)
            archiveMessageIsError = false
            archiveMessage = "已导入「\(url.lastPathComponent)」（合并模式）"
        } catch {
            archiveMessageIsError = true
            archiveMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    private func fileBytes(_ url: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int64
    }

    private func byteText(_ bytes: Int64) -> String {
        bytes >= 1_048_576 ? "\(bytes / 1_048_576) MB" : "\(max(bytes / 1024, 1)) KB"
    }

    private func fileSize(_ url: URL) -> String {
        byteText(fileBytes(url) ?? 0)
    }

    // MARK: 关于信息（来自 Info.plist；swift run 开发态走兜底值）

    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"

    /// 隐私政策链接：Info.plist 的 TypingLandPrivacyPolicyURL，留空则不显示入口
    private static var privacyPolicyURL: URL? {
        guard let s = Bundle.main.infoDictionary?["TypingLandPrivacyPolicyURL"] as? String,
              !s.isEmpty, let url = URL(string: s) else { return nil }
        return url
    }
}
