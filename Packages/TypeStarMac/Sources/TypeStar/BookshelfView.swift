import SwiftUI
import TypeStarCore

// MARK: - 书房：多内容类型的学习中枢（英语 / 诗词 / 文学 三个并列 TAB）
// 书房按内容类型（ContentKind）分馆：每馆有自己的书源、书封语言与学法术语，
// category 降级为馆内的学段分组。三个馆以并列 TAB 呈现（取代原「一页三馆
// 上下通铺」——装机书量个位数时，通铺把每馆都压成半屏；TAB 让当前馆占满
// 首屏，馆间切换一眼可达）。今日书房（日期 + 任务行）是跨馆仪表盘，留在
// TAB 之上。进度仍走 stageStars 记账，与世界主线完全同一套管线。
// 2026-09 走查：书卡从「纸面卡」升格为「实物书」（装帧渲染 + 落地影 +
// 抽书动效），质感来自物件而非描边；诗词由一部大书拆为按体裁/学段的
// 小书群（stage id 全量保留，老进度原样有星）。

/// 书房分馆 TAB（并列入口）。显示名用内容语言（英语/诗词/文学），
/// rawValue 进 AppPreferences.shelfHall 跨启动记忆
enum ShelfHall: String, CaseIterable, Identifiable {
    case english
    case poem
    case library

    var id: String { rawValue }

    var label: String {
        switch self {
        case .english: return "英语"
        case .poem: return "诗词"
        case .library: return "文学"
        }
    }

    /// 馆藏书计数文案（TAB 行右侧的馆藏一览）
    func countText(vocab: Int, poem: Int, library: Int) -> String? {
        switch self {
        case .english: return vocab > 0 ? "\(vocab) 本词书" : nil
        case .poem: return poem > 0 ? "\(poem) 部诗集" : nil
        case .library: return library > 0 ? "\(library) 部名著" : nil
        }
    }
}

struct BookshelfView: View {
    @Environment(AppModel.self) private var appModel
    /// 推入统一导航栈（AppRoute 由 MainView 组装目的地与记档闭包）
    let onPush: (AppRoute) -> Void
    /// 成人书家长门的待放行书（nil = 无门）；通过后推入详情页
    @State private var gatedBook: WorldData?
    /// 当前分馆 TAB（跨启动记忆；空馆自动回落到第一个有书的馆）
    @State private var hall: ShelfHall = ShelfHall(rawValue: AppPreferences
        .string(forKey: AppPreferences.shelfHall) ?? "") ?? .english

    static let allCategories: [(id: String, label: String)] = [
        ("primary", "小学"), ("junior", "初中"), ("senior", "高中"),
        ("cet4", "四级"), ("cet6", "六级"), ("kaoyan", "考研"), ("tem", "专四专八"),
        ("ielts", "雅思"), ("toefl", "托福"), ("gre", "GRE"),
        ("sat", "SAT"), ("gmat", "GMAT"), ("bec", "商务"),
    ]

    // MARK: 分馆书源（内容类型决定去哪个馆；未知类型并入词汇馆）

    private var vocabBooks: [WorldData] {
        appModel.curriculum.vocabWorlds.filter {
            $0.contentKind != .poem && $0.contentKind != .library
        }
    }

    private var poemBooks: [WorldData] {
        appModel.curriculum.vocabWorlds.filter { $0.contentKind == .poem }
    }

    /// 文库馆书单（整本书打字）：儿童书在前、成人书在后
    private var libraryBooks: [WorldData] {
        appModel.curriculum.libraryWorlds.sorted { a, b in
            (a.isAdultOnly ? 1 : 0, a.id) < (b.isAdultOnly ? 1 : 0, b.id)
        }
    }

    /// 儿童档案进成人书前须过家长门（4+ 分级承诺；成人档案直达）
    private func needsAdultGate(_ book: WorldData) -> Bool {
        book.isAdultOnly && appModel.current?.audience != .adult
    }

    /// 词汇馆书单：按学业阶梯排序（小学 → 考研 → 出国系）。不做检索——
    /// 装机书量个位数时，排序就是全部需要的「找书」能力
    private var sortedVocabBooks: [WorldData] {
        let categoryOrder = ["primary": 0, "junior": 1, "senior": 3, "cet4": 4, "cet6": 5,
                             "kaoyan": 6, "tem": 7, "ielts": 8, "toefl": 9, "gre": 10,
                             "sat": 11, "gmat": 12, "bec": 13]
        return vocabBooks.sorted { a, b in
            let ordA = a.category.flatMap { categoryOrder[$0] } ?? 99
            let ordB = b.category.flatMap { categoryOrder[$0] } ?? 99
            if ordA != ordB { return ordA < ordB }
            return a.id < b.id
        }
    }

