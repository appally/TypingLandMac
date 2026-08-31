# Typing Land for macOS

从 Android 版 Typing Land（Unity IL2CPP）重建的原生 Mac 打字教学游戏。
技术栈：SwiftUI + SpriteKit（M3 起），macOS 14+。

## 快速开始

```bash
cd TypingLandMac
swift run            # 启动 App（当前为 M1 练习场）
swift run TypingLandCoreSpec   # 跑核心逻辑测试（17 个用例，零依赖执行器）
```

> 当前机器只有 Command Line Tools，没有 XCTest（那需要完整版 Xcode）。
> `Tests/` 目录保留了等价的 XCTest 用例，装好 Xcode 后 `swift test` 可直接运行。
> M5 上架前需要完整版 Xcode 做 .app 打包、签名与公证。

## 目录结构

```
TypingLandMac/
├── Package.swift
├── Sources/
│   ├── TypingLandCore/              # 纯逻辑层（无 UI 依赖，可完整测试）
│   │   ├── TypingEngine.swift       #   打字状态机：逐键推进/误击/CPM/星级
│   │   ├── Models.swift             #   KeyDef / KeyboardLayout / StageGoals
│   │   ├── Curriculum.swift         #   课程模型 + CurriculumStore
│   │   ├── Progress.swift           #   档案/等级曲线/徽章引擎/存档
│   │   ├── Curriculum/              #   课程数据包（JSON）
│   │   │   ├── Worlds.json          #     4 世界 36 关卡（坐标/解锁链/目标）
│   │   │   └── WordSets.json        #     9 个词表（按键盘分区/句子）
│   │   └── KeyboardLayouts/
│   │       └── KeyboardUS.json      #   US ANSI 布局（含每键手指归属）
│   ├── TypingLand/                  # 应用层（SwiftUI）
│   │   ├── TypingLandApp.swift      #   入口（AppModel 环境）
│   │   ├── AppModel.swift           #   全局状态：课程+档案+结算入账
│   │   ├── AppRoot.swift            #   档案门 → 主界面
│   │   ├── ProfileSelectView.swift  #   多玩家档案选择/新建/管理
│   │   ├── MainView.swift           #   世界地图/自由练习/成长记录
│   │   ├── WorldMapView.swift       #   世界卡片 + 关卡节点地图
│   │   ├── StageDetailView.swift    #   关卡目标 + 课时列表
│   │   ├── PracticeView.swift       #   练习场（课程/自由共用）+ 结算
│   │   ├── StatsView.swift          #   成长记录：等级/统计/徽章图鉴
│   │   ├── KeyboardView.swift       #   数据驱动虚拟键盘 + 指法配色
│   │   └── Theme.swift              #   颜色主题 + 十六进制颜色
│   └── TypingLandCoreSpec/          # 迷你测试执行器（CLT 无 XCTest 的替代）
└── Tests/
    └── TypingLandCoreTests/         # XCTest 版用例（需完整版 Xcode）
```

## 设计要点

- **引擎与 UI 分离**：`TypingEngine` 通过注入 `clock` 闭包实现时间可控，
  全部统计（全程/滑动 CPM、准确率、误击键位）可精确单测。
- **键盘完全数据驱动**：渲染、指法配色、Shift 提示都来自布局 JSON，
  新增 DVORAK/COLEMAK/JIS 只需加文件（M2）。
- **儿童友好的容错**：打错不推进、红色闪一下、等重打；误击按"期望键"统计，
  直接回答"哪个键还没练熟"。
- **星级结算**：准确率达标（默认 90%）是前提，CPM 三档（20/40/70）定 1-3 星，
  与原版 StageData 的门槛语义一致。

## 里程碑

- [x] **M1 骨架**：工程结构 + 打字引擎 + 虚拟键盘 + 练习场
- [x] **M2 课程**：JSON 课程包（4 世界 36 关）、世界地图、星级/解锁链、
      多玩家档案（App Support 持久化）、99 级曲线、17 枚徽章（24 测试全绿）
- [x] **M3 游戏层**：SpriteKit 宿主 + `TypingGameScene` 模板基类 + 4 个小游戏
      （接苹果/打地鼠/武士刀/打气球），关卡详情与自由练习可切换练习形式
- [x] **M4a 音效**：`SoundEngine` 程序化合成（AVAudioPCMBuffer，零音频文件），
      连击升调、按游戏区分单元音色、通关号角，顶栏静音开关（持久化）
- [ ] **M4 打磨**：12 语言、家长门、证书 PDF
- [ ] **M5 上架**：StoreKit 2、Game Center、公证、TestFlight

## 版权注意

本仓库为全新实现：代码、词表、键盘数据均为原创。
不得将 Android APK 中提取的美术/音频/数据文件加入本仓库发布。
