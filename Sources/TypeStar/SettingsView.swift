import SwiftUI
import UniformTypeIdentifiers
import TypeStarCore

/// 设置分组：单页六区块超两屏（窗口固定 620pt），按受众拆 tab
/// ——「通用」影响每天练习，「数据」是低频的家长操作，「关于」几乎只服务于审核
private enum SettingsTab: CaseIterable, Hashable {
    case general
    case data
    case about

    var displayName: String {
        switch self {
        case .general: return "通用"
        case .data: return "数据"
        case .about: return "关于"
        }
    }
}

/// 设置页面：通用（学习目标/音效/键盘布局）· 数据（词库/存档）· 关于
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @State private var tab: SettingsTab = .general
    @State private var selectedLayout: String
    @State private var soundOn = SoundEngine.shared.isEnabled
    @State private var soundVolume = SoundEngine.shared.volume
    @State private var packs: [VocabPackFileInfo] = []
    @State private var builtinPacks: [VocabPackFileInfo] = []
    @State private var packMessage: String?
    @State private var packMessageIsError = false
    /// 存档导出/导入结果反馈
    @State private var archiveMessage: String?
    @State private var archiveMessageIsError = false
    /// 词书明细默认折叠：几十本词书会把设置页撑得很长
    @State private var showingAllPacks = false
    /// 隐私政策外链的家长门（儿童可达的出站链接须过家长验证）
    @State private var showingPrivacyGate = false
    /// 原生 Settings 窗口（⌘,）自带系统标题栏：自绘头部（标题+关闭）只在 sheet 弹出时显示
    private let showsCustomHeader: Bool

    init(showsCustomHeader: Bool = true) {
        _selectedLayout = State(initialValue: AppPreferences.string(forKey: AppPreferences.keyboardLayout) ?? "KeyboardUS")
        self.showsCustomHeader = showsCustomHeader
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsCustomHeader {
                HStack {
                    Text("设置")
                        .font(.system(size: 24, weight: .semibold))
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
            }

            // 分组 tab：居中放置，读作窗口级导航而非某个表单项
            HStack {
                Spacer()
                DuoSegmentedPicker(options: SettingsTab.allCases, selection: $tab) { $0.displayName }
                Spacer()
            }
            .padding(.horizontal, 28)
            .padding(.top, showsCustomHeader ? 0 : 20)
            .padding(.bottom, 18)

            // 各 tab 内容在窗口内基本放得下；ScrollView 兜底（通用 tab 较满、词书列表展开时）
            ScrollView {
                Group {
                    switch tab {
                    case .general: generalSection
                    case .data: dataSection
                    case .about: aboutSection
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 24)
                .frame(maxWidth: 480, alignment: .leading)
                .animation(.easeOut(duration: 0.15), value: tab)
            }
        }
        .background(CourseStyle.canvas)
        .onAppear {
            reloadPacks()
            // 用户可能刚去系统设置下载了增强音色，回来时重挑最优音色并刷新状态
            WordSpeaker.shared.refreshVoice()
        }
    }

    // MARK: - 通用（学习目标 + 音效 + 键盘布局：影响每天练习的设置）

    @ViewBuilder
    private var generalSection: some View {
        // 学习目标（当前档案）：决定启动落点与报告页家长门，功能不隔离。
        // 用竖排单选行而非药丸分段器：上方窗口级 tab 就是同款药丸，再用药丸会被误读成页面切换
        if let profile = appModel.current {
            Text("学习目标 · \(profile.name)".uppercased())
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Duo.dim)
            VStack(spacing: 8) {
                ForEach(LearningGoal.allCases, id: \.self) { goal in
                    let isSelected = profile.learningGoal == goal
                    Button {
                        appModel.setLearningGoal(goal)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isSelected ? Duo.green : Duo.lockedIcon)
                                .font(.system(size: 16, weight: .bold))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(goal.displayName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Duo.text)
                                Text(Self.goalBlurb(goal))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Duo.dim)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(isSelected ? Duo.green.opacity(0.07) : Duo.snow)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(isSelected ? Duo.green.opacity(0.35) : CourseStyle.hairline,
                                              lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .cursor(.pointingHand)
                }
            }
        }

        // 音效（开关 + 音量一体卡：这两件事共同构成「听感」设置）
        Text("音效".uppercased())
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Duo.dim)
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $soundOn) {
                Text("练习音效（按键反馈、连击升调、结算与成就音）")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Duo.text)
            }
            .toggleStyle(.switch)
            .tint(Duo.green)

            HStack(spacing: 12) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Duo.dim)
                Slider(value: $soundVolume, in: 0...1) { editing in
                    // 松手播一声按键音，试听定格后的音量
                    if !editing { SoundEngine.shared.play(.correct(streak: 6)) }
                }
                .tint(Duo.green)
                // 拖动中即时改变听感（onEditingChanged 只在起止时回调，够不着中间）
                .onChange(of: soundVolume) { _, newValue in
                    SoundEngine.shared.volume = newValue
                }
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Duo.dim)
            }
            .disabled(!soundOn)
            .opacity(soundOn ? 1 : 0.4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseCard()
        .onChange(of: soundOn) { _, on in
            SoundEngine.shared.isEnabled = on
            if on { SoundEngine.shared.play(.correct(streak: 6)) }
        }
        Text("听写朗读（🔊/Tab）是题目本身，不受音效开关影响")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Duo.dim)

        // 听写音色状态：enhanced/premium 音色是用户在系统里下载的，App 只能检测 + 引导
        dictationVoiceCard

        // 键盘布局
        Text("键盘布局".uppercased())
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Duo.dim)
            .padding(.top, 8)

        VStack(spacing: 8) {
            ForEach(KeyboardLayout.availableLayouts, id: \.self) { layoutName in
                let displayName = KeyboardLayout.displayNames[layoutName] ?? layoutName
                let isSelected = selectedLayout == layoutName
                Button {
                    selectedLayout = layoutName
                    AppPreferences.set(layoutName, forKey: AppPreferences.keyboardLayout)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isSelected ? Duo.green : Duo.lockedIcon)
                            .font(.system(size: 16, weight: .bold))
                        Text(displayName)
                            .font(.system(size: 14, weight: .semibold))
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
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Duo.dim)
    }

    /// 听写音色卡：enhanced/premium 神经网络音色读听写题明显更自然，但只能由用户
    /// 在系统设置里下载，App 侧只做检测 + 引导（下载音色无需任何权限）
    private var dictationVoiceCard: some View {
        let speaker = WordSpeaker.shared
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: speaker.isEnhancedVoice ? "waveform.badge.checkmark" : "waveform")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(speaker.isEnhancedVoice ? Duo.green : Duo.dim)
                Text(speaker.isEnhancedVoice
                     ? "听写朗读 · \(speaker.voice?.name ?? "增强音色")"
                     : "听写朗读 · 系统基础音色")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Duo.text)
                Spacer()
                if !speaker.isEnhancedVoice {
                    Button("下载增强音色") {
                        if let url = URL(string: "x-apple.systempreferences:") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .cursor(.pointingHand)
                    .help("打开系统设置")
                }
            }
            if !speaker.isEnhancedVoice {
                Text("到 系统设置 → 辅助功能 → 朗读内容 → 系统声音 → 管理声音，下载带「增强」标记的英语音色（如 Ava、Samantha），听写题会读得更清晰自然。下载完成后回到设置页即自动切换。")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Duo.dim)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(CourseStyle.hairline, lineWidth: 1))
        .padding(.top, 4)
    }

    // MARK: - 数据（词库 + 存档备份：低频的家长操作）

    @ViewBuilder
    private var dataSection: some View {
        // 词库管理（词书馆的数据源：App Support 下的词包文件）
        Text("词库".uppercased())
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Duo.dim)
        VStack(alignment: .leading, spacing: 8) {
            if packs.isEmpty {
                Text(builtinPacks.isEmpty
                     ? "还没有安装词书。点击下方「导入词包文件」即可，书架立即生效。"
                     : "书架已内置 \(builtinPacks.count) 本原创词书，导入词包 .json 可继续扩充，立即生效。")
                    .font(.system(size: 12, weight: .medium))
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
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Duo.text)
                        Spacer()
                        Text(showingAllPacks ? "收起" : "管理")
                            .font(.system(size: 12, weight: .semibold))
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
                            ForEach(builtinPacks, id: \.url) { pack in
                                packRow(pack)
                            }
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
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(DuoSecondaryButtonStyle())
                .frame(width: 190)
                if let packMessage {
                    Text(packMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(packMessageIsError ? Duo.red : Duo.green)
                        .lineLimit(2)
                }
            }
            Text("词书数据只保存在本机（第三方版权内容，仅限私人学习），不随应用分发。")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Duo.dim)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseCard()

        // 存档备份：数据自主权的底线能力（换机/防丢，全部玩家一起打包）
        Text("存档".uppercased())
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Duo.dim)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    exportArchive()
                } label: {
                    Label("导出存档…", systemImage: "square.and.arrow.up")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(DuoSecondaryButtonStyle())
                .frame(width: 160)
                Button {
                    importArchive()
                } label: {
                    Label("导入存档…", systemImage: "square.and.arrow.down")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(DuoSecondaryButtonStyle())
                .frame(width: 160)
            }
            if let archiveMessage {
                Text(archiveMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(archiveMessageIsError ? Duo.red : Duo.green)
                    .lineLimit(2)
            }
            Text("导出所有玩家的完整进度为 .json 备份文件；导入时与现有进度合并（同名档案取并集）。")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Duo.dim)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseCard()
    }

    // MARK: - 关于（版本 + 隐私：审核要求应用内可触达隐私声明；URL 在 Info.plist 配置）

    @ViewBuilder
    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("打字星球 TypeStar for Mac")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Duo.text)
                Spacer()
                Text("v\(Self.version)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Duo.dim)
            }
            Text("完全离线：无网络、无追踪、不收集任何数据；练习进度只保存在本机。")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Duo.dim)
            if Self.privacyPolicyURL != nil {
                // 出站链接过家长门：避免儿童一键离开应用（儿童类目审核惯例）
                Button {
                    showingPrivacyGate = true
                } label: {
                    Text("隐私政策…")
                        .font(.system(size: 12, weight: .semibold))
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
        .courseCard()
    }

    /// 各学习目标的效果说明（对应启动落点 + 报告页家长门两条真实行为）
    private static func goalBlurb(_ goal: LearningGoal) -> String {
        switch goal {
        case .typing: return "启动落在「课程」地图；报告页需家长门解锁（儿童档案）"
        case .vocab: return "启动落在「背单词」书架；报告页本人直达"
        case .speed: return "启动落在「指法训练」；报告页本人直达"
        }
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

    /// 摘要行文案："已安装 47 本词书（含内置 3 本）· 导入共 27 MB"（有无法识别的包时追加警示）
    private var summaryText: String {
        let unreadable = packs.filter { !$0.isReadable }.count
        let bytes = packs.reduce(0) { $0 + (fileBytes($1.url) ?? 0) }
        var text = "已安装 \(builtinPacks.count + packs.count) 本词书（含内置 \(builtinPacks.count) 本）"
        if bytes > 0 { text += " · 导入共 \(byteText(bytes))" }
        if unreadable > 0 {
            text += " · \(unreadable) 个无法识别"
        }
        return text
    }

    private func packRow(_ pack: VocabPackFileInfo) -> some View {
        HStack(spacing: 10) {
            Image(systemName: !pack.isReadable ? "exclamationmark.triangle.fill"
                  : pack.isBuiltin ? "sparkles" : "text.book.closed.fill")
                .foregroundStyle(!pack.isReadable ? Duo.orange : pack.isBuiltin ? Duo.green : Duo.blue)
                .font(.system(size: 14))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(pack.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Duo.text)
                    .lineLimit(1)
                Text(pack.isBuiltin
                     ? "内置原创词书 · 随应用提供"
                     : "\(pack.url.lastPathComponent) · \(fileSize(pack.url))\(pack.isReadable ? "" : " · 无法识别")")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Duo.dim)
                    .lineLimit(1)
            }
            Spacer()
            if pack.isBuiltin {
                Text("内置")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Duo.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Duo.green.opacity(0.12)))
            } else {
                Button {
                    removePack(pack)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Duo.red)
                }
                .buttonStyle(DuoIconButtonStyle(size: 26))
                .cursor(.pointingHand)
                .help("移除词书（练习进度保留）")
            }
        }
        .padding(.vertical, 3)
    }

    private func reloadPacks() {
        builtinPacks = CurriculumStore.builtinPackInfos()
        packs = CurriculumStore.installedPacks(in: packsDir)
    }

    private func importPack() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "选择词包 .json 文件（支持多选）"
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        guard !urls.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: packsDir, withIntermediateDirectories: true)
            var importedCount = 0
            var skipped: [String] = []
            for url in urls {
                let dest = packsDir.appendingPathComponent(url.lastPathComponent)
                if FileManager.default.fileExists(atPath: dest.path) {
                    skipped.append(url.lastPathComponent)
                    continue
                }
                try FileManager.default.copyItem(at: url, to: dest)
                importedCount += 1
            }
            appModel.reloadCurriculum()
            reloadPacks()
            if importedCount > 0 && skipped.isEmpty {
                packMessageIsError = false
                packMessage = importedCount == 1 ? "已导入，立即生效。" : "成功导入 \(importedCount) 本词书，立即生效。"
            } else if importedCount > 0 && !skipped.isEmpty {
                packMessageIsError = false
                packMessage = "导入 \(importedCount) 本，跳过已存在 \(skipped.count) 本。"
            } else {
                packMessageIsError = true
                packMessage = "所选词书已存在（\(skipped.first ?? "") 等），未导入新词书。"
            }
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
        panel.nameFieldStringValue = "typestar-archive.json"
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

    /// 隐私政策链接：Info.plist 的 TypeStarPrivacyPolicyURL，留空则不显示入口
    private static var privacyPolicyURL: URL? {
        guard let s = Bundle.main.infoDictionary?["TypeStarPrivacyPolicyURL"] as? String,
              !s.isEmpty, let url = URL(string: s) else { return nil }
        return url
    }
}
