import SwiftUI
import UniformTypeIdentifiers
import TypingLandCore

/// 成长记录：多邻国个人页样式 —— 等级横幅 + 彩色统计瓦片 + 世界进度 + 徽章图鉴
struct StatsView: View {
    @Environment(AppModel.self) private var appModel
    /// 导出结果反馈（成功/失败），几秒后自动消失
    @State private var exportMessage: String?
    @State private var exportFailed = false

    var body: some View {
        ScrollView {
            if let profile = appModel.current {
                VStack(spacing: 20) {
                    HStack {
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
                    levelCard(profile)
                    statTiles(profile)
                    diagnosticsCard(profile)
                    worldsCard(profile)
                    badgesCard(profile)
                }
                .padding(28)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Duo.bg)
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

        return VStack(alignment: .leading, spacing: 14) {
            Text("指法诊断".uppercased())
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.dim)

            if fingerHits.isEmpty && fingerErrors.isEmpty {
                Text("完成几次练习后，这里会出现你的指法画像 🔍")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Duo.dim)
            } else {
                // 手指准确率条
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
                            VStack(spacing: 4) {
                                Text(finger.shortName)
                                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Duo.text)
                                Text(acc.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(accuracyColor(acc))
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

    // MARK: 等级

    private func levelCard(_ profile: PlayerProfile) -> some View {
        let progress = LevelCurve.progress(forCorrect: profile.totalCorrect)
        return HStack(spacing: 22) {
            ZStack {
                Circle().fill(Duo.yellow)
                    .frame(width: 92, height: 92)
                    .shadow(color: Duo.yellowEdge, radius: 0, x: 0, y: 5)
                Circle().strokeBorder(.white, lineWidth: 5).frame(width: 92, height: 92)
                VStack(spacing: -2) {
                    Text("\(progress.level)")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Duo.text)
                    Text("LV").font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(Duo.text.opacity(0.7))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(profile.name)
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                if progress.needed > 0 {
                    Text("再正确 \(progress.needed - progress.current) 键升到 LV \(progress.level + 1)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                } else {
                    Text("已达最高等级 🎉")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.green)
                }
                DuoProgress(value: fraction(progress), color: Duo.yellow)
            }
            Spacer()
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
    }

    private func fraction(_ p: (level: Int, current: Int, needed: Int)) -> Double {
        p.needed > 0 ? Double(p.current) / Double(p.needed) : 1
    }

    // MARK: 统计瓦片

    private func statTiles(_ profile: PlayerProfile) -> some View {
        let minutes = Int(profile.totalSeconds / 60)
        let avgCPM = profile.totalSeconds > 0 ? Double(profile.totalCorrect) / (profile.totalSeconds / 60) : 0.0
        let avgWPM = avgCPM / 5.0
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                DuoStatTile(icon: "checkmark.circle", value: "\(profile.totalCorrect)",
                            label: "累计正确", color: Duo.green)
                DuoStatTile(icon: "target", value: "\(Int((profile.accuracy * 100).rounded()))%",
                            label: "总准确率", color: Duo.blue)
                DuoStatTile(icon: "clock", value: "\(minutes)m",
                            label: "练习时长", color: Duo.orange)
                DuoStatTile(icon: "flag.checkered",
                            value: "\(profile.stageStars.values.filter { $0 >= 1 }.count)",
                            label: "通关关卡", color: Duo.purple)
            }
            HStack(spacing: 12) {
                DuoStatTile(icon: "speedometer", value: "\(Int(avgCPM.rounded()))",
                            label: "平均 CPM", color: Duo.blue)
                DuoStatTile(icon: "textformat.abc", value: "\(Int(avgWPM.rounded()))",
                            label: "平均 WPM", color: Duo.green)
                DuoStatTile(icon: "flame", value: "\(profile.dailyStreak)",
                            label: "连续天数", color: Duo.orange)
                DuoStatTile(icon: "list.number", value: "\(profile.sessionHistory.count)",
                            label: "练习次数", color: Duo.purple)
            }
        }
    }

    // MARK: 世界进度

    private func worldsCard(_ profile: PlayerProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("世界进度".uppercased())
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.dim)
            ForEach(appModel.curriculum.worlds) { world in
                let stars = profile.stageStars
                let earned = world.stages.reduce(0) { $0 + (stars[$1.id] ?? 0) }
                let total = world.stages.count * 3
                let cleared = world.stages.filter { (stars[$0.id] ?? 0) >= 1 }.count
                let palette = Duo.worldPalette(world.colorHex)
                HStack(spacing: 14) {
                    Image(systemName: "globe.asia.australia.fill")
                        .foregroundStyle(palette.color)
                        .frame(width: 22)
                    Text(world.name)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.text)
                        .frame(width: 90, alignment: .leading)
                    DuoProgress(value: total > 0 ? Double(earned) / Double(total) : 0,
                                color: palette.color)
                    Text("\(cleared)/\(world.stages.count)")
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

    // MARK: 徽章图鉴

    private func badgesCard(_ profile: PlayerProfile) -> some View {
        let owned = Set(profile.badges)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("徽章图鉴".uppercased())
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.dim)
                Spacer()
                Text("\(owned.count) / \(BadgeEngine.catalog.count)")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Duo.dim)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(BadgeEngine.catalog) { badge in
                    let has = owned.contains(badge.id)
                    VStack(spacing: 6) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(has ? Duo.yellow.opacity(0.2) : Color(hex: "#F1F1F5"))
                                .frame(width: 46, height: 46)
                            Image(systemName: badge.icon)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(has ? Duo.orange : Duo.lockedIcon)
                        }
                        Text(badge.name)
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(has ? Duo.text : Duo.lockedIcon)
                        Text(badge.detail)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Duo.dim.opacity(0.8))
                            .multilineTextAlignment(.center)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Duo.snow)
                            .shadow(color: Duo.border, radius: 0, x: 0, y: 2)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(has ? Duo.yellow : Duo.border, lineWidth: 2)
                    )
                }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
    }
}
