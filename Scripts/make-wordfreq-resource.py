#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
make-wordfreq-resource.py — 导出英文词频资源 + NGSL 覆盖率报告。

产物：
  1. Packages/TypeStarMac/Sources/TypeStarCore/WordFrequency/wordfreq_top12k.json
     词 → Zipf 频率（top 12000，保留 2 位小数），供 WordFrequency.swift 运行时
     查询词频层级。数据来自 wordfreq 项目（数据 CC BY-SA 4.0，代码 Apache-2.0，
     github.com/rspeer/wordfreq），随应用分发需保留署名（见同目录 README.md）。
  2. build/poem-cache/ngsl.txt — NGSL 新通用词表缓存（CC BY-SA 4.0，
     Browne, Culligan & Phillips，newgeneralservicelist.com），
     供 make-native-pack.py 计算各内置书的高频覆盖率。

用法：
    /tmp/venv-pinyin/bin/python Scripts/make-wordfreq-resource.py
"""

import json
import urllib.request
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
CACHE = SCRIPTS.parent / "build" / "poem-cache"
OUT_DIR = SCRIPTS.parent / "Packages" / "TypeStarMac" / "Sources" / "TypeStarCore" / "WordFrequency"
OUT_JSON = OUT_DIR / "wordfreq_top12k.json"
NGSL_CACHE = CACHE / "ngsl.txt"
NGSL_URL = ("https://raw.githubusercontent.com/lpmi-13/machine_readable_wordlists/"
            "master/General/NGSL/NGSL.json")

TOP_N = 12_000
# 词频层级（词频排名 = 1 基）：核心高频（儿童/入门）、常用（应试主体）、扩展
TIERS = [(3000, "core"), (8000, "common"), (12_000, "extended")]



def export_top12k() -> None:
    from wordfreq import top_n_list, zipf_frequency
    words = top_n_list("en", TOP_N)
    table = {}
    for word in words:
        z = zipf_frequency(word, "en")
        if z <= 0:
            continue
        table[word] = round(z, 2)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    payload = json.dumps(table, ensure_ascii=False, separators=(",", ":"))
    OUT_JSON.write_text(payload, encoding="utf-8")
    size_kb = OUT_JSON.stat().st_size // 1024
    print(f"[wordfreq] top{TOP_N} → {OUT_JSON.relative_to(SCRIPTS.parent)}"
          f"（{size_kb} KB，{len(table)} 词）")
    for bound, name in TIERS:
        sample = words[bound - 1]
        print(f"  {name} 边界词: #{bound} {sample} (zipf {zipf_frequency(sample, 'en')})")


def fetch_ngsl() -> set[str]:
    CACHE.mkdir(parents=True, exist_ok=True)
    if not NGSL_CACHE.exists():
        print(f"[ngsl] 下载 {NGSL_URL}")
        req = urllib.request.Request(NGSL_URL, headers={"User-Agent": "TypeStar/1.0"})
        NGSL_CACHE.write_bytes(urllib.request.urlopen(req, timeout=60).read())
    data = json.loads(NGSL_CACHE.read_text(encoding="utf-8"))
    # 结构：{"1000": {词原形: [屈折形式]}, "2000": …, "3000": …}——分频段累积
    words: set[str] = set()
    for band in data.values():
        words.update(band.keys())
    words = {w.strip().lower() for w in words if w.strip()}
    print(f"[ngsl] {len(words)} 词（CC BY-SA 4.0，署名：Browne, Culligan & Phillips）")
    return words


def coverage_report(ngsl: set[str]) -> None:
    import sys
    sys.path.insert(0, str(SCRIPTS))
    import native_vocab_junior
    import native_vocab_cet4
    import native_vocab_kaoyan
    for module in (native_vocab_junior, native_vocab_cet4, native_vocab_kaoyan):
        book = {e[0].lower() for e in module.WORDS}
        hit = len(book & ngsl)
        print(f"  {module.META['name']}: NGSL 覆盖 {hit}/{len(book)} = {hit / len(book):.0%}")


def main() -> None:
    export_top12k()
    ngsl = fetch_ngsl()
    print("[ngsl] 内置书覆盖率：")
    coverage_report(ngsl)


if __name__ == "__main__":
    main()