    var body: some View {
        Group {
            if appModel.curriculum.vocabWorlds.isEmpty {
                emptyState
            } else {
                shelf
            }
        }
        .background(CourseStyle.canvas)
        .sheet(item: $gatedBook) { book in
            // 成人书家长门（文库馆）：通过后放行进入详情页
            ParentGateSheet(purpose: "进入成人文库《\(book.name)》") {
                Task {
                    try? await Task.sleep(for: .seconds(0.35))
                    onPush(.book(book.id))
                }
            }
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
                    onPush(.book(book.id))
                    return
                }
            }
            // 诊断钩子：TYPESTAR_DIAG_PUSH=review 直达生词本复习局
            // （配 TYPESTAR_DIAG_SEED=1 的 wordMistakes 种子截复习卡/复习练习场）
            if ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "review",
               let profile = appModel.current,
               let plan = VocabNotebook.reviewPlan(profile: profile, curriculum: appModel.curriculum) {
                onPush(.vocabReview(plan))
                return
            }
            guard ProcessInfo.processInfo.environment[AppDiagnostics.diagPush] == "vocab",
                  let book = {
                      // BOOK_ID 可选：缺省直达第一本书（与 capture-appstore-raw.sh 的用法一致）
                      let wantId = ProcessInfo.processInfo
                          .environment["TYPESTAR_DIAG_BOOK_ID"].flatMap(Int.init)
                      return appModel.curriculum.vocabWorlds
                          .first(where: { wantId == nil || $0.id == wantId })
                          ?? appModel.curriculum.vocabWorlds.first
                  }(),
                  let stage = book.stages.first,
                  let lesson = stage.lessons.first
            else { return }
            // TYPESTAR_DIAG_DRILL 可指定练习形式，默认看义打词。VocabDrill 的
            // rawValue 是中文，但钩子契约（AppConfig 注释）用英文 token，两种都认
            let drillToken = ProcessInfo.processInfo
                .environment[AppDiagnostics.diagDrill] ?? ""
            let drill = VocabDrill(rawValue: drillToken)
                ?? ["seeWord": .seeWord, "seeMeaning": .seeMeaning,
                    "dictation": .dictation, "sentence": .sentence][drillToken]
                ?? .seeMeaning
            onPush(.bookLesson(appModel.bookPlan(
                world: book, stage: stage, lesson: lesson, drill: drill)))
        }
        #endif
    }

    // MARK: 书架：今日书房（跨馆仪表盘）+ 分馆 TAB（英语 / 诗词 / 文学）

    private var shelf: some View {
        ScrollViewReader { proxy in
            ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                todayLine

                taskRow

                hallTabs

                hallContent
                    .id(hall)
                    .transition(.opacity)
                    .animation(Motion.smooth, value: hall)
            }
            .padding(.horizontal, Chrome.contentGutter)
            .padding(.top, 22)
            .padding(.bottom, 40)
            .frame(maxWidth: Chrome.contentWidth)
            .frame(maxWidth: .infinity)
            }
            .onAppear { reconcileHall() }
            // 移除词书经设置 sheet 发生：sheet 关闭不触发本页 onAppear，
            // 词库集合变化时也要回落，否则当前馆空转渲染整块空白
            .onChange(of: vocabBooks.count) { _, _ in reconcileHall() }
            .onChange(of: poemBooks.count) { _, _ in reconcileHall() }
            .onChange(of: libraryBooks.count) { _, _ in reconcileHall() }
            #if DEBUG
            .task {
                // 诊断钩子：TYPESTAR_DIAG_HALL=<english|poem|library> 直达分馆 TAB；
                // 旧 TYPESTAR_DIAG_SCROLL=<馆名> 顺带切馆（截图脚本沿用馆名锚点免改）
                let env = ProcessInfo.processInfo.environment
                if let want = env[AppDiagnostics.diagHall], let target = ShelfHall(rawValue: want) {
                    hall = target
                }
                guard let target = env[AppDiagnostics.diagScroll] else { return }
                if let mapped = Self.legacyHallAnchor(target) { hall = mapped }
                try? await Task.sleep(for: .seconds(1.2))
                withAnimation(.easeInOut(duration: 0.4)) {
                    proxy.scrollTo("section-\(target)", anchor: .top)
                }
            }
            #endif
        }
    }

    /// 旧馆名锚点 → 分馆 TAB（TYPESTAR_DIAG_SCROLL=诗词馆 等历史用法平移）
    static func legacyHallAnchor(_ target: String) -> ShelfHall? {
        switch target {
        case "词汇馆": return .english
        case "诗词馆": return .poem
        case "文库馆": return .library
        default: return nil
        }
    }

    /// 有书的馆才进 TAB；记忆的馆已空（词包被移除）时回落到第一个有书的馆
    private var visibleHalls: [ShelfHall] {
        var halls: [ShelfHall] = []
        if !vocabBooks.isEmpty { halls.append(.english) }
        if !poemBooks.isEmpty { halls.append(.poem) }
        if !libraryBooks.isEmpty { halls.append(.library) }
        return halls
    }

    private func reconcileHall() {
        if !visibleHalls.contains(hall) { hall = visibleHalls.first ?? .english }
    }

    /// TAB 行：分段选择器（与全 App 统一的暖纸托盘 + 墨色药丸）+ 右侧馆藏数。
    /// 只有一馆有书时不显示选择器（无可切换），馆藏数仍保留
    @ViewBuilder
    private var hallTabs: some View {
        let halls = visibleHalls
        if !halls.isEmpty {
            HStack(spacing: 12) {
                if halls.count > 1 {
                    DuoSegmentedPicker(options: halls, selection: $hall, label: \.label)
                }
                Spacer(minLength: 12)
                if let count = hall.countText(vocab: vocabBooks.count,
                                              poem: poemBooks.count,
                                              library: libraryBooks.count) {
                    Text("共 \(count)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Duo.dim)
                }
            }
            .onChange(of: hall) { _, newValue in
                AppPreferences.set(newValue.rawValue, forKey: AppPreferences.shelfHall)
            }
        }
    }

    /// 当前馆的书架陈列（TAB 切换时淡入淡出，书卡不做位移动画——
    /// 换馆是换语境不是换位置，移动会读成「书被拖走了」）
    @ViewBuilder
    private var hallContent: some View {
        switch hall {
        case .english: vocabShelf
        case .poem: poemShelf
        case .library: libraryShelf
        }
    }

    // MARK: 今日书房（P1 收敛版）：一行页头 + 一排任务卡，回答「今天打什么」。
    // 原来的抬头横幅 / FSRS 大卡 / 引导横幅 / 统计胶囊四层堆叠全部收编：
    //   页头一行 = 页名 + 日期 + 三项一览（纯文字，不再是四个白胶囊）；
    //   任务卡一行 = 复习 / 继续学习 / 从第一课开始 / 每日一诗（最多三张，同一副骨架）。

    /// 页头一行：左边「今天 + 日期」，右边三项一览（本周打字 · 已学 · 已背）
    private var todayLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("今天")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(DS.ink)
            Text(studyTodayText())
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Duo.dim)
            Spacer()
            if let profile = appModel.current {
                studyDigest(profile: profile)
            }
        }
    }

    /// 三项一览：纯文字轻量化（原来是三枚白底描边胶囊）
    private func studyDigest(profile: PlayerProfile) -> some View {
        let memory = VocabNotebook.memoryStats(profile: profile)
        return HStack(spacing: 6) {
            digestItem("本周打字", appModel.studyWeeklyKeystrokes(), "字")
            digestDot
            digestItem("已学", memory.learned, "词")
            digestDot
            digestItem("已背", appModel.studyPoemsDone(), "首")
        }
    }

    private func digestItem(_ label: String, _ value: Int, _ noun: String) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Duo.dim)
            Text(value.formatted())
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DS.ink)
            Text(noun)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Duo.dim)
        }
    }

    private var digestDot: some View {
        Text("·")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(DS.faint)
    }

    /// 今日任务行：同一副卡骨架最多三张——
    ///   ① 复习到期词（FSRS，有到期才出现）② 继续上次 / 从第一课开始（二选一）
    ///   ③ 每日一诗（每天都有）；没有可办的任务时整行不占位
    @ViewBuilder
    private var taskRow: some View {
        let daily = appModel.dailyPoem()
        let resume = appModel.continueVocabPlan()
        let due = appModel.current.map { VocabNotebook.memoryStats(profile: $0).due } ?? 0
        let hasReview = due > 0
        if resume != nil || daily != nil || hasReview {
            HStack(alignment: .top, spacing: 14) {
                if hasReview {
                    reviewTaskCard(due: due)
                }
                if let resume {
                    continueTaskCard(plan: resume)
                } else if !hasReview, let starter = appModel.starterVocabPlan() {
                    starterTaskCard(plan: starter)
                }
                if let daily {
                    dailyTaskCard(daily)
                }
            }
        }
    }

    /// 每日一诗卡：诗名做主标题，首句退到副行（原来日期在这里重复出现，删）
    private func dailyTaskCard(_ daily: (world: WorldData, stage: StageData,
                                          firstLine: String?, plan: SessionPlan)) -> some View {
        let minutes = max(1, Int(Double(daily.plan.units.count) * 7.5 / 60))
        return TodayTaskCard(icon: "scroll.fill",
                             tint: Duo.worldPalette(daily.world.colorHex).color,
                             label: "每日一诗",
                             title: daily.stage.title,
                             sub: daily.firstLine ?? "跟练",
                             meta: "跟练 · 约 \(minutes) 分钟",
                             helpText: "今天就打这首诗") {
            onPush(.bookLesson(daily.plan))
        }
    }

    /// 复习卡：到期数是唯一的紧迫信号（红），解释性文案压到副行
    private func reviewTaskCard(due: Int) -> some View {
        let minutes = max(1, Int((Double(min(due, 15)) * 7.5 / 60).rounded()))
        return TodayTaskCard(icon: "arrow.triangle.2.circlepath",
                             tint: Duo.red,
                             label: "复习记忆",
                             title: "\(due) 个词等你复习",
                             sub: "生词本 · 按记忆节奏安排",
                             meta: "约 \(minutes) 分钟 · 前 \(min(due, 15)) 词",
                             helpText: "看义打词：按这次的记忆表现安排下次复习") {
            if let profile = appModel.current,
               let plan = VocabNotebook.reviewPlan(profile: profile,
                                                   curriculum: appModel.curriculum) {
                onPush(.vocabReview(plan))
            }
        }
    }

    /// 继续卡：上次学到的书 + 进度点，一键接着打
    private func continueTaskCard(plan: SessionPlan) -> some View {
        let tint = plan.stageId
            .flatMap { appModel.curriculum.world(of: $0) }
            .map { Duo.worldPalette($0.colorHex).color } ?? Duo.green
        let activity: String = {
            switch plan.kind {
            case .poem: return "背诗"
            case .library: return "读文"
            default: return "背词"
            }
        }()
        return TodayTaskCard(icon: "play.fill",
                             tint: tint,
                             label: "继续学习",
                             title: plan.title,
                             sub: plan.subtitle,
                             meta: "\(activity) · 约 \(max(1, Int(Double(plan.units.count) * 7.5 / 60))) 分钟",
                             helpText: "接着上次的内容继续打") {
            onPush(.bookLesson(plan))
        }
    }

    /// 起步卡：没有任何学习记录时的「第一件事」（替代原来的静态引导横幅）
    private func starterTaskCard(plan: SessionPlan) -> some View {
        TodayTaskCard(icon: "sparkles",
                      tint: Duo.green,
                      label: "从第一课开始",
                      title: plan.title,
                      sub: plan.subtitle,
                      meta: "约 \(max(1, Int(Double(plan.units.count) * 7.5 / 60))) 分钟",
                      helpText: "第一本书的第一课，打错的词会自动收进生词本") {
            onPush(.bookLesson(plan))
        }
    }

    // MARK: 英语馆书架：书架网格（学段徽章印在封面上，书自报家门；
    // 装机书少，不设分类胶囊与搜索——排序 + 徽章足够找书）

    private var vocabShelf: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 20)],
                  spacing: 28) {
            ForEach(sortedVocabBooks) { book in
                bookCard(book)
            }
        }
        // 诊断滚动锚点（历史馆名，截图脚本沿用）：TYPESTAR_DIAG_SCROLL=词汇馆
        .id("section-词汇馆")
    }

    // MARK: 诗词馆书架：与英语馆同一套陈列（同网格 + 同一张书卡）。
    // 馆的气质交给书脊色与朱红小印，不再另套宣纸容器——Zen 走查：
    // 两个馆两套容器/两套封面语言，是「不统一」的主要来源。
    // 诗词已按体裁/学段拆成小书群：一部 352 首的大书读成「背不完」，
    // 十本小书让「背完一本」成为可达成的里程碑

    private var poemShelf: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 20)],
                  spacing: 28) {
            ForEach(poemBooks) { book in
                bookCard(book)
            }
        }
        // 诊断滚动锚点：TYPESTAR_DIAG_SCROLL=诗词馆 截诗词馆机位用
        .id("section-诗词馆")
    }

    // MARK: 文学馆书架：整本书打字（一本书一个世界，页 = 章节，页内句子按序连打）。
    // 儿童书在前；成人书卡片带「成人」签，儿童档案点击先过家长门

    private var libraryShelf: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 20)],
                  spacing: 28) {
            ForEach(libraryBooks) { book in
                libraryBookCard(book)
            }
        }
        // 诊断滚动锚点：TYPESTAR_DIAG_SCROLL=文库馆 截文学馆机位用
        .id("section-文库馆")
    }

    /// 文库书卡：装帧沿用布面精装（英文书气质），徽章标注受众；
    /// 成人书 + 儿童档案 = 家长门先行
    private func libraryBookCard(_ book: WorldData) -> some View {
        let stars = appModel.current?.stageStars ?? [:]
        let progress = appModel.curriculum.bookProgress(of: book, stars: stars)
        return BookCardView(book: book,
                            badge: book.isAdultOnly ? "成人" : "名著",
                            trial: false,
                            done: progress.done,
                            total: progress.total,
                            wordCount: appModel.curriculum.sentenceCount(of: book)) {
            if needsAdultGate(book) {
                gatedBook = book
            } else {
                onPush(.book(book.id))
            }
        }
    }

    /// 一张书卡：进度与词数在父层算好传入（与书详情页头卡同源）。
    /// 学段徽章贴在封面上——书自报家门，书架因此不需要学段分节头；
    /// 付费书未解锁时封面加「试读」签
    private func bookCard(_ book: WorldData) -> some View {
        let stars = appModel.current?.stageStars ?? [:]
        let progress = appModel.curriculum.bookProgress(of: book, stars: stars)
        let badge = book.category.flatMap { cat in
            Self.allCategories.first(where: { $0.id == cat })?.label
        }
        return BookCardView(book: book,
                            badge: badge,
                            trial: !appModel.bookAccess(book).isOpen,
                            done: progress.done,
                            total: progress.total,
                            wordCount: appModel.curriculum.wordCount(of: book)) {
            onPush(.book(book.id))
        }
    }

    // MARK: 书卡：一格「实物书」——装帧封面立在同排书架上，馆藏信息做标牌。
    // 词汇书 = 莫兰迪全幅布面封面 + 深色书脊 + 墨/白排印；
    // 诗词书 = 宣纸线装（右缘朱线缝线 + 题签竖排 + 朱砂印）。书底沉进搁板
    // 2pt 直接「坐」在板上（板的前立面挡住书底，同实物堆叠层级）；
    // 落地软影把书钉在搁板上（物件插画的落地影，非 UI 浮层投影，
    // 是 Zen 零阴影的例外位）；悬停 = 从书架抽出（上浮 + 影随 + 微放大），按下放回。

    private struct BookCardView: View {
        let book: WorldData
        /// 学段标签（诗词/无分类书为 nil 不显示）
        var badge: String? = nil
        /// 付费书未解锁：封面「试读」签
        var trial = false
        let done: Int
        let total: Int
        let wordCount: Int
        let onOpen: () -> Void

        @State private var hovered = false

        private var palette: (color: Color, edge: Color) { Duo.worldPalette(book.colorHex) }
        private var kind: ContentKind { book.contentKind }
        private var completed: Bool { total > 0 && done >= total }

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                BookCoverArt(title: book.name,
                             badge: badge,
                             icon: Duo.categoryIcon(book.category),
                             colorHex: book.colorHex,
                             kind: kind,
                             completed: completed,
                             titleSize: 17,
                             trialTag: trial)
                    .aspectRatio(0.74, contentMode: .fit)
                    .frame(maxWidth: 178)
                    .scaleEffect(hovered ? 1.02 : 1)
                    .offset(y: hovered ? -5 : 0)
                    .shadow(color: .black.opacity(hovered ? 0.20 : 0.13),
                            radius: hovered ? 13 : 6,
                            x: 0, y: hovered ? 9 : 4)
                    .animation(Motion.smooth, value: hovered)
                // 书底不留悬空缝：直接坐进搁板（板面书上移 2pt 盖住书底）
                shelfPlank
                caption
                    .padding(.top, 11)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(BookPullStyle())
        .cursor(.pointingHand)
        .onHover { hovered = $0 }
        .help("打开「\(book.name)」：选练法、从任意章节开练")
    }

        /// 搁板：一块有厚度、受光、有木纹、会投影的木板。视觉五层——
        /// ① 板顶面 3pt：微俯视角露出的板顶（最亮最暖，顶灯直射面）；
        /// ② 折角棱线 1pt：顶面折向前立面的受光棱；
        /// ③ 前立面 7.5pt：垂直受光渐变 + 顺纹木纹位图 + 沿板长色差；
        /// ④ 下棱口 2pt：暗一档的板底棱线，板厚的收笔；
        /// ⑤ 板自身向墙面投一道软影——板的体积与「钉在墙上承重」的感觉
        /// 由这条影托出来（此前板无影无棱，读成贴在墙上的金纸条）。
        /// 木色属物件色（灰橡暖调），不随纸面/星空翻转；板面上移 2pt 盖住
        /// 书底（书「坐」进板里），负 padding 让一行连成整板
        private var shelfPlank: some View {
            VStack(spacing: 0) {
                // 板顶面：微俯视角露出的板顶，最亮最暖（顶灯直射）
                LinearGradient(stops: [
                    .init(color: Color(hex: "#EFE4C6"), location: 0),
                    .init(color: Color(hex: "#FAF3DE"), location: 0.35),
                    .init(color: Color(hex: "#F0E6CB"), location: 1),
                ], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 3.5)
                // 折角棱线：顶面折向立面的受光棱（一线亮于立面的暖白）
                LinearGradient(colors: [Color(hex: "#FFFCED"), Color(hex: "#F7F0D9")],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 1)
                ZStack {
                    // 前立面：垂直受光（上亮 → 本色 → 底沉），层次拉开
                    LinearGradient(stops: [
                        .init(color: Color(hex: "#CBBD9A"), location: 0),
                        .init(color: Color(hex: "#B7A986"), location: 0.45),
                        .init(color: Color(hex: "#978765"), location: 0.85),
                        .init(color: Color(hex: "#857453"), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    // 木纹：顺纹深浅线（烘焙位图），木质感的主要来源
                    Image(nsImage: BookTexture.wood)
                        .resizable()
                    // 顺纹色差：木色沿板长的天然深浅（避免一整条均色塑料感）
                    LinearGradient(stops: [
                        .init(color: .white.opacity(0.07), location: 0),
                        .init(color: .clear, location: 0.12),
                        .init(color: .black.opacity(0.07), location: 0.33),
                        .init(color: .clear, location: 0.46),
                        .init(color: .white.opacity(0.05), location: 0.62),
                        .init(color: .black.opacity(0.08), location: 0.8),
                        .init(color: .clear, location: 0.94),
                    ], startPoint: .leading, endPoint: .trailing)
                }
                .frame(height: 8)
                // 下棱口：暗一档的板底棱线，厚度的收笔
                LinearGradient(colors: [Color(hex: "#6E6244"), Color(hex: "#5F543C")],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 2)
            }
            .padding(.top, -2)
            .padding(.horizontal, -12)
            .shadow(color: .black.opacity(0.26), radius: 6, x: 0, y: 4)
        }

        /// 标本标牌：馆藏量 + 进度（书名在封面上，标牌不重复）
        private var caption: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(wordCount) \(kind.unitNoun) · \(total) \(kind.stageNoun)")
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(DS.muted)
                Capsule()
                    .fill(DS.divider)
                    .frame(height: 3.5)
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule()
                                .fill(completed ? DS.accent : palette.color)
                                .frame(width: geo.size.width * min(Double(done) / Double(max(total, 1)), 1))
                        }
                    }
                    .clipShape(Capsule())
                Text(progressText)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(progressColor)
            }
            .frame(maxWidth: 178, alignment: .leading)
        }

        /// 进度行文案：没开过就说「未开始」，别用「0/14 课」刷存在感
        private var progressText: String {
            if completed { return "已完成 ✓" }
            if done == 0 { return "未开始" }
            return "\(done)/\(total) \(kind.stageNoun)"
        }

        private var progressColor: Color {
            if completed { return DS.accent }
            if done == 0 { return DS.faint }
            return DS.muted
        }
    }

    // MARK: 空状态（未装词书）

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "books.vertical")
                .font(.system(size: 52, weight: .bold))
                .foregroundStyle(Duo.lockedIcon)
            Text("书房还没有书")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Duo.text)
            Text("在「设置 → 词库」导入词包 .json 文件，新词书立即出现在书架。\n词包可通过官网提供的配套工具生成（四级 / 考研 / 雅思等 50+ 本）。")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Duo.dim)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

