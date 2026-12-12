# 键盘星球 KeyboardPlanet for macOS

「边打字边背单词」的双引擎学习工具：儿童指法闯关主线 + 词书馆（看词打字 /
看义拼词 / 离线听写 / 真题例句）+ 掌握度模型与弱点特训，全离线、无账号、无追踪。
技术栈：SwiftUI + SpriteKit，macOS 14+。

**官网**：<https://typing.toai.pro> · **Mac App Store**：<https://apps.apple.com/cn/app/id6821662858> · **GitHub Releases**：<https://github.com/appally/TypingLandMac/releases>

完全免费：无内购、无订阅、无广告、不收集任何数据。本项目以 [MIT 协议](LICENSE)开源。

## 下载

- **DMG 安装包（推荐，已签名 + 公证）**：
  <https://github.com/appally/TypingLandMac/releases/latest/download/KeyboardPlanet-1.0.0.dmg>
  （发新版本时：`bash Scripts/build-app.sh release devid` →
  `NOTARY_* bash Scripts/make-dmg.sh --notary` → 发 Release，并同步更新官网下载直链）
- **Mac App Store**：<https://apps.apple.com/cn/app/id6821662858>（审核中，过审后启用）
- 从源码构建：见下方「快速开始」

> **2026-10 品牌升级：打字星球 → 键盘星球（KeyboardPlanet）**。动因：在架应用
> 「TypeFun打字星球」同名同品类、Amazon Appstore 亦有同名 TypeStar 打字游戏，
> 在 4.3(a) 拒审史下构成持续冲突风险；「键盘星球」经中国区 iOS/Mac 双商店与
> 海外三区抽查确认无同名在架应用（决策与查重记录见 docs/brand-upgrade-plan.md）。
> 对外展示层全面换名：窗口标题 / 关于页 / 分享卡 / 内置词书描述 / 官网 / 商店文案
> / OG 图与商店截图（已全量重生成）；Bundle ID 同步换为 `pro.toai.keyboardplanet`
> （v1.0.0 未上架、内购与 Game Center 无存量，换名零成本窗口），内购产品 id
> 一并换入新命名空间。**代码内部标识保留 TypeStar 代号不改动**：SwiftPM target、
> `TypeStar.*` UserDefaults 前缀、存档目录 `TypeStarMac`、`TYPESTAR_*` 环境变量、
> 可执行文件名——用户不可见，避免扰动历史迁移链路。

> **2026-09 彻底去旧品牌化（App Store 4.3(a) 整改）**：应用标识与用户数据标识
> 全面启用新名——Bundle ID `pro.toai.typingstar`（换新 ASC 记录，旧记录删除；
> 2026-10 已随品牌升级二次更名为 `pro.toai.keyboardplanet`，见上文横幅）、
> 存档目录 `TypeStarMac`（旧 `TypingLandMac` 首启自动整体搬迁，含 VocabPacks）、
> 下载缓存 `TypeStarVocab`、UserDefaults 键前缀 `TypeStar.*`（旧键首读自动迁移并删除）、
> 诊断环境变量 `TYPESTAR_*`、导出文件 `typestar-archive.json` / `typestar-history.csv`。
> 迁移实现：`ProgressStore.migratedStoreDirectory(in:)` + `AppPreferences`（单一来源）。
> 内置原创词书（`Scripts/make-native-pack.py` → `Packages/TypeStarMac/Sources/TypeStarCore/BuiltinPacks/`，
> 共 2000+ 词，释义/音标/例句均为原创）与古诗词书（`Scripts/make-poem-pack.py` →
> `builtin_poems.json`，47 首公有领域名篇，打拼音上汉字）让首启书架即为满的，
> 审核环境开箱可玩。
> 注意：`Scripts/capture-game.sh` 靠窗口标题判断推入状态，主界面标题为「键盘星球」。

## 快速开始（开发）

**本项目没有 .xcodeproj——它是 Swift Package，入口是 `Packages/TypeStarMac/Package.swift`。**

```bash
cd TypingLand/Packages/TypeStarMac   # SwiftPM 包根（仓库文档/官网都在包外）
swift run TypeStar              # 开发运行（包内有多个 executable，必须指名）
swift run TypeStarCoreSpec      # 核心逻辑测试（24 用例）
bash Scripts/build-app.sh       # 回仓库根执行：组装 build/TypeStar.app（release + adhoc）
```

