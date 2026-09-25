#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
make-native-pack.py — 把内置原创词书数据（native_vocab_*.py）切成
打字星球「词书馆」词汇包 JSON，写入 Packages/TypeStarMac/Sources/TypeStarCore/BuiltinPacks/，
作为 SPM 资源随应用分发，让首次启动（含审核环境）的书架就是满的。

三本内置书均为本仓库原创内容：词表取自公开通用高频词表（纯单词列表），
释义/音标/例句逐词原创，不含任何第三方词书数据。

用法：
    /tmp/venv-pinyin/bin/python Scripts/make-native-pack.py   # 生成全部内置包
    /tmp/venv-pinyin/bin/python Scripts/make-native-pack.py --check

依赖（venv）：pypinyin 不需要；wordfreq（词频排序，数据 CC BY-SA 4.0）。
词表按 Zipf 词频降序切 List——最高频的词最先学（科学分级，见
docs/open-source-value-research.md 化学反应 4）。NGSL 缓存由
Scripts/make-wordfreq-resource.py 下载（用于高频占比统计）。

包 schema 与 Scripts/make-vocab-pack.py 的产物一致（format:1），
由 CurriculumStore 启动时经 mergeBuiltinPacks 合并（外部词包可覆盖同 id 场景
不存在：内置 world id 11-13 与 1-5 / 61-104 段位互不重叠）。
"""

import json
import re
import sys
import time
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS))

import native_vocab_junior
import native_vocab_cet4
import native_vocab_kaoyan

try:
    from wordfreq import top_n_list, zipf_frequency
except ImportError:
    raise SystemExit("缺少依赖：/tmp/venv-pinyin/bin/pip install wordfreq")

# 词频层级边界（wordfreq top_n_list 的排名）：#3000 核心高频 / #8000 常用
TIER_CORE, TIER_COMMON = 3000, 8000


def sort_by_frequency(words: list[tuple]) -> list[tuple]:
    """按 Zipf 词频降序稳定排序：最高频的词先进 List 1（科学分级）。
    词频相同保持原字母序——分级之外不打乱既有编排。"""
    return sorted(words,
                  key=lambda e: -zipf_frequency(e[0], "en"))


def high_frequency_share(words: list[tuple]) -> tuple[int, int]:
    """(核心高频占比%, 常用词占比%)：命中 wordfreq top3000 / top8000 的比例。
    家长可感知的「高频词覆盖率」指标，写进书籍副标题。"""
    top_core = set(top_n_list("en", TIER_CORE))
    top_common = set(top_n_list("en", TIER_COMMON))
    book = {e[0].lower() for e in words}
    n = max(len(book), 1)
    core = round(len(book & top_core) / n * 100)
    common = round(len(book & top_common) / n * 100)
    return core, common


OUT_DIR = SCRIPTS.parent / "Packages" / "TypeStarMac" / "Sources" / "TypeStarCore" / "BuiltinPacks"

WORD_RE = re.compile(r"^[A-Za-z]+( [A-Za-z]+)?$")
WORDS_PER_LIST = 50
WORDS_PER_LESSON = 20
REVIEW_SIZE = 25
CHUNK_LETTERS = "abcde"

# 已被占用的 id 段：儿童主线 1-4（stage 101-409）、人教小学词包 world 5、
# 外部考试词书 61-104。内置书避开这些段位。
RESERVED_WORLDS = set(range(1, 6)) | set(range(61, 105))

MODULES = [native_vocab_junior, native_vocab_cet4, native_vocab_kaoyan]


def validate(meta: dict, words: list[tuple], name: str) -> list[str]:
    problems = []
    seen = set()
    for entry in words:
        word, phone, trans, sentence, sentence_cn = entry
        if not WORD_RE.match(word):
            problems.append(f"[{name}] 词形不合法: {word!r}")
        key = word.lower()
        if key in seen:
            problems.append(f"[{name}] 书内重复: {word}")
        seen.add(key)
        if not phone:
            problems.append(f"[{name}] 缺音标: {word}")
        if not trans:
            problems.append(f"[{name}] 缺释义: {word}")
        if not sentence or not sentence.isascii():
            problems.append(f"[{name}] 例句缺失或非 ASCII: {word}")
        if not sentence_cn:
            problems.append(f"[{name}] 缺例句中文: {word}")
    if meta["world_id"] in RESERVED_WORLDS:
        problems.append(f"[{name}] world id {meta['world_id']} 撞已占用段位")
    return problems


def build_pack(meta: dict, words: list[tuple]) -> dict:
    key = meta["key"]
    world_id = meta["world_id"]
    color, label = "", ""
    lists = [words[i:i + WORDS_PER_LIST] for i in range(0, len(words), WORDS_PER_LIST)]
    avg_len = sum(len(e[0]) for e in words) / max(len(words), 1)
    game_for_review = "plain" if avg_len > 5.5 else "sword"

    sets, translations, phonetics, sentences, sentence_cns = [], {}, {}, {}, {}
    stages = []
    for li, book_list in enumerate(lists):
        list_no = li + 1
        stage_id = world_id * 1000 + list_no
        set_id = f"{key}_l{list_no:02d}"

        w = [e[0] for e in book_list]
        for word, phone, trans, sentence, sentence_cn in book_list:
            k = word.lower()
            translations[k] = trans
            phonetics[k] = phone
            sentences[k] = sentence
            sentence_cns[k] = sentence_cn

        chunks = [w[i:i + WORDS_PER_LESSON] for i in range(0, len(w), WORDS_PER_LESSON)]
        lessons = []
        for ci, chunk in enumerate(chunks):
            chunk_id = f"{set_id}{CHUNK_LETTERS[ci]}"
            sets.append({"id": chunk_id, "words": chunk})
            lessons.append({
                "id": f"{set_id}-a{ci + 1}",
                "title": f"学词 {CHUNK_LETTERS[ci].upper()}（{len(chunk)} 词）",
                "game": "plain",
                "content": {"wordSet": {"id": chunk_id, "count": len(chunk)}},
            })
        sets.append({"id": set_id, "words": w})
        lessons.append({
            "id": f"{set_id}-review",
            "title": f"巩固（随机 {min(REVIEW_SIZE, len(w))} 词）",
            "game": game_for_review,
            "content": {"wordSet": {"id": set_id, "count": min(REVIEW_SIZE, len(w))}},
        })

        stages.append({
            "id": stage_id,
            "index": list_no,
            "x": 0.1 + ((list_no - 1) % 5) * 0.2,
            "y": 0.5,
            "title": f"List {list_no}",
            "requires": [] if list_no == 1 else [stage_id - 1],
            "lessons": lessons,
        })

    world = {
        "id": world_id,
        "name": meta["name"],
        "subtitle": f"打字星球精选 · {len(words)} 词 · {len(lists)} List · 按词频分级",
        "colorHex": meta["color_hex"],
        "hidden": True,
        "category": meta["category"],
        "goalDefaults": meta["goal_defaults"],
        "stages": stages,
    }
    return {
        "format": 1,
        "name": meta["name"],
        "source": "打字星球内置原创词书",
        "note": "本仓库原创内容（词表/释义/音标/例句），随应用分发。"
                "List 顺序按 Zipf 词频降序（wordfreq 数据，CC BY-SA 4.0，"
                "github.com/rspeer/wordfreq）；高频占比参照 NGSL/wordfreq 频率带统计。",
        "generatedAt": time.strftime("%Y-%m-%d"),
        "worlds": [world],
        "sets": sets,
        "translations": translations,
        "phonetics": phonetics,
        "sentences": sentences,
        "sentenceCns": sentence_cns,
    }


def main() -> None:
    check_only = "--check" in sys.argv
    all_words: dict[str, set[str]] = {}
    for module in MODULES:
        meta = module.META
        words = module.WORDS
        problems = validate(meta, words, meta["name"])

        # 跨书重复允许但给提醒（应用支持同词多书，只补空字段）
        for entry in words:
            all_words.setdefault(entry[0].lower(), set()).add(meta["key"])
        dups = {w: ks for w, ks in all_words.items() if len(ks) > 1}

        words = sort_by_frequency(words)
        core_pct, common_pct = high_frequency_share(words)
        meta = dict(meta, hf_core=core_pct, hf_common=common_pct)
        print(f"  高频占比: 核心(top3000) {core_pct}% · 常用(top8000) {common_pct}%")
        pack = build_pack(meta, words)
        n_lists = len(pack["worlds"][0]["stages"])
        print(f"[{meta['key']}] {meta['name']}: {len(words)} 词 / {n_lists} List · "
              f"world {meta['world_id']} · stage {meta['world_id'] * 1000 + 1} 起")
        if problems:
            for p in problems[:20]:
                print("  !!", p)
            raise SystemExit(f"!! {meta['name']} 校验失败，共 {len(problems)} 处")

        if check_only:
            continue
        OUT_DIR.mkdir(parents=True, exist_ok=True)
        dest = OUT_DIR / meta["file"]
        dest.write_text(json.dumps(pack, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"    → {dest.relative_to(SCRIPTS.parent)}（{dest.stat().st_size // 1024} KB）")

    cross = {w: sorted(ks) for w, ks in all_words.items() if len(ks) > 1}
    if cross:
        print(f"提示：{len(cross)} 个词跨书重复（允许，仅提醒）："
              f"{'、'.join(list(cross)[:10])}{'…' if len(cross) > 10 else ''}")
    print("✅ 内置词书" + ("校验通过" if check_only else "生成完毕") +
          "。swift build 后书架首启即为满书架。")


if __name__ == "__main__":
    main()
