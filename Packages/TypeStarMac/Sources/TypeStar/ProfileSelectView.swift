import SwiftUI
import TypeStarCore

/// 玩家档案选择 / 新建 / 管理
struct ProfileSelectView: View {
    @Environment(AppModel.self) private var appModel
    let onDone: () -> Void

    @State private var addingProfile = false
    @State private var newName = ""
    /// 新档案的学习目标（决定启动落点 Tab）
    @State private var newGoal: LearningGoal = .typing
    /// 新档案的受众（儿童保护判定依据：分享卡家长门等）
    @State private var newAudience: Audience = .child
    /// 新档案的年级（儿童档案的达标线锚点；nil = 先不设置，周报里可再补）
    @State private var newGrade: Int?
    /// 待确认删除的档案（非空时弹确认）
    @State private var pendingDelete: PlayerProfile?
    /// 正在重命名的档案（非空时弹输入层，与新建档案同一套样式）
    @State private var renamingProfile: PlayerProfile?
    @State private var renameText = ""
    /// 通过家长门后待执行的管理操作（儿童不得独自触达删除/重命名）
    @State private var gatedAction: GateAction?
    /// 新建「大人」档案的家长门：成人档案解锁成人文库与免确认分享卡，
    /// 与"改已有档案为大人"同级保护（SettingsView），儿童不得自建绕过
    @State private var showAdultGate = false

    /// 家长门保护的管理操作
    private enum GateAction: Identifiable {
        case rename(PlayerProfile)
        case delete(PlayerProfile)

        var id: UUID {
            switch self {
            case .rename(let p), .delete(let p): return p.id
            }
        }

        var purpose: String {
            switch self {
            case .rename(let p): return "重命名玩家「\(p.name)」"
            case .delete(let p): return "删除玩家「\(p.name)」的全部进度"
            }
        }
    }

