#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
import-vocab.py — 把 kajweb/dict（不背单词词书导出）的人教版小学英语词书
转换成 TypingLand 词汇包，写入 App Support，由 CurriculumStore 启动时叠加。

用法：
    python3 Scripts/import-vocab.py                 # 下载 + 转换 + 安装
    python3 Scripts/import-vocab.py --out /tmp/x    # 输出到指定目录（调试用）

数据来源：https://github.com/kajweb/dict （book/ 目录下的 zip，JSONL 格式）
原始数据为第三方词书导出，仅供私人学习使用——输出文件位于 App Support，
不在 git 仓库内；本脚本本身不含任何词书数据，可以提交。

词汇包格式（CurriculumStore 只消费 worlds 与 sets，其余字段留给后续功能）：
{
  "format": 1,
  "name": "…", "source": "…", "note": "…", "generatedAt": "…",
  "worlds": [ {与 Worlds.json 的世界同 schema} ],
  "sets":   [ {"id": "pep3a", "words": [...]} ],
  "translations": {"word": "中文释义"},
  "phonetics":    {"word": "美式音标"}
}
"""

import argparse
import json
import re
import tempfile
import time
import urllib.request
import zipfile
from pathlib import Path

RAW_BASE = "https://raw.githubusercontent.com/kajweb/dict/master/book"

# zip 文件名（kajweb/dict book/ 目录）→ 学期元数据
# stageId 从 901 起，避开内置世界 101-409；setId 与内置词表（homeShort 等）无冲突
BOOKS = [
    ("1521164661774_PEPXiaoXue3_1.zip", "pep3a", "三年级上", 901),
    ("1521164656604_PEPXiaoXue3_2.zip", "pep3b", "三年级下", 902),
    ("1521164677447_PEPXiaoXue4_1.zip", "pep4a", "四年级上", 903),
    ("1521164663086_PEPXiaoXue4_2.zip", "pep4b", "四年级下", 904),
    ("1530101080610_PEPXiaoXue5_1.zip", "pep5a", "五年级上", 905),
    ("1530101073491_PEPXiaoXue5_2.zip", "pep5b", "五年级下", 906),
    ("1530101075331_PEPXiaoXue6_1.zip", "pep6a", "六年级上", 907),
    ("1521164632445_PEPXiaoXue6_2.zip", "pep6b", "六年级下", 908),
]

# 每课时词数；前面课时轮换小游戏，最后一课时用 plain 综合复习
LESSON_SIZE = 20
GAMES = ["appleCatch", "whackMoles", "sword", "balloons"]

# 世界地图节点坐标：取内置世界 4 的路径前 8 个位置
STAGE_POS = [
    (0.09, 0.62), (0.29, 0.62), (0.49, 0.62), (0.69, 0.62),
    (0.89, 0.62), (0.79, 0.28), (0.59, 0.28), (0.39, 0.28),
]

WORD_RE = re.compile(r"^[A-Za-z]+$")


def download(zip_name: str, cache_dir: Path) -> Path:
    """下载词书 zip 到缓存目录（已存在则复用）"""
    dest = cache_dir / zip_name
    if dest.exists() and dest.stat().st_size > 0:
        return dest
    url = f"{RAW_BASE}/{zip_name}"
    print(f"  ↓ {zip_name}")
    tmp = dest.with_suffix(".part")
    urllib.request.urlretrieve(url, tmp)
    tmp.rename(dest)
    time.sleep(0.5)  # 对 raw.githubusercontent 礼貌限速
    return dest


def parse_book(zip_path: Path):
    """解压并解析 JSONL，返回 [(word, trans, phonetic)]，保持教材顺序"""
    with tempfile.TemporaryDirectory() as td:
        with zipfile.ZipFile(zip_path) as zf:
            zf.extractall(td)
            names = [n for n in zf.namelist() if n.endswith(".json")]
        entries = []
        for name in names:
            for line in (Path(td) / name).read_text(encoding="utf-8").splitlines():
                line = line.strip()
                if not line:
                    continue
                entries.append(json.loads(line))

    out = []
    for e in entries:
        word = (e.get("headWord") or "").strip()
        c = (e.get("content") or {}).get("word", {}).get("content", {})
        trans = "；".join(
            t["tranCn"].strip()
            for t in (c.get("trans") or [])
            if t.get("tranCn", "").strip()
        )[:60]
        out.append((word, trans, c.get("usphone") or ""))
    return out


def build_pack(cache_dir: Path) -> dict:
    sets, translations, phonetics = [], {}, {}
    stages, seen_words = [], set()
    total_kept = total_skip_phrase = total_skip_dup = 0

    for i, (zip_name, set_id, term, stage_id) in enumerate(BOOKS):
        raw = parse_book(download(zip_name, cache_dir))
        words = []
        for word, trans, phone in raw:
            if not WORD_RE.match(word):
                total_skip_phrase += 1
                continue
            if word.lower() in seen_words:  # 跨册去重：出现在低年级的词不再重复
                total_skip_dup += 1
                continue
            seen_words.add(word.lower())
            words.append(word)
            translations[word] = trans
            if phone:
                phonetics[word] = phone
        total_kept += len(words)
        kept_all = len(words)

        # 切课时：前面轮换小游戏，最后一课时 plain 综合复习
        chunks = [words[j:j + LESSON_SIZE] for j in range(0, len(words), LESSON_SIZE)] or [[]]
        lessons = []
        for li, chunk in enumerate(chunks):
            last = li == len(chunks) - 1
            lessons.append({
                "id": f"v5s{stage_id}l{li + 1}",
                "title": f"{term} {'综合' if last else '第%d组' % (li + 1)}",
                "game": "plain" if last else GAMES[li % len(GAMES)],
                "content": {"wordSet": {"id": set_id, "count": len(chunk)}},
            })
        x, y = STAGE_POS[i]
        stages.append({
            "id": stage_id,
            "index": i + 1,
            "x": x, "y": y,
            "title": term,
            "requires": [] if i == 0 else [BOOKS[i - 1][3]],
            "lessons": lessons,
        })
        sets.append({"id": set_id, "words": words})
        print(f"  {term}: {len(raw)} 条 → 保留 {kept_all}（跳过短语/符号 "
              f"{sum(1 for w, _, _ in raw if not WORD_RE.match(w))}，跨册重复 "
              f"{len(raw) - kept_all - sum(1 for w, _, _ in raw if not WORD_RE.match(w))}）")

    world = {
        "id": 5,
        "name": "词汇大陆",
        "subtitle": "人教版小学 · 课文同步词汇",
        "colorHex": "#26A69A",
        # 目标略低于“词语之城”：课本词汇更长，先保证愿意打
        "goalDefaults": {"accuracy": 0.88, "cpm1": 15, "cpm2": 30, "cpmMax": 50},
        "stages": stages,
    }
    print(f"  合计：{total_kept} 词（跳过短语 {total_skip_phrase}，跨册重复 {total_skip_dup}）")

    return {
        "format": 1,
        "name": "人教版小学词汇（PEP 三至六年级）",
        "source": "kajweb/dict（不背单词词书导出）",
        "note": "第三方词书数据，仅供私人学习，请勿分发或提交到仓库",
        "generatedAt": time.strftime("%Y-%m-%d"),
        "worlds": [world],
        "sets": sets,
        "translations": translations,
        "phonetics": phonetics,
    }


def main():
    ap = argparse.ArgumentParser(description="导入人教版小学词书为 TypingLand 词汇包")
    ap.add_argument("--out", type=Path, default=None,
                    help="输出目录（默认 App Support/TypingLandMac/VocabPacks）")
    ap.add_argument("--cache", type=Path, default=None,
                    help="下载缓存目录（默认 ~/Library/Caches/TypingLandVocab）")
    args = ap.parse_args()

    out_dir = args.out or (Path.home() / "Library/Application Support/TypingLandMac/VocabPacks")
    cache_dir = args.cache or (Path.home() / "Library/Caches/TypingLandVocab")
    cache_dir.mkdir(parents=True, exist_ok=True)
    out_dir.mkdir(parents=True, exist_ok=True)

    print("下载/解析词书：")
    pack = build_pack(cache_dir)

    dest = out_dir / "pep-primary.json"
    dest.write_text(json.dumps(pack, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"✅ 已写入 {dest}（{dest.stat().st_size // 1024} KB）")
    print("   启动 TypingLand 后世界地图会出现“词汇大陆”。")


if __name__ == "__main__":
    main()
