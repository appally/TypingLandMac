<div align="center">

# KeyboardPlanet 键盘星球

**Turn the keyboard into your kid's universe — learn to type while learning words**

![KeyboardPlanet](website/assets/og.png)

**macOS 14+** · Apple Silicon & Intel · **100% free** · **fully offline** · [MIT licensed](LICENSE)

[Website](https://typing.toai.pro) · [Download DMG](https://github.com/appally/TypingLandMac/releases/latest/download/KeyboardPlanet-1.0.0.dmg) · [Mac App Store](https://apps.apple.com/cn/app/id6821662858) · [简体中文](README.md)

</div>

---

## What is this

**KeyboardPlanet** is a typing-tutor app for macOS: kids learn touch typing through a
7-world adventure course while picking up vocabulary, classic novels and Chinese poetry
along the way. Adults who just want to type faster get timed benchmarks, weak-key
drills and a vocabulary library too.

No account, no network, no in-app purchases, no ads — it works right after install,
and your data never leaves your Mac.

> **Note:** the app interface and learning content are in Chinese (the curriculum syncs
> with China's PEP elementary textbooks and includes Chinese poetry). Localization to
> other languages is planned but not available yet.

| At a glance | |
|---|---|
| 🗺️ **7 worlds, 101 levels** | From Starter Meadow to Pinyin Continent, one key at a time |
| 🎮 **14 typing games** | Catch apples, whack moles, hop rockets — only keys already learned |
| 📚 **33 books in the Study** | Vocabulary · 352 classical poems · 20 public-domain novels |
| 📈 **Science-based practice** | FSRS spaced review · per-key mastery heatmap · 1/3/5-min benchmarks |

## Take a look

![Typing practice](website/assets/shots/hero-practice-2.jpg)

A few games from the Arcade:

| Catch Apples | Whack Moles | Grow Garden |
|---|---|---|
| ![](website/assets/game-covers/appleCatch.jpg) | ![](website/assets/game-covers/whackMoles.jpg) | ![](website/assets/game-covers/growGarden.jpg) |

## Highlights

### 🗺️ Typing course: 7 worlds, 101 levels

**Starter Meadow → Top-Row Hills → Bottom-Row Coast → Word City → Number Islands →
Punctuation Bay → Pinyin Continent.** Each level introduces one or two new keys;
the on-screen keyboard with finger guides builds the no-peeking habit.
Three-star ratings, 28 badges and a 99-level XP curve keep learners coming back.

### 🎮 Arcade: 14 typing games

Catch apples, whack moles, swing the samurai sword, pop balloons, grow a garden,
ride the comet train… Each game's word pool is layered by the keys already learned,
so **a key that hasn't been taught never appears**. Combo sounds rise in pitch,
and every level rotates the game mode.

### 📚 The Study: vocabulary · poetry · novels

- **Vocabulary library**: built-in original word books (elementary core / CET-4 /
  postgraduate exam — 2,000+ words, each with definition, phonetics and real-world
  example sentences). Four practice modes: type the word, spell from meaning,
  offline dictation, type the sentence. Import your own word lists or whole .txt books
- **Poetry hall**: 352 must-memorize classical Chinese poems — type the pinyin,
  the characters appear
- **Novel hall**: 20 public-domain classics, full text (16,000+ pages), typed
  page by page like finishing a book one level at a time

### 📈 Smart practice & growth

- **Word notebook + FSRS spaced review**: mistyped words enter the notebook automatically;
  the most at-risk words are reviewed first
- **Per-key mastery model**: every key has a profile; the keyboard heatmap shows
  weak spots at a glance, and weak-key drills target them
- **Benchmarks**: 1/3/5-minute timed tests with WPM curves, rhythm stability,
  per-finger speed
- **For parents**: weekly report (this week vs last + grade benchmarks),
  shareable result cards gated behind a parent check

## Download

| Channel | Link | Notes |
|---|---|---|
| **DMG (recommended)** | [KeyboardPlanet-1.0.0.dmg](https://github.com/appally/TypingLandMac/releases/latest/download/KeyboardPlanet-1.0.0.dmg) | Signed & notarized, [all releases](https://github.com/appally/TypingLandMac/releases) |
| **Mac App Store** | [apps.apple.com/cn/app/id6821662858](https://apps.apple.com/cn/app/id6821662858) | Under review |
| **Build from source** | See [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) | Needs Xcode or the Swift toolchain |

## Privacy

**Runs fully offline**: no network access, no account, no data collection,
no tracking SDKs. Progress stays on your machine and can be exported to CSV/JSON
at any time. Free, no IAP, no subscription, no ads, open source under
the [MIT license](LICENSE).

## For developers

The project is a Swift Package (SwiftUI + SpriteKit) — no .xcodeproj required:

```bash
cd Packages/TypeStarMac
swift run TypeStar          # run the app
swift run TypeStarCoreSpec  # core-logic tests
```

Full development docs — build, signing, notarization, distribution, vocab pipelines
and architecture — live in **[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)**.

## License & credits

Code is released under the [MIT license](LICENSE). Word lists, keyboard data, icons
and sounds are original or procedurally generated. The word-frequency data shipped
with the app is derived from [wordfreq](https://github.com/rspeer/wordfreq)
(CC BY-SA 4.0). Copyrighted third-party content (commercial word-book data,
TypingClub hand artwork) never enters the repository or ships with the app —
see "Copyright red lines" in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
