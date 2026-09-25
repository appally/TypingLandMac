import SwiftUI
import TypeStarCore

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
    @State private var searchQuery: String = ""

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
        ("poem", "诗词"),
        ("primary", "小学"), ("junior", "初中"), ("senior", "高中"),
        ("cet4", "四级"), ("cet6", "六级"), ("kaoyan", "考研"), ("tem", "专四专八"),
        ("ielts", "雅思"), ("toefl", "托福"), ("gre", "GRE"),
        ("sat", "SAT"), ("gmat", "GMAT"), ("bec", "商务"),
    ]

    private var filteredBooks: [WorldData] {
        let books = appModel.curriculum.vocabWorlds
        var list = category == nil ? books : books.filter { $0.category == category }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            list = list.filter {
                $0.name.lowercased().contains(query) || $0.subtitle.lowercased().contains(query)
            }
        }
        // 按学业阶梯分类加权排序：诗词 → 初中 → 高中 → 四级 → 六级 → 考研 → 专四专八 → 雅思 → 托福 → GRE → SAT → GMAT → 商务
        let categoryOrder = ["poem": 0, "junior": 1, "senior": 3, "cet4": 4, "cet6": 5, "kaoyan": 6, "tem": 7,
                             "ielts": 8, "toefl": 9, "gre": 10, "sat": 11, "gmat": 12, "bec": 13]
        return list.sorted { a, b in
            let ordA = a.category.flatMap { categoryOrder[$0] } ?? 99
            let ordB = b.category.flatMap { categoryOrder[$0] } ?? 99
            if ordA != ordB { return ordA < ordB }
            return a.id < b.id
        }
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
            .background(CourseStyle.canvas)
            .onChange(of: appModel.tabResetTick["books"]) { _, _ in
                path.removeAll()
            }
            #if DEBUG
            // 诊断钩子：TYPESTAR_DIAG_PUSH=vocab 直达第一本书第一课的「看义打词」练习场
            // （无头截图验证顶栏/提示栏布局，与 MainView/WorldMapView 的 push 钩子同款，
            // 需配合 MainView 的同名钩子先落到本 Tab）。计划组装与 BookDetailView 同源
            .task {
                // 诊断钩子：TYPESTAR_DIAG_PUSH=book 直达书籍详情页（封面视觉回归用），
                // 可选 TYPESTAR_DIAG_BOOK_ID=<worldId> 指定书（词书馆显示序 ≠ curriculum 序）
                if ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "book" {
                    let wantId = ProcessInfo.processInfo
                        .environment["TYPESTAR_DIAG_BOOK_ID"].flatMap(Int.init)
                    if let book = appModel.curriculum.vocabWorlds
                        .first(where: { wantId == nil || $0.id == wantId }) {
                        path.append(.book(book.id))
                        return
                    }
                }
                // 诊断钩子：TYPESTAR_DIAG_PUSH=review 直达生词本复习局
                // （配 TYPESTAR_DIAG_SEED=1 的 wordMistakes 种子截复习卡/复习练习场）
                if ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "review",
                   let profile = appModel.current,
                   let plan = VocabNotebook.reviewPlan(profile: profile, curriculum: appModel.curriculum) {
                    path.append(.review(plan))
                    return
                }
                guard ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "vocab",
                      let wantId = ProcessInfo.processInfo
                          .environment["TYPESTAR_DIAG_BOOK_ID"].flatMap(Int.init),
                      let book = appModel.curriculum.vocabWorlds
                          .first(where: { $0.id == wantId }) ?? appModel.curriculum.vocabWorlds.first,
                      let stage = book.stages.first,
                      let lesson = stage.lessons.first
                else { return }
                // TYPESTAR_DIAG_DRILL 可指定练习形式（听写/例句截图用），默认看义打词
                let drill = VocabDrill(rawValue: ProcessInfo.processInfo
                    .environment[AppDiagnostics.diagDrill] ?? "") ?? .seeMeaning
                path.append(.practice(appModel.vocabPlan(
                    world: book, stage: stage, lesson: lesson, drill: drill)))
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
                    // .id：直达下一课时强制重建练习场（引擎/提示随新计划重来），
                    // 防止同一路径槽位复用旧局 @State
                    let next = appModel.nextVocabPlan(after: plan)
                    PracticeView(plan: plan,
                                 nextLabel: next.map { _ in "下一课" },
                                 onNext: next.map { n in { path[path.count - 1] = .practice(n) } }) { result, diagnostics in
                        let outcome: SessionOutcome?
                        if let stageId = plan.stageId {
                            outcome = appModel.record(result, stageId: stageId, mode: .vocab,
                                                      diagnostics: diagnostics,
                                                      forProfile: plan.profileId)
                        } else {
                            outcome = appModel.recordFree(result, diagnostics: diagnostics,
                                                          mode: .vocab,
                                                          forProfile: plan.profileId)
                        }
                        // FSRS 记忆调度入账：打对的词记 good，错词按错次记 hard/again
                        appModel.applyVocabSchedule(plan: plan, diagnostics: diagnostics,
                                                    forProfile: plan.profileId)
                        return outcome
                    }
                    .id(plan.id)
                case .review(let plan):
                    PracticeView(plan: plan) { result, diagnostics in
                        let outcome = appModel.recordFree(result, diagnostics: diagnostics,
                                                          mode: .vocab,
                                                          forProfile: plan.profileId)
                        // 复习局入 FSRS：这次回忆表现直接决定下次到期时间
                        appModel.applyVocabSchedule(plan: plan, diagnostics: diagnostics,
                                                    forProfile: plan.profileId)
                        return outcome
                    }
                }
            }
        }
    }

    // MARK: 书架

    private var shelf: some View {
        ScrollViewReader { proxy in
            ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                shelfBanner
                notebookCard

                // 一行搞定检索：分类轻量文字胶囊（左，横滚）+ 搜索（右）
                HStack(spacing: 14) {
                    if availableCategories.count > 2 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 2) {
                                ForEach(availableCategories, id: \.id) { cat in
                                    let selected = category == cat.id
                                    Button {
                                        category = cat.id
                                    } label: {
                                        Text(cat.label)
                                            .font(.system(size: 13,
                                                          weight: selected ? .semibold : .medium))
                                            .foregroundStyle(selected
                                                ? Star.aurora.darkened(0.25)
                                                : Duo.dim)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(
                                                Capsule().fill(selected
                                                    ? Star.aurora.opacity(0.12)
                                                    : .clear)
                                            )
                                            .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .cursor(.pointingHand)
                                }
                            }
                            .padding(.horizontal, 2)
                            .padding(.vertical, 2)
                        }
                    }
                    Spacer(minLength: 10)
                    searchField
                }

                if filteredBooks.isEmpty && !searchQuery.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 36, weight: .bold))
                            .foregroundStyle(Duo.lockedIcon)
                        Text("未找到与「\(searchQuery)」匹配的词书")
                            .font(.system(size: 14, weight: .heavy, design: .rounded))
                            .foregroundStyle(Duo.dim)
                        Button("清除搜索") {
                            searchQuery = ""
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Duo.green)
                        .cursor(.pointingHand)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else if category == nil
                            && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // 全部视图：按学段分节——节头色标即分类色图例，扫读靠分区不靠滚动
                    ForEach(groupedSections) { section in
                        VStack(alignment: .leading, spacing: 12) {
                            shelfSectionHeader(label: section.label,
                                               color: section.color,
                                               count: section.books.count)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 20)],
                                      spacing: 24) {
                                ForEach(section.books) { book in
                                    bookCard(book)
                                }
                            }
                        }
                        .id("section-\(section.label)")
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 20)], spacing: 24) {
                        ForEach(filteredBooks) { book in
                            bookCard(book)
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
            #if DEBUG
            .task {
                // 诊断钩子：TYPESTAR_DIAG_SCROLL=<学段名> 滚动到对应分节（书架视觉回归截图用）
                guard let target = ProcessInfo.processInfo.environment[AppDiagnostics.diagScroll] else { return }
                try? await Task.sleep(for: .seconds(1.2))
                withAnimation(.easeInOut(duration: 0.4)) {
                    proxy.scrollTo("section-\(target)", anchor: .top)
                }
            }
            #endif
        }
    }

    /// 一行搞定检索：搜索框（右侧，窄）
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Duo.dim)
            TextField("搜索词书…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Duo.text)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Duo.dim)
                }
                .buttonStyle(.plain)
                .cursor(.pointingHand)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11).fill(Duo.snow)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(CourseStyle.hairline, lineWidth: 1)
        )
        .frame(width: 190)
    }

    /// 一张书卡：进度与词数在父层算好传入（与书详情页头卡同源）
    private func bookCard(_ book: WorldData) -> some View {
        let stars = appModel.current?.stageStars ?? [:]
        let progress = appModel.curriculum.bookProgress(of: book, stars: stars)
        return BookCardView(book: book,
                            done: progress.done,
                            total: progress.total,
                            wordCount: appModel.curriculum.wordCount(of: book)) {
            path.append(.book(book.id))
        }
    }

    /// 学段分节（全部视图）：filteredBooks 已按学段排序，分桶保序即可
    private struct ShelfSection: Identifiable {
        let label: String
        let color: Color
        let books: [WorldData]
        var id: String { label }
    }

    private var groupedSections: [ShelfSection] {
        var buckets: [String: [WorldData]] = [:]
        for book in filteredBooks {
            buckets[book.category ?? "", default: []].append(book)
        }
        var sections: [ShelfSection] = []
        for (id, label) in Self.allCategories {
            if let books = buckets.removeValue(forKey: id), !books.isEmpty {
                // 同分类的书色一致（词包按分类配色），节头色标取本节第一本即可
                sections.append(ShelfSection(label: label,
                                             color: Duo.worldPalette(books[0].colorHex).color,
                                             books: books))
            }
        }
        if let rest = buckets[""], !rest.isEmpty {
            sections.append(ShelfSection(label: "其他", color: Duo.lockedIcon, books: rest))
        }
        return sections
    }

    /// 节头：色标 + 学段名 + 本数 + 收尾发丝线——轻量，让书当主角
    private func shelfSectionHeader(label: String, color: Color, count: Int) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 12, height: 12)
            Text(label)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Duo.text)
            Text("\(count) 本")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(Duo.dim)
            Spacer()
            Rectangle()
                .fill(CourseStyle.divider)
                .frame(height: 1)
        }
    }

    // MARK: 书房横幅（v2 §4.6 晨空版）：淡晨空 + 台灯，轻量品牌位

    private var shelfBanner: some View {
        SkyHeroBand(height: 64, seed: 21) {
            HStack(spacing: 10) {
                Image(systemName: "lamp.desk")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Cosmos.rocketOrange)
                Text("小星书房")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(Duo.text)
                Text("挑一本书，边打边背")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Duo.dim)
            }
        }
    }

    // MARK: 今日复习 hero（FSRS 记忆调度前台化，uiux-upgrade-plan P0-1）
    // 背单词 Tab 的首屏第一答：「今天该复习多少」——到期数 + 三段记忆统计 + 一键开始。

    @ViewBuilder
    private var notebookCard: some View {
        if let profile = appModel.current {
            let stats = VocabNotebook.memoryStats(profile: profile)
            if stats.due == 0 {
                emptyNotebookHint
            } else if let plan = VocabNotebook.reviewPlan(profile: profile,
                                                          curriculum: appModel.curriculum) {
                let words = VocabNotebook.reviewWords(profile: profile)
                // ~7.5s/词（看义打词平均节奏），15 词封顶一局
                let minutes = max(1, Int((Double(min(stats.due, 15)) * 7.5 / 60).rounded()))
                HStack(spacing: 20) {
                    // 左：到期大数字 + 三段统计
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(stats.due)")
                                .font(.system(size: 34, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Duo.red)
                            Text("个词等你复习")
                                .font(.system(size: 13, weight: .heavy, design: .rounded))
                                .foregroundStyle(Duo.text)
                        }
                        HStack(spacing: 6) {
                            memoryStat("已学", stats.learned, color: Duo.green)
                            memoryStat("记忆中", stats.inMemory, color: Duo.blue)
                            memoryStat("待复习", stats.due, color: Duo.red)
                            Text("FSRS 记忆调度 · 最濒危的优先")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Duo.dim.opacity(0.8))
                        }
                        // 词 chips：星光 = FSRS 记忆强度（可提取性越低越亮），角标 = 下次到期
                        HStack(spacing: 6) {
                            ForEach(words.prefix(6)) { word in
                                wordChip(word)
                            }
                            if words.count > 6 {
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
                        VStack(spacing: 3) {
                            Label("开始复习", systemImage: "arrow.triangle.2.circlepath")
                            Text("约 \(minutes) 分钟 · 前 \(min(stats.due, 15)) 词")
                                .font(.system(size: 10, weight: .semibold))
                                .opacity(0.85)
                        }
                    }
                    .buttonStyle(DuoButtonStyle(color: Duo.red, edge: Duo.redEdge))
                    .frame(width: 160)
                    .help("看义打词，FSRS 会按这次的回忆表现安排下次复习")
                }
                .padding(18)
                .courseCard()
            }
        }
    }

    /// 空状态：队列空时给动线引导（不占太多版面）
    private var emptyNotebookHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(Duo.blue)
            Text("先去打一本书的任意一课——打错的词会自动收进生词本，学过的词也会按记忆节奏提醒复习。")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Duo.dim)
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Duo.blue.opacity(0.05)))
    }

    /// 三段统计小胶囊
    private func memoryStat(_ label: String, _ value: Int, color: Color) -> some View {
        HStack(spacing: 3) {
            Text("\(value)")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .monospacedDigit()
            Text(label)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.09)))
    }

    /// 生词 chip：星光 = FSRS 记忆强度（可提取性越低越亮）；角标 = 下次到期天数
    private func wordChip(_ word: VocabNotebook.ReviewWord) -> some View {
        // 有调度数据：亮度 = 1 − 可提取性（越快忘越亮）；老生词沿用错分最亮档
        let strength = word.retrievability.map { 1 - $0 } ?? 1.0
        let days = word.due.map { max(1, Calendar.current.dateComponents(
            [.day], from: Date(), to: $0).day ?? 0) }
        return HStack(spacing: 4) {
            Text(word.word)
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
            if let days {
                Text(days == 1 ? "明天" : "\(days)天")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Duo.dim)
            }
        }
        .foregroundStyle(Duo.red)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Duo.red.opacity(0.08)))
        .overlay(Capsule().strokeBorder(Duo.red.opacity(0.3), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "star.fill")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(Cosmos.starGold)
                .opacity(0.25 + 0.75 * min(strength / 0.6, 1))
                .offset(x: 4, y: -4)
        }
        .help(word.retrievability.map { "记忆强度 \(Int($0 * 100))%" } ?? "老生词，复习一次即入记忆调度")
    }

    // MARK: 书卡：书封即卡片——没有白壳、没有按钮、没有徽章。
    // 封面（书名/词数·课数/完成贴纸）+ 封面下一根细进度条，悬停抽书上浮。

    private struct BookCardView: View {
        let book: WorldData
        let done: Int
        let total: Int
        let wordCount: Int
        let onOpen: () -> Void

        @State private var hovered = false

        private var palette: (color: Color, edge: Color) { Duo.worldPalette(book.colorHex) }
        private var completed: Bool { total > 0 && done >= total }

        var body: some View {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 7) {
                    BookCoverView(title: book.name,
                                  icon: Duo.categoryIcon(book.category),
                                  colorHex: book.colorHex,
                                  info: "\(wordCount) 词 · \(total) 课",
                                  seed: book.id,
                                  lifted: hovered)
                    .overlay(alignment: .topTrailing) {
                        if completed { completedSticker }
                    }
                    .scaleEffect(hovered ? 1.02 : 1)
                    .rotationEffect(.degrees(hovered ? -1 : 0))
                    .offset(y: hovered ? -3 : 0)
                    // 进度行：细条 + 课数（无胶囊无按钮，点书进详情选练法）
                    VStack(alignment: .leading, spacing: 4) {
                        DuoProgress(value: Double(done) / Double(max(total, 1)),
                                    color: palette.color,
                                    height: 5)
                        HStack(spacing: 0) {
                            Text(completed ? "已完成" : "\(done)/\(total) 课")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(completed ? palette.edge : Duo.dim)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(hovered ? palette.color : Duo.lockedIcon.opacity(0.6))
                        }
                    }
                }
                .animation(.spring(response: 0.22, dampingFraction: 0.7), value: hovered)
            }
            .buttonStyle(.plain)
            .cursor(.pointingHand)
            .onHover { hovered = $0 }
            .help("打开「\(book.name)」：选练习形式、从任意章节开练")
        }

        /// 完成贴纸：白底彩字小胶囊贴在封面右上角。
        /// 注意不要给整枚贴纸加 rotationEffect/缩放动画——小字号文本带变换
        /// 会在离屏渲染（自截诊断、部分合成路径）里把字形光栅化搞坏
        private var completedSticker: some View {
            HStack(spacing: 3) {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .semibold))
                Text("已完成")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(palette.edge)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule().fill(Duo.snow)
                    .shadow(color: .black.opacity(0.12), radius: 5, x: 0, y: 2)
            )
            .padding(.top, 6)
            .padding(.trailing, 6)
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

