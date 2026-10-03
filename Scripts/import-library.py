#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
import-library.py — 文库馆内置书管线（整本书打字）

把 Project Gutenberg 的公版书 .txt 切句 → 分页 → 组章，产出与词包同一 schema 的
builtin_library_*.json（放 Sources/TypeStarCore/BuiltinPacks/ 随应用分发）。

切分规则与 TypeStarCore/ProseChunker.swift 逐条对齐（两侧各有单测守护）：
  · 句界 = .!?… + 后随大写/数字/引号；缩写（Mr./Dr./e.g./单字母）与小数点不断句；
    弯引号深度 >0（对话引语未闭合）不断句——"Oh dear! I shall be late!" 中间的
    感叹号不再把对话腰斩；缓冲超 900 字符的安全阀兜底未闭合引号的源文件
  · 超长句软切：>320 字符的「句」在分号/冒号/逗号切点软切成可打片段（文本不丢字符）
  · 页   = 句子按序聚合，target 500 字达标即断页，750 字硬上限，单句超长独占一页
  · 章   = CHAPTER/PART/BOOK/ACT/STAVE/LETTER/Preface… 标题行；关键词行必须长得
    像标题（后半无引号/逗号/叹问号，句点只允许紧跟编号）——"introduction to the
    Mole. "How kind of you!"…" 这类以 Introduction 开头的正文行不再被误当章标题
    （曾导致三本书整行正文丢失）；全大写章名（MR. BADGER）的缩写句点不算终止符

MANIFEST 字段：
  chapter_hint    该书章标题的精确模式（命中即章）；hint_sensitive=True 时区分大小写
  stop_at         正文截断标记（Gutenberg 排版本常在 THE END 后附转写者注/作者小传）

用法：
  1. 公版书 .txt 放进 Scripts/library_source/（文件名 = Gutenberg 编号，如 11-0.txt）
  2. 核对/增补 MANIFEST（标题、作者、受众、封面色、版权依据）
  3. python3 Scripts/import-library.py
     → 生成 Sources/TypeStarCore/BuiltinPacks/builtin_library_<id>.json
     → swift build && swift test 过一遍，书房文库馆验收

版权红线（docs/typelit-integration-plan.md §3）：
  只收 Gutenberg 明确标记 Public domain in the USA 的作品（1929 年前初版为主）；
  MANIFEST.source 记录来源 URL，license_note 记录判定依据，上架前逐本复核。