// MARK: - 搁板材质：一次性烘焙的木纹位图
// 板的「质感」底层：顺纹深浅线 + 木纤毛点用 CoreGraphics 烘成固定种子
// 的位图（静态常量，进程内只烘一次），SwiftUI 拉伸铺在板面上。固定种子
// 保证每次渲染纹理逐像素一致——滚动/悬停不会让木纹「闪」。
// 板面只有 9pt 高，木纹必须极淡（±5% 明度），浓了读成塑料贴皮。

enum BookTexture {
    /// SplitMix64：够用的确定性伪随机（0..<1）
    private struct Rng {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double(z >> 11) / Double(1 << 53)
        }
    }

    /// 烘焙一张 2x 位图（size 为逻辑尺寸，绘制坐标也按逻辑尺寸给）
    private static func bake(_ size: CGSize, seed: UInt64,
                             draw: (CGContext, inout Rng) -> Void) -> NSImage {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return NSImage(size: size) }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        let nsContext = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current = nsContext
        if let ctx = nsContext?.cgContext {
            ctx.scaleBy(x: 2, y: 2)
            var rng = Rng(state: seed)
            draw(ctx, &rng)
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    /// 顺纹木纹：水平微波浪的深浅线（每板一张，跨行重复但幅度极淡，
    /// 相邻卡的接缝处被 4pt 搭接盖住，读不出周期）
    static let wood: NSImage = bake(CGSize(width: 256, height: 24), seed: 0x30D) { ctx, rng in
        var y = 1.2
        while y < 24 {
            let dark = 0.06 + rng.next() * 0.07
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(dark).cgColor)
            ctx.setLineWidth(0.5 + rng.next() * 0.7)
            let amp = rng.next() * 1.2
            let phase = rng.next() * 6.28
            let wave = 40 + rng.next() * 70
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: y + sin(phase) * amp))
            var x: CGFloat = 0
            while x < 256 {
                x += 8
                path.addLine(to: CGPoint(x: x, y: y + sin(phase + x / wave * 6.28) * amp))
            }
            ctx.addPath(path)
            ctx.strokePath()
            // 每条暗纹下缘配一条更淡的受光线，纹与纹才有起伏
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(dark * 0.8).cgColor)
            ctx.setLineWidth(0.5)
            let path2 = CGMutablePath()
            path2.move(to: CGPoint(x: 0, y: y + 0.9 + sin(phase) * amp))
            x = 0
            while x < 256 {
                x += 8
                path2.addLine(to: CGPoint(x: x, y: y + 0.9 + sin(phase + x / wave * 6.28) * amp))
            }
            ctx.addPath(path2)
            ctx.strokePath()
            y += 1.7 + rng.next() * 2.3
        }
        // 木纤毛：顺纹的短线毛点
        for _ in 0..<110 {
            let a = 0.04 + rng.next() * 0.06
            ctx.setFillColor(NSColor.black.withAlphaComponent(a).cgColor)
            ctx.fill(CGRect(x: rng.next() * 252, y: rng.next() * 23,
                            width: 1.5 + rng.next() * 3.5, height: 0.5))
        }
    }
}