- 不想敲命令：双击仓库根目录的 **`启动开发版.command`**
- 装了完整版 Xcode 后：双击 **`Packages/TypeStarMac/Package.swift`**（或终端
  `open Packages/TypeStarMac/Package.swift`），
  Xcode 原生支持 SwiftPM 包，会有完整的 Run 按钮 / 预览 / 断点调试

> 当前机器只有 Command Line Tools。`Tests/` 里的 XCTest 版用例需完整版 Xcode（`swift test`）。

## 踩坑记录

- **`Color(nsColor: NSColor(red:...))` 在 release（-O）构建下会失效**：
  窗口回落到系统默认底色，深色模式下表现为“一片黑”（debug 正常，极难排查）。
  固定色一律用 SwiftUI 原生 `Color(red:green:blue:)`。见 `Theme.swift`。
- **`NSGraphicsContext(bitmapImageRep:)` 是标准左下原点坐标系（非翻转）**：
  旧 `make-icon.swift` 注释声称“翻转坐标系（左上原点）”是错的——对称图案画反了也看不出来。
  现脚本开头用 `translate+scale` 统一翻成屏幕直觉坐标（y 向下），后续程序化绘制脚本请沿用该约定。
- 诊断技巧：`TYPESTAR_DIAG=1` 启动会在 2 秒后自截窗口到 `/tmp/typestar_self.png`，
  4 秒后再截一张 `/tmp/typestar_self2.png`（世界地图此时已滚到最后一个世界，
  用于验证外部词汇包）；课程加载摘要走 stderr（nohup 重定向下 print 会丢日志）。
  （应用截自己的窗口不需要屏幕录制权限），用于无人工介入的渲染验证。

## 信息架构（2026-09 v5 收敛，详见 docs/ia-restructure-plan.md）

顶栏三个 Tab 按用户意图命名（稳定 id：`map/books/stats`，旧 rawValue 含已并入的
`training`/旧中文名，启动时自动迁移）；档案带学习目标（学打字/背单词/提速，新建时选、
设置里可改）只决定启动落点，功能不隔离；受众（孩子/大人）是儿童保护行为
（分享成绩卡家长门）的判定依据，与学习目标解耦：

- **练习**（世界地图）：「继续学习」hero 直达当前关；三分段 = 课程（儿童主线
  4 世界 36 关 + 词汇大陆课文同步）/ 自由练（键位练习、弱点特训（掌握度模型，
  练几次解锁）、基准测试 1/3/5 分钟）/ 星乐场（13 个打字小游戏：今日推荐 +
  个人高分 + 统一记分；儿童档案起步 3 款、每通关一个世界 +3，成人全开；
  词池按推进世界分层，游戏不打未学过的键）
- **书房**：今日任务卡（复习记忆 / 继续学习 / 每日一诗）+ 词汇馆 + 诗词馆书架；
  Tab 角标提示 FSRS 待复习词数
- **成长**：学习者主页（等级/进化/练习足迹/能力速览/指法诊断/词书进度/生词本/徽章/
  CSV 导出）；生词本可一键「去复习」直达复习局；右上角「家长周报」→ 本周 vs 上周
  + 年级达标线

## 词书馆（词汇包：课文同步 + 考试词书）

词汇包分两类入口，同一套 `CurriculumStore` 叠加管线与星级记账：

**① 课文同步（儿童主线）**——人教版 PEP 小学 3-6 年级 8 册，导入为世界地图上的
第 5 个世界“词汇大陆”：

```bash
python3 Scripts/import-vocab.py    # 下载 kajweb/dict 人教小学 8 册 → 生成词汇包
```

**② 词书馆（考试级词书）**——四六级/考研/雅思/托福/GRE/专四专八/初高中等 40+ 本
（kajweb/dict，与“不背单词”同源），以 `hidden: true` 隐藏世界叠加，不进世界地图，
在主界面「背单词」Tab 以书架呈现：

```bash
python3 Scripts/make-vocab-pack.py              # 试点书单（四级/考研/雅思）
python3 Scripts/make-vocab-pack.py --all        # 全部词书
python3 Scripts/make-vocab-pack.py --book cet43 gre3   # 指定书（key 见脚本 BOOKS 表）
```

