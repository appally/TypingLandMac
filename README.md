# Typing Land for macOS — 分发指南

从 Android 版 Typing Land（Unity IL2CPP）重建的原生 Mac 打字教学游戏。
技术栈：SwiftUI + SpriteKit，macOS 14+。

## 快速开始（开发）

**本项目没有 .xcodeproj——它是 Swift Package，入口是 `Package.swift`。**

```bash
cd TypingLandMac
swift run TypingLand            # 开发运行（包内有多个 executable，必须指名）
swift run TypingLandCoreSpec    # 核心逻辑测试（24 用例）
bash Scripts/build-app.sh       # 组装 build/TypingLand.app（release + adhoc 签名）
```

- 不想敲命令：双击仓库根目录的 **`启动开发版.command`**
- 装了完整版 Xcode 后：双击 **`Package.swift`**（或终端 `open Package.swift`），
  Xcode 原生支持 SwiftPM 包，会有完整的 Run 按钮 / 预览 / 断点调试

> 当前机器只有 Command Line Tools。`Tests/` 里的 XCTest 版用例需完整版 Xcode（`swift test`）。

## 踩坑记录

- **`Color(nsColor: NSColor(red:...))` 在 release（-O）构建下会失效**：
  窗口回落到系统默认底色，深色模式下表现为“一片黑”（debug 正常，极难排查）。
  固定色一律用 SwiftUI 原生 `Color(red:green:blue:)`。见 `Theme.swift`。
- 诊断技巧：`TYPINGLAND_DIAG=1` 启动会在 2 秒后自截窗口到 `/tmp/typingland_self.png`，
  4 秒后再截一张 `/tmp/typingland_self2.png`（世界地图此时已滚到最后一个世界，
  用于验证外部词汇包）；课程加载摘要走 stderr（nohup 重定向下 print 会丢日志）。
  （应用截自己的窗口不需要屏幕录制权限），用于无人工介入的渲染验证。

## 外部词汇包（课文同步词汇）

孩子课本（人教版 PEP）的词汇可以导入为第 5 个世界“词汇大陆”：

```bash
python3 Scripts/import-vocab.py    # 下载 kajweb/dict 人教小学 3-6 年级 8 册 → 生成词汇包
```

- 输出到 `~/Library/Application Support/TypingLandMac/VocabPacks/pep-primary.json`，
  `CurriculumStore` 启动时叠加合并（世界 + 词表）；词包损坏/冲突/引用悬空一律整包跳过，不影响启动
- 词包里同时带了 `translations`（中文释义）与 `phonetics`（音标），当前 Swift 侧未消费，留给
  后续“看中文打英文”/听写模式
- 重新生成、换教材（初中/高中同源词书）都只需改脚本里的 `BOOKS` 表

## 打包产物

`bash Scripts/build-app.sh` 产出 `build/TypingLand.app`：

- `Contents/MacOS/TypingLand` — release 可执行文件（~1.8MB）
- `Contents/Resources/TypingLandMac_TypingLandCore.bundle` — 键盘布局 / 课程 JSON
- `Contents/Resources/AppIcon.icns` — 由 `Scripts/make-icon.swift` 程序化绘制
- `Contents/Resources/PrivacyInfo.xcprivacy` — 隐私清单（App Store 提交必需，
  声明 UserDefaults 等 required-reason API；无追踪、无数据收集）
- `Contents/Info.plist` — 来自 `Support/`（版本号在这里改）

签名策略：检测到 "Developer ID Application" 证书则用它签名（含 `--options runtime --timestamp`），
否则退回 adhoc（**仅本机可运行，不可分发**）。

## 分发路径 A：Developer ID（官网/直接分发）

需要：Apple Developer Program 会员 + "Developer ID Application" 证书（Keychain 里）。

```bash
# 1. 装好证书后（自动被脚本识别），构建
bash Scripts/build-app.sh

# 2. 公证（首次需存 App 专用密码；Team ID: APR9T8WQBK）
xcrun notarytool store-credentials TYPINGLAND_NOTARY --apple-id 你的AppleID \
    --team-id APR9T8WQBK --password App专用密码
xcrun notarytool submit build/TypingLand.app.zip --keychain-profile TYPINGLAND_NOTARY --wait
#   （zip 先 ditto -c -k --keepParent build/TypingLand.app build/TypingLand.app.zip）

# 3. 装订公证票据 + 校验
xcrun stapler staple build/TypingLand.app
spctl --assess --type execute -v build/TypingLand.app
```

## 分发路径 B：Mac App Store

需要：完整版 Xcode（App Store 免费下载）+ Apple Developer Program。

1. ~~`Support/` 增加 `TypingLand.entitlements`~~ **已建好**：App Sandbox +
   用户选定文件读写（CSV 导出/词包导入）。注意沙盒会把存档迁到容器目录，
   `~/Library/Application Support` 下的外部词汇包将不可读——MAS 版需改成
   NSOpenPanel 选包拷入容器，或直接砍掉该功能（第三方词书数据本就不许分发）
2. 用 `xcodegen`（`brew install xcodegen`）从 SwiftPM 包生成 .xcodeproj，或在 Xcode 里 File → Open Package 后新建 App target 引用 Core
3. Xcode Organizer 上传 / `xcrun altool`；TestFlight for Mac 做内测
4. 内购用 StoreKit 2（单一买断解锁，对应原版 `typing_sword`），排行用 Game Center

## 目录结构

```
TypingLandMac/
├── Package.swift
├── Scripts/
│   ├── make-icon.swift       # 程序化绘制应用图标（AppKit → PNG）
│   ├── import-vocab.py       # 人教版小学词书 → 外部词汇包（App Support，不进仓库）
│   └── build-app.sh          # release 构建 → .app 组装 → 签名
├── Support/
│   └── Info.plist
├── Sources/
│   ├── TypingLandCore/       # 纯逻辑层：引擎/课程/进度（无 UI 依赖，可完整单测）
│   │   ├── Curriculum/       #   Worlds.json（4 世界 36 关）+ WordSets.json
│   │   └── KeyboardLayouts/  #   KeyboardUS.json（含每键手指归属）
│   ├── TypingLand/           # SwiftUI 应用 + SpriteKit 游戏层
│   │   └── GameKit/          #   TypingGameScene 模板 + 4 游戏 + SoundEngine
│   └── TypingLandCoreSpec/   # 零依赖测试执行器
└── Tests/                    # XCTest 版用例（需完整版 Xcode）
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
- [ ] **M4 打磨**：12 语言、家长门、证书 PDF
- [ ] **M5b 分发**：Developer ID 公证 或 Mac App Store（需开发者账号）

## 版权注意

本仓库为全新实现：代码、词表、键盘数据、图标、音效均为原创或程序生成。
不得将 Android APK 中提取的美术/音频/数据文件加入本仓库发布。
同理，`import-vocab.py` 生成的词书数据（第三方“不背单词”词书导出）只落在
App Support 供私人学习使用，**不得提交进本仓库或随应用分发**——脚本本身
不含数据，可以提交。