// MARK: - 装帧封面（书架卡与书详情头卡共用）：分馆两种装帧——
// 词汇 = 布面精装（垂直受光 + 书脊棱线高光）；诗词 = 宣纸线装（朱线 + 题签）。
// 书的厚度交给书脊与落地影表达。曾垫「右下露 3px 纸页块」造厚度，
// 但米色边贴着圆角绕一圈，深色画布上读成「边缘描线」，删（2026-09 走查）。

struct BookCoverArt: View {
    let title: String
    var badge: String? = nil
    var icon: String? = nil
    var colorHex: String = "#8FA6BC"
    var kind: ContentKind = .vocab
    var completed = false
    var titleSize: CGFloat = 17
    /// 付费书未解锁：封面学段徽章旁加「试读」引导签（书房书店可发现性）
    var trialTag = false

    private var palette: (color: Color, edge: Color) { Duo.worldPalette(colorHex) }
    /// 封面排印色：深封面用白字，浅莫兰迪封面转墨字（白字浮在浅布面上是「廉价感」主源）
    private var titleInk: Color { coverIsLight ? DS.ink : .white }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if kind == .poem {
                poemCover
            } else {
                vocabCover
            }
            if completed {
                doneBadge
                    .padding(7)
            }
        }
    }

    // MARK: 词汇馆：布面精装

    private var vocabCover: some View {
        ZStack(alignment: .topLeading) {
            // 布面：垂直受光（顶亮 → 中间本色 → 底部微沉）
            RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(stops: [
                    .init(color: palette.color.lightened(0.18), location: 0),
                    .init(color: palette.color, location: 0.42),
                    .init(color: palette.color.darkened(0.12), location: 1),
                ], startPoint: .top, endPoint: .bottom))
            // 压印水印：书名首字的大号衬线压花，同色异向微调——布面上的织纹深度，
            // 也是每本书的第二辨识位（白字压亮、墨字压暗，都只露 8%）
            Text(String(title.prefix(1)))
                .font(.system(size: 84, weight: .bold, design: .serif))
                .foregroundStyle(titleInk.opacity(0.08))
                .scaleEffect(x: 0.9, y: 1.1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(x: 14, y: -10)
            // 顶部一道环境反光
            RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(colors: [.white.opacity(0.12), .clear],
                                     startPoint: .top, endPoint: .center))
            // 书脊：贴左缘深一档，右棱一条受光线
            HStack(spacing: 0) {
                UnevenRoundedRectangle(topLeadingRadius: 9,
                                       bottomLeadingRadius: 9,
                                       bottomTrailingRadius: 0,
                                       topTrailingRadius: 0)
                    .fill(LinearGradient(colors: [palette.edge.darkened(0.04),
                                                  palette.edge.darkened(0.14)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: 13)
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(.white.opacity(0.32))
                            .frame(width: 1)
                    }
                Spacer(minLength: 0)
            }
            // 版面文：学段徽章（上）→ 短规线 + 书名排印（下）
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    if let icon, !icon.isEmpty {
                        Image(systemName: icon)
                            .font(.system(size: 9, weight: .semibold))
                    }
                    if let badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 10, weight: .medium))
                            .tracking(0.5)
                    }
                    if trialTag {
                        Text("· 试读")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(titleInk == .white
                                             ? Color(hex: "#F5D27A") : DS.accent)
                    }
                }
                .foregroundStyle(titleInk.opacity(0.75))
                Spacer(minLength: 0)
                Rectangle()
                    .fill(titleInk.opacity(0.55))
                    .frame(width: 26, height: 2)
                Text(title)
                    .font(.system(size: titleSize, weight: .semibold, design: .serif))
                    .foregroundStyle(titleInk)
                    .lineLimit(3)
                    .minimumScaleFactor(0.72)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(2)
                    .padding(.top, 8)
            }
            .padding(.leading, 13 + 13)   // 书脊 + 呼吸
            .padding(.trailing, 12)
            .padding(.vertical, 13)
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(palette.edge.opacity(0.45), lineWidth: 1)
        )
    }

    // MARK: 诗词馆：宣纸线装

    private var poemCover: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(colors: [PoemInk.paper.lightened(0.35),
                                              PoemInk.paper,
                                              PoemInk.paper.darkened(0.05)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(PoemInk.ink.opacity(0.16), lineWidth: 1)
                )
                .overlay(alignment: .trailing) {
                    // 缝线：右缘一条朱红虚线（线装书的订线）
                    DashedVLine()
                        .stroke(PoemInk.sealRed.opacity(0.9),
                                style: StrokeStyle(lineWidth: 1.6,
                                                   lineCap: .round,
                                                   dash: [2.5, 4.5]))
                        .frame(width: 1.6)
                        .padding(.vertical, 12)
                        .padding(.trailing, 7)
                }
            // 题签：左上竖排书名 + 朱砂小印
            VStack(spacing: 7) {
                Text(title.map(String.init).joined(separator: "\n"))
                    .font(.system(size: 13, weight: .medium, design: .serif))
                    .foregroundStyle(PoemInk.ink)
                    .lineSpacing(3)
                    .multilineTextAlignment(.center)
                    .lineLimit(9)
                    .minimumScaleFactor(0.6)
                Text("诗")
                    .font(.system(size: 9.5, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .frame(width: 15, height: 15)
                    .background(RoundedRectangle(cornerRadius: 3).fill(PoemInk.sealRed))
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 5)
            .frame(width: 34)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color(hex: "#FCF9F0")))
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(PoemInk.ink.opacity(0.12), lineWidth: 1)
            )
            .padding(11)
        }
    }

    // MARK: 完成：右上金章（奖励语义专属金）

    private var doneBadge: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(DS.onFill)
            .frame(width: 19, height: 19)
            .background(Circle().fill(DS.gold))
            .overlay(Circle().strokeBorder(DS.onFill.opacity(0.55), lineWidth: 1.5))
            .shadow(color: DS.gold.opacity(0.35), radius: 3, y: 1)
    }

    /// 封面明暗：vocabPalette 已对亮度做钳制，直接对钳制后的主色取感知亮度，
    /// 浅莫兰迪封面转墨字（白字浮在浅布面上是「廉价感」主源）
    private var coverIsLight: Bool {
        guard let ns = NSColor(palette.color).usingColorSpace(.sRGB) else { return false }
        let luma = 0.299 * ns.redComponent + 0.587 * ns.greenComponent + 0.114 * ns.blueComponent
        return luma >= 0.60
    }
}

