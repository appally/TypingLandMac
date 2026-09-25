#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
fetch-tang300.py — 从 chinese-poetry（MIT）抓取《唐诗三百首》，清洗后产出
数据模块 poem_tang300.py，供 make-poem-pack.py 与 poem_sources.py 合并成内置诗词书。

管线：jsDelivr 下载（缓存 build/poem-cache/）→ 剥离括号注/书名号 → OpenCC 繁转简
→ 按标点断句 → 与 poem_sources 现有 47 首按首句去重 → 体裁员次排序
→ 写 poem_tang300.py（POEMS_300 + ORIG_300 + 质量报告）。

数据源：chinese-poetry/chinese-poetry，MIT License（数据可随应用分发）；
诗文本身为公有领域。拼音标注与断句编排为本仓库原创（make-poem-pack.py）。

用法：
    /tmp/venv-pinyin/bin/python Scripts/fetch-tang300.py            # 抓取+转换
    ... fetch-tang300.py --report                                   # 额外打印长句/多音字清单
"""

import json
import re
import sys
import urllib.request
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS))
import poem_sources  # noqa: E402  用于去重

try:
    from opencc import OpenCC
except ImportError:
    raise SystemExit("缺少依赖：/tmp/venv-pinyin/bin/pip install opencc-python-reimplemented")

CACHE = SCRIPTS.parent / "build" / "poem-cache"
CACHE.mkdir(parents=True, exist_ok=True)
SRC_URL = ("https://cdn.jsdelivr.net/gh/chinese-poetry/chinese-poetry@master/"
           "%E8%92%99%E5%AD%A6/tangshisanbaishou.json")
OUT = SCRIPTS / "poem_tang300.py"

# 体裁 → (年级, 次序)。年级只用于排序展示：短诗靠前，长歌行靠后。
GENRE_ORDER = [
    ("五言絕句", 5, 0),
    ("七言絕句", 6, 1),
    ("樂府", 7, 2),
    ("五言律詩", 8, 3),
    ("七言律詩", 9, 4),
    ("五言古詩", 10, 5),
    ("七言古詩", 11, 6),
]

# 需要在注音审核里重点盯的多音字（诗句高频、易错读音）
POLYPHONE_WATCH = list("还重行燕朝似泊为教塞属没间正散簸劲载将骑思斜看浪绿觉汗落干中长都")


def fetch_source() -> dict:
    raw = CACHE / "tangshisanbaishou.json"
    if not raw.exists():
        print(f"[tang300] 下载 {SRC_URL}")
        req = urllib.request.Request(SRC_URL, headers={"User-Agent": "TypeStar/1.0"})
        raw.write_bytes(urllib.request.urlopen(req, timeout=60).read())
    return json.loads(raw.read_text(encoding="utf-8"))


def clean_paragraph(text: str) -> list[str]:
    """段落 → 汉字断句列表：剥校勘注 → OpenCC 简体 → 标点切分。

    源数据的校勘注（一作/通：）有三种形态，都要处理：
      ① 成对括号「（一作：××）」——正则剥离；
      ② 注被拆进诗句段落且未闭合「……天上哀。(猿」——从括号起整段截断；
      ③ 注的残段独占一段「一作：鳴)」——真实诗句不含「一作/通：」，整段丢弃。
    """
    text = re.sub(r"（[^）]*）", "", text)
    text = re.sub(r"\([^)]*\)", "", text)
    for opener in "（(":
        idx = text.find(opener)
        if idx >= 0:
            text = text[:idx]
    if "一作" in text or "通：" in text:
        return []
    text = OpenCC("t2s").convert(text)
    text = re.sub(r"[，。！？；、：]", "|", text)
    clauses = []
    for piece in text.split("|"):
        piece = "".join(ch for ch in piece if "\u4e00" <= ch <= "\u9fff")
        if piece:
            clauses.append(piece)
    return clauses


def display_title(chapter: str, subchapter: str | None) -> str:
    if not subchapter:
        return chapter
    # "送別 / 山中送別" 取现名（后者）；"雜詩三首·其二" 整体保留
    parts = [p.strip() for p in subchapter.split("/")]
    return parts[-1] if len(parts) > 1 else parts[0]


def main() -> None:
    report = "--report" in sys.argv
    data = fetch_source()

    # 现有 47 首的去重键：首句 + 正文前 10 字（选本节选与全文首句常断法不同，
    # 「噫吁嚱危乎高哉」vs「噫吁嚱/危乎高哉」——用拼接前缀兜底）
    existing_firsts = {clauses[0] for _, _, _, clauses in poem_sources.POEMS}
    existing_prefixes = {"".join(clauses)[:10] for _, _, _, clauses in poem_sources.POEMS}
    existing_keys = {(t, a) for _, t, a, _ in poem_sources.POEMS}

    poems: list[tuple[int, int, str, str, list[str]]] = []  # (grade, order, title, author, clauses)
    seen_firsts = set(existing_firsts)
    seen_prefixes = set(existing_prefixes)
    seen_keys: dict[tuple[str, str], int] = {}
    problems: list[str] = []

    vol_order = {g: i for i, (g, _, _) in enumerate(GENRE_ORDER)}
    vol_grade = {g: gr for g, gr, _ in GENRE_ORDER}
    for vol in data["content"]:
        genre = vol["type"]
        if genre not in vol_order:
            problems.append(f"未知体裁卷: {genre}")
            continue
        for item in vol["content"]:
            title = OpenCC("t2s").convert(display_title(item["chapter"], item.get("subchapter")))
            author = OpenCC("t2s").convert(item.get("author") or "佚名")
            clauses: list[str] = []
            for para in item["paragraphs"]:
                clauses.extend(clean_paragraph(para))
            if not clauses:
                problems.append(f"[{title}] 清洗后无正文")
                continue

            first = clauses[0]
            joined = "".join(clauses)
            key = (title, author)
            if first in seen_firsts or joined[:10] in seen_prefixes:
                continue  # 与现有 47 首或本批次前文重复（同首异断法/异名）
            if key in seen_keys:
                # 同名同作者的多首（如李商隐两首《隋宫》）：按出现顺序加序号保唯一
                seen_keys[key] += 1
                title = f"{title}·其{('一二三四五')[seen_keys[key] - 1]}"
                problems.append(f"[{title}·{author}] 同名异诗，已自动加序号（首句 {first}）")
            else:
                seen_keys[key] = 1
            seen_firsts.add(first)
            seen_prefixes.add(joined[:10])

            for c in clauses:
                if len(c) > 7:
                    problems.append(f"[{title}] 长句 {len(c)} 字: {c}（将按安全网切分）")
                if len(c) == 1:
                    # 单字断句几乎必然是校勘注/残段泄漏，且 1 键单元会与英文词撞键
                    problems.append(f"[{title}] 单字断句: {c}")
            poems.append((vol_grade[genre], vol_order[genre], title, author, clauses))

    # 体裁员次为主序，卷内保持原书顺序
    poems.sort(key=lambda p: (p[1],))  # 稳定排序，卷内序 = 源顺序
    n_units = sum(len(p[4]) for p in poems)
    print(f"[tang300] 去重后 {len(poems)} 首 / {n_units} 句（源 320 首）")

    # 多音字审核清单
    watch_hits: list[str] = []
    for _, _, title, _, clauses in poems:
        for c in clauses:
            hit = [ch for ch in c if ch in POLYPHONE_WATCH]
            if hit:
                watch_hits.append(f"{title} | {c} | 盯: {''.join(hit)}")

    if report:
        print("\n== 长句与异常 ==")
        for p in problems:
            print("  ", p)
        print(f"\n== 多音字审核清单（{len(watch_hits)} 句，前 120）==")
        for h in watch_hits[:120]:
            print("  ", h)

    # 产出数据模块
    lines = [
        '#!/usr/bin/env python3',
        '# -*- coding: utf-8 -*-',
        '"""',
        'poem_tang300.py — 《唐诗三百首》数据模块（由 fetch-tang300.py 生成，勿手改）。',
        '',
        '来源：chinese-poetry/chinese-poetry（MIT），诗文公有领域；繁体已转简体、',
        '括号注已剥离。与 poem_sources.py 的 47 首课标诗按首句去重，本模块只含新增。',
        '元组格式：(年级, 篇名, 作者, 断句行列表)；年级为体裁难度序（5-11）。',
        '重新生成：/tmp/venv-pinyin/bin/python Scripts/fetch-tang300.py',
        '"""',
        '',
        'POEMS_300 = [',
    ]
    for grade, _, title, author, clauses in poems:
        rows = ",\n     ".join(json.dumps(c, ensure_ascii=False) for c in clauses)
        lines.append(f"    ({grade}, {json.dumps(title, ensure_ascii=False)}, "
                     f"{json.dumps(author, ensure_ascii=False)},\n     [{rows}]),")
    lines += ["]", "", "# 键 = f'{篇名}·{author}'（不同作者同名诗：顾况/白居易都有《宫词》）", "ORIG_300 = {"]
    for _, _, title, author, clauses in poems:
        lines.append(f"    {json.dumps(f'{title}·{author}', ensure_ascii=False)}: "
                     f"{json.dumps(chr(10).join(clauses), ensure_ascii=False)},")
    lines += ["}", ""]
    OUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"[tang300] → {OUT.relative_to(SCRIPTS.parent)}（{OUT.stat().st_size // 1024} KB）"
          f" · 长句/异常 {len(problems)} 条 · 多音字盯守 {len(watch_hits)} 句")
    if problems and not report:
        print("（--report 查看明细）")


if __name__ == "__main__":
    main()
