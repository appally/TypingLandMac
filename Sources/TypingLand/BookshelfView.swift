import SwiftUI
import TypingLandCore

// MARK: - 词书馆：考试级词书的书架与章节列表
// 词书是隐藏世界（hidden == true，不进世界地图），这里提供独立的线性学习界面：
// 书架封面网格 → 书详情（进度 + 练习形式 + List 章节列表）→ 复用练习场/结算页。
// 进度仍走 stageStars 记账，与世界主线完全同一套管线。

struct BookshelfView: View {
    @Environment(AppModel.self) private var appModel

    enum BookRoute: Hashable {
        case book(Int)                 // 词书世界 id
        case practice(SessionPlan)
        case review(SessionPlan)       // 生词本复习（不挂关卡，记 .vocab）
    }

    @State private var path: [BookRoute] = []
    @State private var category: String? = nil   // nil = 全部

    /// 词书馆出现的分类（只列已装词书的分类，避免空分组）
    private var availableCategories: [(id: String?, label: String)] {
        let present = Set(appModel.curriculum.vocabWorlds.compactMap(\.category))
        var list: [(id: String?, label: String)] = [(nil, "全部")]
        for (id, label) in Self.allCategories where present.contains(id) {
            list.append((id, label))
        }
        return list
    }

    static let allCategories: [(id: String, label: String)] = [
        ("junior", "初中"), ("senior", "高中"),
        ("cet4", "四级"), ("cet6", "六级"), ("kaoyan", "考研"), ("tem", "专四专八"),
        ("ielts", "雅思"), ("toefl", "托福"), ("gre", "GRE"),
        ("sat", "SAT"), ("gmat", "GMAT"), ("bec", "商务"),
    ]