// MARK: - 生成式书封 v2（程序化绘制，不用真实教材封面照片：版权 + 风格一致）
// 构图：平涂书色底 + 左上分类徽章 + 大号书名主视觉 + 下半区程序化纹样 + 底部实色信息带。
// 同分类的书同色（词包按分类配色），书与书的差异靠纹样（seed = 书 id）与书名排版，
// 不再做色相抖动——书架既不"随机彩虹"，也不是"一面墙同构图书"。

struct BookCoverView: View {
    let title: String
    let icon: String
    let colorHex: String
    /// 左上角徽章文字（分类标签；compact 或 nil 不显示）
    var badge: String? = nil
    /// 底部信息带文案（如 "323 词 · 7 课"）
    var info: String? = nil
    /// 纹样种子（词书世界 id）：同色系内五选一，同一本书永远同一纹样
    var seed: Int = 0
    /// 小尺寸（书详情头卡 116pt）：隐藏徽章与纹样，只留标题
    var compact: Bool = false
    /// 悬停「抽书」态：硬阴影浮现（书被拿起）；静止无阴影，卡面干净
    var lifted: Bool = false

    private var palette: (color: Color, edge: Color) { Duo.worldPalette(colorHex) }

    /// 纹样五选一（确定性散列，magnitude 先取余防下溢）
    private var patternIndex: Int { Int((seed &* 2654435761).magnitude % 5) }

    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 12)
                .fill(palette.color)
            pattern
            // 左侧书脊：高光 + 折痕
            HStack(spacing: 0) {
                Rectangle().fill(Color.white.opacity(0.25)).frame(width: 9)
                Rectangle().fill(Color.black.opacity(0.10)).frame(width: 2)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 0) {
                if !compact, let badge {
                    HStack(spacing: 4) {
                        Image(systemName: icon)
                            .font(.system(size: 9, weight: .heavy))
                        Text(badge)
                    }
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
                    .padding(.top, 10)
                    .padding(.leading, 12)
                }
                Text(title)
                    .font(.system(size: compact ? 15 : 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 12)
                    .padding(.top, compact ? 14 : 8)
                Spacer(minLength: 0)
                if let info {
                    HStack(spacing: 0) {
                        Text(info)
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(palette.edge)
                }
            }
        }
        .aspectRatio(0.74, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        // 悬停「抽书」：柔和阴影浮现（书被拿起）；静止无阴影，卡面干净
        .shadow(color: .black.opacity(lifted ? 0.18 : 0), radius: lifted ? 10 : 0, x: 0, y: lifted ? 6 : 0)
    }

    /// 下半区程序化纹样：白 14% 叠印，区分同色系的书；只动绘制不动布局
    @ViewBuilder
    private var pattern: some View {
        if !compact {
            Canvas { context, size in
                guard size.width > 20, size.height > 20 else { return }
                let top = size.height * 0.42
                func stroke(_ path: Path, width: CGFloat) {
                    context.stroke(path, with: .color(.white),
                                   style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
                switch patternIndex {
                case 0:   // 圆点（错排）
                    var y = top + 8
                    var row = 0
                    while y < size.height {
                        var x: CGFloat = row % 2 == 0 ? 9 : 17
                        while x < size.width {
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 4, height: 4)),
                                         with: .color(.white))
                            x += 16
                        }
                        y += 12
                        row += 1
                    }
                case 1:   // 斜纹
                    var path = Path()
                    var x = -size.height
                    while x < size.width {
                        path.move(to: CGPoint(x: x, y: size.height))
                        path.addLine(to: CGPoint(x: x + size.height - top, y: top))
                        x += 13
                    }
                    stroke(path, width: 2.5)
                case 2:   // 横纹
                    var path = Path()
                    var y = top + 8
                    while y < size.height {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                        y += 12
                    }
                    stroke(path, width: 2.5)
                case 3:   // 方格
                    var path = Path()
                    var y = top + 6
                    while y < size.height {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                        y += 13
                    }
                    var x: CGFloat = 6
                    while x < size.width {
                        path.move(to: CGPoint(x: x, y: top))
                        path.addLine(to: CGPoint(x: x, y: size.height))
                        x += 13
                    }
                    stroke(path, width: 1.5)
                default:  // 波浪
                    var path = Path()
                    var y = top + 10
                    while y < size.height {
                        path.move(to: CGPoint(x: -6, y: y))
                        var x: CGFloat = -6
                        while x < size.width {
                            path.addQuadCurve(to: CGPoint(x: x + 20, y: y),
                                              control: CGPoint(x: x + 10, y: y - 6))
                            x += 20
                        }
                        y += 15
                    }
                    stroke(path, width: 2.5)
                }
            }
            .opacity(0.14)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 书详情：进度头 + 练习形式选择 + List 章节列表

struct BookDetailView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    let world: WorldData
    let onStart: (SessionPlan) -> Void

    /// 练习形式（记忆上次选择；例句模式在书内无例句数据时不可选）
    @State private var drill: VocabDrill = VocabDrill(
        rawValue: AppPreferences.string(forKey: AppPreferences.vocabDrill) ?? "") ?? .seeWord
    @State private var hasSentences = false

    private var palette: (color: Color, edge: Color) { Duo.worldPalette(world.colorHex) }
    private var stars: [Int: Int] { appModel.current?.stageStars ?? [:] }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // 返回导航行：轻量文字链
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                            Text("返回书架")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(Duo.dim)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                    .cursor(.pointingHand)
                    .help("返回书架 (Esc)")
                    Spacer()
                }

                headerCard
                drillPicker
                chapterList
            }
            .padding(28)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(CourseStyle.canvas)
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
                          colorHex: world.colorHex,
                          seed: world.id,
                          compact: true)
                .frame(width: 116)
            VStack(alignment: .leading, spacing: 8) {
                Text(world.subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Duo.dim)
                DuoProgress(value: fraction, color: palette.color, height: 8)
                Text(progress.done >= progress.total && progress.total > 0
                     ? "全书完成 🎉 可再刷巩固课时提速"
                     : "\(progress.done)/\(progress.total) 课 · \(words) 词")
                    .font(.system(size: 12))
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
        .courseCard(strong: true)
    }

    // MARK: 练习形式选择（词书特有：看词打字 / 看义打词 / 听写 / 例句）

    private var drillPicker: some View {
        HStack(spacing: 12) {
            Text("练习形式")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Duo.dim)
            // 自定义分段选择器：与整套多邻国语言一致（原生 .segmented 的 Aqua
            // 灰银质感会突兀）；书内没有例句数据时直接不出现例句选项
            // （不能用 disabled：恰好停在例句模式会把选择器锁死）
            DuoSegmentedPicker(options: availableDrills,
                               selection: $drill,
                               label: { $0.rawValue },
                               tint: palette.color)
            Spacer()
            if drill.hidesTarget {
                Text(drill == .dictation ? "听音拼写 · 宽松模式" : "凭记忆拼写 · 宽松模式")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Duo.orange)
            }
        }
        .padding(.horizontal, 4)
        .onChange(of: drill) { _, v in
            AppPreferences.set(v.rawValue, forKey: AppPreferences.vocabDrill)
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
    // LazyVStack：诗词书已扩到 352 关（1400+ 课时胶囊），急切构建会卡开书

    private var chapterList: some View {
        LazyVStack(spacing: 12) {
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
            // List 序号徽章：主题色淡染（锁定 = 灰染）
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(unlocked ? palette.color.opacity(0.12) : Color.black.opacity(0.035))
                    .frame(width: 46, height: 46)
                Text("\(stage.index)")
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(unlocked ? palette.color : Duo.lockedIcon)
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(stage.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(unlocked ? Duo.text : Duo.dim)
                    Text("\(stageWords) 词")
                        .font(.system(size: 11))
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
            CourseStarsView(stars: best, size: 11)
        }
        .padding(14)
        .courseCard()
        .opacity(unlocked ? 1 : 0.75)
    }

    private func lessonPill(_ lesson: LessonData, stage: StageData, unlocked: Bool) -> some View {
        let game = appModel.vocabGame(lesson: lesson, drill: drill)
        let hasContent = appModel.vocabLessonReady(lesson, drill: drill)
        return Button {
            onStart(appModel.vocabPlan(world: world, stage: stage, lesson: lesson, drill: drill))
        } label: {
            HStack(spacing: 5) {
                Image(systemName: drill.hidesTarget ? "keyboard" : game.icon)
                    .font(.system(size: 10, weight: .bold))
                Text(lesson.title)
                    .lineLimit(1)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(unlocked && hasContent ? palette.color : Duo.lockedIcon)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(palette.color.opacity(unlocked ? 0.10 : 0.05)))
        }
        .buttonStyle(.plain)
        .disabled(!unlocked || !hasContent)
        .help(hasContent ? "开始「\(lesson.title)」"
                         : (drill == .sentence ? "本课词表暂无例句" : "词表缺失"))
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
            if let lesson = stage.lessons.first(where: { appModel.vocabLessonReady($0, drill: drill) }) {
                onStart(appModel.vocabPlan(world: world, stage: stage, lesson: lesson, drill: drill))
                return
            }
        }
    }
}
