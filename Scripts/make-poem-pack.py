#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
make-poem-pack.py — 把古诗词数据源（poem_sources.py）切成键盘星球
「书房 · 诗词馆」内置小书群 builtin_poems.json（format:1），随应用分发。

设计对齐 App 现有管线（零引擎改动）：
  * 打字单元 = 一句诗的无声调拼音串（空格分音节），进输入侧（ASCII）；
  * translations[key] = 汉字原句，进提示侧（"看义打词"即"看汉字打拼音"）；
  * phonetics[key]   = 带调拼音，练习页按音标位展示；
  * 不带 sentences/sentenceCns —— 例句模式会把 sentence 当打字单元，
    诗词不能让人"打汉字"，缺字段时 App 自动隐藏该练习形式。

一本书太厚：按 体裁/学段 拆成 N 本小书（POEM_BOOKS），一本 = 一个 world。
拆书铁律：stage id 保持 14001 起的全量连续编号不动 —— 玩家进度
（stageStars）按 stageId 记账，拆书前背过的每一首在新书里原样有星；
只有 index 在各书内重排（章节序号展示用）。

用法：
    /tmp/venv-pinyin/bin/python Scripts/make-poem-pack.py           # 生成
    ... make-poem-pack.py --check                                   # 只校验
    ... make-poem-pack.py --dump                                    # 生成并打印全量拼音（人工校对用）
    ... make-poem-pack.py --resplit                                 # 只做拆书重排（不重算拼音，
                                                                      # 直接变换现有 builtin_poems.json）