    var body: some View {
        VStack(spacing: 24) {
            // chrome 行：档案管理是推入态（有当前档案时），返回入口与全 App 同位同款；
            // 首启动没有返回行，也留出红绿灯安全区并提供窗口拖拽
            Group {
                if appModel.current != nil {
                    HStack {
                        ChromeBackButton(label: "主页", action: onDone,
                                         helpText: "返回当前档案 (Esc)")
                        Spacer()
                    }
                } else {
                    Color.clear
                }
            }
            .padding(.leading, Chrome.leadingInset)
            .padding(.trailing, 20)
            .frame(height: Chrome.headerHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ChromeDragRegion())

            // 品牌区 + 档案网格整体限宽、在剩余空间里垂直居中：
            // 宽窗口下不再顶着上沿留一整屏空底
            Spacer(minLength: 0)

            VStack(spacing: 28) {
                VStack(spacing: 10) {
                    // 品牌位吉祥物：待机眨眼；停留 45 秒无操作睡着（zzZ），
                    // 任意键鼠操作即醒（napEgg 生命周期见 onAppear/onDisappear）。
                    // 可戳：睡着时戳一下惊醒（alert 一闪），醒着时戳一下眯眼笑。
                    // 戴进化配饰——进门第一眼就看到自己的成长（无档案 = 陨石段灰尘态）
                    StageMascotView(pose: heroPose, stage: heroStage)
                        .frame(width: 80, height: 80)
                        .contentShape(Rectangle())
                        .onTapGesture { pokeHeroStar() }
                    Text("键盘星球")
                        .font(.system(size: 30, weight: .semibold))
                        .tracking(-0.4)
                        .foregroundStyle(DS.ink)
                    Text(appModel.profiles.isEmpty ? "创建一个玩家档案，开始练习吧！" : "选择你的玩家档案")
                        .font(.system(size: 13))
                        .foregroundStyle(DS.muted)
                }

                if appModel.profiles.isEmpty {
                    // 一个档案都没有时居中展示"新玩家"卡，不进网格（网格会把唯一的卡片靠左排）
                    addButton
                        .frame(width: 254)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 18)], spacing: 18) {
                        ForEach(appModel.profiles) { profile in
                            ProfileCard(profile: profile,
                                        onDone: onDone,
                                        onRename: { gatedAction = .rename(profile) },
                                        onDelete: { gatedAction = .delete(profile) })
                        }
                        addButton
                    }
                    .frame(maxWidth: 660)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 40)
            .frame(maxWidth: 780)
            .frame(maxWidth: .infinity)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { SkyGradientBackground() }
        .sheet(isPresented: $addingProfile) {
            newNameSheet
        }
        .sheet(item: $renamingProfile) { profile in
            nameSheet(title: "重命名玩家", placeholder: "输入名字", initial: profile.name,
                      text: $renameText, confirmTitle: "保存") {
                appModel.rename(profile.id, to: renameText)
                renamingProfile = nil
            }
        }
        .sheet(item: $gatedAction) { action in
            ParentGateSheet(purpose: action.purpose) {
                // 家长通过后延迟半秒再呈现下一层，避免与收起中的 sheet 抢占呈现
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    switch action {
                    case .rename(let profile):
                        renameText = ""
                        renamingProfile = profile
                    case .delete(let profile):
                        pendingDelete = profile
                    }
                }
            }
        }
        .sheet(isPresented: $showAdultGate) {
            ParentGateSheet(purpose: "创建「大人」档案（解锁成人文库，分享成绩不再需家长确认）") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { performAdd() }
            }
        }
        .overlay {
            // 破坏性确认统一走 Zen 纸墨弹窗（此前系统 confirmationDialog 银灰样式脱节）
            ZenConfirmDialog(
                copy: {
                    ZenConfirmDialog.Copy(
                        title: "删除玩家档案",
                        message: "将永久删除 \(pendingDelete?.name ?? "") 的等级、星级、徽章和练习历史，无法恢复。",
                        confirmTitle: "删除「\(pendingDelete?.name ?? "")」的全部进度")
                },
                onConfirm: { if let profile = pendingDelete { appModel.delete(profile.id) } },
                onCancel: {},
                isPresented: Binding(get: { pendingDelete != nil },
                                     set: { if !$0 { pendingDelete = nil } }))
        }
        .onAppear {
            newName = ""
            installNapEgg()
            #if DEBUG
            // 诊断钩子：TYPESTAR_DIAG_NEW_PROFILE=1 启动即弹新建档案层
            // （受众/年级选择的无头截图机位，配 TYPESTAR_DIAG 自截）
            if ProcessInfo.processInfo.environment[AppDiagnostics.diagNewProfile] == "1" {
                addingProfile = true
            }
            #endif
        }
        // 戳星瞬态 1.2s 回基础态（tick 换新即取消上一个倒计时）
        .task(id: starFlashTick) {
            guard starFlash != nil else { return }
            try? await Task.sleep(for: .seconds(1.2))
            starFlash = nil
        }
        .onDisappear {
            napTask?.cancel()
            if let monitor = napMonitor { NSEvent.removeMonitor(monitor) }
            napMonitor = nil
        }
    }

    // MARK: 闲置睡眠彩蛋 + 戳星互动

    /// 档案页停留 45s 无键鼠操作，小星睡着；任意键鼠事件即醒并重计时。
    /// 用 NSEvent 本地监听而非 SwiftUI 手势：键盘/鼠标移动/滚轮都算「醒」，
    /// 且不必逐个控件挂手势。进出场即装拆，不泄漏。
    @State private var napped = false
    @State private var napMonitor: Any?
    @State private var napTask: Task<Void, Never>?

    // 戳星瞬态：惊醒 alert / 开心 success，tick 保证重复戳也重置倒计时
    @State private var starFlash: DotsMascotView.Pose?
    @State private var starFlashTick = 0

    /// 品牌位姿态：戳星瞬态 > 睡觉 > 待机
    private var heroPose: DotsMascotView.Pose {
        if let starFlash { return starFlash }
        return napped ? .sleep : .idle
    }

    /// 进化阶段跟随当前档案（无档案 = 陨石段：初来乍到的灰尘小星）
    private var heroStage: MascotStage? {
        appModel.current.map { MascotStage.stage(lifetime: $0.stardust.lifetime) }
    }

    private func pokeHeroStar() {
        if napped {
            // 戳醒：吓一跳的表情，比直接睁眼更有戏
            napped = false
            scheduleNap()
            flashHeroStar(.alert)
        } else {
            flashHeroStar(.success)
        }
    }

    private func flashHeroStar(_ pose: DotsMascotView.Pose) {
        starFlash = pose
        starFlashTick += 1
    }

    private func installNapEgg() {
        // 只监听移动/滚轮/键盘：这些是「孩子在别处活动」的信号，静默唤醒。
        // 鼠标点击不进监听——点击星星要走 pokeHeroStar 的「戳醒」分支（惊吓表情），
        // 若被监听抢先静默唤醒，戳醒永远轮不到执行
        napMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .mouseMoved, .scrollWheel]
        ) { event in
            napped = false
            scheduleNap()
            return event
        }
        scheduleNap()
    }

    private func scheduleNap() {
        napTask?.cancel()
        napTask = Task {
            try? await Task.sleep(for: .seconds(45))
            if !Task.isCancelled { napped = true }
        }
    }

    // MARK: 档案卡片

    /// 档案卡：纸面一格 + 发丝线（零阴影，悬停只把线画深半度）。
    /// 头像按名字取色（同一玩家处处同色），是这张卡上唯一的色彩
    private struct ProfileCard: View {
        @Environment(AppModel.self) private var appModel
        let profile: PlayerProfile
        var onDone: () -> Void
        var onRename: () -> Void
        var onDelete: () -> Void

        @State private var hovered = false

        var body: some View {
            let level = LevelCurve.level(forCorrect: profile.totalCorrect)
            let starTotal = profile.stageStars.values.reduce(0, +)
            let avatar = Duo.avatarColor(profile.name)
            return VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(avatar.color)
                        .frame(width: 60, height: 60)
                    Text(String(profile.name.prefix(1)).uppercased())
                        .font(.system(size: 25, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text(profile.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DS.ink)
                    .lineLimit(1)
                Text("LV \(level) · ★ \(starTotal)")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(DS.muted)

                Button("进入") {
                    appModel.select(profile.id)
                    onDone()
                }
                .buttonStyle(DuoButtonStyle())
                .padding(.top, 4)

                HStack(spacing: 14) {
                    Button("重命名", action: onRename)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.muted)
                    Text("·").foregroundStyle(DS.line)
                    Button("删除", action: onDelete)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DS.danger.opacity(0.85))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).fill(DS.surface))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(hovered ? DS.muted.opacity(0.45) : DS.line, lineWidth: 1)
            )
            .animation(Motion.hover, value: hovered)
            .onHover { hovered = $0 }
            .cursor(.pointingHand)
        }
    }

    private var addButton: some View {
        Button {
            newName = ""
            newAudience = .child
            newGrade = nil
            addingProfile = true
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(DS.faint)
                Text("新玩家")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DS.faint)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 214)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [6])
                    )
                    .foregroundStyle(DS.line)
            )
        }
        .buttonStyle(.plain)
        .cursor(.pointingHand)
    }

    // MARK: 新建弹层

    private var newNameSheet: some View {
        nameSheet(title: "新玩家", placeholder: "输入名字", initial: "",
                  text: $newName, confirmTitle: "创建", onConfirm: confirmAdd) {
            VStack(alignment: .leading, spacing: 8) {
                Text("这个档案是给谁用的？")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Duo.dim)
                    .textCase(.uppercase)
                HStack(spacing: 6) {
                    ForEach(Audience.allCases, id: \.self) { audience in
                        audienceCard(audience)
                    }
                }
                if newAudience == .child {
                    Text("孩子读几年级？（家长周报达标线的锚点，之后可改）")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Duo.dim)
                        .textCase(.uppercase)
                    gradeChips
                }
                Text("这个档案主要想做什么？")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Duo.dim)
                    .textCase(.uppercase)
                VStack(spacing: 6) {
                    ForEach(LearningGoal.allCases, id: \.self) { goal in
                        goalCard(goal)
                    }
                }
                Text("一台 Mac 全家共用，档案各自独立；学习目标决定启动落点，之后可在设置里修改")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Duo.dim)
            }
        }
    }

    /// 受众二选一卡（孩子 / 大人）：儿童保护行为的开关，与学习意图无关
    private func audienceCard(_ audience: Audience) -> some View {
        let selected = newAudience == audience
        let spec: (icon: String, color: Color, subtitle: String) = audience == .child
            ? ("figure.and.child.hands", Duo.green, "分享成绩需家长确认")
            : ("person.fill", Duo.blue, "全功能直达，无家长确认")
        return Button {
            newAudience = audience
        } label: {
            HStack(spacing: 8) {
                Image(systemName: spec.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(spec.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(audience.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Duo.text)
                    Text(spec.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Duo.dim)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(spec.color)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(selected ? spec.color.opacity(0.08) : Duo.snow))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
                selected ? spec.color.opacity(0.4) : CourseStyle.hairline,
                lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(.plain)
    }

    /// 年级快选（未设置 + 1-12）：周报页用的是 Menu，这里给两排小药丸——
    /// 建档场景一眼可见全部选项，Menu 多一层点击反而费事。
    /// 药丸只放数字：弹层限宽下"1年级"三字会截断，标题已说明语义
    private var gradeChips: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                gradeChip(nil, label: "不设")
                ForEach(1...6, id: \.self) { gradeChip($0) }
            }
            HStack(spacing: 4) {
                ForEach(7...12, id: \.self) { gradeChip($0) }
            }
        }
    }

    private func gradeChip(_ grade: Int?, label: String? = nil) -> some View {
        let selected = newGrade == grade
        return Button {
            newGrade = grade
        } label: {
            Text(label ?? grade.map(String.init) ?? "")
                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(selected ? Duo.text : Duo.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(selected ? DS.accentSoft : Duo.snow)
                )
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(
                    selected ? Duo.green.opacity(0.4) : CourseStyle.hairline,
                    lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(grade.map { "\($0) 年级" } ?? "不设置年级")
    }

    /// 学习目标三选一意图卡（图标 + 名称 + 一句话定位），选中态彩色描边
    private func goalCard(_ goal: LearningGoal) -> some View {
        let spec = goalSpec(goal)
        let selected = newGoal == goal
        return Button {
            newGoal = goal
        } label: {
            HStack(spacing: 10) {
                Image(systemName: spec.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(spec.color)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(spec.color.opacity(0.12)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(goal.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Duo.text)
                    Text(spec.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Duo.dim)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(spec.color)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(selected ? spec.color.opacity(0.08) : Duo.snow))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
                selected ? spec.color.opacity(0.4) : CourseStyle.hairline,
                lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(.plain)
    }

    private func goalSpec(_ goal: LearningGoal) -> (icon: String, color: Color, subtitle: String) {
        switch goal {
        case .typing:
            return ("keyboard", Duo.green, "闯关学指法，从基准键到全键盘")
        case .vocab:
            return ("text.book.closed.fill", Duo.blue, "内置词书开箱即打，看词、看义、听写、例句四种练法")
        case .speed:
            return ("speedometer", Duo.orange, "基准测试 + 弱点特训，专治慢键")
        }
    }

    /// 新建 / 重命名共用的名字输入层（新建额外带学习目标选择）。
    /// 空名字时按钮禁用 + 行内提示——守卫若只做静默 return，孩子会以为按坏了
    private func nameSheet(title: String, placeholder: String, initial: String,
                           text: Binding<String>, confirmTitle: String,
                           onConfirm: @escaping () -> Void,
                           @ViewBuilder extra: () -> some View = { EmptyView() }) -> some View {
        let nameFilled = !text.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty
        return VStack(spacing: 18) {
            Text(title).font(.system(size: DS.FontSize.headline, weight: .semibold))
                .foregroundStyle(Duo.text)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .onSubmit { if nameFilled { onConfirm() } }
            extra()
            if !nameFilled {
                Text("先给玩家起个名字")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DS.danger)
            }
            Button(confirmTitle, action: onConfirm)
                .buttonStyle(DuoButtonStyle())
                .disabled(!nameFilled)
                .opacity(nameFilled ? 1 : 0.45)
                .frame(width: 260)
            Button("取消", role: .cancel) { addingProfile = false; renamingProfile = nil }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Duo.dim)
        }
        .padding(30)
        .frame(width: 400)
        .background(Duo.snow)
        .onAppear { text.wrappedValue = initial }
    }

    private func confirmAdd() {
        // 空名守卫显式化：静默关闭弹层会让孩子以为"按坏了"
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if newAudience == .adult {
            // 大人档案先过家长门（与 gatedAction 同款延迟：等新建 sheet 收起再呈现）
            addingProfile = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showAdultGate = true }
        } else {
            performAdd()
        }
    }

    /// 真正建档（孩子档案直达；大人档案由家长门放行后调用，受众字段此时仍为 .adult）
    private func performAdd() {
        appModel.addProfile(name: newName, learningGoal: newGoal,
                            audience: newAudience, grade: newGrade)
        addingProfile = false
        newName = ""
        newGoal = .typing
        newAudience = .child
        newGrade = nil
        if appModel.profiles.count == 1 { onDone() }   // 首个档案直接进入
    }
}
