import SwiftUI

/// 家长门：切换/新建大人档案、删除/重命名档案、解锁内购、进入成人文库、
/// 儿童成绩卡分享、打开隐私政策外链等敏感操作前，要求家长解一道带进位的两位数乘法。
/// 题目难度锚定「学打字的儿童算不动」（目标用户 6-12 岁，基准键位课对应 1-3 年级），
/// 答错按次数递增冷却（3s/10s/30s）并重新出题，防止儿童穷举；
/// 儿童教育类目审核惯例（破坏性操作不得由儿童单独触达），纯本地实现、无任何网络。
struct ParentGateSheet: View {
    /// 门后要执行的操作说明（展示给家长看）
    let purpose: String
    /// 验证通过后执行（此时 sheet 正在收起，调用方应延迟呈现下一层）
    let onPass: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var question = (a: 0, b: 0)
    @State private var answer = ""
    @State private var wrong = false
    @State private var wrongAttempts = 0
    @State private var lockSeconds = 0
    @State private var lockEpoch = 0

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Duo.purple)

            VStack(spacing: 6) {
                Text("家长验证")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Duo.text)
                Text(purpose)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Duo.dim)
                    .multilineTextAlignment(.center)
            }

            Text("\(question.a) × \(question.b) = ?")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Duo.text)
                .padding(.vertical, 6)

            TextField("答案", text: $answer)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .font(.system(size: 20, weight: .bold))
                .frame(width: 160)
                .disabled(lockSeconds > 0)
                .onSubmit(verify)

            if wrong {
                Text("答案不对，请家长来操作")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Duo.red)
            }
            if lockSeconds > 0 {
                Text("请稍候 \(lockSeconds) 秒后再试")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Duo.dim)
                    .contentTransition(.numericText())
            }

            HStack(spacing: 12) {
                Button("取消", role: .cancel, action: { dismiss() })
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Duo.dim)
                    .keyboardShortcut(.cancelAction)
                Button("确认", action: verify)
                    .buttonStyle(DuoButtonStyle())
                    .frame(width: 140)
                    .disabled(lockSeconds > 0)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(30)
        .frame(width: 380)
        .background(Duo.bg)
        .onAppear(perform: makeQuestion)
        .task(id: lockEpoch) {
            guard lockSeconds > 0 else { return }
            while lockSeconds > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                lockSeconds = max(0, lockSeconds - 1)
            }
        }
    }

    private func makeQuestion() {
        // 难度随答错次数递增：两位数×一位数对 10 岁以上目标用户偏弱，
        // 连错后第二个乘数升到两位数（冷却照旧叠加）
        let bRange = wrongAttempts >= 2 ? 23...89 : 3...9
        question = (Int.random(in: 23...89), Int.random(in: bRange))
        answer = ""
        wrong = false
    }

    private func verify() {
        guard lockSeconds == 0 else { return }
        guard Int(answer.trimmingCharacters(in: .whitespaces)) == question.a * question.b else {
            wrong = true
            wrongAttempts += 1
            // 冷却随答错次数递增；出题也换一道，背答案没有意义
            lockSeconds = wrongAttempts >= 3 ? 30 : (wrongAttempts == 2 ? 10 : 3)
            lockEpoch += 1
            makeQuestion()
            return
        }
        onPass()
        dismiss()
    }
}
