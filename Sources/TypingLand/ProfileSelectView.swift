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
            VStack(spacing: 8) {
                Text("Typing Land".uppercased())
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.green)
                Text("选择你的玩家档案")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
            }
            .padding(.top, 36)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 18)], spacing: 18) {
                ForEach(appModel.profiles) { profile in
                    profileCard(profile)
                }
                addButton
            }
            .padding(.horizontal, 60)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Duo.bg.ignoresSafeArea())
        .sheet(isPresented: $addingProfile) {
            newNameSheet
        }
        .onAppear { newName = "" }
    }

    // MARK: 档案卡片

    private func profileCard(_ profile: PlayerProfile) -> some View {
        let level = LevelCurve.level(forCorrect: profile.totalCorrect)
        let starTotal = profile.stageStars.values.reduce(0, +)
        return VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Duo.purple)
                    .frame(width: 66, height: 66)
                    .shadow(color: Duo.purpleEdge, radius: 0, x: 0, y: 4)
                Circle().strokeBorder(.white, lineWidth: 4).frame(width: 66, height: 66)
                Text(String(profile.name.prefix(1)).uppercased())
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }
            Text(profile.name)
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.text)
                .lineLimit(1)
            HStack(spacing: 6) {
                Text("LV \(level)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(Duo.yellow))
                Text("★ \(starTotal)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(Duo.border))
            }

            Button("进入") {
                appModel.select(profile.id)
                onDone()
            }
            .buttonStyle(DuoButtonStyle(color: Duo.green, edge: Duo.greenEdge))
            .padding(.top, 4)

            HStack(spacing: 14) {
                Button("重命名") { renameDialog(profile) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.blue)
                Text("·").foregroundStyle(Duo.border)
                Button("删除") { appModel.delete(profile.id) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.red)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
    }

    private var addButton: some View {
        Button {
            newName = ""
            addingProfile = true
        } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Duo.lockedIcon)
                Text("新玩家".uppercased())
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.lockedIcon)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 220)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7]))
                    .foregroundStyle(Duo.border)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: 新建弹层

    private var newNameSheet: some View {
        VStack(spacing: 18) {
            Text("新玩家").font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.text)
            TextField("输入名字", text: $newName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .onSubmit(confirmAdd)
            Button("创建", action: confirmAdd)
                .buttonStyle(DuoButtonStyle())
                .frame(width: 260)
            Button("取消", role: .cancel) { addingProfile = false }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Duo.dim)
        }
        .padding(30)
        .frame(width: 380)
        .background(Duo.bg)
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