    private var filteredBooks: [WorldData] {
        let books = appModel.curriculum.vocabWorlds
        guard let category else { return books }
        return books.filter { $0.category == category }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if appModel.curriculum.vocabWorlds.isEmpty {
                    emptyState
                } else {
                    shelf
                }
            }
            .background(Duo.bg)
            #if DEBUG
            // 诊断钩子：TYPINGLAND_DIAG_PUSH=vocab 直达第一本书第一课的「看义打词」练习场
            // （无头截图验证顶栏/提示栏布局，与 MainView/WorldMapView 的 push 钩子同款，
            // 需配合 MainView 的同名钩子先落到本 Tab）。计划组装与 BookDetailView.vocabPlan
            // 的看义打词分支一致（书架层没有 drill 状态，就地内联）
            .task {
                guard ProcessInfo.processInfo.environment["TYPINGLAND_DIAG_PUSH"] == "vocab",
                      let book = appModel.curriculum.vocabWorlds.first,
                      let stage = book.stages.first,
                      let lesson = stage.lessons.first
                else { return }
                let curriculum = appModel.curriculum
                let units = curriculum.makeUnits(for: lesson)
                var hints: [String: WordMeta] = [:]
                for word in units { hints[word] = curriculum.meta(for: word) ?? WordMeta() }
                path.append(.practice(SessionPlan(
                    title: "\(book.name) · \(stage.title)",
                    subtitle: "\(lesson.title) · \(VocabDrill.seeMeaning.rawValue)",
                    units: units,
                    goals: curriculum.resolvedGoals(for: stage),
                    stageId: stage.id,
                    game: .plain,
                    mode: .freeTyping,
                    profileId: appModel.current?.id,
                    drill: .seeMeaning,
                    unitHints: hints.isEmpty ? nil : hints)))
            }
            #endif
            .navigationDestination(for: BookRoute.self) { route in
                switch route {
                case .book(let worldId):
                    if let world = appModel.curriculum.vocabWorlds.first(where: { $0.id == worldId }) {
                        BookDetailView(world: world) { plan in
                            path.append(.practice(plan))
                        }
                    }
                case .practice(let plan):
                    PracticeView(plan: plan) { result, diagnostics in
                        if let stageId = plan.stageId {
                            appModel.record(result, stageId: stageId, mode: .vocab,
                                            diagnostics: diagnostics,
                                            forProfile: plan.profileId)
                        } else {
                            appModel.recordFree(result, diagnostics: diagnostics,
                                                mode: .vocab,
                                                forProfile: plan.profileId)
                        }
                    }
                case .review(let plan):
                    PracticeView(plan: plan) { result, diagnostics in
                        appModel.recordFree(result, diagnostics: diagnostics,
                                            mode: .vocab,
                                            forProfile: plan.profileId)
                    }
                }
            }
        }
    }

    // MARK: 书架

    private var shelf: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                notebookCard
                if availableCategories.count > 2 {
                    // 分类横滚胶囊行：十几个分类的 segmented 控件在窄窗口会挤压变形，
                    // 胶囊行可横向滚动，选中态与顶栏 Tab 药丸同一套视觉语言
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(availableCategories, id: \.id) { cat in
                                let selected = category == cat.id
                                Button {
                                    category = cat.id
                                } label: {
                                    Text(cat.label)
                                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                                        .foregroundStyle(selected ? .white : Duo.dim)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(selected ? Duo.green : Duo.snow))
                                        .overlay(Capsule().strokeBorder(
                                            selected ? Duo.green : Duo.border, lineWidth: 2))
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 2)
                        .padding(.vertical, 2)
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 20)], spacing: 24) {
                    ForEach(filteredBooks) { book in
                        let stars = appModel.current?.stageStars ?? [:]
                        let progress = appModel.curriculum.bookProgress(of: book, stars: stars)
                        BookCardView(book: book,
                                     done: progress.done,
                                     total: progress.total) {
                            path.append(.book(book.id))
                        }
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 24)
            .padding(.bottom, 40)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: 生词本复习卡（词书练习打错的词在这里一键复习；成长/报告页只留只读明细）

    @ViewBuilder
    private var notebookCard: some View {
        if let profile = appModel.current,
           let plan = VocabNotebook.reviewPlan(profile: profile,
                                               curriculum: appModel.curriculum) {
            let entries = VocabNotebook.mistakes(profile: profile)
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.stack.badge.plus")
                            .foregroundStyle(Duo.red)
                        Text("生词本")
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.text)
                        Text("\(entries.count) 个待复习")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Duo.dim)
                    }
                    HStack(spacing: 6) {
                        ForEach(entries.prefix(6)) { entry in
                            Text(entry.word)
                                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                                .foregroundStyle(Duo.red)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Duo.red.opacity(0.08)))
                                .overlay(Capsule().strokeBorder(Duo.red.opacity(0.3), lineWidth: 1))
                        }
                        if entries.count > 6 {
                            Text("…")
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(Duo.dim)
                        }
                    }
                }
                Spacer()
                Button {
                    path.append(.review(plan))
                } label: {
                    Label("复习 \(min(entries.count, 15)) 词", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(DuoButtonStyle(color: Duo.red, edge: Duo.redEdge))
                .frame(width: 160)
                .help("看义打词，把生词再拼一遍")
            }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Duo.snow)
                    .shadow(color: Duo.border, radius: 0, x: 0, y: 3)
            )
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
        }
    }

    // MARK: 书卡：书名只在封面出现（像真书），下方只留元信息 + 三态状态行

    private struct BookCardView: View {
        let book: WorldData
        let done: Int
        let total: Int
        let onOpen: () -> Void

        @State private var hovered = false

        private var palette: (color: Color, edge: Color) { Duo.worldPalette(book.colorHex) }

        var body: some View {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 8) {
                    BookCoverView(title: book.name,
                                  icon: Duo.categoryIcon(book.category),
                                  colorHex: book.colorHex)
                    Text(book.subtitle)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.dim)
                        .lineLimit(1)
                    Spacer(minLength: 10)
                    statusRow
                }
                .padding(12)
                // 撑满格子：同一行卡片等高，CTA 基线对齐
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Duo.snow)
                        .shadow(color: Duo.border, radius: 0, x: 0, y: hovered ? 6 : 3)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(hovered ? palette.color.opacity(0.5) : Duo.border, lineWidth: 2)
                )
                .offset(y: hovered ? -2 : 0)
                .animation(.spring(response: 0.2, dampingFraction: 0.7), value: hovered)
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .help("打开「\(book.name)」：选练习形式、从任意章节开练")
        }

        /// 三态：已完成打勾；未开始不给空进度条，直接给行动召唤；进行中才出进度条 + 继续
        @ViewBuilder
        private var statusRow: some View {
            if total > 0 && done >= total {
                statusLabel("已完成", icon: "checkmark.circle.fill")
            } else if done == 0 {
                statusLabel("开始学习", icon: "chevron.right")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    DuoProgress(value: Double(done) / Double(max(total, 1)),
                                color: palette.color,
                                height: 10)
                    HStack(spacing: 4) {
                        Text("\(done)/\(total) 课")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Duo.dim)
                        Spacer()
                        statusLabel("继续", icon: "chevron.right")
                    }
                }
            }
        }

        private func statusLabel(_ text: String, icon: String) -> some View {
            HStack(spacing: 3) {
                Text(text)
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .heavy))
            }
            .font(.system(size: 12, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(palette.color)
        }
    }

    // MARK: 空状态（未装词书）

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "books.vertical")
                .font(.system(size: 52, weight: .bold))
                .foregroundStyle(Duo.lockedIcon)
            Text("书架还没有书")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.text)
            Text("在「设置 → 词库」导入词包 .json 文件，新词书立即出现在书架。\n词包可通过官网提供的配套工具生成（四级 / 考研 / 雅思等 50+ 本）。")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Duo.dim)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

