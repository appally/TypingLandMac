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
// 2026-10 走查：搁板从逐卡拼板改行级通长板（接缝源：每段板各自拉伸
// 木纹 + 各自投影，卡界错位成竖缝）；材质烘焙三件套（无缝木纹 / 断续
// 纱段布纹 / 纸纤）+ 精装折面沟 + 内倒角 + 凹版水印，书与板都有了实物质感。
// 同月二次走查：布面精装封面的居中首字大水印退场（同系列书共享首字，
// 一排四个「人」读成复制粘贴），书名移进纸面题签 + 盲压规线框的经典版式。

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
        ShelfRows(books: sortedVocabBooks, card: { catalogBookCard($0) })
        // 诊断滚动锚点（历史馆名，截图脚本沿用）：TYPESTAR_DIAG_SCROLL=词汇馆
        .id("section-词汇馆")
    }

    // MARK: 诗词馆书架：与英语馆同一套陈列（同网格 + 同一张书卡）。
    // 馆的气质交给书脊色与朱红小印，不再另套宣纸容器——Zen 走查：
    // 两个馆两套容器/两套封面语言，是「不统一」的主要来源。
    // 诗词已按体裁/学段拆成小书群：一部 352 首的大书读成「背不完」，
    // 十本小书让「背完一本」成为可达成的里程碑

    private var poemShelf: some View {
        ShelfRows(books: poemBooks, card: { catalogBookCard($0) })
        // 诊断滚动锚点：TYPESTAR_DIAG_SCROLL=诗词馆 截诗词馆机位用
        .id("section-诗词馆")
    }

    // MARK: 文学馆书架：整本书打字（一本书一个世界，页 = 章节，页内句子按序连打）。
    // 儿童书在前；成人书不挂签，儿童档案点击先过家长门

    private var libraryShelf: some View {
        ShelfRows(books: libraryBooks, card: { libraryBookCard($0) })
        // 诊断滚动锚点：TYPESTAR_DIAG_SCROLL=文库馆 截文学馆机位用
        .id("section-文库馆")
    }

    /// 文库书卡：装帧用初版真封面（缺图回落布面精装）；
    /// 不挂「成人」签——真封面自带书名，分级交给家长门把守：
    /// 成人书 + 儿童档案 = 家长门先行
    private func libraryBookCard(_ book: WorldData) -> BookCard {
        var card = bookCard(book,
                            badge: nil,
                            trial: false,
                            wordCount: appModel.curriculum.sentenceCount(of: book))
        if needsAdultGate(book) {
            card.art.onOpen = { gatedBook = book }
        }
        return card
    }

    /// 一张书卡：进度与词数在父层算好传入（与书详情页头卡同源）。
    /// 学段徽章贴在封面上——书自报家门，书架因此不需要学段分节头；
    /// 付费书未解锁时封面加「试读」签
    private func bookCard(_ book: WorldData, badge: String?, trial: Bool,
                          wordCount: Int) -> BookCard {
        let stars = appModel.current?.stageStars ?? [:]
        let progress = appModel.curriculum.bookProgress(of: book, stars: stars)
        let completed = progress.total > 0 && progress.done >= progress.total
        let palette = Duo.worldPalette(book.colorHex)
        return BookCard(
            art: BookArtButton(book: book,
                               badge: badge,
                               kind: book.contentKind,
                               completed: completed,
                               trialTag: trial,
                               onOpen: { onPush(.book(book.id)) }),
            caption: BookCardCaption(kind: book.contentKind,
                                     wordCount: wordCount,
                                     done: progress.done,
                                     total: progress.total,
                                     completed: completed,
                                     barColor: completed ? DS.accent : palette.color))
    }

    /// 词汇/诗词馆书卡：学段徽章按书的 category 自报
    private func catalogBookCard(_ book: WorldData) -> BookCard {
        let badge = book.category.flatMap { cat in
            Self.allCategories.first(where: { $0.id == cat })?.label
        }
        return bookCard(book,
                        badge: badge,
                        trial: !appModel.bookAccess(book).isOpen,
                        wordCount: appModel.curriculum.wordCount(of: book))
    }

    // MARK: 空状态（未装词书）

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "books.vertical")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(Duo.lockedIcon)
            Text("书房还没有书")
                .font(.system(size: DS.FontSize.headline, weight: .semibold))
                .foregroundStyle(Duo.text)
            Text("在「设置 → 数据 → 词库」导入词包 .json 文件，新词书立即出现在书架。\n也可以导入整本 .txt / .md，自动切句分页成一本书。")
                .font(.system(size: DS.FontSize.body, weight: .medium))
                .foregroundStyle(Duo.dim)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

/// 一张书卡的两个部件（行级书架：art 立板上、caption 挂板下，
/// 一份进度计算喂两个部件）
struct BookCard {
    var art: BookArtButton
    var caption: BookCardCaption
}