依赖：pip install pypinyin（仓库约定用临时 venv，见脚本头部说明）。
"""

import json
import re
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPTS))

# --resplit 只做结构重排（不重算拼音），无需 pypinyin
if "--resplit" not in sys.argv:
    try:
        from pypinyin import pinyin, Style
    except ImportError:
        raise SystemExit("缺少依赖：请先 python3 -m venv /tmp/venv-pinyin && "
                         "/tmp/venv-pinyin/bin/pip install pypinyin，"
                         "再用 /tmp/venv-pinyin/bin/python 运行本脚本")

import poem_sources
import poem_tang300

OUT = SCRIPTS.parent / "Packages" / "TypeStarMac" / "Sources" / "TypeStarCore" / "BuiltinPacks" / "builtin_poems.json"
PHRASE_CACHE = SCRIPTS.parent / "build" / "poem-cache" / "large_pinyin.txt"

WORLD_ID = 14                      # 历史起点：第一本诗词小书沿用 14（原大部头书号）
STAGE_ID_BASE = WORLD_ID * 1000    # 14001 起
SET_PREFIX = "poem"
MAX_CLAUSE = 7                     # 断句后超过此长度的行再切（安全网，数据源已保证 ≤7）
MAX_UNITS_PER_LESSON = 6
SYLLABLE_RE = re.compile(r"^[a-z]+( [a-z]+)*$")

# 小书书目：体裁/学段 → 一本小书（一个 world）。顺序 = 原大书的分节顺序
# （课标三本在前，唐诗三百首按体裁）。world id 避开：主线 1-5、内置词汇 11-13、
# 内置文库 20-31、外部词包 61-104；诗词小书 = 14-19 + 32-35。
# colorHex 只上信息带（进度条/书卡点缀；封面统一宣纸线装），取分布均匀的源色相，
# App 端 vocabPalette 会统一钳成莫兰迪。
POEM_BOOKS = [
    # (genre, world_id, 书名, 副题前缀, colorHex)
    ("小学必背", 14, "小学必背诗词", "课标篇目", "#F9A825"),
    ("初中必背", 15, "初中必背诗词", "课标篇目", "#E53935"),
    ("高中必背", 16, "高中必背诗词", "课标篇目", "#8E24AA"),
    ("五言绝句", 17, "五言绝句", "唐诗三百首", "#43A047"),
    ("七言绝句", 18, "七言绝句", "唐诗三百首", "#00897B"),
    ("乐府", 19, "乐府", "唐诗三百首", "#AD1457"),
    ("五言律诗", 32, "五言律诗", "唐诗三百首", "#3949AB"),
    ("七言律诗", 33, "七言律诗", "唐诗三百首", "#5E35B1"),
    ("五言古诗", 34, "五言古诗", "唐诗三百首", "#795548"),
    ("七言古诗", 35, "七言古诗", "唐诗三百首", "#455A64"),
]
GENRE_TO_BOOK = {genre: (wid, name, prefix, color)
                 for genre, wid, name, prefix, color in POEM_BOOKS}

# 长句手工断句（唐三百乐府/歌行的 9-11 字句，安全网 5 字硬切会腰斩语义）。
# 键 = 原始长句，值 = 语义断句；各段须 ≤ MAX_CLAUSE，拼接须与原句全等（validate 把关）。
LINE_CURATION = {
    "君不见走马川行雪海边": ["君不见", "走马川行雪海边"],
    "君不见金粟堆前松柏里": ["君不见", "金粟堆前松柏里"],
    "君不见昔时燕家重郭隗": ["君不见", "昔时燕家重郭隗"],
    "君不见吴中张翰称达生": ["君不见", "吴中张翰称达生"],
    "君不见沙场征战苦": ["君不见", "沙场征战苦"],
    "云之君兮纷纷而来下": ["云之君兮", "纷纷而来下"],
    "安能摧眉折腰事权贵": ["安能摧眉", "折腰事权贵"],
    "以为封禅玉检明堂基": ["以为封禅玉检", "明堂基"],
    "然后天梯石栈相钩连": ["然后", "天梯石栈相钩连"],
    "上有六龙回日之高标": ["上有六龙", "回日之高标"],
    "下有冲波逆折之回川": ["下有冲波", "逆折之回川"],
    "嗟尔远道之人胡为乎来哉": ["嗟尔远道之人", "胡为乎来哉"],
}

# 多音字人工校正（pypinyin 默认读音在诗句语境下会错的）：
# phrase → {字: (无声调, 带调)}——按"字"映射，短语命中时短语内所有该字都替换
# （「朝朝马策」两朝都是 zhāo、「出塞入塞」两塞都是 sài），杜绝按偏移错位的隐患。
# 约定读音口径 = 现行统编教材：石径斜 xié、骑 qí、看 kàn、思 sī；古诗「还」通读 huán。
PHRASE_OVERRIDES = [
    # —— 还：回还义 huán（副词"依然"hái 走 pypinyin 默认，教材口径）——
    ("人未还", {"还": ("huan", "huán")}),         # 万里长征人未还
    ("照我还", {"还": ("huan", "huán")}),         # 明月何时照我还
    ("一日还", {"还": ("huan", "huán")}),         # 千里江陵一日还
    ("乍暖还寒", {"还": ("huan", "huán")}),       # 声声慢
    ("流者还", {"还": ("huan", "huán")}),         # 迁者追回流者还（归回）
    ("有人还", {"还": ("huan", "huán")}),         # 不见有人还
    ("且未还", {"还": ("huan", "huán")}),         # 词客哀时且未还
    ("去不还", {"还": ("huan", "huán")}),         # 大江茫茫去不还
    ("还丹", {"还": ("huan", "huán")}),           # 早服还丹（丹药专名）
    ("相与还", {"还": ("huan", "huán")}),         # 暮禽相与还（归）
    ("遂不还", {"还": ("huan", "huán")}),         # 及至成仙遂不还
    ("还家", {"还": ("huan", "huán")}),           # 竞引还家问都邑
    ("何时还", {"还": ("huan", "huán")}),         # 别君去兮何时还
    ("每醉还", {"还": ("huan", "huán")}),         # 相逢每醉还（归）
    ("还掩", {"还": ("huan", "huán")}),           # 还掩故园扉（回身）
    ("还祠庙", {"还": ("huan", "huán")}),         # 可怜后主还祠庙
    ("无还期", {"还": ("huan", "huán")}),         # 谈笑无还期
    ("独北还", {"还": ("huan", "huán")}),         # 时清独北还
    ("还来", {"还": ("huan", "huán")}),           # 还来就菊花（回再来，教材口径）
    ("孤棹还", {"还": ("huan", "huán")}),         # 天涯孤棹还
    ("还乡", {"还": ("huan", "huán")}),           # 青春作伴好还乡
    ("还寝", {"还": ("huan", "huán")}),           # 还寝梦佳期（回寝）
    # —— 泊（停泊 bó）——
    ("门泊", {"泊": ("bo", "bó")}),               # 门泊东吴万里船
    # —— 燕（燕鸟 yàn 默认不稳处钉死）——
    ("新燕", {"燕": ("yan", "yàn")}),             # 谁家新燕啄春泥
    # —— 长 zhǎng（生长义，防全局策略误伤）——
    ("草长莺飞", {"长": ("zhang", "zhǎng")}),     # 草长莺飞二月天（生长）
    # —— 重（层叠/再 chóng；器重 zhòng 由各项单独钉）——
    ("万重山", {"重": ("chong", "chóng")}),       # 轻舟已过万重山
    ("意万重", {"重": ("chong", "chóng")}),       # 欲作家书意万重
    ("数重山", {"重": ("chong", "chóng")}),       # 钟山只隔数重山
    ("三重茅", {"重": ("chong", "chóng")}),       # 卷我屋上三重茅
    ("山重水复", {"重": ("chong", "chóng")}),     # 游山西村
    ("九重", {"重": ("chong", "chóng")}),         # 九重城阙/九重谁省
    ("不重来", {"重": ("chong", "chóng")}),       # 穆王何事不重来
    ("百重泉", {"重": ("chong", "chóng")}),       # 树杪百重泉
    ("暗几重", {"重": ("chong", "chóng")}),       # 秋云暗几重
    ("又几重", {"重": ("chong", "chóng")}),       # 秋山又几重
    ("薄几重", {"重": ("chong", "chóng")}),       # 凤尾香罗薄几重
    ("一万重", {"重": ("chong", "chóng")}),       # 更隔蓬山一万重
    ("重帏", {"重": ("chong", "chóng")}),         # 重帏深下莫愁堂
    ("花影重", {"重": ("chong", "chóng")}),       # 日高花影重
    ("夜千重", {"重": ("chong", "chóng")}),       # 城阙夜千重
    ("岭树重遮", {"重": ("chong", "chóng")}),     # 岭树重遮千里目
    ("杯重把", {"重": ("chong", "chóng")}),       # 几时杯重把（再）
    ("重相见", {"重": ("chong", "chóng")}),       # 何当重相见
    ("重寄词", {"重": ("chong", "chóng")}),       # 临别殷勤重寄词
    ("重问", {"重": ("chong", "chóng")}),         # 岂宜重问后庭花
    ("阻重深", {"重": ("chong", "chóng")}),       # 奈何阻重深
    ("重郭隗", {"重": ("zhong", "zhòng")}),       # 昔时燕家重郭隗（器重）
    ("不重生男", {"重": ("zhong", "zhòng")}),     # 长恨歌：不重生男重生女（看重）
    # —— 行（行列 háng）——
    ("一行白鹭", {"行": ("hang", "háng")}),       # 绝句·杜甫
    ("太行", {"行": ("hang", "háng")}),           # 将登太行雪满山
    # —— 燕（燕地 yān；燕鸟 yàn 是默认）——
    ("都护在燕然", {"燕": ("yan", "yān")}),       # 使至塞上
    ("勒燕然", {"燕": ("yan", "yān")}),           # 何时返旆勒燕然
    ("寄燕然", {"燕": ("yan", "yān")}),           # 愿随春风寄燕然
    ("燕弓", {"燕": ("yan", "yān")}),             # 愿得燕弓射大将
    ("燕家", {"燕": ("yan", "yān")}),             # 昔时燕家重郭隗
    ("幽燕", {"燕": ("yan", "yān")}),             # 少小幽燕客
    ("燕草", {"燕": ("yan", "yān")}),             # 燕草如碧丝
    ("燕台", {"燕": ("yan", "yān")}),             # 燕台一望客心惊
    # —— 朝（清晨 zhāo；朝廷/朝代 cháo 是默认）——
    ("朝辞", {"朝": ("zhao", "zhāo")}),           # 朝辞白帝
    ("朝朝", {"朝": ("zhao", "zhāo")}),           # 朝朝马策/朝朝误妾期/朝朝空自归/圣主朝朝
    ("渭城朝雨", {"朝": ("zhao", "zhāo")}),       # 渭城朝雨浥轻尘（晨雨）
    ("明朝", {"朝": ("zhao", "zhāo")}),           # 明朝驿使/明朝散发/明朝挂帆/更有明朝恨
    ("朝如青丝", {"朝": ("zhao", "zhāo")}),       # 将进酒
    ("朝别黄鹤", {"朝": ("zhao", "zhāo")}),       # 庐山谣
    ("青山朝别", {"朝": ("zhao", "zhāo")}),       # 青山朝别暮还见
    ("朝闻游子", {"朝": ("zhao", "zhāo")}),       # 送魏万之京
    ("观朝槿", {"朝": ("zhao", "zhāo")}),         # 山中习静观朝槿（晨槿）
    ("朝为越溪女", {"朝": ("zhao", "zhāo"), "为": ("wei", "wéi")}),  # 西施咏
    ("事早朝", {"朝": ("chao", "cháo")}),         # 辜负香衾事早朝（朝廷，防朝朝误伤）
    ("一宿行人", {"宿": ("xiu", "xiǔ")}),         # 题金陵渡：一宿行人自可愁（一夜）
    # —— 似 / 泊（停泊 bó）——
    ("似剪", {"似": ("si", "sì")}),               # 二月春风似剪刀
    ("泊烟渚", {"泊": ("bo", "bó")}),             # 移舟泊烟渚
    ("夜泊", {"泊": ("bo", "bó")}),               # 夜泊秦淮/独树临江夜泊船
    ("羁泊", {"泊": ("bo", "bó")}),               # 羁泊欲穷年
    # —— 为（成为/作为 wéi；替/因为 wèi 是默认）——
    ("为异客", {"为": ("wei", "wéi")}),           # 独在异乡为异客
    ("亦为", {"为": ("wei", "wéi")}),             # 死亦为鬼雄
    ("且为乐", {"为": ("wei", "wéi")}),           # 烹羊宰牛且为乐
    ("为君妇", {"为": ("wei", "wéi")}),           # 十四为君妇
    ("乞为奴", {"为": ("wei", "wéi")}),           # 乞为奴
    ("今为羌笛", {"为": ("wei", "wéi")}),         # 今为羌笛出塞声（成为）
    ("自尔为佳节", {"为": ("wei", "wéi")}),       # 感遇
    ("若为容", {"为": ("wei", "wéi")}),           # 教妾若为容（如何扮）
    ("一为取龙城", {"为": ("wei", "wéi")}),       # 一为取龙城
    ("霓为衣", {"为": ("wei", "wéi")}),           # 霓为衣兮风为马
    ("风为马", {"为": ("wei", "wéi")}),
    ("好为", {"为": ("wei", "wéi")}),             # 好为庐山谣（爱作）
    ("久为簪组", {"为": ("wei", "wéi")}),         # 久为簪组累（被）
    ("聊为", {"为": ("wei", "wéi")}),             # 日暮聊为梁甫吟（姑且作）
    ("何为者", {"为": ("wei", "wéi")}),           # 夫子何为者（做）
    ("宜为辞", {"为": ("wei", "wéi")}),           # 汝从事愈宜为辞
    ("臣能为", {"为": ("wei", "wéi")}),           # 金石刻画臣能为
    ("为摩挲", {"为": ("wei", "wéi")}),           # 谁复著手为摩挲
    ("半为鬼", {"为": ("wei", "wéi")}),           # 访旧半为鬼（成为）
    ("一为别", {"为": ("wei", "wéi")}),           # 此地一为别
    ("为客", {"为": ("wei", "wéi")}),             # 少孤为客早/江汉曾为客（作客）
    ("为庶为", {"为": ("wei", "wéi")}),           # 于今为庶为清门
    ("难为用", {"为": ("wei", "wéi")}),           # 材大难为用（被用）
    ("竹为觱篥", {"为": ("wei", "wéi")}),         # 南山截竹为觱篥（做成）
    ("川为静", {"为": ("wei", "wéi")}),           # 川为静其波（变得）
    ("愿为", {"为": ("wei", "wéi")}),             # 愿为连理枝/愿为持竿叟
    ("山为樽", {"为": ("wei", "wéi")}),           # 石鱼湖上醉歌
    ("水为沼", {"为": ("wei", "wéi")}),
    ("此为别", {"为": ("wei", "wéi")}),           # 今朝此为别
    ("为我吹", {"为": ("wei", "wèi")}),           # 凉州胡人为我吹（替，钉防误同前一挥）
    ("幼为长所育", {"为": ("wei", "wéi"), "长": ("zhang", "zhǎng")}),  # 被+长姐
    # —— 教（使令 jiāo；职务/教授 jiào 是默认）——
    ("不教", {"教": ("jiao", "jiāo")}),           # 不教胡马度阴山
    ("莫教", {"教": ("jiao", "jiāo")}),           # 莫教枝上啼
    ("悔教", {"教": ("jiao", "jiāo")}),           # 悔教夫婿觅封侯
    ("教吹箫", {"教": ("jiao", "jiāo")}),         # 玉人何处教吹箫
    ("更教", {"教": ("jiao", "jiāo")}),           # 更教明月照流黄
    ("亲教舞", {"教": ("jiao", "jiāo")}),         # 自怜碧玉亲教舞
    ("谁教", {"教": ("jiao", "jiāo")}),           # 月露谁教桂叶香
    ("教妾", {"教": ("jiao", "jiāo")}),           # 教妾若为容
    ("但教", {"教": ("jiao", "jiāo")}),           # 但教心似金钿坚
    ("转教", {"教": ("jiao", "jiāo")}),           # 转教小玉报双成
    ("遂教", {"教": ("jiao", "jiāo")}),           # 遂教方士殷勤觅
    # —— 塞（边塞 sài；堵塞 sè；多音 sāi 是 pypinyin 对「塞下」误判）——
    ("汉塞", {"塞": ("sai", "sài")}),             # 征蓬出汉塞
    ("秦塞", {"塞": ("sai", "sài")}),             # 不与秦塞通人烟
    ("冰塞川", {"塞": ("se", "sè")}),             # 欲渡黄河冰塞川
    ("出塞入塞", {"塞": ("sai", "sài")}),         # 出塞入塞寒
    ("塞草", {"塞": ("sai", "sài")}),             # 大漠穷秋塞草腓/陇上羊归塞草烟
    ("楚塞", {"塞": ("sai", "sài")}),             # 楚塞三湘接
    ("归塞尽", {"塞": ("sai", "sài")}),           # 几行归塞尽
    ("虏塞", {"塞": ("sai", "sài")}),             # 虏塞兵气连云屯
    # —— 属（劝酒/正值 zhǔ）——
    ("属客", {"属": ("zhu", "zhǔ")}),             # 举酒属客
    ("君属秋夜", {"属": ("zhu", "zhǔ")}),         # 怀君属秋夜
    ("相属君", {"属": ("zhu", "zhǔ")}),           # 一杯相属君当歌
    # —— 没（没入/隐没 mò）——
    ("没马蹄", {"没": ("mo", "mò")}),             # 浅草才能没马蹄
    ("没在石", {"没": ("mo", "mò")}),             # 没在石棱中
    ("日未没", {"没": ("mo", "mò")}),             # 平沙日未没
    ("苍苔没", {"没": ("mo", "mò")}),             # 谢公行处苍苔没
    ("没全师", {"没": ("mo", "mò")}),             # 城下没全师
    ("飞鸟没", {"没": ("mo", "mò")}),             # 飞鸟没何处
    # —— 干（干竭/冲犯 gān；树枝 gàn、人名韩干 gàn 是默认）——
    ("泪不干", {"干": ("gan", "gān")}),           # 双袖龙钟泪不干
    ("干云霄", {"干": ("gan", "gān")}),           # 哭声直上干云霄
    ("露未干", {"干": ("gan", "gān")}),           # 柳拂旌旗露未干
    ("泪始干", {"干": ("gan", "gān")}),           # 蜡炬成灰泪始干
    ("泪痕干", {"干": ("gan", "gān")}),           # 双照泪痕干
    ("长干里", {"长": ("chang", "cháng"), "干": ("gan", "gān")}),  # 长干里（地名）
    ("长干人", {"长": ("chang", "cháng"), "干": ("gan", "gān")}),
    ("干戈", {"干": ("gan", "gān")}),             # 干戈（兵器）
    ("阑干", {"干": ("gan", "gān")}),             # 北斗阑干/玉容寂寞泪阑干
    # —— 相（宰相 xiàng；相互 xiāng 是默认）——
    ("丞相", {"相": ("xiang", "xiàng")}),         # 丞相祠堂/慎莫近前丞相嗔
    ("将相", {"相": ("xiang", "xiàng")}),         # 侯王将相望久绝
    ("穷殊相", {"相": ("xiang", "xiàng")}),       # 亦能画马穷殊相（相貌）
    ("良相", {"相": ("xiang", "xiàng")}),         # 良相头上进贤冠
    ("得相能开国", {"相": ("xiang", "xiàng")}),   # 蜀先主庙
    ("圣相", {"相": ("xiang", "xiàng")}),         # 呜呼圣王及圣相
    ("相相曰度", {"相": ("xiang", "xiàng")}),     # 帝得圣相相曰度（两相）
    ("亚相", {"相": ("xiang", "xiàng")}),         # 亚相勤王甘苦辛
    ("长相忆", {"长": ("chang", "cháng"), "相": ("xiang", "xiāng")}),  # 明我长相忆
    # —— 数（点数/称道 shǔ；屡次 shuò；几/命数 shù 是默认）——
    ("肯数", {"数": ("shu", "shǔ")}),             # 肯数邺下黄须儿
    ("数花朵", {"数": ("shu", "shǔ")}),           # 行到中庭数花朵
    ("载数骆驼", {"数": ("shu", "shǔ")}),         # 十鼓只载数骆驼
    ("独数", {"数": ("shu", "shǔ")}),             # 神妙独数江都王
    ("承恩数上", {"数": ("shuo", "shuò")}),       # 承恩数上南薰殿（屡次）
    ("数问", {"数": ("shuo", "shuò")}),           # 数问夜如何（屡次）
    # —— 曲（歌曲 qǔ；弯曲 qū 是默认）——
    ("歌一曲", {"曲": ("qu", "qǔ")}),             # 与君歌一曲
    ("声一曲", {"曲": ("qu", "qǔ")}),             # 美酒一杯声一曲
    ("阳春一曲", {"曲": ("qu", "qǔ")}),           # 阳春一曲和皆难
    ("此曲", {"曲": ("qu", "qǔ")}),               # 此曲有意无人传/妙舞此曲
    ("理曲", {"曲": ("qu", "qǔ")}),               # 戏罢曾无理曲时
    ("曲江曲", {"曲": ("qu", "qǔ")}),             # 春日潜行曲江曲（曲江地名；尾曲弯曲默认）
    ("曲尽", {"曲": ("qu", "qǔ")}),               # 曲尽河星稀（曲终）
    ("汉地曲", {"曲": ("qu", "qǔ")}),             # 流传汉地曲转奇
    ("管曲复", {"曲": ("qu", "qǔ")}),             # 玳筵急管曲复终
    ("羽衣曲", {"曲": ("qu", "qǔ")}),             # 惊破霓裳羽衣曲
    ("恨曲中", {"曲": ("qu", "qǔ")}),             # 分明怨恨曲中论（曲中）
    # —— 兴（兴致 xìng；兴起 xīng 是默认）——
    ("兴来", {"兴": ("xing", "xìng")}),           # 兴来每独往
    ("乘兴", {"兴": ("xing", "xìng")}),           # 乘兴南游不戒严
    ("兴是清秋发", {"兴": ("xing", "xìng")}),     # 兴是清秋发
    ("逸兴", {"兴": ("xing", "xìng")}),           # 俱怀逸兴壮思飞
    ("兴尽", {"兴": ("xing", "xìng")}),           # 兴尽方下山
    ("兴因庐山", {"兴": ("xing", "xìng")}),       # 兴因庐山发
    # —— 省（察看 xǐng；宫禁 shěng 是默认）——
    ("谁省", {"省": ("xing", "xǐng")}),           # 九重谁省谏书函
    ("省识", {"省": ("xing", "xǐng")}),           # 画图省识春风面
    # —— 载（年 zǎi；装载 zài 是默认）——
    ("千载", {"载": ("zai", "zǎi")}),             # 白云千载/千载琵琶/千载名
    ("三十载", {"载": ("zai", "zǎi")}),           # 将军得名三十载
    ("五十载", {"载": ("zai", "zǎi")}),           # 淮西有贼五十载
    # —— 长 zhǎng（「长 cháng」走全局策略，此处只钉真 zhǎng）——
    ("长者虽有问", {"长": ("zhang", "zhǎng")}),   # 长者
    ("生长明妃", {"长": ("zhang", "zhǎng")}),     # 生长明妃尚有村
    ("长大一相逢", {"长": ("zhang", "zhǎng")}),   # 长大一相逢
    ("初长成", {"长": ("zhang", "zhǎng")}),       # 杨家有女初长成
    ("为长所育", {"长": ("zhang", "zhǎng")}),     # 幼为长所育（长姐；为已单列）
    # —— 其它专名/古音（保留既有结论）——
    ("会稽", {"会": ("kuai", "kuài"), "稽": ("ji", "jī")}),   # 兰亭集序
    ("阿房", {"阿": ("e", "ē"), "房": ("pang", "páng")}),     # 阿房宫
    ("浓抹", {"抹": ("mo", "mǒ")}),               # 淡妆浓抹
    ("一水间", {"间": ("jian", "jiān")}),         # 京口瓜洲一水间（之间）
    ("风正一帆悬", {"正": ("zheng", "zhèng")}),   # 风正 = 风顺
    ("儿童散学", {"散": ("san", "sàn")}),         # 放学
    ("风簸", {"簸": ("bo", "bǒ")}),               # 浪淘风簸（颠簸）
    ("坚劲", {"劲": ("jing", "jìng")}),           # 千磨万击还坚劲
    ("噫吁嚱", {"吁": ("xu", "xū")}),             # 蜀道难叹词
    ("孟陬", {"陬": ("zou", "zōu")}),             # 正月
    ("少长咸集", {"少": ("shao", "shào"), "长": ("zhang", "zhǎng")}),  # 兰亭集序
    ("石径斜", {"斜": ("xie", "xié")}),           # 教材统读 xié（显式钉死）
    ("将进酒", {"将": ("qiang", "qiāng")}),       # 将进酒，杯莫停（请）
    ("瀚海", {"瀚": ("han", "hàn")}),             # 瀚海阑干百丈冰
    ("落魄", {"魄": ("tuo", "tuò")}),             # 落魄江南载酒行
    ("荷笠", {"荷": ("he", "hè")}),               # 荷笠带斜阳（背负）
    ("一觉扬州梦", {"觉": ("jiao", "jiào")}),     # 十年一觉扬州梦（睡醒）
]

# 全局单字策略：应用在短语纠错之前（短语可推翻）。
# 「长」古诗中 90%+ 为 cháng，真 zhǎng（生长/长者/长大/初长成/草长莺飞）走短语钉子。
# 「还」不走全局：回还义 huán、副词"依然"义 hái（教材口径），全走短语钉子。
CHAR_POLICY = {
    "长": ("chang", "cháng"),
}


def load_large_phrases() -> None:
    """可选：加载 phrase-pinyin-data large（41 万词组）增强词组级消歧。
    默认不加载——pypinyin 已内置标准版 4.7 万词组；大词典偏现代汉语，
    对古诗文的净收益需回归验证后再开（--large-phrases）。"""
    from pypinyin import load_phrases_dict
    from pypinyin.contrib.tone_convert import to_tone
    phrases: dict[str, list[list[str]]] = {}
    for line in PHRASE_CACHE.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        word, _, pys = line.partition(":")
        parts = pys.split()
        if word and parts:
            phrases[word] = [[to_tone(p)] for p in parts]
    load_phrases_dict(phrases)
    print(f"[poem] 已加载大词典 {len(phrases)} 词组")


# 分组标签：47 首课标诗按学段，唐三百新增按体裁（fetch-tang300 的 grade 即体裁序）
SCHOOL_GENRES = [(6, "小学必背"), (9, "初中必背"), (12, "高中必背")]
TANG300_GENRES = {5: "五言绝句", 6: "七言绝句", 7: "乐府", 8: "五言律诗",
                  9: "七言律诗", 10: "五言古诗", 11: "七言古诗"}


def genre_label(grade: int, is_tang300: bool) -> str:
    if is_tang300:
        return TANG300_GENRES.get(grade, "名篇")
    for bound, label in SCHOOL_GENRES:
        if grade <= bound:
            return label
    return "名篇"


def merged_poems() -> list[tuple[int, str, str, list[str], str]]:
    """47 首课标诗（原序原断句，stage id 不动）+ 唐三百新增，附原文校验文本。"""
    records = []
    for grade, title, author, clauses in poem_sources.POEMS:
        orig = poem_sources.ORIG_TEXT.get(title)
        if orig is None:
            raise SystemExit(f"poem_sources 缺 ORIG_TEXT: {title}")
        records.append((grade, title, author, clauses, orig))
    for grade, title, author, clauses in poem_tang300.POEMS_300:
        orig = poem_tang300.ORIG_300.get(f"{title}·{author}")
        if orig is None:
            raise SystemExit(f"poem_tang300 缺 ORIG_300: {title}·{author}")
        records.append((grade, title, author, clauses, orig))
    keys = [(t, a) for _, t, a, _, _ in records]
    if len(set(keys)) != len(keys):
        dupes = [k for k in keys if keys.count(k) > 1]
        raise SystemExit(f"(篇名,作者) 重复，stage 无法区分: {sorted(set(dupes))[:5]}")
    return records


def line_pinyin(clause: str) -> list[tuple[str, str]]:
    """一行的逐字 (无声调, 带调) 拼音：全局单字策略 → 短语纠错（短语可推翻策略）。"""
    plain = [p[0] for p in pinyin(clause, style=Style.NORMAL, errors="raise")]
    toned = [p[0] for p in pinyin(clause, style=Style.TONE, errors="raise")]
    for i, ch in enumerate(clause):
        if ch in CHAR_POLICY:
            plain[i], toned[i] = CHAR_POLICY[ch]
    for phrase, fixes in PHRASE_OVERRIDES:
        start = 0
        while True:
            idx = clause.find(phrase, start)
            if idx < 0:
                break
            for i, ch in enumerate(phrase):
                if ch in fixes:
                    if clause[idx + i] != ch:
                        raise SystemExit(f"override 字错位: {phrase}[{i}]≠{clause[idx + i]}")
                    plain[idx + i], toned[idx + i] = fixes[ch]
                    OVERRIDE_HITS[phrase] += 1
            start = idx + len(phrase)
    return list(zip(plain, toned))


OVERRIDE_HITS = defaultdict(int)


def split_clause(clause: str) -> list[str]:
    """手工断句优先（长句语义切分）；≤7 字整句成单元；
    8 字 4+4；更长按 5 字切、尾巴 ≤2 并回前块（安全网）。"""
    if clause in LINE_CURATION:
        curated = LINE_CURATION[clause]
        if "".join(curated) != clause or any(len(c) > MAX_CLAUSE for c in curated):
            raise SystemExit(f"LINE_CURATION 非法: {clause} → {curated}")
        return curated
    n = len(clause)
    if n <= MAX_CLAUSE:
        return [clause]
    if n == 8:
        return [clause[:4], clause[4:]]
    chunks = [clause[i:i + 5] for i in range(0, n, 5)]
    if len(chunks[-1]) <= 2:
        chunks[-2] += chunks.pop()
    return chunks


def build_units(clauses: list[str]) -> list[dict]:
    """一行 → 一个或多个打字单元 {text, pinyin, toned}。"""
    units = []
    for clause in clauses:
        for chunk in split_clause(clause):
            py = line_pinyin(chunk)
            units.append({
                "text": chunk,
                "pinyin": " ".join(p for p, _ in py),
                "toned": " ".join(t for _, t in py),
            })
    return units


def validate(poems, units_by_poem):
    """poems: (grade, title, author, clauses, orig) 五元组列表。"""
    problems = []
    if any("沁园春" in title for _, title, _, _, _ in poems):
        problems.append("版权期内作品混入（沁园春·雪）")

    for grade, title, author, clauses, orig in poems:
        # 转录校验：断句只允许改换行，不允许增删改字
        if sorted("".join(clauses)) != sorted(orig.replace("\n", "")):
            problems.append(f"[{title}·{author}] 断句与选本原文不一致（字符集不符）")
        # 单元合法性
        for u in units_by_poem[(title, author)]:
            if not u["text"]:
                problems.append(f"[{title}] 空单元")
            if len(u["text"]) > MAX_CLAUSE:
                problems.append(f"[{title}] 单元过长: {u['text']}")
            if not SYLLABLE_RE.match(u["pinyin"]):
                problems.append(f"[{title}] 拼音不合法: {u['pinyin']!r} ({u['text']})")
            if len(u["pinyin"].split()) != len(u["text"]):
                problems.append(f"[{title}] 拼音音节数与字数不符: {u['text']} → {u['pinyin']}")

    # 同拼音键不同汉字 = 提示侧会张冠李戴，必须整包失败
    seen: dict[str, str] = {}
    for _grade, title, author, _clauses, _orig in poems:
        for u in units_by_poem[(title, author)]:
            prev = seen.setdefault(u["pinyin"], u["text"])
            if prev != u["text"]:
                problems.append(f"拼音键冲突: {u['pinyin']} → {prev} vs {u['text']}")

    stage_ids = [STAGE_ID_BASE + i + 1 for i in range(len(poems))]
    if len(set(stage_ids)) != len(stage_ids):
        problems.append("stage id 重复")
    return problems


def split_worlds(stages: list[dict], units_by_stage_id: dict[int, int]) -> list[dict]:
    """大书 stages（已带 genre 与全量 stage id）→ N 本小书 world。

    铁律：stage id / lessons / sets 引用原样搬运（玩家进度按 stageId 记账）；
    index 书内重排；requires 书内重组（首首免前置，其余链前一首）。
    units_by_stage_id: stage id → 该诗句数（副题句数用它累加）。
    """
    missing = [s["id"] for s in stages if s["id"] not in units_by_stage_id]
    if missing:
        raise SystemExit(f"句数表缺 stage: {missing[:5]}")
    unknown = {s["genre"] for s in stages} - set(GENRE_TO_BOOK)
    if unknown:
        raise SystemExit(f"POEM_BOOKS 未覆盖的 genre: {sorted(unknown)}")

    worlds = []
    for genre, wid, name, prefix, color in POEM_BOOKS:
        book_stages = [dict(s) for s in stages if s["genre"] == genre]
        if not book_stages:
            continue
        for i, s in enumerate(book_stages):
            s["index"] = i + 1
            # 拆书后链只在书内：每本第一首免前置（可从任意小书进入），书内保持顺序
            s["requires"] = [] if i == 0 else [book_stages[i - 1]["id"]]
        n_units = sum(units_by_stage_id[s["id"]] for s in book_stages)
        worlds.append({
            "id": wid,
            "name": name,
            "subtitle": f"{prefix} · {len(book_stages)} 首 · {n_units} 句",
            "colorHex": color,
            "hidden": True,
            "category": "poem",
            "goalDefaults": {"accuracy": 0.85, "cpm1": 8, "cpm2": 16, "cpmMax": 32},
            "stages": book_stages,
        })
    covered = sum(len(w["stages"]) for w in worlds)
    if covered != len(stages):
        raise SystemExit(f"拆书丢诗: {covered} vs {len(stages)}")
    return worlds


def build_pack(poems, units_by_poem) -> dict:
    sets, translations, phonetics = [], {}, {}
    stages = []
    for i, (grade, title, author, clauses, _orig) in enumerate(poems):
        stage_id = STAGE_ID_BASE + i + 1
        units = units_by_poem[(title, author)]
        for u in units:
            translations[u["pinyin"]] = u["text"]
            phonetics[u["pinyin"]] = u["toned"]

        groups = [units[i:i + MAX_UNITS_PER_LESSON]
                  for i in range(0, len(units), MAX_UNITS_PER_LESSON)]
        lessons = []
        for gi, group in enumerate(groups):
            part = chr(ord("A") + gi)
            set_id = f"{SET_PREFIX}_{stage_id}{part.lower()}"
            sets.append({"id": set_id, "words": [u["pinyin"] for u in group]})
            label = f"跟练 {part}" if len(groups) > 1 else "全诗跟练"
            lessons.append({
                "id": f"poem_{stage_id}-p{gi + 1}",
                "title": f"{label}（{len(group)} 句）",
                "game": "plain",
                "content": {"wordSet": {"id": set_id, "count": len(group)}},
            })
        full_set = f"{SET_PREFIX}_stage_{stage_id}"
        sets.append({"id": full_set, "words": [u["pinyin"] for u in units]})
        lessons.append({
            "id": f"poem_{stage_id}-review",
            "title": f"巩固（全诗 {min(len(units), 10)} 句）",
            "game": "plain",
            "content": {"wordSet": {"id": full_set, "count": min(len(units), 10)}},
        })

        is_tang300 = i >= len(poem_sources.POEMS)
        genre = genre_label(grade, is_tang300)
        stages.append({
            "id": stage_id,
            "index": i + 1,
            "x": 0.1 + (i % 5) * 0.2,
            "y": 0.5,
            "title": f"{title} · {author}",
            "genre": genre,
            # 原大书的分组解锁链（拆书时 split_worlds 会按书内重组）
            "requires": [],
            "lessons": lessons,
        })

    pack = {
        "format": 1,
        "name": "古诗词经典",
        "source": "键盘星球内置词书",
        "note": "诗文为公有领域古典作品（作者卒年均远超著作权保护期；"
                "版权期内近代作品已剔除）。小学必背 47 首为本仓库人工校订断句；"
                "《唐诗三百首》部分文本取自 chinese-poetry 项目（MIT License，"
                "github.com/chinese-poetry/chinese-poetry），经繁转简与重新断句。"
                "打字单元为无声调拼音串，释义为汉字原句，带调拼音存音标位；"
                "拼音标注与课程编排为本仓库原创。按体裁/学段拆为 "
                f"{len(POEM_BOOKS)} 本小书，stage id 沿用大书全量编号（进度不迁移也不断档）。",
        "generatedAt": time.strftime("%Y-%m-%d"),
        "worlds": split_worlds(
            stages,
            {s["id"]: len(units_by_poem[(poems[i][1], poems[i][2])])
             for i, s in enumerate(stages)}),
        "sets": sets,
        "translations": translations,
        "phonetics": phonetics,
    }
    return pack


def resplit_pack(pack: dict) -> dict:
    """--resplit：直接变换现有 builtin_poems.json（不重算拼音）。

    句数从每首的整诗词表 poem_stage_<id> 取（words 长度 = 该诗句数），
    sets/translations/phonetics 逐字节保留 —— 重算拼音有校对漂移风险，
    拆书只动 worlds 的分组结构。
    """
    stage_ids = [s["id"] for w in pack.get("worlds", []) for s in w.get("stages", [])]
    if len(set(stage_ids)) != len(stage_ids):
        raise SystemExit("现有包 stage id 重复")
    set_sizes = {s["id"]: len(s["words"]) for s in pack.get("sets", [])}
    all_stages = [s for w in pack.get("worlds", []) for s in w.get("stages", [])]
    # 原大书按 id 升序即原分节顺序；句数表缺整诗词表 = 数据形态变了，停下人工看
    units_by_stage_id = {}
    for s in all_stages:
        full = f"{SET_PREFIX}_stage_{s['id']}"
        if full not in set_sizes:
            raise SystemExit(f"缺整诗词表 {full}，--resplit 无法推导句数")
        units_by_stage_id[s["id"]] = set_sizes[full]
    pack["worlds"] = split_worlds(all_stages, units_by_stage_id)
    pack["generatedAt"] = time.strftime("%Y-%m-%d")
    return pack


def main() -> None:
    check_only = "--check" in sys.argv
    dump = "--dump" in sys.argv
    resplit = "--resplit" in sys.argv
    if resplit:
        # 拆书重排：不碰拼音（sets/translations/phonetics 逐字节保留），
        # 也不需要 pypinyin——现有包在手即可变换
        pack = json.loads(OUT.read_text(encoding="utf-8"))
        stage_ids_before = sorted(s["id"] for w in pack["worlds"] for s in w["stages"])
        pack = resplit_pack(pack)
        stage_ids_after = sorted(s["id"] for w in pack["worlds"] for s in w["stages"])
        if stage_ids_before != stage_ids_after:
            raise SystemExit("!! 拆书改变了 stage id 集合（会丢玩家进度），中止")
        OUT.write_text(json.dumps(pack, ensure_ascii=False, indent=1), encoding="utf-8")
        for w in pack["worlds"]:
            print(f"[poem] world {w['id']:>3} 《{w['name']}》 {w['subtitle']}")
        print(f"    → {OUT.relative_to(SCRIPTS.parent)}（{OUT.stat().st_size // 1024} KB）")
        print("✅ 诗词小书群重排完毕（stage id 全量保留，进度不断档）。")
        return
    if "--large-phrases" in sys.argv:
        load_large_phrases()
    poems = merged_poems()

    units_by_poem = {(title, author): build_units(clauses)
                     for _, title, author, clauses, _orig in poems}
    problems = validate(poems, units_by_poem)

    unused = [phrase for phrase, _fixes in PHRASE_OVERRIDES if OVERRIDE_HITS[phrase] == 0]
    if unused:
        print(f"[poem] ⚠️ 未命中纠错项 {len(unused)} 条（疑似笔误或诗已移出）: "
              + "、".join(unused[:12]))

    n_units = sum(len(v) for v in units_by_poem.values())
    print(f"[poem] 古诗词经典: {len(poems)} 首 / {n_units} 句 · "
          f"{len(POEM_BOOKS)} 本小书 · stage {STAGE_ID_BASE + 1} 起")
    if problems:
        for p in problems[:20]:
            print("  !!", p)
        raise SystemExit(f"!! 校验失败，共 {len(problems)} 处")
    if dump:
        for _, title, author, _, _orig in poems:
            print(f"—— {title} · {author}")
            for u in units_by_poem[(title, author)]:
                print(f"   {u['text']}  →  {u['pinyin']}  ({u['toned']})")
    if check_only:
        print("✅ 校验通过")
        return

    pack = build_pack(poems, units_by_poem)
    OUT.write_text(json.dumps(pack, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"    → {OUT.relative_to(SCRIPTS.parent)}（{OUT.stat().st_size // 1024} KB）")
    print("✅ 诗词包生成完毕。swift build 后词书馆新增《古诗词经典》。")


if __name__ == "__main__":
    main()