// MARK: - 生成式书封（程序化绘制，不用真实教材封面照片：版权 + 风格一致）

struct BookCoverView: View {
    let title: String
    let icon: String
    let colorHex: String

    var body: some View {
        let palette = Duo.worldPalette(colorHex)
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [palette.color, palette.edge],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            // 左侧书脊：高光 + 折痕
            HStack(spacing: 0) {
                Rectangle().fill(Color.white.opacity(0.25)).frame(width: 9)
                Rectangle().fill(Color.black.opacity(0.10)).frame(width: 2)
                Spacer()
            }
            Image(systemName: icon)
                .font(.system(size: 46, weight: .bold))
                .foregroundStyle(.white.opacity(0.92))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: -12)
            Text(title)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.20))
        }
        .aspectRatio(0.74, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(palette.edge, lineWidth: 2))
        .shadow(color: palette.edge, radius: 0, x: 0, y: 4)
    }
}

// MARK: - 书详情：进度头 + 练习形式选择 + List 章节列表

struct BookDetailView: View {
    @Environment(AppModel.self) private var appModel
    let world: WorldData
    let onStart: (SessionPlan) -> Void

    /// 练习形式（记忆上次选择；例句模式在书内无例句数据时不可选）
    @State private var drill: VocabDrill = VocabDrill(
        rawValue: UserDefaults.standard.string(forKey: "TypingLand.vocabDrill") ?? "") ?? .seeWord
    @State private var hasSentences = false