/// 书本体：可点击、悬停抽出的装帧封面
struct BookArtButton: View {
    let book: WorldData
    /// 学段标签（诗词/无分类书为 nil 不显示）
    var badge: String? = nil
    var kind: ContentKind
    var completed = false
    /// 付费书未解锁：封面「试读」签
    var trialTag = false
    var onOpen: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: onOpen) {
            BookCoverArt(title: book.name,
                         worldId: book.id,
                         badge: badge,
                         icon: Duo.categoryIcon(book.category),
                         colorHex: book.colorHex,
                         kind: kind,
                         completed: completed,
                         titleSize: 17,
                         trialTag: trialTag)
                .aspectRatio(BookCoverAssets.displayAspect(worldId: book.id, kind: kind),
                             contentMode: .fit)
                // 统一书高：书架是等高书（240pt，与布面精装书同高），
                // 宽度随初版开本自然变化；宽幅开本（汤姆·索亚 0.92）压到
                // 200pt 宽安全上限防窄窗口溢出，视觉上只是「矮胖一点」
                .frame(maxWidth: 200)
                .frame(height: 240, alignment: .bottom)
                .scaleEffect(hovered ? 1.02 : 1)
                .offset(y: hovered ? -6 : 0)
                .shadow(color: .black.opacity(hovered ? 0.22 : 0.14),
                        radius: hovered ? 14 : 6,
                        x: 0, y: hovered ? 10 : 4)
                .animation(Motion.smooth, value: hovered)
        }
        .buttonStyle(BookPullStyle())
        .cursor(.pointingHand)
        .onHover { hovered = $0 }
        .help("打开「\(book.name)」：选练法、从任意章节开练")
    }
}

/// 标本标牌：馆藏量 + 进度（书名在封面上，标牌不重复）
struct BookCardCaption: View {
    var kind: ContentKind
    let wordCount: Int
    let done: Int
    let total: Int
    let completed: Bool
    let barColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(wordCount) \(kind.unitNoun) · \(total) \(kind.stageNoun)")
                .font(.system(size: DS.FontSize.caption))
                .monospacedDigit()
                .foregroundStyle(DS.muted)
            Capsule()
                .fill(DS.divider)
                .frame(height: 3.5)
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Capsule()
                            .fill(barColor)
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

// MARK: - 行级书架：每行一整块通长搁板（旧版逐卡拼板的接缝修复）
// 旧 LazyVGrid 里每张书卡自带一段搁板，靠负 padding 搭接 4pt 连成「整板」；
// 但木纹位图按各卡宽度各自拉伸 + 每段板各自投影，卡界处纹理错位成
// 一排竖缝（走查截图可见）。行级结构把板从卡里抽出来：书按列数分块，
// 每行铺一块通长板，书立于板顶面上——板是一块，缝就不存在了。
// 列数算法与原 adaptive 网格一致（最小 168 + 间距 20），换窗宽时重排。

/// 行级书架：书按列数分块，每行一块通长搁板 + 板下标牌行
private struct ShelfRows: View {
    let books: [WorldData]
    let card: (WorldData) -> BookCard

    /// 首帧先按常规内容宽排版（背景量宽在 onAppear 校正，常规窗口下无重排）
    @State private var rowWidth: CGFloat = Chrome.contentWidth - Chrome.contentGutter * 2

    private let spacing: CGFloat = 20
    private let minColumn: CGFloat = 168

    private var columns: Int {
        max(1, Int((rowWidth + spacing) / (minColumn + spacing)))
    }

    private var rows: [[WorldData]] {
        stride(from: 0, to: books.count, by: columns).map {
            Array(books[$0..<min($0 + columns, books.count)])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            ForEach(rows.indices, id: \.self) { index in
                ShelfRow(books: rows[index], card: card)
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { if geo.size.width > 0 { rowWidth = geo.size.width } }
                    .onChange(of: geo.size.width) { _, width in
                        if width > 0 { rowWidth = width }
                    }
            }
        )
    }
}

/// 一行：书立于搁板顶面（书底沉入 2.5pt，板的前立面挡住书底，
/// 同实物堆叠层级），馆藏标牌挂在板下
private struct ShelfRow: View {
    let books: [WorldData]
    let card: (WorldData) -> BookCard

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                // 板比书行左右各长 8pt：真搁板的两端不会与首末本书齐平
                ShelfPlank()
                    .padding(.horizontal, -8)
                HStack(alignment: .bottom, spacing: 20) {
                    ForEach(books) { book in
                        card(book).art
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.bottom, ShelfPlank.height - ShelfPlank.sink)
            }
            HStack(alignment: .top, spacing: 20) {
                ForEach(books) { book in
                    card(book).caption
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 12)
        }
    }
}

// MARK: - 搁板：一块有厚度、受光、有木纹、会投影的通长木板
// 视觉五层——① 板顶面 4pt：微俯视角露出的板顶（最亮最暖，顶灯直射面）；
// ② 受光棱 1pt：顶面折向前立面的亮线；③ 前立面 10pt：暖橡木色 + 顺纹
// 木纹（横向无缝平铺）+ 顶面悬唇投影 + 沿板长色差与两端吃光衰减；
// ④ 底棱口 2pt：暗一档的板底棱线，板厚的收笔；⑤ 双段落地影（贴板紧影
// + 远影）托出板的体积与「钉在墙上承重」的感觉。
// 木色属物件色（暖橡），不随纸面/星空翻转。

