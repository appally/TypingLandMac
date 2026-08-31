import SwiftUI
import TypingLandCore

/// 玩家档案选择 / 新建 / 管理
struct ProfileSelectView: View {
    @Environment(AppModel.self) private var appModel
    let onDone: () -> Void

    @State private var addingProfile = false
    @State private var newName = ""

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 6) {
                Text("Typing Land")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                Text("选择你的玩家档案")
                    .foregroundStyle(Theme.textDim)
            }
            .padding(.top, 30)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 18)], spacing: 18) {
                ForEach(appModel.profiles) { profile in
                    profileCard(profile)
                }
                addButton
            }
            .padding(.horizontal, 60)

            if !appModel.profiles.isEmpty {
                Button("以新档案继续") { addingProfile = true }
                    .foregroundStyle(Theme.textDim)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $addingProfile) {
            newNameSheet
        }
        .onAppear { newName = "" }
    }

    // MARK: 档案卡片

    private func profileCard(_ profile: PlayerProfile) -> some View {
        let level = LevelCurve.level(forCorrect: profile.totalCorrect)
        let starTotal = profile.stageStars.values.reduce(0, +)
        return VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Theme.accent.gradient)
                    .frame(width: 64, height: 64)
                Text(String(profile.name.prefix(1)).uppercased())
                    .font(.system(size: 28, weight: .bold, design: .rounded))
            }
            Text(profile.name)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
            Text("Lv.\(level) · ★\(starTotal)")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textDim)

            HStack(spacing: 8) {
                Button("进入") {
                    appModel.select(profile.id)
                    onDone()
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                Button("重命名") { renameDialog(profile) }
                    .buttonStyle(.bordered)
                Button("删除", role: .destructive) { appModel.delete(profile.id) }
                    .buttonStyle(.bordered)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    private var addButton: some View {
        Button {
            newName = ""
            addingProfile = true
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(Theme.textDim)
                Text("新玩家")
                    .foregroundStyle(Theme.textDim)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 190)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                    .foregroundStyle(Theme.textDim.opacity(0.5))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 新建弹层

    private var newNameSheet: some View {
        VStack(spacing: 18) {
            Text("新玩家").font(.system(size: 20, weight: .bold))
            TextField("输入名字", text: $newName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .onSubmit(confirmAdd)
            HStack {
                Button("取消", role: .cancel) { addingProfile = false }
                Button("创建", action: confirmAdd)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
            }
        }
        .padding(30)
        .frame(width: 380)
    }

    private func confirmAdd() {
        appModel.addProfile(name: newName)
        addingProfile = false
        if appModel.profiles.count == 1 { onDone() }   // 首个档案直接进入
    }

    private func renameDialog(_ profile: PlayerProfile) {
        let alert = NSAlert()
        alert.messageText = "重命名玩家"
        alert.informativeText = profile.name
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        input.stringValue = profile.name
        alert.accessoryView = input
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            appModel.rename(profile.id, to: input.stringValue)
        }
    }
}