- 词包输出到词库目录，每书一个 `.json`；损坏/冲突/引用悬空一律整包跳过，绝不影响启动。
  脚本默认**双写**两处：普通 `~/Library/Application Support/TypeStarMac/VocabPacks/`
  （swift run / adhoc 非沙盒构建读这里）+ 沙盒容器
  `~/Library/Containers/pro.toai.keyboardplanet/Data/Library/Application Support/TypeStarMac/VocabPacks/`
  （Xcode / MAS 沙盒构建读这里——沙盒会把 App Support 访问重定向进容器）。
  设置 →「词库」可查看、导入、移除词包（应用内导入即时生效，MAS 沙盒版也走
  这条 NSOpenPanel 路径）
- 词包带 `translations`/`phonetics`/`sentences`（真题例句）逐词元数据，支撑词书馆
  四种练习形式：**看词打字**（释义辅助）、**看义打词**（显示中文+音标拼英文，
  README 早年预留的模式）、**听写**（AVSpeechSynthesizer 离线朗读）、**例句**
  （打真题例句）。看义打词/听写自动宽松模式、关闭键盘下一键提示，防止“照抄”
- 词书练习中打错的词自动进入**生词本**（近 50 局加权，越久越淡），
  「背单词」Tab 顶部一键“复习 N 词”（Tab 角标提示待复习数），明细在报告页
- 词书进度按关卡 id 记在 `stageStars`，与世界主线共用星级/徽章/等级管线；
  全三星等徽章判定只看可见世界，装词书不抬高儿童主线门槛
- world/stage id 段位规划：内置 101-409、人教小学 901-908（世界 5）、
  词书馆世界 61+（stage = world_id × 1000 + List 号，段位表见脚本 BOOKS 注释，
  新增词书切勿挤占已有 id，否则进度丢失）

## 打包产物

`bash Scripts/build-app.sh [release] [adhoc|devid|mas]` 产出 `build/TypeStar.app`：

- `Contents/MacOS/TypeStar` — release 可执行文件（devid/mas 模式为 universal 双架构）
- `Contents/Resources/TypeStarMac_TypeStarCore.bundle` — 键盘布局 / 课程 JSON
- `Contents/Resources/AppIcon.icns` — 由 `Scripts/make-icon.swift` 程序化绘制
- `Contents/Resources/PrivacyInfo.xcprivacy` — 隐私清单（App Store 提交必需，
  声明 UserDefaults 等 required-reason API；无追踪、无数据收集）
- `Contents/Info.plist` — 来自 `Support/`（版本号在这里改）

三种分发模式：

| 模式 | 用途 | 签名 |
|---|---|---|
| `adhoc`（默认） | 本机开发测试 | adhoc，无沙盒，单架构 |
| `devid` | 官网/直接分发 | Developer ID 证书 + Hardened Runtime + universal；`NOTARY_PROFILE=xxx` 附加自动公证装订 |
| `mas` | Mac App Store | Apple Distribution 证书 + App Sandbox entitlements + universal；需描述文件放 `Support/`（或 `PROVISION_PROFILE=path`） |

其他环境变量：`VERSION=1.0.0` 覆盖版本号、`BUILD=42` 覆盖构建号（MAS 每次上传必须递增）。
脚本会打印实际生效的 entitlements 与 `lipo` 架构信息，签名校验用 `--strict`。

## 分发路径 A：Developer ID（官网/直接分发）✅ 就绪

本机已有 "Developer ID Application: Liu Yong (WTG6UTV87R)" 证书，直接：

```bash
bash Scripts/build-app.sh release devid          # 签名 + universal

# 公证（首次先存 keychain profile；注意证书在 WTG6UTV87R 团队，别用错 team-id）
xcrun notarytool store-credentials TYPESTAR_NOTARY --apple-id 你的AppleID \
    --team-id WTG6UTV87R --password App专用密码
NOTARY_PROFILE=TYPESTAR_NOTARY bash Scripts/build-app.sh release devid
```

## 分发路径 B：Mac App Store

脚本已支持 `mas` 模式（沙盒 entitlements / provisionprofile / universal / 两段签名），
还差两样东西（开发者后台操作）：

1. **Apple Distribution 证书**（当前 Keychain 只有 Apple Development + Developer ID），
   需在证书页为 App Store 分发创建/下载
2. **Mac Distribution 描述文件**：后台注册显式 App ID `pro.toai.keyboardplanet`
   （App Sandbox 勾选），生成描述文件放到 `Support/`，然后
   `bash Scripts/build-app.sh release mas`；上传用 Transporter 或
   `xcrun altool --upload-app`