struct ShelfPlank: View {
    /// 板总厚：顶面 4 + 受光棱 1 + 前立面 10 + 底棱 2
    static let height: CGFloat = 17
    /// 书底沉入顶面的深度（书「坐」进板里，无悬空缝）
    static let sink: CGFloat = 2.5

    var body: some View {
        VStack(spacing: 0) {
            // ① 板顶面：微俯视角露出的板顶，最亮最暖（顶灯直射）
            LinearGradient(stops: [
                .init(color: Color(hex: "#E3CD9C"), location: 0),
                .init(color: Color(hex: "#F7EBC8"), location: 0.4),
                .init(color: Color(hex: "#E0C894"), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
                .frame(height: 4)
            // ② 受光棱：顶面折向前立面的亮线
            Rectangle()
                .fill(Color(hex: "#FFF7DB"))
                .frame(height: 1)
            // ③ 前立面
            ZStack {
                // 木色本体：暖橡，垂直微渐变（上受光、下沉色）
                LinearGradient(colors: [Color(hex: "#C9A76F"),
                                        Color(hex: "#B18E5A"),
                                        Color(hex: "#8E6F45")],
                               startPoint: .top, endPoint: .bottom)
                // 顺纹木纹：横向无缝平铺（一整板 + 无缝纹，接缝彻底消失）
                Image(nsImage: BookTexture.wood)
                    .resizable(resizingMode: .tile)
                // 顶面悬唇在立面上的投影 + 底部沉色（垂直受光）
                LinearGradient(stops: [
                    .init(color: Color(hex: "#2E2213").opacity(0.30), location: 0),
                    .init(color: .clear, location: 0.16),
                    .init(color: .clear, location: 0.55),
                    .init(color: Color(hex: "#241A0E").opacity(0.22), location: 1),
                ], startPoint: .top, endPoint: .bottom)
                // 板长色差 + 两端端面吃光少（真木板的进深呼吸，避免均色塑料感）
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.16), location: 0),
                    .init(color: .black.opacity(0), location: 0.05),
                    .init(color: .white.opacity(0.05), location: 0.32),
                    .init(color: .black.opacity(0.05), location: 0.6),
                    .init(color: .white.opacity(0.04), location: 0.82),
                    .init(color: .black.opacity(0.16), location: 1),
                ], startPoint: .leading, endPoint: .trailing)
            }
            .frame(height: 10)
            // ④ 底棱口：暗一档的板底棱线，厚度的收笔
            LinearGradient(colors: [Color(hex: "#4E3E28"), Color(hex: "#3D2F1E")],
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 2)
        }
        // ⑤ 双段落地影：贴板紧影定厚度，远影托体积
        .shadow(color: .black.opacity(0.20), radius: 3, x: 0, y: 2)
        .shadow(color: .black.opacity(0.13), radius: 11, x: 0, y: 7)
    }
}

