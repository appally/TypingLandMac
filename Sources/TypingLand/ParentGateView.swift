import SwiftUI

/// 家长门：删除/重命名档案等管理操作前，要求家长解一道两位数乘法。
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

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Duo.purple)

            VStack(spacing: 6) {
                Text("家长验证")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                Text(purpose)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                    .multilineTextAlignment(.center)
            }

            Text("\(question.a) × \(question.b) = ?")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.text)
                .padding(.vertical, 6)

            TextField("答案", text: $answer)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .frame(width: 160)
                .onSubmit(verify)

            if wrong {
                Text("答案不对，请家长来操作")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.red)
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
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(30)
        .frame(width: 380)
        .background(Duo.bg)
        .onAppear(perform: makeQuestion)
    }

    private func makeQuestion() {
        question = (Int.random(in: 11...19), Int.random(in: 3...9))
        answer = ""
        wrong = false
    }

    private func verify() {
        guard Int(answer.trimmingCharacters(in: .whitespaces)) == question.a * question.b else {
            wrong = true
            answer = ""
            return
        }
        onPass()
        dismiss()
    }
}