/// 竖直虚线（线装缝线用）
private struct DashedVLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

/// 抽书按压：按下时书放回搁板（微缩），松手弹起
struct BookPullStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

// MARK: - 书封（书详情页头卡的小尺寸变体）
// 与书架同一套装帧语言（BookCoverArt 的定宽变体）：布面/线装 + 落地影。
// icon/lifted 参数保留旧调用签名兼容，不再参与绘制。

struct BookCoverView: View {
    let title: String
    var icon: String = ""
    var colorHex: String = "#8FA6BC"
    /// 学段标签（nil 不显示）
    var badge: String? = nil
    var info: String? = nil
    var seed: Int = 0
    var compact: Bool = true
    var lifted: Bool = false
    var kind: ContentKind = .vocab

    var body: some View {
        BookCoverArt(title: title,
                     badge: badge,
                     icon: icon.isEmpty ? nil : icon,
                     colorHex: colorHex,
                     kind: kind,
                     titleSize: 14)
            .aspectRatio(0.76, contentMode: .fit)
            .frame(width: 116)
            .shadow(color: .black.opacity(0.12), radius: 6, y: 4)
    }
}

// MARK: - 书详情：进度头 + 练习形式选择 + List 章节列表

struct BookDetailView: View {
    @Environment(AppModel.self) private var appModel
    let world: WorldData
    let onStart: (SessionPlan) -> Void