// MARK: - 材质位图：一次性烘焙（固定种子，进程内只烘一次）
// 材质的「质感」底层：木纹 / 布纹 / 纸纤用 CoreGraphics 烘成固定种子的
// 位图（静态常量，进程内只烘一次），SwiftUI 以 tile 模式平铺。固定种子
// 保证每次渲染纹理逐像素一致——滚动/悬停不会让纹理「闪」。
// 三张图都做横向（布/纸含纵向）无缝：波动线在图宽内取整数周期，噪点
// 平移补画副本，平铺拼合处逐像素连续——整板铺纹不再有周期接缝。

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

    /// 一条沿主轴方向、整数周期波动的细线（波动在 span 内取整周期 →
    /// 平铺到图缘时相位回绕，拼合处无缝）
    private static func waveLine(_ ctx: CGContext, vertical: Bool, at: CGFloat,
                                 span: CGFloat, periods: Double, phase: Double,
                                 amp: CGFloat, color: NSColor, width: CGFloat) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        func point(_ t: CGFloat) -> CGPoint {
            let off = amp * CGFloat(sin(phase + Double(t) / Double(span) * 6.28 * periods))
            return vertical ? CGPoint(x: at + off, y: t) : CGPoint(x: t, y: at + off)
        }
        let path = CGMutablePath()
        path.move(to: point(0))
        var t: CGFloat = 0
        while t < span {
            t += 5
            path.addLine(to: point(t))
        }
        path.addLine(to: point(span))
        ctx.addPath(path)
        ctx.strokePath()
    }

    /// 顺纹木纹（搁板前立面）：生长轮深浅线 + 每纹下缘受光线 + 宽松木影带
    /// + 纤毛点。尺寸 240×10 与板前立面同高（tile 恰好一排，纵向不重复）。
    /// 画在暖橡渐变之上，暗纹 ±9% 明度——浓了塑料贴皮，淡了读不出木。
    static let wood: NSImage = bake(CGSize(width: 240, height: 10), seed: 0x30D1) { ctx, rng in
        let w: CGFloat = 240, h: CGFloat = 10
        var y: CGFloat = 1.0
        while y < h - 0.5 {
            let dark = 0.09 + rng.next() * 0.09
            let periods = Double([2, 3, 5][Int(rng.next() * 3)])
            let phase = rng.next() * 6.28
            let amp = 0.4 + rng.next() * 0.9
            waveLine(ctx, vertical: false, at: y, span: w, periods: periods,
                     phase: phase, amp: amp,
                     color: .black.withAlphaComponent(dark),
                     width: 0.5 + rng.next() * 0.8)
            // 每条暗纹下缘配一条更淡的受光线，纹与纹才有起伏
            waveLine(ctx, vertical: false, at: y + 0.8, span: w, periods: periods,
                     phase: phase, amp: amp,
                     color: .white.withAlphaComponent(dark * 0.75), width: 0.5)
            y += 1.6 + rng.next() * 2.2
        }
        // 宽松木影带：板面天然的宽幅明暗带（极淡）
        for _ in 0..<3 {
            waveLine(ctx, vertical: false, at: rng.next() * h, span: w, periods: 1,
                     phase: rng.next() * 6.28, amp: 0.6,
                     color: .black.withAlphaComponent(0.05), width: 2.4)
        }
        // 木纤毛：顺纹短线毛点（三份平移补画，横向无缝）
        for _ in 0..<150 {
            let a = 0.05 + rng.next() * 0.07
            ctx.setFillColor(NSColor.black.withAlphaComponent(a).cgColor)
            let fx = rng.next() * w, fy = rng.next() * h
            let fw = 1.5 + rng.next() * 4
            for dx in [-w, CGFloat(0), w] {
                ctx.fill(CGRect(x: fx + dx, y: fy, width: fw, height: 0.5))
            }
        }
    }

    /// 布面织纹（精装封面）：断续的经纬「纱段」交错 + 纤维噪点，透明底
    /// 平铺。不用通长直线——通长经纬线读成方格窗纱；断续纱段才有织物的
    /// 织与空。44×44、纱距 2.4，九份平移补画保证平铺无缝。
    static let cloth: NSImage = bake(CGSize(width: 44, height: 44), seed: 0x9E17) { ctx, rng in
        let s: CGFloat = 44
        for axis in [false, true] {
            var across: CGFloat = 1.2
            while across < s {
                var t = rng.next() * 5
                while t < s {
                    let seg = 3 + rng.next() * 8
                    let jitter = (rng.next() - 0.5) * 0.6
                    // 八成暗纱，两成亮纱（织物受光的丝光）
                    let color: NSColor = rng.next() < 0.8
                        ? .black.withAlphaComponent(0.026 + rng.next() * 0.026)
                        : .white.withAlphaComponent(0.022 + rng.next() * 0.018)
                    ctx.setStrokeColor(color.cgColor)
                    ctx.setLineWidth(0.65 + rng.next() * 0.3)
                    let end = min(t + seg, s + 6)
                    for dx in [-s, CGFloat(0), s] {
                        for dy in [-s, CGFloat(0), s] {
                            let p1 = axis ? CGPoint(x: across + jitter + dx, y: t + dy)
                                          : CGPoint(x: t + dx, y: across + jitter + dy)
                            let p2 = axis ? CGPoint(x: across + jitter + dx, y: end + dy)
                                          : CGPoint(x: end + dx, y: across + jitter + dy)
                            ctx.move(to: p1)
                            ctx.addLine(to: p2)
                            ctx.strokePath()
                        }
                    }
                    t = end + 1.2 + rng.next() * 2.6
                }
                across += 2.4
            }
        }
        // 织物纤维点（九份平移补画，横纵皆无缝）
        for _ in 0..<70 {
            let a = 0.025 + rng.next() * 0.035
            ctx.setFillColor(NSColor.black.withAlphaComponent(a).cgColor)
            let fx = rng.next() * s, fy = rng.next() * s
            let fw = 0.8 + rng.next() * 1.6, fh = 0.5 + rng.next() * 0.4
            for dx in [-s, CGFloat(0), s] {
                for dy in [-s, CGFloat(0), s] {
                    ctx.fill(CGRect(x: fx + dx, y: fy + dy, width: fw, height: fh))
                }
            }
        }
    }

    /// 宣纸纤维（诗词封面）：极淡的横纤 + 噪点，透明底平铺——
    /// 纸的毛茸感，比重到看不出来为止
    static let paper: NSImage = bake(CGSize(width: 56, height: 56), seed: 0x51C3) { ctx, rng in
        let s: CGFloat = 56
        for _ in 0..<26 {
            waveLine(ctx, vertical: false, at: rng.next() * s, span: s, periods: 2,
                     phase: rng.next() * 6.28, amp: 0.5,
                     color: .black.withAlphaComponent(0.028 + rng.next() * 0.024),
                     width: 0.5)
        }
        for _ in 0..<60 {
            let a = 0.02 + rng.next() * 0.03
            ctx.setFillColor(NSColor.black.withAlphaComponent(a).cgColor)
            let fx = rng.next() * s, fy = rng.next() * s
            let fw = 1 + rng.next() * 3, fh: CGFloat = 0.5
            for dx in [-s, CGFloat(0), s] {
                for dy in [-s, CGFloat(0), s] {
                    ctx.fill(CGRect(x: fx + dx, y: fy + dy, width: fw, height: fh))
                }
            }
        }
    }
}

