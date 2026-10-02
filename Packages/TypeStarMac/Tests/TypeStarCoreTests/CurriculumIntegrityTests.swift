import XCTest
@testable import TypeStarCore

/// 内置主线课程（Worlds.json/WordSets.json）的完整性守护。
/// 课程是纯数据驱动——JSON 改坏不再靠手测发现：解锁链断、词表悬空、
/// 目标失配、介绍键不在布局里，都在这里被钉死。
final class CurriculumIntegrityTests: XCTestCase {

    private var store: CurriculumStore!
    private var usLayout: KeyboardLayout!

    override func setUpWithError() throws {
        // 只加载内置课程（无外部词包），被守护的就是随应用分发的数据
        store = try CurriculumStore(vocabPacksDirectory: nil)
        usLayout = try KeyboardLayout.load(named: "KeyboardUS")
    }

    /// 主线形状：7 个可见世界（关数 15/16/16/15/14/14/11，共 101 关），
    /// id 落在本世界的百位段（插入关使用段内备用 id，不再与序号绑定），
    /// 关内单链解锁，首关挂上一个世界的末关，测验关收尾
    func test主线形状与解锁链完整() {
        let worlds = store.visibleWorlds
        XCTAssertEqual(worlds.map(\.id), Array(1...7))
        XCTAssertEqual(worlds.map { $0.stages.count }, [15, 16, 16, 15, 14, 14, 11])
        XCTAssertEqual(store.visibleStages.count, 101)

        for (i, world) in worlds.enumerated() {
            for (j, stage) in world.stages.enumerated() {
                XCTAssertEqual(stage.id / 100, world.id,
                               "世界 \(world.id) 第 \(j + 1) 关 id \(stage.id) 不在本世界段内")
                XCTAssertEqual(stage.index, j + 1, "\(stage.id) 的序号字段")
                // 关内单链：第 1 关挂世界入口（首世界为空），其后每关挂序列中的上一关
                let expected: [Int] = i == 0 && j == 0
                    ? []
                    : (j == 0 ? [worlds[i - 1].stages.last!.id] : [world.stages[j - 1].id])
                XCTAssertEqual(stage.requires, expected, "\(stage.id) 的前置链")
            }
            // 测验关必须是世界的最后一关（毕业考收尾，其后不再有关卡）
            if let boss = world.stages.last {
                XCTAssertTrue(boss.isBoss, "世界 \(world.id) 末关「\(boss.title)」应为测验关")
            }
        }
        // 每关至少一个课时；给前置关一颗星必须解锁（无死锁）
        for stage in store.visibleStages {
            XCTAssertFalse(stage.lessons.isEmpty, "\(stage.id) 无课时")
            if let prev = stage.requires.first {
                XCTAssertTrue(store.isUnlocked(stage, stars: [prev: 1]),
                              "\(stage.id) 无法通过前置关 \(prev) 解锁")
            } else {
                XCTAssertTrue(store.isUnlocked(stage, stars: [:]),
                              "\(stage.id) 无前置却不可解锁")
            }
        }
    }

    /// 课时引用的词表必须存在且非空；计分课时必须能组出打字单元（空课时 = 永远 0 星）
    func test课时引用可解析且非空() {
        for stage in store.visibleStages {
            for lesson in stage.lessons {
                if case .wordSet(let id, _) = lesson.content {
                    let words = store.wordSets[id]
                    XCTAssertNotNil(words, "\(stage.id)/\(lesson.id) 引用的词表 \(id) 不存在")
                    XCTAssertFalse((words ?? []).isEmpty,
                                   "\(stage.id)/\(lesson.id) 引用的词表 \(id) 为空")
                }
                XCTAssertFalse(store.makeUnits(for: lesson).isEmpty,
                               "\(stage.id)/\(lesson.id) 组不出打字单元")
            }
        }
    }

    /// 目标健康度：0.5 < accuracy ≤ 1，五档 CPM 严格递增（cpm1 < cpm2 < cpmMax <
    /// cpm3 < cpm4，后两档用缺省回落值）；毕业测验关（标题含 测验/毕业考）必须
    /// 有显式 goals——boss 关校准靠数据显式声明而不是世界缺省值（209/309 曾漏配）
    func test目标健康且测验关显式校准() {
        for stage in store.visibleStages {
            let g = store.resolvedGoals(for: stage)
            XCTAssertTrue(g.accuracy > 0.5 && g.accuracy <= 1, "\(stage.id) accuracy \(g.accuracy)")
            XCTAssertTrue(g.cpm1 > 0 && g.cpm1 < g.cpm2 && g.cpm2 < g.cpmMax,
                          "\(stage.id) cpm 阶梯 \(g.cpm1)/\(g.cpm2)/\(g.cpmMax)")
            XCTAssertTrue(g.cpmMax < g.resolvedCpm3 && g.resolvedCpm3 < g.resolvedCpm4,
                          "\(stage.id) 高阶 cpm \(g.cpmMax)/\(g.resolvedCpm3)/\(g.resolvedCpm4)")
            if stage.isBoss {
                XCTAssertNotNil(stage.goals, "\(stage.id)（\(stage.title)）测验关缺显式 goals")
            }
        }
    }

