<div align="center">

# 键盘星球 KeyboardPlanet

**把键盘，变成孩子的宇宙 —— 边打字，边背单词**

![键盘星球](website/assets/og.png)

**macOS 14+** · Apple Silicon & Intel · **完全免费** · **完全离线** · [MIT 开源](LICENSE)

[官网](https://typing.toai.pro) · [下载 DMG](https://github.com/appally/TypingLandMac/releases/latest/download/KeyboardPlanet-1.0.0.dmg) · [Mac App Store](https://apps.apple.com/cn/app/id6821662858) · [English](README.en.md)

</div>

---

## 这是什么

**键盘星球**是一款给 Mac 做的打字学习应用：孩子跟着 7 个世界的闯关课程学会标准指法，
顺便背单词、读名著、练古诗；想提速的大人也能用它的基准测试、弱点特训和词书馆。

没有账号、没有联网、没有内购、没有广告——装上就能用，数据永远只在你自己电脑上。

| 一图看懂 |  |
|---|---|
| 🗺️ **7 个世界 101 关** | 从起步草原到拼音大陆，整副键盘一步步教 |
| 🎮 **14 款打字游戏** | 接苹果、打地鼠、火箭跳跳……只打学过的键 |
| 📚 **书房 33 本书** | 背单词 · 352 首古诗 · 20 部公版名著 |
| 📈 **科学训练** | FSRS 记忆复习 · 键位掌握度热力图 · 1/3/5 分钟基准测试 |

## 看一眼

![指法练习界面](website/assets/shots/hero-practice-2.jpg)

星乐场里的游戏（部分）：

| 接苹果 | 打地鼠 | 育星花园 |
|---|---|---|
| ![](website/assets/game-covers/appleCatch.jpg) | ![](website/assets/game-covers/whackMoles.jpg) | ![](website/assets/game-covers/growGarden.jpg) |

## 功能亮点

### 🗺️ 指法课程：7 个世界 101 关

**起步草原 → 上排山丘 → 下排海岸 → 词语之城 → 数字群岛 → 标点海湾 → 拼音大陆。**
每关只引入一两个新键，虚拟键盘 + 手型引导帮孩子养成不看键盘的习惯；
三星评价、28 枚徽章、99 级经验曲线让练得越久越停不下来。

### 🎮 星乐场：14 款打字游戏

接苹果、打地鼠、武士刀、打气球、育星花园、彗星列车、火箭跳跳……
游戏词池按孩子已学过的键分层，**永远不会打到没学过的键**；
连击音效逐级升调，每关换玩法，零失败设计。

### 📚 书房：词书馆 · 诗词馆 · 文库馆

- **词书馆**：内置原创词书（小学核心 / 四级高频 / 考研词汇，共 2000+ 词，逐词带释义、
  音标、真题例句），看词打字、看义拼词、离线听写、例句连打四种练法；
  也支持导入自选词书和 .txt 整本书
- **诗词馆**：352 首必背古诗（课标必背 + 唐诗三百首），打拼音上汉字
- **文库馆**：20 部公版名著全文（16,000+ 页），逐页连打，像闯关一样读完一本书

### 📈 科学训练与成长

- **生词本 + FSRS 间隔复习**：打错的词自动进生词本，最濒危的词优先安排复习
- **键位掌握度模型**：每个键都有档案，键盘热力图一眼看到弱点，弱点特训专打最弱键
- **基准测试**：1/3/5 分钟限时，WPM 曲线、节奏稳定性、手指均速
- **家长看板**：家长周报（本周 vs 上周 + 年级达标线）、成绩分享卡带家长门

## 下载

| 方式 | 链接 | 说明 |
|---|---|---|
| **DMG 安装包（推荐）** | [KeyboardPlanet-1.0.0.dmg](https://github.com/appally/TypingLandMac/releases/latest/download/KeyboardPlanet-1.0.0.dmg) | 已签名 + 公证，[全部版本](https://github.com/appally/TypingLandMac/releases) |
| **Mac App Store** | [apps.apple.com/cn/app/id6821662858](https://apps.apple.com/cn/app/id6821662858) | 审核中，过审后启用 |
| **从源码构建** | 见 [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | 需要 Xcode 或 Swift 工具链 |

更多截图与玩法介绍见官网：**https://typing.toai.pro**

## 隐私承诺

**完全离线运行**：不联网、不注册账号、不收集任何数据、无任何追踪 SDK。
进度数据只存在你本机，可随时在应用内导出 CSV/JSON 带走。
免费、无内购、无订阅、无广告，以 [MIT 协议](LICENSE)开源。

## 给开发者

本项目是一个 Swift Package（SwiftUI + SpriteKit），无 .xcodeproj 也可直接构建：

```bash
cd Packages/TypeStarMac
swift run TypeStar          # 开发运行
swift run TypeStarCoreSpec  # 核心逻辑测试
```

构建、签名、公证、分发、词书生成管线、架构说明等完整开发文档见
**[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)**。

## 许可与版权

代码以 [MIT 协议](LICENSE)开源；词表、键盘数据、图标、音效均为原创或程序生成。
随应用分发的词频数据衍生自 [wordfreq](https://github.com/rspeer/wordfreq)（CC BY-SA 4.0）。
第三方词书数据、TypingClub 手型素材等有版权红线的内容一律不进仓库、不随应用分发，
详见 [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) 的「版权红线」一节。
