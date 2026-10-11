import SwiftUI
import UniformTypeIdentifiers
import TypeStarCore

/// 设置分组：四档按「改动影响谁」拆——「学习」是当前玩家的目标/受众/兴趣档案，
/// 「通用」是这台 Mac 的观感与听感（全家共享、与档案无关），「数据」是低频的
/// 家长操作，「关于」几乎只服务于审核。窗口 620pt 下学习/通用各自单屏放得下：
/// 低频子项（兴趣档案/击键音色/键盘布局）收进展开行，不再全部平铺。
/// 模块内可见：家长专区（ParentZoneSheet）按用途直达对应分组。
enum SettingsTab: String, CaseIterable, Hashable {
    case learning
    case general
    case data
    case about

    var displayName: String {
        switch self {
        case .learning: return "学习"
        case .general: return "通用"
        case .data: return "数据"
        case .about: return "关于"
        }
    }
}

/// 设置页面：学习（当前档案的目标/受众/兴趣）· 通用（这台 Mac 的外观/音效/键盘）
/// · 数据（词库/存档）· 关于
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @State private var tab: SettingsTab
    @State private var selectedLayout: String
    @State private var soundOn = SoundEngine.shared.isEnabled
    @State private var soundVolume = SoundEngine.shared.volume
    @State private var soundTimbre = SoundEngine.shared.timbre
    @State private var appearance = AppAppearance.stored
    @State private var restReminderOn = AppPreferences.bool(forKey: AppPreferences.restReminder) ?? true
    @State private var aiSentencesOn = AppPreferences.bool(forKey: AppPreferences.aiSentencesEnabled) ?? false
    @State private var interestName = ""
    @State private var interestPet = ""
    @State private var interestHobby = ""
    @State private var interestFavorite = ""
    @State private var packs: [VocabPackFileInfo] = []
    /// 待确认移除的词书（非 nil 时弹确认框）
    @State private var pendingRemovePack: VocabPackFileInfo?
    @State private var builtinPacks: [VocabPackFileInfo] = []
    @State private var packMessage: String?
    @State private var packMessageIsError = false
    /// 文库馆（导入的整本书）：LibraryPacks 目录下的包文件
    @State private var libraryPacks: [VocabPackFileInfo] = []
    @State private var libraryMessage: String?
    @State private var libraryMessageIsError = false
    /// 存档导出/导入结果反馈
    @State private var archiveMessage: String?
    @State private var archiveMessageIsError = false
    /// 练习记录导出（CSV）结果反馈：低频家长操作，原沉在成长页底，归数据 Tab
    @State private var historyMessage: String?
    @State private var historyMessageIsError = false
    /// 词书明细默认折叠：几十本词书会把设置页撑得很长
    @State private var showingAllPacks = false
    /// 兴趣档案编辑器（学习 tab）：家长一次性填写的低频项，默认折叠成一行状态
    @State private var showingInterestEditor = false
    /// 击键音色（通用 tab）：选一次就不再动的低频偏好，默认折叠
    @State private var showingTimbrePicker = false
    /// 键盘布局（通用 tab）：装机时定一次，默认折叠
    @State private var showingLayoutPicker = false
    /// 隐私政策外链的家长门（儿童可达的出站链接须过家长验证）
    @State private var showingPrivacyGate = false
    /// 档案切到「大人」的家长门：关闭分享确认是家长级决定，孩子不能独自切换
    @State private var showingAudienceGate = false
    /// 原生 Settings 窗口（⌘,）自带系统标题栏：自绘头部（标题+关闭）只在 sheet 弹出时显示
    private let showsCustomHeader: Bool
    /// 打开时落定的分组（家长专区「数据与词库」直达 data；默认 general）
    private let initialTab: SettingsTab

    init(showsCustomHeader: Bool = true, initialTab: SettingsTab = .general) {
        _selectedLayout = State(initialValue: AppPreferences.string(forKey: AppPreferences.keyboardLayout) ?? "KeyboardUS")
        self.showsCustomHeader = showsCustomHeader
        self.initialTab = initialTab
        _tab = State(initialValue: initialTab)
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
                    .accessibilityLabel("关闭设置")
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
                    case .learning: learningSection
                    case .general: generalSection
                    case .data: dataSection
                    case .about: aboutSection
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 24)
                .frame(maxWidth: 480, alignment: .leading)
                .animation(Motion.smooth, value: tab)
            }
        }
        .background(CourseStyle.canvas)
        // 破坏性确认统一走 Zen 纸墨弹窗（此前系统 confirmationDialog 银灰样式脱节）
        .overlay {
            ZenConfirmDialog(
                copy: {
                    ZenConfirmDialog.Copy(
                        title: "移除词书「\(pendingRemovePack?.name ?? "")」？",
                        message: "练习进度与生词本记录会保留；需要时可重新导入同一文件。",
                        confirmTitle: "移除（词书文件将被删除）")
                },
                onConfirm: { if let pack = pendingRemovePack { removePack(pack) } },
                onCancel: {},
                isPresented: Binding(get: { pendingRemovePack != nil },
                                     set: { if !$0 { pendingRemovePack = nil } }))
        }
        .sheet(isPresented: $showingAudienceGate) {
            ParentGateSheet(purpose: "将当前档案设为「大人的档案」（关闭分享成绩的家长确认）") {
                appModel.setAudience(.adult)
            }
        }
        .onAppear {
            reloadPacks()
            // 用户可能刚去系统设置下载了增强音色，回来时重挑最优音色并刷新状态
            WordSpeaker.shared.refreshVoice()
        }
    }

    // MARK: - 学习（当前档案：目标 / 受众 / 兴趣——改的是「这个玩家」）

    @ViewBuilder
    private var learningSection: some View {
        if let profile = appModel.current {
            sectionLabel("学习目标 · \(profile.name)")
            // 行式单选而非药丸分段器：上方窗口级 tab 就是药丸，再用会被误读成页面切换
            rowsCard {
                ForEach(LearningGoal.allCases, id: \.self) { goal in
                    if goal != LearningGoal.allCases.first { rowDivider }
                    optionRow(goal.displayName,
                              note: Self.goalBlurb(goal),
                              isSelected: profile.learningGoal == goal) {
                        appModel.setLearningGoal(goal)
                    }
                }
            }

            sectionLabel("档案详情 · \(profile.name)")
            rowsCard {
                audienceRow(profile)
                rowDivider
                gradeRow(profile)
                rowDivider
                interestRow
                if showingInterestEditor {
                    interestEditor
                }
                rowDivider
                aiSentencesRow
            }
            // 进入分组 / 切换档案时把已保存的兴趣档案回填进编辑框
            .onAppear { loadInterests() }
            .onChange(of: appModel.current?.id) { _, _ in loadInterests() }
        } else {
            // 原生 Settings 窗口（⌘,）可以在未选档案时打开：学习设置无从谈起
            Text("先在主页创建或选择一个玩家档案，这里才会出现它的学习设置。")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Duo.dim)
        }
    }

    /// 档案受众行：受众是儿童保护（分享卡家长门）的判定依据，与学习意图解耦；
    /// 切到成人 = 关闭家长确认，属家长级决定，须过家长门
    private func audienceRow(_ profile: PlayerProfile) -> some View {
        rowShell {
            rowTitles("档案受众",
                      profile.audience == .child
                      ? "分享成绩卡需家长确认；周报按年级锚定达标线"
                      : "全功能直达；若这是孩子在用的档案，请改回「孩子」")
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                ForEach(Audience.allCases, id: \.self) { audience in
                    miniPill(audience == .child ? "孩子" : "大人",
                             isSelected: profile.audience == audience,
                             tint: Duo.green) {
                        if audience == .adult && profile.audience == .child {
                            showingAudienceGate = true
                        } else {
                            appModel.setAudience(audience)
                        }
                    }
                }
            }
        }
    }

    /// 年级行：周报达标线的锚点。Menu 收纳 1-12 + 不设置（行内塞不下两排快选药丸）
    private func gradeRow(_ profile: PlayerProfile) -> some View {
        rowShell {
            rowTitles("年级", "家长周报达标线的锚点")
            Spacer(minLength: 12)
            Menu {
                Button("不设置") { appModel.setGrade(nil) }
                ForEach(1...12, id: \.self) { grade in
                    Button("\(grade) 年级") { appModel.setGrade(grade) }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "graduationcap.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(profile.grade.map { "\($0) 年级" } ?? "未设置")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                }
                .foregroundStyle(Duo.blue)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    /// 兴趣档案行：默认折叠成一行状态（填没填一眼可见），展开才是四个字段——
    /// 家长一次性填写的低频项不再常驻占位
    private var interestRow: some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) { showingInterestEditor.toggle() }
        } label: {
            rowShell {
                rowTitles("兴趣档案",
                          interestFilledCount == 0
                          ? "AI 例句的个人素材 · 未填写"
                          : "AI 例句的个人素材 · 已填 \(interestFilledCount) 项")
                Spacer(minLength: 12)
                Text(showingInterestEditor ? "收起" : "填写")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Duo.blue)
                chevron(expanded: showingInterestEditor)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHover()
    }

    /// 兴趣档案编辑器：字段是英语短语——它们要被孩子打出来。
    /// 例句有个人语境的锚点更牢固（自我参照效应）
    private var interestEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("填几句孩子的世界（用英文，孩子要打出来）。词书的例句会优先用这些信息改写——「妹妹的猫认识 apple」比通用例句好记得多。")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Duo.dim)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                GridRow {
                    interestLabel("名字", "如 lily")
                    TextField("lily", text: $interestName)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    interestLabel("宠物", "如 a cat named mango")
                    TextField("a cat named mango", text: $interestPet)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    interestLabel("爱好", "如 playing soccer")
                    TextField("playing soccer", text: $interestHobby)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    interestLabel("喜欢的说法", "如 very cool")
                    TextField("very cool", text: $interestFavorite)
                        .textFieldStyle(.roundedBorder)
                }
            }
            Button("保存兴趣档案") { saveInterests() }
                .buttonStyle(DuoSecondaryButtonStyle())
                .frame(width: 150)
                .disabled(!interestsDirty)
                .help(interestsDirty ? "保存后例句立即采用新素材" : "与已保存的内容一致，无需保存")
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    /// AI 例句行：与兴趣档案解耦的独立开关——它管「例句怎么生成」，
    /// 兴趣档案管「素材是什么」，挤在同一张卡里会被误读成一件事
    private var aiSentencesRow: some View {
        rowShell {
            rowTitles("AI 增强例句（实验）", "需要 Apple Intelligence；关闭时用本地模板句")
            Spacer(minLength: 12)
            Toggle("AI 增强例句", isOn: $aiSentencesOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Cosmos.aiViolet)
        }
        .onChange(of: aiSentencesOn) { _, on in
            AppPreferences.set(on, forKey: AppPreferences.aiSentencesEnabled)
        }
    }

    // MARK: - 通用（这台 Mac：外观 / 听感 / 输入——与档案无关，全家共享）

    @ViewBuilder
    private var generalSection: some View {
        sectionLabel("这台 Mac · 全家共享")
        rowsCard {
            appearanceRow
            rowDivider
            soundRow
            if soundOn {
                rowDivider
                volumeRow
            }
            rowDivider
            timbreRow
            if showingTimbrePicker {
                timbrePicker
            }
            rowDivider
            dictationRow
            if !WordSpeaker.shared.isEnhancedVoice {
                dictationHint
            }
            rowDivider
            layoutRow
            if showingLayoutPicker {
                layoutPicker
            }
            rowDivider
            restReminderRow
        }
    }

    /// 外观行：纸面 = 暖纸白；星空 = 暖炭黑夜空；物件色（书封/诗笺/吉祥物）不随
    /// 外观翻转——夜空里的纸墨。选中态 tint + 墨字而非实心反转：DS.ink 在星空下
    /// 是浅色，实心填充白字会浅底浅字（视觉验收曾判 ~1.2:1 不可读）
    private var appearanceRow: some View {
        rowShell {
            rowTitles("外观", "星空 = 暖炭黑夜空，练习更沉浸")
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                ForEach(AppAppearance.allCases) { mode in
                    miniPill(mode.displayName,
                             isSelected: appearance == mode,
                             tint: DS.ink) {
                        appearance = mode
                        applyAppearance(mode)
                    }
                }
            }
        }
    }

    private var soundRow: some View {
        rowShell {
            // 听写朗读（🔊/Tab）是题目本身——这条澄清从独立脚注行并入副标题
            rowTitles("练习音效", "按键反馈、连击升调、结算音；听写朗读不受此开关影响")
            Spacer(minLength: 12)
            Toggle("练习音效", isOn: $soundOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Duo.green)
        }
        .onChange(of: soundOn) { _, on in
            SoundEngine.shared.isEnabled = on
            if on { SoundEngine.shared.play(.correct(streak: 6)) }
        }
    }

    private var volumeRow: some View {
        rowShell {
            rowTitles("音量")
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Duo.dim)
                Slider(value: $soundVolume, in: 0...1) { editing in
                    // 松手播一声按键音，试听定格后的音量
                    if !editing { SoundEngine.shared.play(.correct(streak: 6)) }
                }
                .tint(Duo.green)
                .frame(width: 170)
                // 拖动中即时改变听感（onEditingChanged 只在起止时回调，够不着中间）
                .onChange(of: soundVolume) { _, newValue in
                    SoundEngine.shared.volume = newValue
                }
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Duo.dim)
            }
        }
    }

    /// 击键音色行：五声音阶（宫商角徵羽）上五种配方，怎么打都和谐——
    /// 选一次就不再动的低频偏好，折叠成一行的「当前」状态
    private var timbreRow: some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) { showingTimbrePicker.toggle() }
        } label: {
            rowShell {
                rowTitles("击键音色",
                          soundOn ? "五声音阶配方 · 当前：\(soundTimbre.displayName)"
                                  : "五声音阶配方 · 开启音效后可调")
                Spacer(minLength: 12)
                chevron(expanded: showingTimbrePicker)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHover()
        .disabled(!soundOn)
        .opacity(soundOn ? 1 : 0.4)
    }

    /// 音色展开区：切换即试听一段琶音
    private var timbrePicker: some View {
        HStack(spacing: 6) {
            ForEach(SoundEngine.Timbre.allCases) { timbre in
                miniPill(timbre.displayName,
                         isSelected: soundTimbre == timbre,
                         tint: Duo.green) {
                    soundTimbre = timbre
                    SoundEngine.shared.timbre = timbre
                    SoundEngine.shared.play(.unitComplete(.plain))
                }
                .help("试听「\(timbre.displayName)」音色")
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    /// 听写朗读行：enhanced/premium 神经网络音色读听写题明显更自然，但只能由用户
    /// 在系统设置里下载，App 侧只做检测 + 引导（下载音色无需任何权限）。
    /// 它是状态提示不是设置项：增强后整行只剩一行 ✓，不再常驻大段引导
    private var dictationRow: some View {
        let speaker = WordSpeaker.shared
        return rowShell {
            rowTitles("听写朗读",
                      speaker.isEnhancedVoice
                      ? "\(speaker.voice?.name ?? "增强音色") · 增强音色，读题清晰自然"
                      : "当前是系统基础音色，读题偏机械")
            Spacer(minLength: 12)
            if speaker.isEnhancedVoice {
                Image(systemName: "waveform.badge.checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Duo.green)
            } else {
                Button("下载增强音色…") {
                    if let url = URL(string: "x-apple.systempreferences:") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .buttonStyle(.plain)
                .rowHover()
                .foregroundStyle(Duo.blue)
                .cursor(.pointingHand)
                .help("打开系统设置")
            }
        }
    }

    private var dictationHint: some View {
        Text("系统设置 → 辅助功能 → 朗读内容 → 系统声音 → 管理声音，下载带「增强」标记的英语音色（如 Ava、Samantha），完成后回到设置页自动切换。")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Duo.dim)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.bottom, 11)
    }

    /// 键盘布局行：装机时定一次的低频项，折叠成「当前 + 键位预览」一行
    private var layoutRow: some View {
        Button {
            withAnimation(.easeOut(duration: 0.18)) { showingLayoutPicker.toggle() }
        } label: {
            rowShell {
                rowTitles("键盘布局",
                          "当前：\(KeyboardLayout.displayNames[selectedLayout] ?? selectedLayout)")
                Spacer(minLength: 12)
                Text(previewKeys(for: selectedLayout))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Duo.dim)
                chevron(expanded: showingLayoutPicker)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHover()
    }

    private var layoutPicker: some View {
        VStack(spacing: 0) {
            ForEach(KeyboardLayout.availableLayouts, id: \.self) { layoutName in
                if layoutName != KeyboardLayout.availableLayouts.first { rowDivider }
                optionRow(KeyboardLayout.displayNames[layoutName] ?? layoutName,
                          note: previewKeys(for: layoutName),
                          isSelected: selectedLayout == layoutName) {
                    selectedLayout = layoutName
                    AppPreferences.set(layoutName, forKey: AppPreferences.keyboardLayout)
                }
            }
            Text("切换布局后，从下一次练习开始生效")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Duo.dim)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
        }
    }

    /// 护眼行（v1.2 N2）：连续练习 20 分钟的温和提醒——教师群体推荐 Typing Land
    /// 的理由之一；非阻断（顶部滑入提示条，不夺焦点不打断心流）
    private var restReminderRow: some View {
        rowShell {
            rowTitles("护眼休息提醒", "连续练习 20 分钟时温和提示一次，可随时关闭")
            Spacer(minLength: 12)
            Toggle("护眼休息提醒", isOn: $restReminderOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Duo.green)
        }
        .onChange(of: restReminderOn) { _, on in
            AppPreferences.set(on, forKey: AppPreferences.restReminder)
        }
    }

    // MARK: - 设置行共享件（System Settings 语法：一卡多行 + 发丝线分隔）

    /// 区块小标签：分节的最高语法（不再垫卡头）。统一走 ZenSectionLabel
    /// （此前与 Stats/Bookshelf/ExitConfirm/WorldMap 各写一套，五套并存）。
    /// Group 多子视图的隐式布局会把裸 Text 居中，这里显式占满行宽压到左沿
    private func sectionLabel(_ text: String) -> some View {
        ZenSectionLabel(text: text)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 行容器卡：行间零间距，分隔线手工画（比逐行套卡少一圈描边噪音）
    private func rowsCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .courseCard()
    }

    /// 行间分隔线：左端对齐到行文字、右端到边——读作行与行的界，不是卡片的框
    private var rowDivider: some View {
        Rectangle()
            .fill(CourseStyle.hairline)
            .frame(height: 1)
            .padding(.leading, 14)
    }

    /// 行壳：标题列在左、控件在右，行高靠 padding 撑出呼吸感
    private func rowShell<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12, content: content)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 行标题组：主标题 + 一行说明
    private func rowTitles(_ title: String, _ sub: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Duo.text)
            if let sub {
                Text(sub)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Duo.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func chevron(expanded: Bool) -> some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Duo.dim)
            .rotationEffect(.degrees(expanded ? 180 : 0))
    }

    /// 迷你选择药丸：行内右置控件共用（外观/受众/音色）。
    /// 选中 = tint 淡底 + tint 字，未选 = 白瓷面 + 发丝线，与全 App 选择语言一致
    private func miniPill(_ title: String, isSelected: Bool, tint: Color,
                          action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? tint : Duo.dim)
                // 行宽吃紧时挤压的是左侧标题列，药丸文字永不折行（「跟随系统」变两行的教训）
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? tint.opacity(0.10) : DS.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isSelected ? tint.opacity(0.45) : CourseStyle.hairline,
                                      lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHover()
    }

    /// 单选行（学习目标 / 键盘布局共用）：对勾 + 名称 + 右侧灰注
    private func optionRow(_ title: String, note: String?, isSelected: Bool,
                           action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Duo.green : Duo.lockedIcon)
                    .font(.system(size: 15, weight: .bold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Duo.text)
                Spacer(minLength: 12)
                if let note {
                    Text(note)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Duo.dim)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rowHover()
    }

    // MARK: - 数据（词库 + 存档备份：低频的家长操作）

    @ViewBuilder
    private var dataSection: some View {
        // 词库管理（词书馆的数据源：App Support 下的词包文件）
        Text("词库")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Duo.dim)
        VStack(alignment: .leading, spacing: 8) {
            if packs.isEmpty {
                Text(builtinPacks.isEmpty
                     ? "还没有安装词书。点击下方「导入词包文件」即可，书房立即生效。"
                     : "已内置 \(builtinPacks.reduce(0) { $0 + $1.worldIds.count }) 本书（原创词书 · 古诗词 · 公版名著），导入词包 .json 可继续扩充，书房立即生效。")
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
                .rowHover()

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
                .font(.system(size: DS.FontSize.caption, weight: .medium))
                .foregroundStyle(Duo.dim)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseCard()

        // 文库馆（整本书打字）：导入 .txt/.md 整本切页，免费功能
        Text("文库")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Duo.dim)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    importWholeBook()
                } label: {
                    Label("导入整本文本…", systemImage: "book.closed")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(DuoSecondaryButtonStyle())
                .frame(width: 190)
                if let libraryMessage {
                    Text(libraryMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(libraryMessageIsError ? Duo.red : Duo.green)
                        .lineLimit(2)
                }
            }
            if libraryPacks.isEmpty {
                Text("把整本 .txt/.md 拖进来，自动切句分页成一本书，出现在书房「文学馆」，逐页连打。")
                    .font(.system(size: DS.FontSize.caption, weight: .medium))
                    .foregroundStyle(Duo.dim)
            } else {
                ForEach(libraryPacks, id: \.url) { pack in
                    packRow(pack)
                }
            }
            Text("导入的整本书只保存在本机，请自行确认文本可自由使用（如 Project Gutenberg 公版书）。")
                .font(.system(size: DS.FontSize.caption, weight: .medium))
                .foregroundStyle(Duo.dim)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseCard()

        // 练习记录导出（CSV）：面向家长的明细数据（Excel 可打开），
        // 原沉在成长页底部——孩子日常不会用，挪进数据 Tab 与存档备份同类
        Text("记录")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Duo.dim)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    exportHistory()
                } label: {
                    Label("导出练习记录 CSV…", systemImage: "square.and.arrow.up")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(DuoSecondaryButtonStyle())
                .frame(width: 190)
                if let historyMessage {
                    Text(historyMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(historyMessageIsError ? Duo.red : Duo.green)
                        .lineLimit(2)
                }
            }
            Text("把当前玩家的完整练习历史导出为 CSV（Excel 可打开）。")
                .font(.system(size: DS.FontSize.caption, weight: .medium))
                .foregroundStyle(Duo.dim)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseCard()

        // 存档备份：数据自主权的底线能力（换机/防丢，全部玩家一起打包）
        Text("存档")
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
                .font(.system(size: DS.FontSize.caption, weight: .medium))
                .foregroundStyle(Duo.dim)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .courseCard()
    }

    // MARK: - 关于（版本 + 隐私：审核要求应用内可触达隐私声明；URL 在 Info.plist 配置）

    @ViewBuilder
    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("键盘星球 KeyboardPlanet for Mac")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Duo.text)
                Spacer()
                Text("v\(Self.version)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Duo.dim)
            }
            Text("学习数据不出设备：无追踪、不收集任何数据；练习进度只保存在本机，完全离线可练。")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Duo.dim)
            // 起源一句话：应用内可见的原创性证据（与商店描述开场互证，4.3 应对）
            Text("这个应用最初是一位父亲写给孩子的打字课，后来一点一点长成了现在这个样子。")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Duo.text)

            bookstoreCard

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
                .rowHover()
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

    /// 购买与解锁：状态一览 + 恢复购买（重装/换机的排查路径，常驻不打扰）
    private var bookstoreCard: some View {
        let store = appModel.bookStore
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("购买与解锁", systemImage: "books.vertical.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Duo.text)
                Spacer()
                Text(bookstoreStatusText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Duo.dim)
            }
            // 商业化开关关闭（v1.0 全免费）：不显示付费说明与恢复购买，只声明免费边界
            if BookCatalog.monetizationEnabled {
                Text("课程与全部功能免费；付费书一次买断、全家共享、无订阅无广告。解锁入口在书房的书籍详情页。")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Duo.dim)
                HStack(spacing: 14) {
                    Button("恢复购买…") {
                        Task { await store.restore() }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Duo.blue)
                    .disabled(store.purchasing)
                    if let error = store.lastError, !error.isEmpty {
                        Text(error)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Duo.red)
                            .lineLimit(2)
                    }
                }
            } else {
                Text("本版本全部内容免费开放：33 本书、全部课程与功能都可用，无内购、无订阅、无广告。")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Duo.dim)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(CourseStyle.hairline, lineWidth: 1))
    }

    /// 书店状态一览：Pass 优先，其次单本计数，全未购则说明试读制
    private var bookstoreStatusText: String {
        let store = appModel.bookStore
        if store.entitlements.contains(BookCatalog.shared.passProductId) {
            return "书房全览 · 已解锁 ✓"
        }
        let singles = store.entitlements.count
        if singles > 0 { return "已解锁 \(singles) 本书" }
        return "未解锁付费书（可免费试读）"
    }

    /// 各学习目标的效果说明（对应启动落点这条真实行为）
    private static func goalBlurb(_ goal: LearningGoal) -> String {
        switch goal {
        case .typing: return "启动落在「练习」的课程地图"
        case .vocab: return "启动落在「书房」词书馆"
        case .speed: return "启动落在「练习」，用基准测试测速"
        }
    }

    /// 显示主键行字母预览
    private func previewKeys(for layoutName: String) -> String {
        switch layoutName {
        case "KeyboardUS": return "ASDF JKL;"
        case "KeyboardCOLEMAK": return "ARST NEOF"
        case "KeyboardDVORAK": return "AOE UID HTNS"
        default:
            // 未知/未来新增布局：读真实布局主键行的基准位，不再渲染空 Text
            let home = (try? KeyboardLayout.load(named: layoutName))?.rows
                .dropFirst(2).first?.prefix(8)
                .compactMap { $0.character.isEmpty ? nil : $0.character.uppercased() }
            return home.map { $0.joined(separator: " ") } ?? ""
        }
    }

    private func interestLabel(_ title: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Duo.text)
            Text(hint)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.muted)
        }
    }

    /// 载入当前档案的兴趣档案到编辑框（保存后/切档案时同步）
    private func loadInterests() {
        let interests = appModel.current?.interests ?? InterestProfile()
        interestName = interests.name
        interestPet = interests.pet
        interestHobby = interests.hobby
        interestFavorite = interests.favorite
    }

    /// 已保存的兴趣档案填了几项（折叠行状态的依据）
    private var interestFilledCount: Int {
        let interests = appModel.current?.interests ?? InterestProfile()
        return [interests.name, interests.pet, interests.hobby, interests.favorite]
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .count
    }

    /// 编辑框与已保存内容是否有差异（保存钮的启停依据）。
    /// 旧逻辑拿「字段与自身去空白后比较」，干净输入恒等 → 保存钮永远禁用，是个 bug
    private var interestsDirty: Bool {
        let saved = appModel.current?.interests ?? InterestProfile()
        func norm(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
        return norm(interestName) != norm(saved.name)
            || norm(interestPet) != norm(saved.pet)
            || norm(interestHobby) != norm(saved.hobby)
            || norm(interestFavorite) != norm(saved.favorite)
    }

    private func saveInterests() {
        appModel.setInterests(InterestProfile(
            name: interestName.trimmingCharacters(in: .whitespaces),
            pet: interestPet.trimmingCharacters(in: .whitespaces),
            hobby: interestHobby.trimmingCharacters(in: .whitespaces),
            favorite: interestFavorite.trimmingCharacters(in: .whitespaces)))
        loadInterests()   // 回填规范后的值，保存钮回到禁用态
    }

    // MARK: 词库管理

    private var packsDir: URL { CurriculumStore.defaultVocabPacksDirectory() }

    /// 摘要行文案："已安装 47 本书（内置 33 本 · 导入 14 本）· 导入共 27 MB"（有无法识别的包时追加警示；
    /// 无法识别的坏包不计入「已安装」，避免把装不上的也算成书）。内置按"本书"计
    /// （词书 3 + 诗集 10 册 + 名著 20，与书房一致），导入包一个文件即一本。
    private var summaryText: String {
        let imported = packs.filter { $0.isReadable }
        let unreadable = packs.count - imported.count
        let bytes = packs.reduce(0) { $0 + (fileBytes($1.url) ?? 0) }
        let builtinBooks = builtinPacks.reduce(0) { $0 + $1.worldIds.count }
        var text = "已安装 \(builtinBooks + imported.count) 本书（内置 \(builtinBooks) 本 · 导入 \(imported.count) 本）"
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
                    .background(Capsule().fill(DS.accentSoft))
            } else {
                Button {
                    // 删除类操作先确认：一键删文件（家长的导入成果）太容易误触
                    pendingRemovePack = pack
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Duo.red)
                }
                .buttonStyle(DuoIconButtonStyle(size: 26))
                .cursor(.pointingHand)
                .accessibilityLabel("移除词书 \(pack.name)")
                .help("移除词书（练习进度保留）")
            }
        }
        .padding(.vertical, 3)
    }

    private func reloadPacks() {
        builtinPacks = CurriculumStore.builtinPackInfos()
        packs = CurriculumStore.installedPacks(in: packsDir)
        libraryPacks = CurriculumStore.installedPacks(
            in: LibraryImporter.defaultDirectory())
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

    // MARK: 文库馆导入（整本 .txt/.md → 切句分页成书；免费功能）

    private func importWholeBook() {
        let panel = NSOpenPanel()
        var types: [UTType] = [.plainText]
        if let markdown = UTType(filenameExtension: "md") { types.append(markdown) }
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "选择整本书的 .txt / .md 文件（支持多选）"
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        guard !urls.isEmpty else { return }

        var summaries: [String] = []
        var failures: [String] = []
        for url in urls {
            do {
                let raw = try String(contentsOf: url, encoding: .utf8)
                let title = url.deletingPathExtension().lastPathComponent
                    .replacingOccurrences(of: "_", with: " ")
                let summary = try LibraryImporter.importBook(
                    title: title, author: "", audience: .child,
                    text: raw, worldID: LibraryImporter.nextWorldID(
                        usedIn: appModel.curriculum.worlds))
                summaries.append("《\(title)》\(summary.pageCount) 页")
            } catch {
                failures.append("\(url.lastPathComponent)：\(error.localizedDescription)")
            }
        }
        appModel.reloadCurriculum()
        reloadPacks()
        if !summaries.isEmpty {
            libraryMessageIsError = failures.isEmpty
            libraryMessage = "已导入 " + summaries.joined(separator: "、")
                + (failures.isEmpty ? "，书房立即生效。"
                                    : "；\(failures.count) 个失败：\(failures[0])")
        } else {
            libraryMessageIsError = true
            libraryMessage = failures.first ?? "未导入任何文件。"
        }
    }

    // MARK: 练习记录导出（当前玩家完整练习历史 → 单个 .csv，Excel 可打开）

    private func exportHistory() {
        guard let profile = appModel.current else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "csv") ?? .plainText]
        panel.nameFieldStringValue = "keyboardplanet-history.csv"
        panel.message = "导出 \(profile.name) 的练习历史"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // BOM：让 Excel 正确识别 UTF-8 中文表头
        let csv = "\u{FEFF}" + HistoryExporter.csv(profile: profile)
        do {
            try csv.data(using: .utf8)?.write(to: url, options: .atomic)
            historyMessageIsError = false
            historyMessage = "已导出到 \(url.lastPathComponent)"
        } catch {
            historyMessageIsError = true
            historyMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    // MARK: 存档备份（全部玩家进度 → 单个 .json）

    private func exportArchive() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "keyboardplanet-archive.json"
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
        bytes >= 1_048_576 ? "\(bytes / 1_048_576) MB" : "\(bytes / 1024) KB"
    }

    private func fileSize(_ url: URL) -> String {
        byteText(fileBytes(url) ?? 0)
    }

    // MARK: 关于信息（来自 Info.plist；swift run 开发态走兜底值）

    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"

    /// 隐私政策链接：Info.plist 的 TypeStarPrivacyPolicyURL，留空则不显示入口
    /// 隐私政策外链（InfoPlist 注入）；家长专区与关于页共用同一入口口径
    static var privacyPolicyURL: URL? {
        guard let s = Bundle.main.infoDictionary?["TypeStarPrivacyPolicyURL"] as? String,
              !s.isEmpty, let url = URL(string: s) else { return nil }
        return url
    }
}