    /// 本书的分馆（内容类型）：决定学法集、术语与量词
    private var kind: ContentKind { world.contentKind }
    /// 练习形式按馆记忆（诗词馆跟练/默写不与词汇馆互相带跑）
    private var drillKey: String {
        switch kind {
        case .poem: return AppPreferences.poemDrill
        case .library: return AppPreferences.libraryDrill
        default: return AppPreferences.vocabDrill
        }
    }
    /// 练习形式（按馆记忆上次选择；例句模式在书内无例句数据时不可选）
    @State private var drill: VocabDrill = .seeWord
    @State private var hasSentences = false
    /// 章节搜索（长书可用性：>30 章显示搜索框，按篇名/作者过滤）
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    /// 解锁流程：家长门 → 解锁页（所有购买入口必先过家长门，儿童品类惯例）
    @State private var unlockFlow: UnlockFlow?

    private enum UnlockFlow: String, Identifiable {
        case gate, paywall
        var id: String { rawValue }
    }

    private var palette: (color: Color, edge: Color) { Duo.worldPalette(world.colorHex) }
    private var stars: [Int: Int] { appModel.current?.stageStars ?? [:] }
    /// 付费边界：本书是否已全解锁（免费书恒 true）
    private var bookOpen: Bool { appModel.bookAccess(world).isOpen }
    /// 章节是否被付费墙锁住（试读书第 N+1 章起）
    private func storeLocked(_ stage: StageData) -> Bool {
        !BookCatalog.shared.isStageAccessible(stage, worldId: world.id,
                                               owned: appModel.bookStore.entitlements)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                // 返回入口统一在页头（MainView 的推入态 PageHeader），页内不再重复
                headerCard
                drillPicker
                if world.stages.count > 30 {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Duo.dim)
                        TextField("搜篇名或作者…", text: $search)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .focused($searchFocused)
                            .onChange(of: searchFocused) { _, focused in
                                // 搜索框聚焦时 Esc 归编辑语义（清空/退场），页头返回键让位
                                TextInputPresence.shared.set(focused)
                            }
                        if !search.isEmpty {
                            Button {
                                search = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Duo.dim)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Duo.snow))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(CourseStyle.hairline, lineWidth: 1))
                }
                chapterList
            }
            .padding(28)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(CourseStyle.canvas)
        .onAppear {
            hasSentences = bookHasSentences()
            // 按馆载入学法偏好；越界（如听写带进诗词馆、记住的例句模式
            // 带进无例句的书）回落到本馆第一式——绝不停在不可选的形式上
            let stored = VocabDrill(rawValue: AppPreferences.string(forKey: drillKey) ?? "")
            let modes = availableDrills
            drill = stored.flatMap { modes.contains($0) ? $0 : nil }
                ?? (modes.first ?? .seeWord)
        }
        .sheet(item: $unlockFlow) { flow in
            switch flow {
            case .gate:
                ParentGateSheet(purpose: "解锁《\(world.name)》整本书") {
                    // sheet 正在收起，延迟呈现下一层（ParentGateSheet 的调用约定）
                    Task {
                        try? await Task.sleep(for: .seconds(0.35))
                        unlockFlow = .paywall
                    }
                }
            case .paywall:
                BookPaywallSheet(world: world)
            }
        }
    }

    // MARK: 书头卡片

    private var headerCard: some View {
        let progress = appModel.curriculum.bookProgress(of: world, stars: stars)
        let fraction = progress.total > 0 ? Double(progress.done) / Double(progress.total) : 0
        let words = appModel.curriculum.unitTotal(of: world)
        return HStack(spacing: 20) {
            BookCoverView(title: world.name,
                          icon: Duo.categoryIcon(world.category),
                          colorHex: world.colorHex,
                          seed: world.id,
                          compact: true,
                          kind: kind)
                .frame(width: 116)
            VStack(alignment: .leading, spacing: 8) {
                Text(world.subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(Duo.dim)
                DuoProgress(value: fraction, color: palette.color, height: 8)
                Text(progressLine(progress: progress, words: words))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Duo.text)
                Button {
                    startNext()
                } label: {
                    Text(headerActionTitle(progress: progress))
                }
                .buttonStyle(DuoButtonStyle(color: palette.color, edge: palette.edge))
            }
        }
        .padding(20)
        .courseCard(strong: true)
    }

    /// 进度行：付费书未解锁时标注试读范围（家长侧的预期管理）
    private func progressLine(progress: (done: Int, total: Int), words: Int) -> String {
        if progress.done >= progress.total && progress.total > 0 {
            return "全书完成！再打一遍巩固课，会越打越快"
        }
        let base = "\(progress.done)/\(progress.total) \(kind.stageNoun) · \(words) \(kind.unitNoun)"
        return bookOpen ? base
            : base + " · 前 \(BookCatalog.shared.trialStages) \(kind.stageNoun)免费试读"
    }

    /// 头卡主按钮：试读读完的付费书直接变成解锁入口（2 次点击内到购买页）
    private func headerActionTitle(progress: (done: Int, total: Int)) -> String {
        if !bookOpen, !hasPlayableStage { return "解锁整本书" }
        if progress.done == 0 { return "开始学习" }
        return progress.done >= progress.total ? "再学一轮" : "继续学习"
    }

    /// 解锁区之外还有没有没拿星的章节（有 = 正常「继续学习」）
    private var hasPlayableStage: Bool {
        world.stages.contains { !storeLocked($0) && (stars[$0.id] ?? 0) == 0 }
    }

    // MARK: 学法选择（按分馆：词汇 = 看词打字/看义打词/听写/例句；诗词 = 跟练/默写）

    private var drillPicker: some View {
        HStack(spacing: 12) {
            Text("练法")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Duo.dim)
            // 自定义分段选择器：与整套多邻国语言一致（原生 .segmented 的 Aqua
            // 灰银质感会突兀）；书内没有例句数据时直接不出现例句选项
            // （不能用 disabled：恰好停在例句模式会把选择器锁死）。
            // 选项集与术语都按分馆给（VocabDrill.modes/title）——
            // 诗词馆只会出现跟练/默写，不会出现「给诗选听写」的错乱
            DuoSegmentedPicker(options: availableDrills,
                               selection: $drill,
                               label: { $0.title(for: kind) },
                               tint: palette.color)
            Spacer()
            if drill.hidesTarget {
                Text(drillHintText)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Duo.orange)
            }
        }
        .padding(.horizontal, 4)
        .onChange(of: drill) { _, v in
            AppPreferences.set(v.rawValue, forKey: drillKey)
        }
    }

    /// 宽松模式提示：按学法说明「题目是什么、怎么算过」
    private var drillHintText: String {
        switch drill {
        case .fillBlank: return "补写缺字 · 宽松模式"
        case .dictation: return "听音拼写 · 宽松模式"
        default:
            return kind == .poem ? "凭记忆默写 · 宽松模式" : "凭记忆拼写 · 宽松模式"
        }
    }

    /// 本馆可选的练习形式（无例句数据的书不含例句模式）
    private var availableDrills: [VocabDrill] {
        VocabDrill.modes(for: kind).filter { $0 != .sentence || hasSentences }
    }

    // MARK: 章节列表（List N：学词分块 + 巩固，课时以行内胶囊直接开练）
    // LazyVStack：诗词书已扩到 352 关（1400+ 课时胶囊），急切构建会卡开书

    // MARK: 章节分组（uiux-upgrade-plan P1）：有 genre 的书按体裁/学段分组节头渲染，
    // 无 genre 的书维持平铺；搜索同时作用两种形态

    /// 搜索过滤后的章节：标题与章节分组名（genre）都参与匹配——
    /// 文库书页标题是「第 N 页」，按章名找位置是主要路径
    private var filteredStages: [StageData] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return world.stages }
        return world.stages.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || ($0.genre?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    /// 分组（仅当全书章节都带 genre 才分组，否则 nil = 平铺）
    private struct GenreGroup: Identifiable {
        let label: String
        let stages: [StageData]
        var id: String { label }
    }

    private var genreGroups: [GenreGroup]? {
        let stages = world.stages
        guard !stages.isEmpty, stages.allSatisfy({ $0.genre != nil }) else { return nil }
        var order: [String] = []
        var buckets: [String: [StageData]] = [:]
        for stage in stages {
            let g = stage.genre!
            if buckets[g] == nil { order.append(g) }
            buckets[g, default: []].append(stage)
        }
        return order.map { GenreGroup(label: $0, stages: buckets[$0] ?? []) }
    }

    private var chapterList: some View {
        let stages = filteredStages
        // 分组直接对「已过滤」的章节重新分桶（沿用全书体裁顺序）：组内若再按
        // 标题单独过滤，体裁搜索（如"五言"）会把所有组过滤成空——列表一片
        // 空白且无任何提示
        let groups: [GenreGroup]? = {
            guard let all = genreGroups else { return nil }
            guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return all }
            var order: [String] = []
            var buckets: [String: [StageData]] = [:]
            for stage in stages {
                let g = stage.genre ?? ""
                if buckets[g] == nil { order.append(g) }
                buckets[g, default: []].append(stage)
            }
            return order.map { GenreGroup(label: $0, stages: buckets[$0] ?? []) }
        }()
        return LazyVStack(spacing: 12) {
            if stages.isEmpty {
                Text("没有匹配「\(search)」的章节")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Duo.dim)
                    .padding(.vertical, 24)
            } else if let groups {
                ForEach(groups) { group in
                    sectionHeader(group.label, count: group.stages.count)
                    ForEach(group.stages) { chapterRow($0) }
                }
            } else {
                ForEach(stages) { chapterRow($0) }
            }
        }
    }

    /// 分组节头：体裁名 + 该组诗数 + 组内已完成数
    private func sectionHeader(_ label: String, count: Int) -> some View {
        let done = world.stages.filter { $0.genre == label && (stars[$0.id] ?? 0) > 0 }.count
        return HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.color)
            Text("\(done)/\(count) \(kind.stageNoun)")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Duo.dim)
            Spacer()
        }
        .padding(.top, 6)
    }

    private func chapterRow(_ stage: StageData) -> some View {
        let unlocked = appModel.curriculum.isUnlocked(stage, stars: stars)
        let payLocked = storeLocked(stage)
        let playable = unlocked && !payLocked
        let best = stars[stage.id] ?? 0
        let stageWords = stageWordCount(stage)
        return HStack(spacing: 14) {
            // List 序号徽章：主题色淡染（锁定 = 灰染）；付费锁定的章直接示锁
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(playable ? palette.color.opacity(0.12) : Color.black.opacity(0.035))
                    .frame(width: 46, height: 46)
                if payLocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Duo.lockedIcon)
                } else {
                    Text("\(stage.index)")
                        .font(.system(size: 17, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(unlocked ? palette.color : Duo.lockedIcon)
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(stage.title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(unlocked ? Duo.text : Duo.dim)
                    Text("\(stageWords) \(kind.unitNoun)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(Duo.dim)
                    if payLocked {
                        Text("解锁后可练")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DS.gold.darkened(0.18))
                    } else if !unlocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Duo.lockedIcon)
                            .help("先通过上一课")
                    }
                }
                // 课时胶囊：学词 A/B/C + 巩固，点一个练一局（付费锁定章禁用）
                HStack(spacing: 8) {
                    ForEach(stage.lessons) { lesson in
                        lessonPill(lesson, stage: stage, unlocked: unlocked, payLocked: payLocked)
                    }
                }
            }
            Spacer()
            if payLocked {
                unlockStageButton
            } else {
                CourseStarsView(stars: best, count: 5, size: 11)
            }
        }
        .padding(14)
        .courseCard()
        .opacity(playable ? 1 : 0.75)
    }

    /// 付费锁定章的解锁入口（金色 = 值得付费的手工艺位；先过家长门）
    private var unlockStageButton: some View {
        Button {
            unlockFlow = .gate
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 10, weight: .bold))
                Text("解锁整本")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(DS.onFill)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(DS.gold))
            .overlay(Capsule().strokeBorder(DS.onFill.opacity(0.35), lineWidth: 1))
            .shadow(color: DS.gold.opacity(0.3), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .cursor(.pointingHand)
        .help("一次买断解锁整本书 · 支持全家共享")
    }

    private func lessonPill(_ lesson: LessonData, stage: StageData, unlocked: Bool,
                            payLocked: Bool = false) -> some View {
        let game = appModel.vocabGame(lesson: lesson, drill: drill)
        let hasContent = appModel.vocabLessonReady(lesson, drill: drill)
        return Button {
            onStart(appModel.bookPlan(world: world, stage: stage, lesson: lesson, drill: drill))
        } label: {
            HStack(spacing: 5) {
                Image(systemName: drill.hidesTarget ? "keyboard" : game.icon)
                    .font(.system(size: 10, weight: .bold))
                Text(lesson.title)
                    .lineLimit(1)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(unlocked && !payLocked && hasContent ? palette.color : Duo.lockedIcon)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(palette.color.opacity(unlocked && !payLocked ? 0.10 : 0.05)))
        }
        .buttonStyle(.plain)
        .disabled(!unlocked || !hasContent || payLocked)
        .help(payLocked ? "解锁整本书后可练"
                        : hasContent ? "开始「\(lesson.title)」"
                                     : (drill == .sentence ? "本课词表暂无例句" : "词表缺失"))
    }

    // MARK: 数据辅助

    /// 章节内容量：词书 = 章内词表词并集（去重）；文库页 = 页内句数（不去重，
    /// 句子重复是正常的）。量词随分馆（N 词 / N 句）
    private func stageWordCount(_ stage: StageData) -> Int {
        if kind == .library {
            var count = 0
            for lesson in stage.lessons {
                if case .wordSet(let id, let n) = lesson.content {
                    let words = appModel.curriculum.wordSets[id] ?? []
                    count += words.isEmpty ? n : words.count
                }
            }
            return count
        }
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

    /// 继续学习：第一个没拿星且未锁章节的第一个"当前形式可练"课时；
    /// 该章没有可练课时（如例句模式下词表无例句）则顺延到下一章，绝不开 0 单元死局。
    /// 付费书试读读完（无章可练）→ 直接进解锁流程
    private func startNext() {
        let remaining = world.stages.drop { (stars[$0.id] ?? 0) != 0 }
        let searchOrder = remaining.isEmpty ? world.stages : Array(remaining)
        for stage in searchOrder {
            guard !storeLocked(stage) else { continue }
            if let lesson = stage.lessons.first(where: { appModel.vocabLessonReady($0, drill: drill) }) {
                onStart(appModel.bookPlan(world: world, stage: stage, lesson: lesson, drill: drill))
                return
            }
        }
        if !bookOpen { unlockFlow = .gate }
    }
}