3. 沙盒注意：存档会迁到容器目录（`~/Library/Application Support` 下的旧数据
   MAS 版读不到，老用户用 设置 → 存档备份 导入迁移）；词包导入已走
   NSOpenPanel 选包拷入容器（设置 →「词库」），MAS 沙盒版功能完整
   （第三方词书数据本就不许分发）
4. 提交材料：隐私政策已部署 **https://typing.toai.pro**（Cloudflare Pages 项目
   `typing-land`，源文件 `website/`；`Support/Info.plist` 的
   `TypeStarPrivacyPolicyURL` 已回填，应用内 设置 → 关于 可见链接）；
   App Store 截图已就绪：`build/appstore/*.png`（10 张 1280×800，真实窗口截图
   合成品牌背景，`swift Scripts/make-appstore-shots.swift` 重新生成；
   素材在 `build/appstore-raw/`，背景插画 `build/appstore-bg.png`）
5. 内购用 StoreKit 2（三产品非消耗型买断：四级词书 / 考研词书 / 书房全览 Pass，
   见 `BookGate.swift` 与 `docs/asc/iap-setup.md`）；Game Center 不使用
   （代码零 `import GameKit`）
6. **提审主控清单：`docs/asc/submission-runbook.md`**（证书/记录/文案/IAP/上传/
   审核材料全流程；问卷答案证据 `docs/asc/privacy-and-rating.md`；产品事实底座
   `docs/asc/product-baseline.md`）

## 分发路径 C：Xcode 图形化发布（推荐日常使用）