// MARK: - 装帧封面（书架卡与书详情头卡共用）：分馆三种装帧——
// 词汇 = 布面精装（盲压规线框 + 纸面题签，书名印在签上）；诗词 = 宣纸线装
// （朱线 + 题签）；文库 = 公版初版真封面（扫描件，来源与许可见 docs/book-covers.md）。
// 书的厚度交给书脊与落地影表达。曾垫「右下露 3px 纸页块」造厚度，
// 但米色边贴着圆角绕一圈，深色画布上读成「边缘描线」，删（2026-09 走查）；
// 居中首字大水印同月删——同系列书共享首字，一排四个「人」读成复制粘贴，
// 换盲压框 + 题签的经典版式（2026-10 走查）。

/// 真实书封资产：Resources/BookCovers/cover_lib<world id>.jpg。
/// 文学馆的公版初版封面/扉页扫描（1929 年前出版，作品与复制品均无版权负担）；
/// 缺图返回 nil，调用方回落程序化装帧（回退纪律同 GameBackdrop/HandGuideAsset）；
/// 进程内缓存——书架网格每次 body 求值都取封面，不缓存会反复走磁盘解码。
enum BookCoverAssets {

    private static var cache: [Int: NSImage] = [:]

    /// 文库世界 id → 内置初版封面；非文库书或无图返回 nil
    static func cover(worldId: Int) -> NSImage? {
        if let hit = cache[worldId] { return hit }
        // SwiftPM bundle 与 XcodeGen 资源阶段的目录结构不同，多路径兜底
        // （SPM：Resources/BookCovers/；Xcode 工程：group 平铺进主包根目录）
        for sub in ["Resources/BookCovers", "BookCovers", nil] {
            if let url = Bundle.module.url(forResource: "cover_lib\(worldId)",
                                           withExtension: "jpg", subdirectory: sub),
               let image = NSImage(contentsOf: url) {
                cache[worldId] = image
                return image
            }
        }
        return nil
    }

    /// 书封展示宽高比：真封面按扫描件原始比例（钳在书形区间，防异常图撑破书架），
    /// 其余回落布面精装定比。书架卡与书详情头卡共用这一个比值来源，
    /// 外层 .aspectRatio 与封面分支才能一致，不会出现框与图互相留空。
    static func displayAspect(worldId: Int, kind: ContentKind) -> CGFloat {
        guard kind == .library, let image = cover(worldId: worldId) else { return 0.74 }
        let ratio = image.size.width / max(image.size.height, 1)
        return min(max(ratio, 0.55), 0.95)
    }
}

struct BookCoverArt: View {
    let title: String
    /// 文库世界的 id：有内置真封面时走真实封面分支（nil = 永远程序化装帧）
    var worldId: Int? = nil
    var badge: String? = nil
    var icon: String? = nil
    var colorHex: String = "#8FA6BC"
    var kind: ContentKind = .vocab
    var completed = false
    var titleSize: CGFloat = 17
    /// 付费书未解锁：封面学段徽章旁加「试读」引导签（书房书店可发现性）
    var trialTag = false
    /// 装帧元素随开本缩放（书架 240pt 高 = 1，详情 156 / 付费页 96 按
    /// displayHeight/240 收缩；钳在 0.55 以上，再小的开本也保住装帧细节）
    var coverScale: CGFloat = 1

