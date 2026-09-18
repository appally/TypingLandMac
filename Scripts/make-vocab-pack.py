#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
make-vocab-pack.py — 把 kajweb/dict（不背单词词书导出）的词书转换成
TypingLand「词书馆」词汇包（隐藏世界），写入 App Support。

用法：
    python3 Scripts/make-vocab-pack.py                    # 试点书单（四级/考研/雅思）
    python3 Scripts/make-vocab-pack.py --book cet43 gre3  # 指定书（见 BOOKS 的 key）
    python3 Scripts/make-vocab-pack.py --all              # 全部词书
    python3 Scripts/make-vocab-pack.py --out /tmp/x       # 输出到指定目录（调试用）

数据来源：https://github.com/kajweb/dict （book/ 目录 zip，JSONL；与
remix-words-funny 网站同一数据谱系，字段更全：释义/音标/真题例句/短语）。
原始数据为第三方词书内容，仅供私人学习——输出文件位于 App Support，
不进 git 仓库、不随应用分发；本脚本本身不含任何词书数据，可以提交。

词汇包格式（CurriculumStore 消费 worlds/sets，translations/phonetics/
sentences 供"看义打词/听写/例句"模式；键为小写单词）：
{
  "format": 1, "name": "…", "source": "…", "generatedAt": "…",
  "worlds": [ {..., "hidden": true, "category": "cet4"} ],
  "sets":         [ {"id": "cet43_l01", "words": [...50]} ],
  "translations": {"cancel": "vt. 取消，撤销；删去"},
  "phonetics":    {"cancel": "'kænsl"},
  "sentences":    {"cancel": "Our flight was cancelled."},
  "sentenceCns":  {"cancel": "我们的航班取消了。"}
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

# 分类 → (地图横幅/书架主色, 展示名)
CATEGORIES = {
    "junior":  ("#29B6F6", "初中词汇"),
    "senior":  ("#FFA726", "高中词汇"),
    "cet4":    ("#66BB6A", "大学英语四级"),
    "cet6":    ("#26C6DA", "大学英语六级"),
    "kaoyan":  ("#AB47BC", "考研英语"),
    "tem":     ("#7E57C2", "专四专八"),
    "ielts":   ("#FF7043", "雅思"),
    "toefl":   ("#FF7043", "托福"),
    "gre":     ("#FF7043", "GRE"),
    "sat":     ("#EC407A", "SAT"),
    "gmat":    ("#EC407A", "GMAT"),
    "bec":     ("#EC407A", "商务英语"),
}

# key → (zip 文件名, 书名, 分类, world_id)。乱序版（luan）一律不收：应用抽词本来就乱序。
# world_id 必须显式固定（新书画不能挤占已有 id，否则 stage id 漂移会丢玩家进度）；
# stage id = world_id * 1000 + List 号（每本词书最多 999 课）。
BOOKS = {
    # ---- 初中 ----
    "pep7a":      ("1530101067588_PEPChuZhong7_1.zip", "人教七年级上", "junior", 61),
    "pep7b":      ("1521164677043_PEPChuZhong7_2.zip", "人教七年级下", "junior", 62),
    "pep8b":      ("1521164666522_PEPChuZhong8_2.zip", "人教八年级下", "junior", 63),
    "pep9":       ("1530101078234_PEPChuZhong9_1.zip", "人教九年级",   "junior", 64),
    "chuzhong2":  ("1521164647926_ChuZhong_2.zip",     "初中词汇 1600", "junior", 65),
    "chuzhong3":  ("1521164652700_ChuZhong_3.zip",     "新东方初中",    "junior", 66),
    # ---- 高中 ----
    **{f"pepgz{i}": (zip_name, f"人教高中{i}", "senior", 67 + i - 1) for i, zip_name in [
        (1, "1521164674793_PEPGaoZhong_1.zip"), (2, "1521164678610_PEPGaoZhong_2.zip"),
        (3, "1521164676690_PEPGaoZhong_3.zip"), (4, "1521164657462_PEPGaoZhong_4.zip"),
        (5, "1521164657147_PEPGaoZhong_5.zip"), (6, "1521164629184_PEPGaoZhong_6.zip"),
        (7, "1521164648940_PEPGaoZhong_7.zip"), (8, "1521164666266_PEPGaoZhong_8.zip"),
        (9, "1521164670293_PEPGaoZhong_9.zip"), (10, "1521164634796_PEPGaoZhong_10.zip"),
        (11, "1521164639915_PEPGaoZhong_11.zip")]},
    "gaozhong2":  ("1521164675301_GaoZhong_2.zip", "高中词汇 3500", "senior", 78),
    "gaozhong3":  ("1521164679263_GaoZhong_3.zip", "新东方高中",   "senior", 79),
    # ---- 大学 ----
    "cet41":      ("1521164649209_CET4_1.zip", "四级真题核心", "cet4", 80),
    "cet42":      ("1521164635506_CET4_2.zip", "四级大纲词汇", "cet4", 81),
    "cet43":      ("1521164643060_CET4_3.zip", "新东方四级",   "cet4", 82),
    "cet61":      ("1521164668667_CET6_1.zip", "六级真题核心", "cet6", 83),
    "cet62":      ("1524052554766_CET6_2.zip", "六级大纲词汇", "cet6", 84),
    "cet63":      ("1521164633851_CET6_3.zip", "新东方六级",   "cet6", 85),
    "kaoyan1":    ("1521164669833_KaoYan_1.zip", "考研必考词",   "kaoyan", 86),
    "kaoyan2":    ("1521164654696_KaoYan_2.zip", "考研大纲词汇", "kaoyan", 87),
    "kaoyan3":    ("1521164658897_KaoYan_3.zip", "新东方考研",   "kaoyan", 88),
    "tem4-1":     ("1521164647417_Level4_1.zip", "专四真题高频", "tem", 89),
    "tem4-2":     ("1521164653685_Level4_2.zip", "专四核心",     "tem", 90),
    "tem8-1":     ("1521164635290_Level8_1.zip", "专八真题高频", "tem", 91),
    "tem8-2":     ("1521164663794_Level8_2.zip", "专八核心",     "tem", 92),
    # ---- 出国 / 职场 ----
    "ielts2":     ("1521164657744_IELTS_2.zip",  "雅思词汇",       "ielts", 93),
    "ielts3":     ("1521164666922_IELTS_3.zip",  "新东方雅思",     "ielts", 94),
    "toefl2":     ("1521164640451_TOEFL_2.zip",  "托福词汇",       "toefl", 95),
    "toefl3":     ("1521164667985_TOEFL_3.zip",  "新东方托福",     "toefl", 96),
    "gre2":       ("1521164637271_GRE_2.zip",    "GRE词汇",        "gre", 97),
    "gre3":       ("1521164677706_GRE_3.zip",    "新东方GRE",      "gre", 98),
    "sat2":       ("1521164670910_SAT_2.zip",    "SAT词汇",        "sat", 99),
    "sat3":       ("1521164636496_SAT_3.zip",    "SAT核心",        "sat", 100),
    "gmat2":      ("1521164662073_GMAT_2.zip",   "GMAT词汇",       "gmat", 101),
    "gmat3":      ("1521164672691_GMAT_3.zip",   "GMAT核心",       "gmat", 102),
    "bec2":       ("1521164626760_BEC_2.zip",    "商务英语 B2",    "bec", 103),
    "bec3":       ("1521164649506_BEC_3.zip",    "新东方 BEC",     "bec", 104),
}

# 试点书单：数据最全（新东方版例句/短语覆盖率高）+ 覆盖最主流的三类考生
PILOT = ["cet43", "kaoyan3", "ielts3"]

WORD_RE = re.compile(r"^[A-Za-z]+$")
WORDS_PER_LIST = 50          # 一课 = 50 词（教材式 List）
WORDS_PER_LESSON = 20        # 学词课时每次 ~20 词，一局 2–3 分钟
REVIEW_SIZE = 25             # 巩固课时从本课 50 词里随机抽

# 分块学词课时 + 末尾巩固课时
CHUNK_LETTERS = "abcde"


def download(zip_name: str, cache_dir: Path, force: bool = False) -> Path:
    """下载词书 zip 到缓存目录（已存在则复用；raw.githubusercontent 失败自动
    重试并回退 jsDelivr CDN 镜像）"""
    dest = cache_dir / zip_name
    if dest.exists() and dest.stat().st_size > 0 and not force:
        return dest
    urls = [f"{RAW_BASE}/{zip_name}",
            f"https://cdn.jsdelivr.net/gh/kajweb/dict@master/book/{zip_name}"]
    last_error: Exception | None = None
    for attempt in range(3):
        url = urls[0] if attempt == 0 else urls[1]
        try:
            print(f"  ↓ {zip_name}（{url.split('/')[2]}）")
            tmp = dest.with_suffix(".part")
            urllib.request.urlretrieve(url, tmp)
            tmp.rename(dest)
            time.sleep(0.5)  # 对源站礼貌限速
            return dest
        except Exception as e:   # 网络\r抖动重试，两次失败后切镜像
            last_error = e
            time.sleep(1.5 * (attempt + 1))
    raise SystemExit(f"!! 下载失败 {zip_name}：{last_error}（可重跑命令续传，已完成的书走缓存）")


def normalize_sentence(s: str) -> str | None:
    """例句必须能在纯 ASCII 键盘上打出来：弯引号/破折号换直引号，
    其余非 ASCII（漏译符号等）直接放弃该例句"""
    s = (s.replace("’", "'").replace("‘", "'")
          .replace("“", '"').replace("”", '"')
          .replace("—", "-").replace("–", "-").replace("…", "..."))
    return s if s.isascii() and s.strip() else None


def parse_book(zip_path: Path):
    """解压并解析 JSONL，返回按词书原始顺序（词频/重要度）的词条列表"""
    with tempfile.TemporaryDirectory() as td:
        with zipfile.ZipFile(zip_path) as zf:
            zf.extractall(td)
            names = [n for n in zf.namelist() if n.endswith(".json")]
        entries = []
        for name in names:
            for line in (Path(td) / name).read_text(encoding="utf-8").splitlines():
                line = line.strip()
                if line:
                    entries.append(json.loads(line))

    out = []
    for e in entries:
        word = (e.get("headWord") or "").strip()
        c = (e.get("content") or {}).get("word", {}).get("content", {})
        trans = "；".join(
            (f"{t['pos']}. {t['tranCn'].strip()}" if t.get("pos")
             else t.get("tranCn", "").strip())
            for t in (c.get("trans") or []) if t.get("tranCn", "").strip()
        )[:80]
        sents = (c.get("sentence") or {}).get("sentences") or []
        sentence = normalize_sentence(sents[0]["sContent"]) if sents else None
        sentence_cn = (sents[0].get("sCn") or "").strip() if sents else None
        out.append({
            "word": word,
            "trans": trans,
            "phone": c.get("usphone") or "",
            "sentence": sentence,
            "sentenceCn": sentence_cn if sentence else None,
        })
    return out


def build_book(key: str, cache_dir: Path, force: bool) -> dict:
    zip_name, book_name, category, world_id = BOOKS[key]
    cat_color, cat_label = CATEGORIES[category]
    raw = parse_book(download(zip_name, cache_dir, force))

    # 书内去重（同词保留首个=词频更高）；跨书不去重——每本词书都是完整独立的学习路径
    seen = set()
    entries = []
    skipped_phrase = skipped_dup = 0
    for e in raw:
        if not WORD_RE.match(e["word"]):
            skipped_phrase += 1
            continue
        k = e["word"].lower()
        if k in seen:
            skipped_dup += 1
            continue
        seen.add(k)
        entries.append(e)

    # 切课（List）→ 课时（学词分块 + 巩固）；词长偏长的书全部 plain（长词上气球没法玩）
    lists = [entries[i:i + WORDS_PER_LIST] for i in range(0, len(entries), WORDS_PER_LIST)]
    avg_len = sum(len(e["word"]) for e in entries) / max(len(entries), 1)
    game_for_review = "plain" if avg_len > 5.5 else "sword"

    sets, translations, phonetics, sentences, sentence_cns = [], {}, {}, {}, {}
    stages = []
    for li, book_list in enumerate(lists):
        list_no = li + 1
        stage_id = world_id * 1000 + list_no
        set_id = f"{key}_l{list_no:02d}"

        words = [e["word"] for e in book_list]
        for e in book_list:
            w = e["word"].lower()
            if e["trans"]:
                translations[w] = e["trans"]
            if e["phone"]:
                phonetics[w] = e["phone"]
            if e["sentence"]:
                sentences[w] = e["sentence"]
            if e["sentenceCn"]:
                sentence_cns[w] = e["sentenceCn"]

        # 学词分块课时：每次 ~20 词，固定分块（像教材 List 一样可预期）
        chunks = [words[i:i + WORDS_PER_LESSON]
                  for i in range(0, len(words), WORDS_PER_LESSON)]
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
        # 巩固课时：本课全部词随机抽（makeUnits 抽词时乱序）
        sets.append({"id": set_id, "words": words})
        lessons.append({
            "id": f"{set_id}-review",
            "title": f"巩固（随机 {min(REVIEW_SIZE, len(words))} 词）",
            "game": game_for_review,
            "content": {"wordSet": {"id": set_id,
                                    "count": min(REVIEW_SIZE, len(words))}},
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
        "name": book_name,
        "subtitle": f"{cat_label} · {len(entries)} 词 · {len(lists)} 课",
        "colorHex": cat_color,
        "hidden": True,
        "category": category,
        # 长词目标的 CPM 星级低于儿童短词：先保证愿意打
        "goalDefaults": ({"accuracy": 0.88, "cpm1": 10, "cpm2": 20, "cpmMax": 40}
                         if category in ("junior",) else
                         {"accuracy": 0.90, "cpm1": 8, "cpm2": 18, "cpmMax": 35}),
        "stages": stages,
    }

    n_sent = sum(1 for e in entries if e["sentence"])
    print(f"  [{key}] {book_name}: {len(entries)} 词 / {len(lists)} 课"
          f"（跳过短语/符号 {skipped_phrase}，书内重复 {skipped_dup}）"
          f" · 例句覆盖 {n_sent * 100 // max(len(entries), 1)}%")
    return {
        "format": 1,
        "name": f"{cat_label} · {book_name}",
        "source": "kajweb/dict（不背单词词书导出）",
        "note": "第三方词书数据，仅供私人学习，请勿分发或提交到仓库",
        "generatedAt": time.strftime("%Y-%m-%d"),
        "worlds": [world],
        "sets": sets,
        "translations": translations,
        "phonetics": phonetics,
        "sentences": sentences,
        "sentenceCns": sentence_cns,
    }


def install_targets(out_dir: Path | None) -> list[Path]:
    """词包落点：沙盒化的 .app（Xcode/MAS 构建）读容器目录，非沙盒（adhoc/swift run）
    读普通 App Support——两处存在就都写，保证哪种方式启动都能看到词书。"""
    if out_dir:
        return [out_dir]
    targets = [Path.home() / "Library/Application Support/TypingLandMac/VocabPacks"]
    container = (Path.home() / "Library/Containers/pro.toai.typing/Data/"
                 "Library/Application Support/TypingLandMac/VocabPacks")
    if container.parent.parent.parent.exists():        # 沙盒容器已生成过
        targets.append(container)
    return targets


def main():
    ap = argparse.ArgumentParser(description="生成 TypingLand 词书馆词汇包")
    ap.add_argument("--book", nargs="*", default=None, metavar="KEY",
                    help=f"指定词书 key（可选：{' '.join(BOOKS)}）")
    ap.add_argument("--all", action="store_true", help="生成全部词书")
    ap.add_argument("--out", type=Path, default=None,
                    help="输出目录（默认：普通 App Support + 沙盒容器各一份）")
    ap.add_argument("--cache", type=Path, default=None,
                    help="下载缓存目录（默认 ~/Library/Caches/TypingLandVocab）")
    ap.add_argument("--force", action="store_true", help="忽略缓存重新下载")
    args = ap.parse_args()

    keys = sorted(BOOKS) if args.all else (args.book if args.book else PILOT)
    bad = [k for k in keys if k not in BOOKS]
    if bad:
        ap.error(f"未知词书 key：{' '.join(bad)}（可选：{' '.join(BOOKS)}）")

    out_dirs = install_targets(args.out)
    cache_dir = args.cache or (Path.home() / "Library/Caches/TypingLandVocab")
    cache_dir.mkdir(parents=True, exist_ok=True)
    for d in out_dirs:
        d.mkdir(parents=True, exist_ok=True)

    print(f"生成词书包（{len(keys)} 本）→ {', '.join(str(d) for d in out_dirs)}")
    for key in keys:
        pack = build_book(key, cache_dir, args.force)
        data = json.dumps(pack, ensure_ascii=False, indent=1)
        for out_dir in out_dirs:
            dest = out_dir / f"{key}.json"
            dest.write_text(data, encoding="utf-8")
        world_id = BOOKS[key][3]
        print(f"    → {key}.json（{len(data) // 1024} KB，"
              f"world {world_id}，stage {world_id * 1000 + 1} 起）")
    print("✅ 完成。启动（或重启）TypingLand →「词书馆」即可看到词书。")


if __name__ == "__main__":
    main()
