import SwiftUI
import UniformTypeIdentifiers
import TypingLandCore

// MARK: - 报告页：家长 / 数据复盘视角
// 从旧「成长记录」长页里拆出来的数据面：激励面（等级/徽章/世界进度）留在成长页，
// 这里只放诊断与明细。儿童档案（学打字目标）从成长页进入需过家长门，成人档案直达。

struct ReportView: View {
    @Environment(AppModel.self) private var appModel
    /// 导出结果反馈（成功/失败），几秒后自动消失
    @State private var exportMessage: String?
    @State private var exportFailed = false

    var body: some View {
        ScrollView {
            if let profile = appModel.current {
                VStack(spacing: 20) {
                    HStack {
                        Text("指法诊断 · 词书进度 · 生词明细")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Duo.dim)
                        Spacer()
                        Button {
                            exportCSV(profile)
                        } label: {
                            Label("导出 CSV", systemImage: "square.and.arrow.up")
                                .font(.system(size: 12, weight: .heavy, design: .rounded))
                        }
                        .buttonStyle(DuoSecondaryButtonStyle())
                        .frame(width: 150)
                        .help("把练习历史导出为 CSV（Excel 可打开）")

                        if let message = exportMessage {
                            Label(message, systemImage: exportFailed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(exportFailed ? Duo.red : Duo.green)
                                .task(id: message) {
                                    try? await Task.sleep(for: .seconds(4))
                                    exportMessage = nil
                                }
                        }
                    }
                    diagnosticsCard(profile)
                    if !appModel.curriculum.vocabWorlds.isEmpty {
                        vocabBooksCard(profile)
                    }
                    wordMistakesCard(profile)
                }
                .padding(28)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Duo.bg)
        .navigationTitle("报告")
    }

    // MARK: CSV 导出

    private func exportCSV(_ profile: PlayerProfile) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "csv") ?? .plainText]
        panel.nameFieldStringValue = "typingland-history.csv"
        panel.message = "导出 \(profile.name) 的练习历史"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // BOM：让 Excel 正确识别 UTF-8 中文表头
        let csv = "\u{FEFF}" + HistoryExporter.csv(profile: profile)
        do {
            try csv.data(using: .utf8)?.write(to: url, options: .atomic)
            exportFailed = false
            exportMessage = "已导出到 \(url.lastPathComponent)"
        } catch {
            exportFailed = true
            exportMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    // MARK: 指法诊断

    /// 各手指均速（CPM）：由跨局双字计时按手指加权平均换算（60000 ÷ 平均毫秒）
    private func fingerSpeeds(_ profile: PlayerProfile) -> [Int: Double] {
        let layout = appModel.keyboardLayout
        var weightedMs: [Int: Double] = [:]
        var hits: [Int: Int] = [:]
        for (_, mastery) in MasteryModel.keyMastery(records: profile.sessionHistory) {
            guard let ms = mastery.avgMs,
                  let finger = layout.physicalKey(for: mastery.key)?.key.fingerKind,
                  finger != .none else { continue }
            weightedMs[finger.rawValue, default: 0] += ms * Double(mastery.hitCount)
            hits[finger.rawValue, default: 0] += mastery.hitCount
        }
        var speeds: [Int: Double] = [:]
        for (finger, sum) in weightedMs {
            guard let hit = hits[finger], hit > 0 else { continue }
            speeds[finger] = 60_000 / (sum / Double(hit))
        }
        return speeds
    }

    private func diagnosticsCard(_ profile: PlayerProfile) -> some View {
        // 聚合全部练习记录
        var fingerHits: [Int: Int] = [:]
        var fingerErrors: [Int: Int] = [:]
        var pairs: [String: Int] = [:]
        for record in profile.sessionHistory {
            for (f, n) in record.fingerHitCounts { fingerHits[f, default: 0] += n }
            for (f, n) in record.fingerErrorCounts { fingerErrors[f, default: 0] += n }
            for (p, n) in record.confusionPairs { pairs[p, default: 0] += n }
        }
        let speeds = fingerSpeeds(profile)

        return VStack(alignment: .leading, spacing: 14) {
            Text("指法诊断".uppercased())
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.dim)

            if fingerHits.isEmpty && fingerErrors.isEmpty {
                Text("完成几次练习后，这里会出现指法画像 🔍")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Duo.dim)
            } else {
                // 手指准确率 + 均速
                VStack(alignment: .leading, spacing: 8) {
                    Text("各手指准确率")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(Duo.dim)
                        .textCase(.uppercase)
                    HStack(spacing: 6) {
                        ForEach([Finger.leftPinky, .leftRing, .leftMiddle, .leftIndex, .thumb,
                                 .rightIndex, .rightMiddle, .rightRing, .rightPinky], id: \.self) { finger in
                            let hits = fingerHits[finger.rawValue] ?? 0
                            let errs = fingerErrors[finger.rawValue] ?? 0
                            let total = hits + errs
                            let acc: Double? = total > 0 ? Double(hits) / Double(total) : nil
                            let speed = speeds[finger.rawValue]
                            VStack(spacing: 4) {
                                Text(finger.shortName)
                                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Duo.text)
                                Text(acc.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(accuracyColor(acc))
                                Text(speed.map { "\(Int($0.rounded())) CPM" } ?? " ")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(speedColor(cpm: speed))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(acc.map { _ in Duo.snow } ?? Color(hex: "#F1F1F5"))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(acc.map { accuracyColor($0).opacity(0.5) } ?? Duo.border,
                                                  lineWidth: 2)
                            )
                        }
                    }
                    Text("小字为该手指均速（双字计时统计，越大越快）；由目标速度换算颜色")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Duo.dim.opacity(0.8))
                }

                // 混淆键对 Top 5
                if !pairs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("混淆键对 TOP 5")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.dim)
                            .textCase(.uppercase)
                        let top = pairs.sorted { $0.value > $1.value }.prefix(5)
                        let maxCount = top.first?.value ?? 1
                        ForEach(Array(top), id: \.key) { pair, count in
                            HStack(spacing: 10) {
                                Text(pair.replacingOccurrences(of: "→", with: " → "))
                                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(Duo.text)
                                    .frame(width: 90, alignment: .leading)
                                GeometryReader { proxy in
                                    Capsule()
                                        .fill(Duo.red.opacity(0.75))
                                        .frame(width: proxy.size.width * CGFloat(count) / CGFloat(maxCount))
                                }
                                Text("\(count)")
                                    .font(.system(size: 11, weight: .bold)).monospacedDigit()
                                    .foregroundStyle(Duo.dim)
                            }
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
    }

    private func accuracyColor(_ acc: Double?) -> Color {
        guard let acc else { return Duo.lockedIcon }
        if acc >= 0.95 { return Duo.green }
        if acc >= 0.88 { return Duo.yellow }
        return Duo.red
    }

    /// 手指均速着色：与掌握度同一把尺（目标 60 CPM → 置信度 = 1000ms ÷ 均速毫秒）
    private func speedColor(cpm: Double?) -> Color {
        guard let cpm else { return Duo.lockedIcon.opacity(0) }   // 无数据占位隐藏
        return MasteryLevel(confidence: cpm / MasteryModel.defaultTargetCPM).duoColor
    }

    // MARK: 词书进度（词书馆的隐藏世界）

    private func vocabBooksCard(_ profile: PlayerProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("词书进度".uppercased())
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.dim)
            ForEach(appModel.curriculum.vocabWorlds) { book in
                let stars = profile.stageStars
                let progress = appModel.curriculum.bookProgress(of: book, stars: stars)
                let palette = Duo.worldPalette(book.colorHex)
                HStack(spacing: 14) {
                    Image(systemName: Duo.categoryIcon(book.category))
                        .foregroundStyle(palette.color)
                        .frame(width: 22)
                    Text(book.name)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.text)
                        .frame(width: 90, alignment: .leading)
                    DuoProgress(value: progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0,
                                color: palette.color)
                    Text("\(progress.done)/\(progress.total)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Duo.dim)
                        .frame(width: 52, alignment: .trailing)
                }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
    }

    // MARK: 生词本明细（只读；复习入口在「背单词」Tab 顶部）

    private func wordMistakesCard(_ profile: PlayerProfile) -> some View {
        let mistakes = VocabNotebook.mistakes(profile: profile)
        return Group {
            if !mistakes.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("生词本".uppercased())
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(Duo.dim)
                    let maxScore = mistakes.first?.score ?? 1
                    ForEach(mistakes.prefix(8)) { item in
                        HStack(spacing: 10) {
                            Text(item.word)
                                .font(.system(size: 13, weight: .heavy, design: .monospaced))
                                .foregroundStyle(Duo.red)
                                .frame(width: 120, alignment: .leading)
                                .lineLimit(1)
                            Text(appModel.curriculum.meta(for: item.word)?.translation ?? "")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(Duo.dim)
                                .lineLimit(1)
                                .frame(maxWidth: 200, alignment: .leading)
                            GeometryReader { proxy in
                                Capsule()
                                    .fill(Duo.red.opacity(0.6))
                                    .frame(width: proxy.size.width * CGFloat(item.score / maxScore),
                                           height: 8, alignment: .leading)
                            }
                            .frame(height: 8)
                        }
                    }
                    Text("打错的词会自动进生词本，答对后逐渐淡出；到「背单词」页可一键复习。")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
            }
        }
    }
}