    private var palette: (color: Color, edge: Color) { Duo.worldPalette(world.colorHex) }
    private var stars: [Int: Int] { appModel.current?.stageStars ?? [:] }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                headerCard
                drillPicker
                chapterList
            }
            .padding(28)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Duo.bg)
        .navigationTitle(world.name)
        .onAppear {
            hasSentences = bookHasSentences()
            // 记住的例句模式带进一本无例句的书：@State 新建即为 false，onChange 不触发，
            // 必须进场同步校正，否则选择器空选、开课即 0 单元死局
            if !hasSentences && drill == .sentence { drill = .seeWord }
        }
    }

    // MARK: 书头卡片

    private var headerCard: some View {
        let progress = appModel.curriculum.bookProgress(of: world, stars: stars)
        let fraction = progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0
        let words = appModel.curriculum.wordCount(of: world)
        return HStack(spacing: 20) {
            BookCoverView(title: world.name,
                          icon: Duo.categoryIcon(world.category),
                          colorHex: world.colorHex)
                .frame(width: 116)
            VStack(alignment: .leading, spacing: 8) {
                Text(world.subtitle)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.dim)
                DuoProgress(value: fraction, color: palette.color)
                Text(progress.done >= progress.total && progress.total > 0
                     ? "全书完成 🎉 可再刷巩固课时提速"
                     : "\(progress.done)/\(progress.total) 课 · \(words) 词")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Duo.text)
                Button {
                    startNext()
                } label: {
                    Text(progress.done == 0 ? "开始学习" : (progress.done >= progress.total ? "再学一轮" : "继续学习"))
                }
                .buttonStyle(DuoButtonStyle(color: palette.color, edge: palette.edge))
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 16).fill(Duo.snow))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
    }

    // MARK: 练习形式选择（词书特有：看词打字 / 看义打词 / 听写 / 例句）

    private var drillPicker: some View {
        HStack(spacing: 12) {
            Text("练习形式")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(Duo.dim)
                .textCase(.uppercase)
            Picker("练习形式", selection: $drill) {
                // 书内没有例句数据时直接不出现例句选项（不能用 disabled：
                // 恰好停在例句模式会把选择器锁死）
                ForEach(availableDrills) { d in
                    Text(d.rawValue).tag(d)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 460)
            Spacer()
            if drill.hidesTarget {
                Text(drill == .dictation ? "听音拼写 · 宽松模式" : "凭记忆拼写 · 宽松模式")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.orange)
            }
        }
        .padding(.horizontal, 4)
        .onChange(of: drill) { _, v in
            UserDefaults.standard.set(v.rawValue, forKey: "TypingLand.vocabDrill")
        }
        .onChange(of: hasSentences) { _, has in
            if !has && drill == .sentence { drill = .seeWord }
        }
    }

    /// 当前书可选的练习形式（无例句数据的书不含例句模式）
    private var availableDrills: [VocabDrill] {
        VocabDrill.allCases.filter { $0 != .sentence || hasSentences }
    }

    // MARK: 章节列表（List N：学词分块 + 巩固，课时以行内胶囊直接开练）

    private var chapterList: some View {
        VStack(spacing: 12) {
            ForEach(world.stages) { stage in
                chapterRow(stage)
            }
        }
    }

    private func chapterRow(_ stage: StageData) -> some View {
        let unlocked = appModel.curriculum.isUnlocked(stage, stars: stars)
        let best = stars[stage.id] ?? 0
        let stageWords = stageWordCount(stage)
        return HStack(spacing: 14) {
            // List 序号徽章
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(unlocked ? palette.color : Duo.locked)
                    .frame(width: 48, height: 48)
                    .shadow(color: unlocked ? palette.edge : Duo.lockedEdge, radius: 0, x: 0, y: 3)
                Text("\(stage.index)")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(unlocked ? .white : Duo.lockedIcon)
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(stage.title)
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(unlocked ? Duo.text : Duo.dim)
                    Text("\(stageWords) 词")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Duo.dim)
                    if !unlocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Duo.lockedIcon)
                            .help("先通过上一课")
                    }
                }
                // 课时胶囊：学词 A/B/C + 巩固，点一个练一局
                HStack(spacing: 8) {
                    ForEach(stage.lessons) { lesson in
                        lessonPill(lesson, stage: stage, unlocked: unlocked)
                    }
                }
            }
            Spacer()
            // 星级行
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: i < best ? "star.fill" : "star")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(i < best ? Duo.yellow : Duo.border)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Duo.snow)
                .shadow(color: Duo.border, radius: 0, x: 0, y: 3)
        )
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Duo.border, lineWidth: 2))
        .opacity(unlocked ? 1 : 0.75)
    }

    private func lessonPill(_ lesson: LessonData, stage: StageData, unlocked: Bool) -> some View {
        let game = effectiveGame(for: lesson)
        let hasContent = lessonReady(lesson)
        return Button {
            onStart(vocabPlan(world: world, stage: stage, lesson: lesson))
        } label: {
            HStack(spacing: 5) {
                Image(systemName: drill.hidesTarget ? "keyboard" : game.icon)
                    .font(.system(size: 10, weight: .bold))
                Text(lesson.title)
                    .lineLimit(1)
            }
            .font(.system(size: 11, weight: .heavy, design: .rounded))
            .foregroundStyle(unlocked && hasContent ? palette.color : Duo.lockedIcon)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(palette.color.opacity(unlocked ? 0.12 : 0.06)))
            .overlay(Capsule().strokeBorder(palette.color.opacity(0.4), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .disabled(!unlocked || !hasContent)
        .help(hasContent ? "开始「\(lesson.title)」"
                         : (drill == .sentence ? "本课词表暂无例句" : "词表缺失"))
    }

    /// 课时在当前练习形式下是否可练：例句模式的单元来自本课时词表，
    /// 还要求词表里至少一个词带例句，否则会组出 0 单元死局
    private func lessonReady(_ lesson: LessonData) -> Bool {
        if drill == .sentence && !lessonHasSentences(lesson) { return false }
        return lessonHasContent(lesson)
    }

    /// 课时是否可练：只查词表非空，不做随机抽样（makeUnits 每次渲染都会重新洗牌）
    private func lessonHasContent(_ lesson: LessonData) -> Bool {
        switch lesson.content {
        case .wordSet(let id, _): return !(appModel.curriculum.wordSets[id] ?? []).isEmpty
        case .characters(let chars, _): return !chars.isEmpty
        case .pairs: return !CurriculumStore.baseKeys.isEmpty
        }
    }

    /// 本课时词表是否有词带例句（例句模式按课逐词检查，书级检查只决定入口是否显示）
    private func lessonHasSentences(_ lesson: LessonData) -> Bool {
        guard case .wordSet(let id, _) = lesson.content else { return false }
        let curriculum = appModel.curriculum
        return (curriculum.wordSets[id] ?? []).contains {
            curriculum.meta(for: $0)?.sentence != nil
        }
    }

    // MARK: 数据辅助

    /// 章节词数：章节内所有课时引用词表的词并集（分块 + 全列表引用同一批词）
    private func stageWordCount(_ stage: StageData) -> Int {
        var ids: [String] = []
        for lesson in stage.lessons {
            if case .wordSet(let id, _) = lesson.content { ids.append(id) }
        }
        var words: Set<String> = []
        for id in ids { words.formUnion(appModel.curriculum.wordSets[id] ?? []) }
        return words.count
    }

    /// 看义打词/听写/例句必须用打字卡（游戏场景会亮出目标词，等于泄题）
    private func effectiveGame(for lesson: LessonData) -> GameKind {
        drill.hidesTarget || drill == .sentence ? .plain : GameKind(id: lesson.game)
    }

    private func bookHasSentences() -> Bool {
        let curriculum = appModel.curriculum
        for stage in world.stages {
            for lesson in stage.lessons {
                if case .wordSet(let id, _) = lesson.content {
                    for word in curriculum.wordSets[id] ?? [] {
                        if curriculum.meta(for: word)?.sentence != nil { return true }
                    }
                }
            }
        }
        return false
    }

    /// 继续学习：第一个没拿星的章节的第一个"当前形式可练"课时；
    /// 该章没有可练课时（如例句模式下词表无例句）则顺延到下一章，绝不开 0 单元死局
    private func startNext() {
        let remaining = world.stages.drop { (stars[$0.id] ?? 0) != 0 }
        let searchOrder = remaining.isEmpty ? world.stages : Array(remaining)
        for stage in searchOrder {
            if let lesson = stage.lessons.first(where: lessonReady) {
                onStart(vocabPlan(world: world, stage: stage, lesson: lesson))
                return
            }
        }
    }

    /// 词书课时 → SessionPlan：按练习形式组装单元与逐词提示
    private func vocabPlan(world: WorldData, stage: StageData, lesson: LessonData) -> SessionPlan {
        let curriculum = appModel.curriculum
        let goals = curriculum.resolvedGoals(for: stage)
        let game = effectiveGame(for: lesson)
        // 回忆型练习用宽松模式：拼错标红继续，不把孩子卡在严关里
        var mode: ValidationMode = .blockOnError
        var units = curriculum.makeUnits(for: lesson)

        var hints: [String: WordMeta] = [:]
        switch drill {
        case .seeWord, .seeMeaning, .dictation:
            if drill != .seeWord { mode = .freeTyping }
            for word in units {
                hints[word] = curriculum.meta(for: word) ?? WordMeta()
            }
        case .sentence:
            mode = .freeTyping
            // 例句单元：本课时词表的例句（词书原始顺序），提示为句子翻译
            var words: [String] = []
            if case .wordSet(let id, _) = lesson.content {
                words = curriculum.wordSets[id] ?? []
            }
            var sentenceUnits: [(String, WordMeta)] = []
            for word in words {
                if let m = curriculum.meta(for: word), let s = m.sentence {
                    sentenceUnits.append((s, WordMeta(translation: m.sentenceCn ?? m.translation)))
                }
            }
            units = sentenceUnits.map(\.0)
            hints = Dictionary(sentenceUnits, uniquingKeysWith: { a, _ in a })
        }

        return SessionPlan(
            title: "\(world.name) · \(stage.title)",
            subtitle: "\(lesson.title) · \(drill.rawValue)",
            units: units,
            goals: goals,
            stageId: stage.id,
            game: game,
            mode: mode,
            profileId: appModel.current?.id,
            drill: drill,
            unitHints: hints.isEmpty ? nil : hints
        )
    }
}