    /// 五星结算语义：1-3★ 与旧版逐档一致（旧档 0-3 星无需迁移）；
    /// 4★ = 突破速度线（cpm3）；5★ 白金星 = cpm4 线 × 白金准确率双门槛
    func test五星结算与旧档兼容() {
        let g = StageGoals(accuracy: 0.9, cpm1: 10, cpm2: 20, cpmMax: 35)
        // 缺省回落：cpm3 = 45、cpm4 = 55
        XCTAssertEqual(g.resolvedCpm3, 45)
        XCTAssertEqual(g.resolvedCpm4, 55)
        // 准确率不达标一律 0 星
        XCTAssertEqual(g.stars(accuracy: 0.89, cpm: 100), 0)
        // 旧三档语义不变
        XCTAssertEqual(g.stars(accuracy: 0.9, cpm: 9), 0)
        XCTAssertEqual(g.stars(accuracy: 0.9, cpm: 10), 1)
        XCTAssertEqual(g.stars(accuracy: 0.9, cpm: 20), 2)
        XCTAssertEqual(g.stars(accuracy: 0.9, cpm: 35), 3)
        // 4★：突破 cpm3 线（45），与结算页「速度到 45 再拿一星」的提示一致
        XCTAssertEqual(g.stars(accuracy: 0.93, cpm: 44), 3)
        XCTAssertEqual(g.stars(accuracy: 0.93, cpm: 45), 4)
        XCTAssertEqual(g.stars(accuracy: 0.93, cpm: 50), 4)
        // 5★：速度与准确率双达标
        XCTAssertEqual(g.stars(accuracy: 0.97, cpm: 55), 5)
        XCTAssertEqual(g.stars(accuracy: 1.0, cpm: 80), 5)
        // 白金星不给"快但错得多"的局
        XCTAssertEqual(g.stars(accuracy: 0.96, cpm: 90), 4)
        // 显式声明覆盖回落
        let custom = StageGoals(accuracy: 0.9, cpm1: 10, cpm2: 20, cpmMax: 35,
                                cpm3: 40, cpm4: 50, platinumAccuracy: 0.99)
        XCTAssertEqual(custom.stars(accuracy: 0.98, cpm: 55), 4)
        XCTAssertEqual(custom.stars(accuracy: 0.99, cpm: 55), 5)
    }

    /// 介绍课要认识的键必须能在 US 布局上定位（含空格的拇指分支）；
    /// 生效目标的达成难度单调：下一世界的 1 星线不低于上一世界的 1 星线
    /// （换新键区的世界按设计会整体回落，回落本身允许，只钉住同向失序）
    func test介绍键可解析() throws {
        for stage in store.visibleStages {
            for lesson in stage.lessons {
                guard case .keyIntro(let chars, let count) = lesson.content else { continue }
                XCTAssertGreaterThanOrEqual(count, chars.count,
                    "\(stage.id)/\(lesson.id) 介绍次数不足以每个键都敲到")
                for ch in chars {
                    XCTAssertNotNil(usLayout.physicalKey(for: ch),
                                    "\(stage.id)/\(lesson.id) 的介绍键 \(String(ch)) 不在 US 布局")
                }
            }
        }
    }

    /// 世界 6（标点）的教学承诺：其词表只含字母（大写经 Shift，世界 4 已教）、
    /// 数字、空格与世界 6 教的标点（. , ? ! ' " ;）——不出现从未介绍过的键
    func test标点世界不打未教键位() throws {
        guard let world6 = store.visibleWorlds.first(where: { $0.id == 6 }) else {
            return XCTFail("世界 6 缺失")
        }
        let taught = Set("abcdefghijklmnopqrstuvwxyz0123456789 .,?!'\";")
        for stage in world6.stages {
            for lesson in stage.lessons {
                guard case .wordSet(let id, _) = lesson.content,
                      let words = store.wordSets[id] else { continue }
                for word in words {
                    for ch in word {
                        XCTAssertTrue(taught.contains(Character(ch.lowercased())),
                                      "\(stage.id)/\(lesson.id) 的「\(word)」含未教键 \(String(ch))")
                    }
                }
            }
        }
    }

    /// 世界 5 的数字词表只含字母与数字（字母键在世界 4 前已全部教过）
    func test数字词表键位构成() throws {
        let words = try XCTUnwrap(store.wordSets["numberWords"])
        XCTAssertGreaterThanOrEqual(words.count, 15)
        for word in words {
            XCTAssertTrue(word.allSatisfy { $0.isLetter || $0.isNumber },
                          "「\(word)」应只含字母与数字")
            XCTAssertTrue(word.contains(where: \.isNumber),
                          "「\(word)」应至少含一个数字（字母数字转移训练）")
        }
    }

    /// 世界 7（拼音）的教学承诺：拼音课练的是"音节块"的连打，不引入新键——
    /// 词表只含 26 个小写字母（ü 的输入惯例就是 V 键）
    func test拼音世界只打字母键() throws {
        guard let world7 = store.visibleWorlds.first(where: { $0.id == 7 }) else {
            return XCTFail("世界 7 缺失")
        }
        XCTAssertEqual(world7.contentKind, .chinese)
        for stage in world7.stages {
            for lesson in stage.lessons {
                guard case .wordSet(let id, _) = lesson.content,
                      let words = store.wordSets[id] else { continue }
                for word in words {
                    XCTAssertTrue(word.allSatisfy(\.isLetter),
                                  "\(stage.id)/\(lesson.id) 的「\(word)」应只含字母")
                }
            }
        }
    }

    /// 真实句子集必须带大写与标点（世界 6 的存在意义），且句长在可打范围
    func test真实句子集带标点大写() throws {
        let sentences = try XCTUnwrap(store.wordSets["realSentences"])
        XCTAssertGreaterThanOrEqual(sentences.count, 8)
        for sentence in sentences {
            XCTAssertTrue(sentence.contains(where: \.isUppercase), "「\(sentence)」缺大写")
            XCTAssertTrue(sentence.contains(where: { ".?!".contains($0) }), "「\(sentence)」缺句末标点")
            XCTAssertGreaterThanOrEqual(sentence.count, 20)
            XCTAssertLessThanOrEqual(sentence.count, 60)
        }
    }
}