    private var palette: (color: Color, edge: Color) { Duo.worldPalette(colorHex) }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if kind == .poem {
                poemCover
            } else if kind == .library, let worldId,
                      let image = BookCoverAssets.cover(worldId: worldId) {
                realCover(image)
            } else {
                vocabCover
            }
            if completed {
                doneBadge
                    .padding(7)
            }
        }
    }

    // MARK: 文库馆：初版真封面
    // 真封面自带书名与装帧设计，叠加层只做两件事：板材语言（内倒角、折缝、
    // 受光/缘影，与布面精装同一套光照）和角标可读性——真封面颜色不可控，
    // 徽章/试读签一律垫黑底衬签，裸字会被浅色封面的留白吃掉。

    private func realCover(_ image: NSImage) -> some View {
        ZStack(alignment: .topLeading) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
            // 顶部环境反光 + 右缘曲率（封面板材的受光语言，压到最低存在感）
            LinearGradient(colors: [.white.opacity(0.08), .clear],
                           startPoint: .top, endPoint: .center)
            LinearGradient(stops: [
                .init(color: .clear, location: 0.94),
                .init(color: .black.opacity(0.10), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
            // 精装折缝：封面板翻折处的暗缝 + 沟棱亮线（无脊面带，不遮画心）
            HStack(spacing: 0) {
                Rectangle().fill(Color.black.opacity(0.15)).frame(width: 1.2)
                Rectangle().fill(Color.white.opacity(0.18)).frame(width: 0.8)
                Spacer(minLength: 0)
            }
            .padding(.leading, 7)
            if badge != nil || trialTag {
                HStack(spacing: 5) {
                    if let badge, !badge.isEmpty { Text(badge) }
                    if trialTag {
                        Text("试读")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(hex: "#F5D27A"))
                    }
                }
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(Color.black.opacity(0.46)))
                .padding(8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        // 精装板厚：内倒角（上缘受光、下缘入影）——与布面精装同一笔收笔
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.45),
                                                      .white.opacity(0.06),
                                                      .black.opacity(0.10),
                                                      .black.opacity(0.24)],
                                             startPoint: .top, endPoint: .bottom),
                              lineWidth: 1)
        )
    }

    // MARK: 词汇馆：布面精装（盲压规线框 + 纸面题签）
    // 2026-10 走查重排：旧版把书名首字凹嵌在封面正中做大水印——同系列书共享
    // 首字（人教系一排四个「人」），大字读不出装帧只读成「印错的名字」；书名
    // 白字平贴布面也没有印刷工艺。改用真实布面精装的两件套版式：
    //   ① 盲压规线框——素压（无墨）凹槽边饰，只压在封面板上（避开书脊折面），
    //     每道规线「上暗线下亮线」错位 0.8pt 读成顶光下的压痕；
    //   ② 纸面题签——书名印在贴上去的米白纸签上（布脊纸面装的贴签工艺），
    //     签纸自带纸纹与印刷细框，贴面影读出「贴」；签上排「学段行（丛书位）
    //     → 墨规线 → 书名」，墨字带微量亮影读成铅印压进纸里。
    // 签纸恒为浅色、书名恒为深墨——浅色布面配白字的「廉价感」源头随之消失。

    private var vocabCover: some View {
        let s = coverScale
        let spineWidth = max(6, 14 * s)
        let foldOffset = spineWidth + max(1, 2.5 * s)
        return ZStack(alignment: .topLeading) {
            // 布面：垂直受光（顶亮 → 中间本色 → 底部微沉）
            RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(stops: [
                    .init(color: palette.color.lightened(0.18), location: 0),
                    .init(color: palette.color, location: 0.42),
                    .init(color: palette.color.darkened(0.12), location: 1),
                ], startPoint: .top, endPoint: .bottom))
            // 布面织纹：经纬细线平铺（布而非卡纸的表层语言）
            Image(nsImage: BookTexture.cloth)
                .resizable(resizingMode: .tile)
            // 右缘曲率：封面朝右折离视线，边缘微沉（厚度的第二暗示）
            LinearGradient(stops: [
                .init(color: .clear, location: 0.93),
                .init(color: .black.opacity(0.10), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
            // ① 盲压规线框：封面板上的素压边饰（凹槽同款明暗对），浓了读成描边
            stampedGroove
                .padding(.leading, foldOffset + 4 * s)
                .padding(.trailing, 5)
                .padding(.vertical, 5)
            // 板心小饰：框内一枚盲压菱花，书名移进纸签后板面上部的收笔
            stampedDiamond
                .frame(maxWidth: .infinity)
                .padding(.top, 6 + 10 * s)
                .offset(x: foldOffset / 2)
            // 顶部一道环境反光
            RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(colors: [.white.opacity(0.12), .clear],
                                     startPoint: .top, endPoint: .center))
            // 书脊 + 精装折面沟：脊面包裹（受光渐变）→ 折缝（暗）→
            // 沟棱（亮一线）——硬壳书封翻折处的立体位
            HStack(spacing: 0) {
                UnevenRoundedRectangle(topLeadingRadius: 9,
                                       bottomLeadingRadius: 9,
                                       bottomTrailingRadius: 0,
                                       topTrailingRadius: 0)
                    .fill(LinearGradient(colors: [palette.edge.darkened(0.02),
                                                  palette.edge.darkened(0.20)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: spineWidth)
                Rectangle()
                    .fill(Color.black.opacity(0.22))
                    .frame(width: max(0.9, 1.5 * s))
                Rectangle()
                    .fill(Color.white.opacity(0.28))
                    .frame(width: max(0.7, s))
                Spacer(minLength: 0)
            }
            // ② 纸面题签：贴在板面下部，签条离右规线留出布面呼吸
            titleLabel
                .padding(.leading, foldOffset + 7 * s)
                .padding(.trailing, max(9, 24 * s))
                .padding(.bottom, max(9, 14 * s))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        // 精装板厚：内倒角（上缘受光、下缘入影）——封面板材的 1pt 收笔
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.45),
                                                      .white.opacity(0.06),
                                                      .black.opacity(0.10),
                                                      .black.opacity(0.24)],
                                             startPoint: .top, endPoint: .bottom),
                              lineWidth: 1)
        )
    }

    /// 盲压凹槽规线（双细一组）：每道「上暗 + 下亮」错位 0.8pt——顶光下
    /// 凹槽上缘背光、下缘受光的压痕语言；无墨素压，浓了读成描边框
    private var stampedGroove: some View {
        ZStack {
            stampedGrooveRule
            stampedGrooveRule.padding(3.2)
        }
    }

    private var stampedGrooveRule: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4.5)
                .strokeBorder(Color.black.opacity(0.15), lineWidth: 0.8)
            RoundedRectangle(cornerRadius: 4.5)
                .strokeBorder(Color.white.opacity(0.19), lineWidth: 0.8)
                .offset(y: 0.8)
        }
    }

    /// 板心菱花：素压小饰（凹槽同款明暗对），板面上部的一点装帧收笔
    private var stampedDiamond: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.black.opacity(0.11))
                .frame(width: 5.5, height: 5.5)
                .rotationEffect(.degrees(45))
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.14))
                .frame(width: 5.5, height: 5.5)
                .rotationEffect(.degrees(45))
                .offset(y: 0.8)
        }
    }

    /// 纸面题签：米白签纸（渐变 + 纸纹 + 印刷细框 + 贴面影），贴在板面下部，
    /// 签上「学段行（丛书位）→ 墨规线 → 书名」居中排印——签条是贴上去的
    /// 印刷品，居中版式才是签条自己的语言（板面排印的左对齐留给布面）；
    /// 书名墨字带铅印压痕（亮影垫底）
    private var titleLabel: some View {
        VStack(alignment: .center, spacing: 0) {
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
                        .foregroundStyle(PoemInk.sealRed)
                }
            }
            .foregroundStyle(PoemInk.ink.opacity(0.62))
            Rectangle()
                .fill(PoemInk.ink.opacity(0.34))
                .frame(width: 26, height: 1.4)
                .padding(.top, 7)
            Text(title)
                .font(.system(size: titleSize, weight: .semibold, design: .serif))
                .foregroundStyle(PoemInk.ink)
                // 铅印压痕：墨字压进纸里，下缘一线纸面受光
                .shadow(color: .white.opacity(0.5), radius: 0.4, x: 0, y: 0.6)
                .lineLimit(3)
                .minimumScaleFactor(0.72)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.top, 7)
        }
        .padding(.horizontal, max(6, 10 * coverScale))
        .padding(.vertical, max(6, 9 * coverScale))
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 3)
                .fill(LinearGradient(colors: [Color(hex: "#FBF7EC"),
                                              Color(hex: "#F0E8D4")],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    Image(nsImage: BookTexture.paper)
                        .resizable(resizingMode: .tile)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                )
                // 签上印刷细框：题签的印制收笔（墨印，区别于布面的素压）
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(PoemInk.ink.opacity(0.22), lineWidth: 0.7)
                        .padding(2.6)
                )
                // 贴面影：签纸是贴上去的，一点紧影浮于布面
                .shadow(color: .black.opacity(0.22), radius: 2.2, x: 0, y: 1.4)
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
                    // 宣纸纤维：极淡横纤 + 噪点平铺（纸的毛茸感）
                    Image(nsImage: BookTexture.paper)
                        .resizable(resizingMode: .tile)
                )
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
                    .font(.system(size: 11, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .frame(width: 17, height: 17)
                    .background(RoundedRectangle(cornerRadius: 3.5).fill(PoemInk.sealRed))
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 5)
            .frame(width: 34)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color(hex: "#FCF9F0")))
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(PoemInk.ink.opacity(0.12), lineWidth: 1)
            )
            // 题签是贴上去的纸片：一点落地影让它浮于纸面
            .shadow(color: PoemInk.ink.opacity(0.14), radius: 2, y: 1)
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
    /// 文库世界的 id：有内置真封面时走真实封面分支（nil = 永远程序化装帧）
    var worldId: Int? = nil
    var icon: String = ""
    var colorHex: String = "#8FA6BC"
    /// 学段标签（nil 不显示）
    var badge: String? = nil
    var info: String? = nil
    var seed: Int = 0
    var compact: Bool = true
    var lifted: Bool = false
    var kind: ContentKind = .vocab
    /// 统一书高（头卡等高书）：宽度随封面比例浮动
    var displayHeight: CGFloat = 156

    var body: some View {
        BookCoverArt(title: title,
                     worldId: worldId,
                     badge: badge,
                     icon: icon.isEmpty ? nil : icon,
                     colorHex: colorHex,
                     kind: kind,
                     titleSize: 14,
                     coverScale: min(1, max(0.55, displayHeight / 240)))
            .aspectRatio(worldId.map { BookCoverAssets.displayAspect(worldId: $0, kind: kind) }
                               ?? 0.76,
                         contentMode: .fit)
            .frame(maxWidth: displayHeight * 0.96)
            .frame(height: displayHeight, alignment: .bottom)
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
                                    .frame(width: 18, height: 18)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清空搜索")
                            .help("清空搜索")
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
                          worldId: world.id,
                          icon: Duo.categoryIcon(world.category),
                          colorHex: world.colorHex,
                          seed: world.id,
                          compact: true,
                          kind: kind)
                .frame(width: 116)
            VStack(alignment: .leading, spacing: 9) {
                // 丛书定位行：滤掉数据 subtitle 里的纯数字统计段（N 词 / N 组）——
                // 统计归统计行、来源归来源行，同一数字不在两行各念一遍
                Text(Self.provenanceText(world.subtitle))
                    .font(.system(size: 13))
                    .foregroundStyle(Duo.dim)
                // 统计行：进度条限宽与数字同行——全宽空轨道会读成「分隔线」，
                // 挨着数字才读成进度控件
                HStack(spacing: 10) {
                    DuoProgress(value: fraction, color: palette.color, height: 8)
                        .frame(width: 170)
                    Text(progressLine(progress: progress, words: words))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(Duo.text)
                }
                // CTA 行：键帽限宽（单一动作拉满 600pt 就没了键帽的物理感），
                // 旁注「约 N 分钟」预告点击成本（口径与今日任务卡一致）
                HStack(spacing: 12) {
                    Button {
                        startNext()
                    } label: {
                        Text(headerActionTitle(progress: progress))
                    }
                    .buttonStyle(DuoButtonStyle(color: palette.color, edge: palette.edge))
                    .frame(width: 210)
                    if let minutes = nextUpInfo() {
                        Text("约 \(minutes) 分钟")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Duo.dim)
                    }
                }
                .padding(.top, 3)
            }
        }
        // 撑满内容列：HStack 全是定宽子项会缩成理想宽（约 514pt），
        // 比下方搜索框/章节列表（664pt）窄出一截，看起来像没对齐
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .courseCard(strong: true)
    }

    /// 丛书定位文案：按「·」分段滤掉纯数字统计段（“678 词”“14 组”），
    /// 段级整段匹配（防误伤书名式内容如「301 词根速记」）；滤空则退回原文
    static func provenanceText(_ subtitle: String) -> String {
        let statsPattern = #/^[\d]+\s*(词|组|句|首|页|课)$/#
        let kept = subtitle
            .split(separator: "·")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.firstMatch(of: statsPattern) == nil }
        let joined = kept.joined(separator: " · ")
        return joined.isEmpty ? subtitle : joined
    }

    /// 进度行：没开过就说「未开始」（与书架标牌同一原则，不用 0/14 刷存在感）；
    /// 付费书未解锁时标注试读范围（家长侧的预期管理）
    private func progressLine(progress: (done: Int, total: Int), words: Int) -> String {
        if progress.done >= progress.total && progress.total > 0 {
            return "全书完成！再打一遍巩固课，会越打越快"
        }
        let stage = progress.done == 0
            ? "未开始 · 共 \(progress.total) \(kind.stageNoun)"
            : "\(progress.done)/\(progress.total) \(kind.stageNoun)"
        let base = "\(stage) · \(words) \(kind.unitNoun)"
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
            // 尾部死白换当前学法的一句话说明（选中即换，解释「这是什么练法」）；
            // 回忆型学法的「宽松模式」标记保持橙色加粗——它是行为提示不是注解
            Text(drill.blurb(for: kind))
                .font(.system(size: 11, weight: drill.hidesTarget ? .bold : .medium))
                .foregroundStyle(drill.hidesTarget ? Duo.orange : Duo.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 4)
        .onChange(of: drill) { _, v in
            AppPreferences.set(v.rawValue, forKey: drillKey)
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
                // 标题行带着成绩走：星级/解锁键与组名同行（星星是这一组的成绩，
                // 不是整行的页脚），课时胶囊行因此独占整行宽——长课名不再截断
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
                    Spacer(minLength: 10)
                    if payLocked {
                        unlockStageButton
                    } else {
                        CourseStarsView(stars: best, count: 5, size: 11)
                    }
                }
                // 课时胶囊：学词 A/B/C + 巩固，点一个练一局（付费锁定章禁用）
                HStack(spacing: 8) {
                    ForEach(stage.lessons) { lesson in
                        lessonPill(lesson, stage: stage, unlocked: unlocked, payLocked: payLocked)
                    }
                }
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
                    .minimumScaleFactor(0.8)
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

    /// 第一个「当前学法可练」的课时（头卡 CTA 与预告共用同一搜索内核）：
    /// 没拿星的第一章 → 没章可练时从头找复习章；付费锁定的章跳过
    private func nextPlayableLesson() -> (stage: StageData, lesson: LessonData)? {
        let remaining = world.stages.drop { (stars[$0.id] ?? 0) != 0 }
        let searchOrder = remaining.isEmpty ? Array(world.stages) : Array(remaining)
        for stage in searchOrder {
            guard !storeLocked(stage) else { continue }
            if let lesson = stage.lessons.first(where: { appModel.vocabLessonReady($0, drill: drill) }) {
                return (stage, lesson)
            }
        }
        return nil
    }

    /// 头卡 CTA 旁注：接着要打的那一课的预计时长（约 N 分钟，
    /// 与今日任务卡同一 7.5s/单元口径）；无可练课时（试读读完）返回 nil
    private func nextUpInfo() -> Int? {
        guard let hit = nextPlayableLesson() else { return nil }
        let plan = appModel.bookPlan(world: world, stage: hit.stage, lesson: hit.lesson, drill: drill)
        return max(1, Int(Double(plan.units.count) * 7.5 / 60))
    }

    /// 继续学习：第一节可练课直接起局；付费书试读读完（无章可练）→ 进解锁流程。
    /// 例句模式下词表无例句的课自动顺延，绝不开 0 单元死局
    private func startNext() {
        if let hit = nextPlayableLesson() {
            onStart(appModel.bookPlan(world: world, stage: hit.stage, lesson: hit.lesson, drill: drill))
        } else if !bookOpen {
            unlockFlow = .gate
        }
    }
}