"""

import json
import re
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE_DIR = ROOT / "Scripts" / "library_source"
OUTPUT_DIR = ROOT / "Packages" / "TypeStarMac" / "Sources" / "TypeStarCore" / "BuiltinPacks"

TARGET_PAGE_CHARS = 500   # 与 ProseChunker.targetPageChars 一致
MAX_PAGE_CHARS = 750      # 与 ProseChunker.maxPageChars 一致
MAX_PAGES = 9000          # 与 LibraryImporter.maxPages 一致（长篇小说 1300+ 页也要能成包）

# 柳林风声 #289：正文里有大量全大写行（门牌「MR. BADGER.」、蟾蜍宴会节目单
# 「SPEECH. . . . BY TOAD.」），按行形状猜章名必中假章。它的真实章结构是
# 两行式「I.」+「THE RIVER BANK」（与金银岛同构），章号行即章界，
# 两行合并逻辑自动把下一行章名并入标题。
WILLOWS_CHAPTER = r"^[IVXLC]+\.$"

# 首发书单（world id 20-31；stage id = world*10000 + 页序）
MANIFEST = [
    # —— 儿童线（文库馆前八部；4+ 分级自检：均为童话/冒险题材）——
    dict(gid="11",   world=20, title="爱丽丝梦游仙境", en="Alice's Adventures in Wonderland",
         author="Lewis Carroll", audience="child", color="#7FA8D9",
         license="1865年初版；作者卒于1898，英美均已公版（Gutenberg eBook #11）"),
    dict(gid="12",   world=21, chapter_hint=r"^CHAPTER [IVXLC]+\.?$", title="爱丽丝镜中奇遇", en="Through the Looking-Glass",
         author="Lewis Carroll", audience="child", color="#8FA6BC",
         license="1871年初版；作者卒于1898，英美均已公版（Gutenberg eBook #12）"),
    dict(gid="16",   world=22, chapter_hint=r"^Chapter [IVXLC0-9]+\.?\s*$", title="彼得·潘", en="Peter Pan",
         author="J. M. Barrie", audience="child", color="#6FAF8F",
         license="1911年初版；作者卒于1937，美国公版（Gutenberg eBook #16）"),
    dict(gid="55",   world=23, chapter_hint=r"^Chapter [IVXLC0-9]+\.?\s*$", title="绿野仙踪", en="The Wonderful Wizard of Oz",
         author="L. Frank Baum", audience="child", color="#D9B45B",
         license="1900年初版；作者卒于1919，英美均已公版（Gutenberg eBook #55）"),
    dict(gid="113",  world=24, chapter_hint=r"^CHAPTER [IVXLC]+\.?$", title="秘密花园", en="The Secret Garden",
         author="Frances Hodgson Burnett", audience="child", color="#93B884",
         license="1911年初版；作者卒于1924，美国公版（Gutenberg eBook #113）"),
    dict(gid="289",  world=25, chapter_hint=r"^[IVXLC]+\.$", hint_sensitive=True,
         title="柳林风声", en="The Wind in the Willows",
         author="Kenneth Grahame", audience="child", color="#8FB99B",
         license="1908年初版；作者卒于1932，美国公版（Gutenberg eBook #289）"),
    dict(gid="120",  world=26, chapter_hint=r"^[IVXLC]+$|^PART\s", hint_sensitive=True,
         title="金银岛", en="Treasure Island",
         author="Robert Louis Stevenson", audience="child", color="#C9A227",
         license="1883年初版；作者卒于1894，英美均已公版（Gutenberg eBook #120）"),
    dict(gid="2591", world=27, stop_at=r"^\*{5,}\s*$", title="格林童话精选", en="Grimms' Fairy Tales",
         author="Brothers Grimm", audience="child", color="#B48E6F",
         license="Edgar Taylor 英译本（1823/1886）等，美国公版（Gutenberg eBook #2591）"),
    # —— 成人线（成人签 + 家长门；经典文学）——
    dict(gid="1342", world=28, chapter_hint=r"^CHAPTER [IVXLC0-9]+|^Chapter [IVXLC0-9]+\.\]?$",
         hint_sensitive=True, stop_at=r"THE\s*\n\s*END\s*\n\s*\]",
         title="傲慢与偏见", en="Pride and Prejudice",
         author="Jane Austen", audience="adult", color="#A88FB4",
         license="1813年初版；作者卒于1817，英美均已公版（Gutenberg eBook #1342）"),
    dict(gid="98",   world=29, chapter_hint=r"^CHAPTER [IVXLC0-9]+|^Book the ", hint_sensitive=True,
         title="双城记", en="A Tale of Two Cities",
         author="Charles Dickens", audience="adult", color="#8C9BAB",
         license="1859年初版；作者卒于1870，英美均已公版（Gutenberg eBook #98）"),
    dict(gid="1661", world=30, chapter_hint=r"^[IVXLC]+\.\s+[A-Z]", title="福尔摩斯探案集", en="The Adventures of Sherlock Holmes",
         author="Arthur Conan Doyle", audience="adult", color="#7B8FA3",
         license="1892年初版（12短篇）；作者卒于1930，美国公版（Gutenberg eBook #1661）"),
    dict(gid="84",   world=31, title="弗兰肯斯坦", en="Frankenstein",
         author="Mary Shelley", audience="adult", color="#9AA8B4",
         license="1818年初版；作者卒于1851，英美均已公版（Gutenberg eBook #84）"),
    # —— 二批书目（world id 36-39 + 44-47；32-35 是内置诗词书（五言/七言律诗
    # 等），撞号会让诗词包整包被弃；100 起归用户导入，见 LibraryImporter.firstWorldId）——
    dict(gid="46",   world=44, chapter_hint=r"^STAVE [IVXLC]+:", hint_sensitive=True,
         title="圣诞颂歌", en="A Christmas Carol",
         author="Charles Dickens", audience="adult", color="#B48A5A",
         license="1843年初版；作者卒于1870，英美均已公版（Gutenberg eBook #46）"),
    dict(gid="1260", world=45, chapter_hint=r"^CHAPTER [IVXLC]+\.?(—.*)?$", hint_sensitive=True,
         title="简·爱", en="Jane Eyre",
         author="Charlotte Brontë", audience="adult", color="#8F9BB0",
         license="1847年初版；作者卒于1855，英美均已公版（Gutenberg eBook #1260）"),
    dict(gid="768",  world=46, chapter_hint=r"^CHAPTER [IVXLC]+\.?$", hint_sensitive=True,
         title="呼啸山庄", en="Wuthering Heights",
         author="Emily Brontë", audience="adult", color="#94A3A0",
         license="1847年初版；作者卒于1848，英美均已公版（Gutenberg eBook #768）"),
    dict(gid="64317", world=47, chapter_hint=r"^[IVX]+$", hint_sensitive=True,
         start_at=r"^[ \t]+I[ \t]*$",
         title="了不起的盖茨比", en="The Great Gatsby",
         author="F. Scott Fitzgerald", audience="adult", color="#C9A96A",
         license="1925年初版，2021年起美国公版；作者卒于1940（Gutenberg eBook #64317）"),
    dict(gid="74",   world=36, chapter_hint=r"^CHAPTER [IVXLC0-9]+$", hint_sensitive=True,
         title="汤姆·索亚历险记", en="The Adventures of Tom Sawyer",
         author="Mark Twain", audience="child", color="#7FA87F",
         license="1876年初版；作者卒于1910，英美均已公版（Gutenberg eBook #74）"),
    dict(gid="514",  world=37, chapter_hint=r"^CHAPTER [A-Z-]+$|^PART \d$", hint_sensitive=True,
         start_at=r"CHAPTER ONE\nPLAYING PILGRIMS",
         title="小妇人", en="Little Women",
         author="Louisa May Alcott", audience="child", color="#B08FA0",
         license="1868-69年初版；作者卒于1888，英美均已公版（Gutenberg eBook #514）"),
    dict(gid="45",   world=38, chapter_hint=r"^CHAPTER [IVXLC]+\.", hint_sensitive=True,
         title="绿山墙的安妮", en="Anne of Green Gables",
         author="L. M. Montgomery", audience="child", color="#8FB49B",
         license="1908年初版；作者卒于1942，美国公版（Gutenberg eBook #45）"),
    dict(gid="345",  world=39, chapter_hint=r"^CHAPTER [IVXLC]+$", hint_sensitive=True,
         stop_at=r"There.s More to Follow",
         title="德古拉", en="Dracula",
         author="Bram Stoker", audience="adult", color="#7E8A9E",
         license="1897年初版；作者卒于1912，英美均已公版（Gutenberg eBook #345）"),
]

# 与 ProseChunker.isAbbreviation 同表（不含句点的小写形式）
ABBREVIATIONS = {
    "mr", "mrs", "ms", "dr", "prof", "st", "sr", "jr", "mt", "ft",
    "capt", "gen", "col", "sgt", "lieut", "rev", "hon", "pres",
    "gov", "sen", "no", "vs", "etc", "eg", "ie", "approx",
    "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept",
    "oct", "nov", "dec",
}
TERMINATORS = set(".!?…。！？；∶")
CLOSING_PUNCTS = set("\"'”’）》」』】]")
CHAPTER_RE = re.compile(
    r"^(chapter|stave|preface|prologue|epilogue|introduction"
    r"|(part|book|act|letter)\s+([IVXLCivxlc]+|\d+|[A-Z])\b)",
    re.IGNORECASE)
CN_CHAPTER_RE = re.compile(r"^第[一二三四五六七八九十百千0-9]+[章回节卷篇]")


def strip_gutenberg(text: str, stop_at: str | None = None,
                    start_at: str | None = None) -> str:
    """剥掉 *** START OF … *** 与 *** END OF … *** 之间之外的主任生命令头尾。

    start_at（正则）：从首个命中处开始（跳过扉页题词/献词等前置区）。
    stop_at（多行正则）：*** END OF 之前常还夹着排版本自带的尾巴
    （转写者注、印刷商签、整理者写的作者小传）——命中即截断，不是书的内容。"""
    m_start = re.search(r"\*\*\* START OF", text)
    if not m_start:
        return text.strip()
    body = text[m_start.end():]
    nl = body.find("\n")
    if nl >= 0:
        body = body[nl + 1:]
    m_end = re.search(r"\*\*\* END OF", body)
    if m_end:
        body = body[:m_end.start()]
    lines = body.split("\n")
    while lines and ":" in lines[0].strip():
        lines.pop(0)
    body = "\n".join(lines).strip()
    if start_at:
        m_go = re.search(start_at, body, re.MULTILINE)
        if m_go:
            body = body[m_go.start():]
    if stop_at:
        m_stop = re.search(stop_at, body, re.MULTILINE)
        if m_stop:
            body = body[:m_stop.start()]
    return body.strip()


# 关键词章标题行后半不许出现的字符：正文句带引号/逗号/叹问号/分号；
# 真章标题（CHAPTER I. Down the Rabbit-Hole）不会有
_KEYWORD_TAIL_BAN = set("\"“”‘’,!?；“”")


def _keyword_tail_sane(line: str, keyword_len: int) -> bool:
    """CHAPTER/Introduction… 开头的行必须长得像标题才认：
    · 后半无引号/逗号/叹问号（"introduction to the Mole. "How kind of you!"…"
      这类以 Introduction 起头的正文行在此被拒——曾把整行正文吞成章名）
    · 句点只允许紧跟编号（CHAPTER I. Title 的 I. ）"""
    rest = line[keyword_len:]
    if any(c in _KEYWORD_TAIL_BAN for c in rest):
        return False
    for i, c in enumerate(rest):
        if c == "." and not re.search(r"(?:[IVXLCivxlc]+|\d+)$", rest[:i].strip()):
            return False
    return True


def is_chapter_heading(line: str) -> bool:
    if not (2 <= len(line) <= 80):
        return False
    m = CHAPTER_RE.match(line)
    if m:
        return _keyword_tail_sane(line, m.end())
    if line.startswith("第") and len(line) <= 30 and any(c in line for c in "章回节卷篇"):
        return True
    # 全大写篇名（THE GOLDEN BIRD / "I. A SCANDAL IN BOHEMIA" 编号式）；
    # 缩写句点不算终止符（MR. BADGER / MR. TOAD 是柳林风声的真章名）
    stripped = re.sub(r"^[IVXLC]+[.、]\s+", "", line)
    alpha = sum(c.isalpha() for c in stripped)
    if alpha >= 4 and len(stripped) <= 60 and stripped == stripped.upper():
        return not has_terminator(re.sub(r"\b(?:MR|MRS|DR|ST)\.", "", stripped))
    return False


TERMINATOR_CHARS = set(".!?…。！？；")


def has_terminator(line: str) -> bool:
    return any(c in TERMINATOR_CHARS for c in line)


def has_sentence_terminator(line: str) -> bool:
    """缩写点（MR./DR./ST.）不算句点——两行式章标题合并判断用。"""
    return has_terminator(re.sub(r"\b(?:MR|MRS|DR|ST)\.", "", line))


def strip_illustration_blocks(text: str, heading_of=None) -> str:
    """[Illustration: …] 块剥离（可跨行，图注里常有出版商签/画题）。
    块内若混有章标题行（P&P 的「Chapter I.」印在扉页插图框里），保留该行；
    保留时剥掉插图框的残留括号（该块以 `]` 收框 → "Chapter I.]"）。"""
    def repl(m):
        if heading_of:
            kept = []
            for l in m.group(0).split("\n"):
                l = re.sub(r"^\[+|\]+$", "", l.strip()).strip()
                if l and heading_of(l):
                    kept.append(l)
            if kept:
                return "\n" + "\n".join(kept) + "\n"
        return ""
    return re.sub(r"\[Illustration[^\]]*\]", repl, text, flags=re.IGNORECASE | re.DOTALL)


def tidy_lines(lines: list[str]) -> list[str]:
    """行级净化：插图标记 / Gutenberg 斜体下划线 / THE END / 分隔符。"""
    out = []
    for l in lines:
        l = re.sub(r"\[Illustration[^\]]*\]?", "", l)
        l = l.replace("_", "")          # Gutenberg 用 _下划线_ 表斜体，打字面去掉
        l = l.strip()
        l = re.sub(r"^\][^\w]*$", "", l)   # 多行插图块被上半段剥掉后的残余 "]" 行
        if not l:
            continue
        if l in ("***", "* * *", "*       *       *"):
            continue
        if re.fullmatch(r"[\*\s]+", l):   # 场景分隔线（*  *  *  *  * 等）一律跳过
            continue
        if l.upper().rstrip(".") == "THE END":
            continue
        out.append(l)
    return out


def normalize_ws(text: str) -> str:
    """句内空白规整：段内硬换行与多空格折叠成单空格（打字面必须是一行可打的文本）。"""
    return re.sub(r"\s+", " ", text)


# 键盘外字符 → 可打等价物（与 ProseChunker.normalizeForTyping 同口径）：
# Gutenberg 原文的弯引号/破折号/重音字母在 US 键盘上打不出来，引擎按字面
# 比较会让每个此类字符 100% 记误击——生成期必须规整，运行期导入管线同规
_CHAR_MAP = {
    "\u201c": '"', "\u201d": '"', "\u2033": '"', "\u201e": '"',
    "\u2018": "'", "\u2019": "'", "\u201a": "'", "\u2032": "'", "`": "'",
    "\u2014": "-", "\u2013": "-", "\u2015": "-",
    "\u2026": "...",
    "\u00bd": "1/2", "\u00bc": "1/4", "\u00be": "3/4",
    "\u00a3": "$",
    "\u0153": "oe", "\u0152": "OE", "\u00e6": "ae", "\u00c6": "AE",
}


def normalize_for_typing(text: str) -> str:
    out = "".join(_CHAR_MAP.get(ch, ch) for ch in text)
    out = unicodedata.normalize("NFKD", out)
    return "".join(c for c in out if not unicodedata.combining(c))


def split_sentences(text: str) -> list[str]:
    """切句：与 ProseChunker.sentences 同规则。

    弯引号深度：对话引语（"…! …?"）没闭合时句内叹问号不断句——
    "Oh dear! Oh dear! I shall be late!" 中间的 !? 曾把对话拦腰斩成
    "Oh dear!" / "I shall be late!"" 之类的碎片（引号失衡 1.1 万句的根源）。
    安全阀：引语在源文件里真未闭合时，缓冲超 900 字符强制断句兜底。"""
    sentences, buffer = [], []
    has_cjk = False
    quote_depth = 0            # “ +1 / ” -1（钳到 0）；直引号 " 翻转
    chars = text
    i, n = 0, len(chars)
    while i < n:
        ch = chars[i]
        if "\u4e00" <= ch <= "\u9fff":
            has_cjk = True
        buffer.append(ch)
        if ch == "“":
            quote_depth += 1
        elif ch == "”":
            quote_depth = max(0, quote_depth - 1)
        elif ch == '"':
            quote_depth = 1 - quote_depth
        if ch in TERMINATORS:
            j = i + 1
            while j < n and chars[j] in CLOSING_PUNCTS:
                cj = chars[j]
                buffer.append(cj)
                if cj == "”":
                    quote_depth = max(0, quote_depth - 1)
                elif cj == '"':
                    quote_depth = 1 - quote_depth
                j += 1
            # 找下一个非空白
            nxt = ""
            for k in range(j, n):
                if not chars[k].isspace():
                    nxt = chars[k]
                    break
            boundary = True
            if not has_cjk:
                if quote_depth > 0 and len(buffer) < 900:
                    boundary = False          # 引语未闭合：句内叹问号不是句界
                elif not nxt:
                    boundary = True
                else:
                    word = "".join(buffer).strip().split()[-1] if buffer else ""
                    letters = [c for c in word if c.isalpha()]
                    # 单字母缩写（J. K. Rowling 的 J.）——但 I. 是代词/罗马数字，不是缩写
                    is_abbrev = ((len(letters) == 1 and letters[0].lower() != "i")
                                 or ("".join(letters).lower() in ABBREVIATIONS))
                    is_decimal = (ch == "." and len(buffer) >= 2 and buffer[-2].isdigit()
                                  and nxt.isdigit())
                    boundary = (not is_decimal and not is_abbrev
                                and (nxt.isupper() or nxt.isdigit()
                                     or nxt in "\"'“”‘’—–(["))
            if boundary:
                sentence = "".join(buffer).strip()
                if sentence:
                    sentences.append(sentence)
                buffer = []
                i = j
                continue
            # 未判界：closing-punct 循环已吞过的收尾引号不能再进主循环
            # （二次追加会产出 “Hooray!”” 这类双引号）——i 直接跳过已吞字符
            i = j
            continue
        i += 1
    sentence = "".join(buffer).strip()
    if sentence:
        sentences.append(sentence)
    return sentences


# 软切常量：单个可打片段的上限与最早切点（比 maxPageChars 短——片段是一次
# 连打的单元，300+ 字符连打对儿童过长）。与 ProseChunker.maxSegmentChars 一致。
MAX_SEGMENT_CHARS = 320
MIN_SEGMENT_CUT = 120


def _depth_ok(sentence: str, index: int) -> bool:
    """切点处弯引号须闭合（引号内分号/逗号切开会产出失衡片段）。"""
    depth = 0
    for ch in sentence[:index]:
        if ch == "“":
            depth += 1
        elif ch == "”":
            depth = max(0, depth - 1)
        elif ch == '"':
            depth = 1 - depth
    return depth == 0


def split_overlong(sentence: str,
                   limit: int = MAX_SEGMENT_CHARS,
                   min_cut: int = MIN_SEGMENT_CUT) -> list[str]:
    """超长「句」软切成可打片段：在句点之后的 ; : , 切点（优先引号外）取
    ≤limit 的最后一切点，递归到全部达标。文本字符不增不减，只动边界。"""
    if len(sentence) <= limit:
        return [sentence]
    for sep, balanced in (("; ", True), (": ", True), (", ", True), ("; ", False),
                          (", ", False)):
        pos, end = -1, min(limit + 1, len(sentence) - 1)
        while True:
            pos = sentence.rfind(sep, min_cut, end)
            if pos < 0:
                break
            if not balanced or _depth_ok(sentence, pos):
                head, tail = sentence[:pos + 1].strip(), sentence[pos + 1:].strip()
                if head and tail:
                    return split_overlong(head, limit, min_cut) \
                        + split_overlong(tail, limit, min_cut)
            end = pos - 1
    return [sentence]


def paginate(sentences: list[str]) -> list[list[str]]:
    """分页：达标即断页；超硬上限提前断；单句超长独占一页。"""
    pages, current, length = [], [], 0
    for s in sentences:
        cnt = len(s)
        if current and length + cnt > MAX_PAGE_CHARS:
            pages.append(current)
            current, length = [], 0
        current.append(s)
        length += cnt
        if length >= TARGET_PAGE_CHARS:
            pages.append(current)
            current, length = [], 0
    if current:
        pages.append(current)
    return pages


def build_pack(entry: dict, raw: str) -> dict:
    body = strip_gutenberg(raw, stop_at=entry.get("stop_at"),
                           start_at=entry.get("start_at"))
    hint = entry.get("chapter_hint")
    flags = 0 if entry.get("hint_sensitive") else re.IGNORECASE
    hint_re = re.compile(hint, flags) if hint else None

    def heading_of(line: str) -> bool:
        return bool(hint_re.match(line)) if hint_re else is_chapter_heading(line)

    body = strip_illustration_blocks(body, heading_of)
    lines = tidy_lines([l.strip() for l in body.split("\n")])

    chapters: list[tuple[str, list[str]]] = [("", [])]
    i = 0
    while i < len(lines):
        line = lines[i]
        if heading_of(line):
            title = line
            # 两行式章标题（"CHAPTER I." + 下一行篇名）：短篇名行并入标题，
            # 不落进正文第一句
            if i + 1 < len(lines):
                nxt = lines[i + 1]
                if (not heading_of(nxt) and not has_sentence_terminator(nxt)
                        and len(nxt) <= 45):
                    title = f"{title} {nxt}"
                    i += 1
            chapters.append((title, []))
        else:
            chapters[-1][1].append(line)
        i += 1
    # 第一个标题前的整块前置区（标题页/目录/整理者注）一律丢弃——
    # 有正式章节结构的书，前置区不是阅读内容（前言一般自成 Preface 标题章）
    if len(chapters) > 1:
        chapters = chapters[1:]
    # 每书 hint 模式下，第一个匹配标题之前的整块前置区（标题页/目录/序言导语）
    # 一律不算内容——hint 精确定义了章节从哪里开始
    if hint_re:
        chapters = [c for c in chapters if c[0]]
    chapters = [(t, b) for t, b in chapters if b]
    # 前置「章」不是阅读内容：PREPARER'S NOTE / CONTENTS / TRANSLATOR'S NOTE…
    front = re.compile(r"preparer|contents|transcriber|translator|illustrations?"
                       r"|editor's note|about the (author|book)", re.IGNORECASE)
    chapters = [(t, b) for t, b in chapters if not front.search(t)]
    # 标题页/扉页曾切成迷你「章」（作者介绍、出版商签）：开头正文量不足 150 字
    # 的章连丢，直到第一个有正文的章（正式章节几乎不可能少于 150 字）
    while len(chapters) > 1 and sum(len(l) for l in chapters[0][1]) < 150:
        chapters.pop(0)
    if not chapters:
        raise ValueError(f"{entry['gid']}: 没有切出正文（检查源文件是否为 .txt 全文）")

    has_chapters = len(chapters) > 1 or bool(chapters[0][0])
    world_id = entry["world"]
    stages, sets = [], []
    sentence_total = 0
    for title, body_lines in chapters:
        chapter_body = normalize_ws(" ".join(body_lines))
        # 纯编号句过滤：只认大写罗马数字/阿拉伯数字（小写集会误删 civil/ill 这类词）
        sents = [x for x in split_sentences(chapter_body)
                 if not re.fullmatch(r"[\dIVXLC]+[\.。]?", x.strip())]
        # 超长句软切（对话归因合并后 Dickens/Austen 会出现 300+ 字符长句）
        sents = [piece for s in sents for piece in split_overlong(s)]
        sentence_total += len(sents)
        genre = title if has_chapters else None
        if genre and len(genre) > 72:
            genre = genre[:72] + "…"
        for page in paginate(sents):
            page_index = len(stages) + 1
            if page_index > MAX_PAGES:
                raise ValueError(f"{entry['gid']}: 页数超上限 {MAX_PAGES}")
            page = [normalize_for_typing(s) for s in page]
            stage_id = world_id * 10_000 + page_index
            set_id = f"lib{world_id}_p{page_index}"
            stages.append({
                "id": stage_id, "index": page_index, "x": 0.5, "y": 0.5,
                "title": f"第 {page_index} 页",
                "requires": [] if page_index == 1 else [stage_id - 1],
                "genre": genre,
                "lessons": [{
                    "id": f"lib{world_id}_c{page_index}",
                    "title": f"分段打字（{len(page)} 句）",
                    "game": "plain",
                    "content": {"wordSet": {"id": set_id, "count": len(page)}},
                }],
            })
            sets.append({"id": set_id, "words": page})

    subtitle_parts = []
    if entry["author"]:
        subtitle_parts.append(entry["author"])
    if has_chapters and len(chapters) > 1:
        subtitle_parts.append(f"共 {len(chapters)} 章")
    subtitle_parts.append("整本连打")
    subtitle = " · ".join(subtitle_parts) + f" · {sentence_total} 句"

    return {
        "format": 1,
        "name": entry["title"],
        "source": f"https://www.gutenberg.org/ebooks/{entry['gid']}",
        "license_note": entry["license"],
        "generatedAt": "import-library.py",
        "worlds": [{
            "id": world_id,
            "name": entry["title"],
            "subtitle": subtitle,
            "colorHex": entry["color"],
            "hidden": True,
            "category": "library-classics" if entry["audience"] == "adult" else "library-kids",
            "kind": "library",
            "audience": entry["audience"],
            "goalDefaults": ({"accuracy": 0.92, "cpm1": 60, "cpm2": 120, "cpmMax": 200}
                             if entry["audience"] == "adult"
                             else {"accuracy": 0.90, "cpm1": 30, "cpm2": 60, "cpmMax": 100}),
            "stages": stages,
        }],
        "sets": sets,
    }


def main() -> int:
    if not SOURCE_DIR.exists():
        print(f"源目录不存在：{SOURCE_DIR}\n先把 Gutenberg 的 .txt 下载进去（见 MANIFEST.gid）")
        return 1
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    failed = []
    for entry in MANIFEST:
        candidates = sorted(SOURCE_DIR.glob(f"{entry['gid']}*.txt"))
        if not candidates:
            print(f"缺少源文件：{entry['gid']}（{entry['en']}）——跳过")
            failed.append(entry["gid"])
            continue
        raw = candidates[0].read_text(encoding="utf-8", errors="ignore")
        pack = build_pack(entry, raw)
        out = OUTPUT_DIR / f"builtin_library_{entry['world']}.json"
        out.write_text(json.dumps(pack, ensure_ascii=False, sort_keys=True),
                       encoding="utf-8")
        world = pack["worlds"][0]
        print(f"✓ {entry['title']:<8} world={entry['world']} "
              f"页={len(world['stages']):>3} 句={sum(len(s['words']) for s in pack['sets']):>5} "
              f"→ {out.relative_to(ROOT)}")
    if failed:
        print(f"\n{len(failed)} 本缺源文件：{', '.join(failed)}")
        return 2
    print("\n全部生成。下一步：swift build && swift test，再到书房验收文库馆。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
