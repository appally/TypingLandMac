import SwiftUI
import TypeStarCore

/// 玩家档案选择 / 新建 / 管理
struct ProfileSelectView: View {
    @Environment(AppModel.self) private var appModel
    let onDone: () -> Void

    @State private var addingProfile = false
    @State private var newName = ""
    /// 新档案的学习目标（决定启动落点 Tab 与报告页家长门）
    @State private var newGoal: LearningGoal = .typing
    /// 待确认删除的档案（非空时弹确认）
    @State private var pendingDelete: PlayerProfile?
    /// 正在重命名的档案（非空时弹输入层，与新建档案同一套样式）
    @State private var renamingProfile: PlayerProfile?
    @State private var renameText = ""
    /// 通过家长门后待执行的管理操作（儿童不得独自触达删除/重命名）
    @State private var gatedAction: GateAction?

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
            if appModel.current != nil {
                HStack {
                    Button {
                        onDone()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                            Text("返回主页")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(Duo.dim)
                    }
                    .buttonStyle(.plain)
                    .help("返回当前档案 (Esc)")
                    .keyboardShortcut(.escape, modifiers: [])
                    Spacer()
                }
                .padding(.horizontal, 40)
                .padding(.top, 20)
            }

            // 品牌区 + 档案网格整体限宽、在剩余空间里垂直居中：
            // 宽窗口下不再顶着上沿留一整屏空底
            Spacer(minLength: 0)

            VStack(spacing: 28) {
                VStack(spacing: 8) {
                    StarMascotView(expression: .happy, wobble: true)
                        .frame(width: 88, height: 88)
                    Text("打字星球")
                        .font(.system(size: 36, weight: .semibold))
                        .tracking(-0.6)
                        .foregroundStyle(Duo.green)
                    Text(appModel.profiles.isEmpty ? "创建一个玩家档案，开始练习吧！" : "选择你的玩家档案")
                        .font(.system(size: 14))
                        .foregroundStyle(Duo.dim)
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
                }
            }
            .frame(maxWidth: 780)
            .padding(.horizontal, 40)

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
        .confirmationDialog("删除玩家档案",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("删除 “\(pendingDelete?.name ?? "")” 的全部进度", role: .destructive) {
                if let profile = pendingDelete { appModel.delete(profile.id) }
                pendingDelete = nil
            }
        } message: {
            Text("将永久删除 \(pendingDelete?.name ?? "") 的等级、星级、徽章和练习历史，无法恢复。")
        }
        .onAppear { newName = "" }
    }

    // MARK: 档案卡片

    /// 档案卡：头像按名字取色（同一玩家处处同色），悬停轻微上浮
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
                        .frame(width: 64, height: 64)
                        .shadow(color: avatar.color.opacity(0.32), radius: 12, x: 0, y: 4)
                    Text(String(profile.name.prefix(1)).uppercased())
                        .font(.system(size: 27, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text(profile.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Duo.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("LV \(level)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Duo.text)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(Duo.yellow.opacity(0.85)))
                    Text("★ \(starTotal)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Duo.text)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.05)))
                }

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
                        .foregroundStyle(Duo.blue)
                    Text("·").foregroundStyle(Duo.border)
                    Button("删除", action: onDelete)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Duo.red)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
            .shadow(color: .black.opacity(hovered ? 0.09 : 0.045),
                    radius: hovered ? 16 : 11, x: 0, y: hovered ? 6 : 3)
            .offset(y: hovered ? -2 : 0)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: hovered)
            .onHover { hovered = $0 }
            .cursor(.pointingHand)
        }
    }

    private var addButton: some View {
        Button {
            newName = ""
            addingProfile = true
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(Duo.lockedIcon)
                Text("新玩家")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Duo.lockedIcon)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 220)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [7]))
                    .foregroundStyle(CourseStyle.hairline)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 新建弹层

    private var newNameSheet: some View {
        nameSheet(title: "新玩家", placeholder: "输入名字", initial: "",
                  text: $newName, confirmTitle: "创建", onConfirm: confirmAdd) {
            VStack(alignment: .leading, spacing: 8) {
                Text("这个档案主要想做什么？")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Duo.dim)
                    .textCase(.uppercase)
                VStack(spacing: 6) {
                    ForEach(LearningGoal.allCases, id: \.self) { goal in
                        goalCard(goal)
                    }
                }
                Text("一台 Mac 全家共用，档案各自独立；学习目标决定启动落点，之后可在设置里修改。「学打字」档案的报告页设有家长门")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Duo.dim)
            }
        }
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
            return ("text.book.closed.fill", Duo.blue, "内置词书开箱即打，看词、听写、例句四种练法")
        case .speed:
            return ("speedometer", Duo.orange, "基准测试 + 弱点特训，专治慢键")
        }
    }

    /// 新建 / 重命名共用的名字输入层（新建额外带学习目标选择）
    private func nameSheet(title: String, placeholder: String, initial: String,
                           text: Binding<String>, confirmTitle: String,
                           onConfirm: @escaping () -> Void,
                           @ViewBuilder extra: () -> some View = { EmptyView() }) -> some View {
        VStack(spacing: 18) {
            Text(title).font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Duo.text)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .onSubmit(onConfirm)
            extra()
            Button(confirmTitle, action: onConfirm)
                .buttonStyle(DuoButtonStyle())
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
        appModel.addProfile(name: newName, learningGoal: newGoal)
        addingProfile = false
        newGoal = .typing
        if appModel.profiles.count == 1 { onDone() }   // 首个档案直接进入
    }
}