工程由 [xcodegen](https://github.com/yonaskolb/XcodeGen) 从 `project.yml` 生成
（`.gitignore` 已排除 `*.xcodeproj`，改了 `project.yml` 就重新生成）：

```bash
xcodegen generate && open TypeStar.xcodeproj
```

工程结构：App target 直接编译 `Packages/TypeStarMac/Sources/TypeStar`，链接本地包 `TypeStarCore`
（课程/键盘布局资源由 SPM 自动带出）；Info.plist / entitlements / 资产目录图标 /
隐私清单全部接好，⌘U 跑 XCTest（62 用例），Product → Archive 走通。

Xcode 发布步骤：

1. 打开工程 → 选中 TypeStar target → **Signing & Capabilities** 勾选团队
   （Developer ID 分发选 WTG6UTV87R；MAS 上传选 App 记录所在团队）
2. 顶部目标设备选 **My Mac**（或 Any Mac），**Product → Archive**
3. Organizer → **Distribute App**：
   - **App Store Connect** → 上传（需 Apple Distribution 证书 + MAS 描述文件；
     沙盒 entitlements 已在 `Support/TypeStar.entitlements` 里）
   - **Direct Distribution**（Developer ID，Xcode 15+ 直接在 Organizer 里公证，
     不再需要命令行 notarytool）

> 两种方式源代码完全同源：Xcode 工程与 `Scripts/build-app.sh` 二选一即可，
> `project.yml` 与脚本引用同一份 `Support/` 配置。

## 目录结构

```
TypingLand/（仓库目录）
├── Packages/
│   └── TypeStarMac/          # SwiftPM 包（swift build / run / test 在此执行）
│       ├── Package.swift
│       ├── Sources/
│       │   ├── TypeStarCore/        # 纯逻辑层：引擎/课程/进度（无 UI 依赖，可完整单测）
│       │   │   ├── Curriculum/       #   Worlds.json（4 世界 36 关）+ WordSets.json
│       │   │   └── KeyboardLayouts/  #   KeyboardUS.json（含每键手指归属）
│       │   ├── TypeStar/            # SwiftUI 应用 + SpriteKit 游戏层
│       │   │   └── GameKit/          #   TypingGameScene 模板 + 4 游戏 + SoundEngine
│       │   └── TypeStarCoreSpec/    # 零依赖测试执行器
│       └── Tests/                    # XCTest 版用例（需完整版 Xcode）
├── Scripts/
│   ├── make-icon.swift       # 程序化绘制应用图标（AppKit → PNG）
│   ├── import-vocab.py       # 人教版小学词书 → 外部词汇包（App Support，不进仓库）
│   ├── make-vocab-pack.py    # 考试级词书（四六级/考研/雅思…40+ 本）→ 词书馆词汇包
│   └── build-app.sh          # release 构建 → .app 组装 → 签名
├── Support/                  # Info.plist / entitlements / 图标资产目录 / 隐私清单
├── docs/ · design/ · website/ # 文档 / 设计稿（design/handguide 手型素材仅限本地）/ 官网
└── project.yml               # XcodeGen 配置（xcodegen generate 产出 TypeStar.xcodeproj）
```

## 里程碑

- [x] **M1 骨架**：工程结构 + 打字引擎 + 虚拟键盘 + 练习场
- [x] **M2 课程**：JSON 课程包（4 世界 36 关）、世界地图、星级/解锁链、
      多玩家档案（App Support 持久化）、99 级曲线、17 枚徽章（24 测试全绿）
- [x] **M3 游戏层**：SpriteKit 宿主 + `TypingGameScene` 模板基类 + 4 个小游戏
      （接苹果/打地鼠/武士刀/打气球），关卡详情与自由练习可切换练习形式
- [x] **M4a 音效**：`SoundEngine` 程序化合成（AVAudioPCMBuffer，零音频文件），
      连击升调、按游戏区分单元音色、通关号角，顶栏静音开关（持久化）
- [x] **M5a 打包**：程序化图标 + .app 组装脚本 + adhoc 签名（本文档）
- [x] **P2 词汇包**：外部词汇包叠加加载（CurriculumStore + App Support），
      人教版小学 3-6 年级词书导入脚本，“词汇大陆”世界（40 测试全绿）
- [x] **P4 词书馆**：考试级词书 40+ 本（隐藏世界 + 书架 Tab）；看词打字/看义打词/
      听写/例句四种练习形式（释义/音标/真题例句逐词元数据，AVSpeechSynthesizer
      离线朗读）；生词本（逐词错误加权统计 + 一键复习）；设置页词库管理
      （导入/移除即时生效）；生成式书封（程序化绘制，不用真实教材封面照片）；
      make-vocab-pack.py 全目录词书管线（raw 断流自动重试 + jsDelivr 镜像回退）
- [x] **P5 开源价值注入 · 第一批**（2026-09，调研全文见
      docs/open-source-value-research.md）：
      ① 古诗词 47 → 352 首：`fetch-tang300.py` 抓 chinese-poetry（MIT）唐诗三百首
      → OpenCC 繁转简 → 校勘注清洗（一作/通：三种形态）→ 断句 → `make-poem-pack.py`
      词组级注音 + 100+ 条多音字短语纠错表（按字映射，杜绝偏移错位）+ CHAR_POLICY
      （长→cháng）+ 教材口径（石径斜 xié、还分 huán/hái）；前 47 首字节级回归，
      老用户进度零迁移；② 听写朗读自动挑系统最优英语音色 + 设置页增强音色下载
      引导（WordSpeaker）；③ 看义打词/听写近义 scaffold（SynonymIndex，
      NLEmbedding 系统词向量，距离阈值 ≤0.92 + 同根过滤）；④ 修复顶栏词数计数/
      进度条整局冻结（引擎非 @Observable、缺 version 观察依赖）；⑤ 词书馆章节
      列表 LazyVStack（352 关不卡开书）；诊断钩子 TYPESTAR_DIAG_BOOK_ID 指定书
- [x] **P6 FSRS 间隔复习**（2026-09，第二批头号项）：
      ① `TypeStarCore/FSRS.swift`——FSRS-6 调度器纯 Swift 移植（逐式对齐
      open-spaced-repetition/py-fsrs，MIT；官方预训练 21 权重开箱即用、长期调度变体、
      确定性无 fuzz），黄金值单测逐位对齐官方实现；② 档案新增 `vocabFSRS`
      词级记忆状态（旧存档缺字段解码为空表，零迁移）；③ 生词本升级：
      复习队列 = FSRS 到期词按可提取性升序（最濒危先复习）+ 无状态老生词按
      加权错分兜底（复习一次即入 FSRS 轨道）；词书局结束按词入账（全对 good /
      错 1 键 hard / 错 2+ again），复习局本身就是调度反馈闭环；④ Tab 角标与
      「复习 N 词」改用复习队列；⑤ 顺手修复 seedDemoData 被 sync() 单向覆盖、
      种子数据从未生效的既有 bug
- [x] **P7 词频科学分级**（2026-09，第二批）：
      ① `Scripts/make-wordfreq-resource.py` 导出 wordfreq 英文 Zipf top-12k
      （171 KB，CC BY-SA 4.0）为 Core 资源；② `WordFrequency.swift` 运行时
      词频层级（核心高频 top3000 / 高频常用 top8000 / 低频扩展）；③ 三本内置书
      List 按词频降序重排——最高频的词先进 List 1（小学 List 1: and/a/in/I/for…），
      书籍副标题加「按词频分级」；④ 练习页看义打词/听写提示区新增词频层级胶囊；
      ⑤ 《小学核心词汇》分类标签初中→小学（BookshelfView 新增 primary 映射）
- [x] **P3 打字科学**（借鉴 type.review，MIT）：双字转移计时（引擎采集 + 存档持久化，
      40ms–12s 异常值过滤）；键位掌握度模型（按局 EMA + 历史最佳双轴，置信度 = 目标/实际）；
      键盘热力图着色 + 成长页手指均速；弱点特训模式（.adaptive，从练过的键出发重点打最弱键）；
      基准测试（.benchmark，1/3 分钟限时，首键起算、失焦不计时）；节奏稳定性指标 + 结算页
      WPM 曲线；存档健壮性（三态加载 / 版本号迁移器 / 损坏自动备份 / 保存失败可见）。
      57 测试全绿
- [ ] **M4 打磨**：12 语言、家长门、证书 PDF
- [ ] **M5b 分发**：Developer ID 公证 或 Mac App Store（需开发者账号）

## 产品官网（website/）

纯静态宣传页（设计方案见 `docs/promo-website-design.md`），零依赖零构建：

```bash
cd website && python3 -m http.server 8741   # 预览 http://127.0.0.1:8741
```

- `index.html`：单页九区块（Hero / 为什么不一样(对比表+创新卡) / 课程世界 7 世界
  101 关 / 星乐场 14 款游戏 / 书房三馆（词书·诗词·文库）/ 学习科学 / 成长 / 家长 /
  下载+定价 / FAQ），视觉 token 与 `Theme.swift` 的 v6「Zen 纸墨 · 实体键帽」
  设计系统一一对应（暖纸画布 + 发丝线零阴影 + 叶绿主 CTA；游戏场景插画保留
  SpriteKit 贴纸物件色）；页面数字与代码事实核对过
  （14 游 / 7 世界 101 关 / 28 徽章 / 白金星 / 352 首诗词 / 20 部名著 16,600+ 页）
- 徽章跑马灯由页尾内联脚本复制一份实现无缝循环（原 demo.js 已随试玩模块移除）
- `demo.js`：可玩的「打地鼠」打字试玩，机制复刻 `WhackMolesScene`
  （一次一只地鼠举词、连击升调 WebAudio 音效、三星结算）；
  `?t=秒数` 可缩短局时（回归测试用，上限 30）
- `privacy.html`：隐私政策（App Store 提交同款文案，含 ICP 备案）
- OG 分享图程序化生成：`swift Scripts/make-og.swift website/assets/og.png`
- 部署：Cloudflare Pages（项目 `typing-land`），
  `wrangler pages deploy website --project-name=typing-land`；
  下载主按钮指向 DMG 资产直链（`releases/latest/download/KeyboardPlanet-<版本>.dmg`，
  发版后记得同步换版本号），Mac App Store 过审后再切回商店入口

## 版权注意

本仓库代码以 [MIT 协议](LICENSE)开源；词表、键盘数据、图标、音效均为原创或程序生成。
`Packages/TypeStarMac/Sources/TypeStarCore/WordFrequency/wordfreq_top12k.json` 为 wordfreq 项目
（github.com/rspeer/wordfreq）英文词频数据的衍生词表（仅词→Zipf 数值），
数据 CC BY-SA 4.0、随应用分发即视为署名，本衍生数据同样以 CC BY-SA 4.0 共享；
NGSL（Browne, Culligan & Phillips，CC BY-SA 4.0）仅用于构建期覆盖率统计，不随应用分发。
不得将 Android APK 中提取的美术/音频/数据文件加入本仓库发布。
`design/handguide/` 的手型引导 SVG 提取自 TypingClub（edclub），**仅限本地
学习/测试，不在任何构建目标的资源声明内、绝不随应用分发**（见 `docs/handguide-assets.md`）；
2026-12 开源整改已将其移出 git 跟踪（`.gitignore`），早期提交历史中的旧版副本
待历史重写清除。包内现行素材为 2026-10 重绘的可分发版本，与本红线无关。
同理，`import-vocab.py` / `make-vocab-pack.py` 生成的词书数据（第三方“不背单词”
词书导出，其中词书内容版权归原出版方）只落在 App Support 供私人学习使用，
**不得提交进本仓库或随应用分发**——脚本本身不含数据，可以提交；
应用内不提供词书批量下载，导入走用户自选文件（NSOpenPanel）。
