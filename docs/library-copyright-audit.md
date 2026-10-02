# 文库馆版权核查表

> 文库馆（整本书打字）内置书的版权证据链。红线见 `docs/typelit-integration-plan.md` §3：
> 只收 Project Gutenberg 明确标记美国公版的作品；每本书记录 作者卒年/初版年/来源/判定依据；
> **每次发版前逐本复核一遍**（Gutenberg 偶尔换源文本，需确认仍是同一公版版本）。
> 文本来源脚本：`Scripts/import-library.py`（源文件缓存在 `Scripts/library_source/`，不进 git）。

## 首发内置 12 本（2026-09-30 核查）

| 世界 id | 书名 | Gutenberg | 初版 | 作者卒年 | 判定依据 | 译者/版本注意 |
|---|---|---|---|---|---|---|
| 20 | 爱丽丝梦游仙境 | [ebooks/11](https://www.gutenberg.org/ebooks/11) | 1865 | Lewis Carroll，1898 | 出版早于 1929，美英均公版 | Millennium Fulcrum Edition 3.0（Gutenberg 公版排版本） |
| 21 | 爱丽丝镜中奇遇 | [ebooks/12](https://www.gutenberg.org/ebooks/12) | 1871 | Lewis Carroll，1898 | 同上 | 同上 |
| 22 | 彼得·潘 | [ebooks/16](https://www.gutenberg.org/ebooks/16) | 1911 | J. M. Barrie，1937 | 1911 出版 + 卒年 1937 < 1941（美国 95 年线内出版，Gutenberg 标记 US PD） | 注意：英国特殊立法（Great Ormond Street 医院永久版税权）仅限英国内施行的表演权，美国文本分发不受影响；MAS 美区分发安全 |
| 23 | 绿野仙踪 | [ebooks/55](https://www.gutenberg.org/ebooks/55) | 1900 | L. Frank Baum，1919 | 出版早于 1929 | Gutenberg 公版排版本 |
| 24 | 秘密花园 | [ebooks/113](https://www.gutenberg.org/ebooks/113) | 1911 | F. H. Burnett，1924 | 1911 出版（< 1929） | Gutenberg 公版排版本 |
| 25 | 柳林风声 | [ebooks/289](https://www.gutenberg.org/ebooks/289) | 1908 | Kenneth Grahame，1932 | 出版早于 1929 | 同上 |
| 26 | 金银岛 | [ebooks/120](https://www.gutenberg.org/ebooks/120) | 1883 | R. L. Stevenson，1894 | 同上 | 同上 |
| 27 | 格林童话精选 | [ebooks/2591](https://www.gutenberg.org/ebooks/2591) | 英译 1823–1886 | Grimm 兄弟（1859/1863）、英译者 Edgar Taylor（1852）等 | 译本与原文均远早于 1929 | 这是安全关键点：中文版格林童话译本多有版权，**本 app 只收英译本** |
| 28 | 傲慢与偏见 | [ebooks/1342](https://www.gutenberg.org/ebooks/1342) | 1813 | Jane Austen，1817 | 同上 | 该 Gutenberg 版含 George Saintsbury 前言（1904 出版，Saintsbury 卒于 1933，美国公版） |
| 29 | 双城记 | [ebooks/98](https://www.gutenberg.org/ebooks/98) | 1859 | Charles Dickens，1870 | 同上 | — |
| 30 | 福尔摩斯探案集 | [ebooks/1661](https://www.gutenberg.org/ebooks/1661) | 1892（12 短篇） | A. Conan Doyle，1930 | 出版早于 1929（本集 12 篇全部 < 1929；注意柯南·道尔后期短篇在美国拖到 2023 年才全部公版，**不要混入**） | — |
| 31 | 弗兰肯斯坦 | [ebooks/84](https://www.gutenberg.org/ebooks/84) | 1818 | Mary Shelley，1851 | 同上 | 1831 修订版（Gutenberg #84 所用）同样公版 |

## 复核流程（每次发版前）

1. 打开每本书的 Gutenberg 页面，确认「Copyright」栏仍为 Public Domain in the USA；
2. 核对源文件头部声明（`Scripts/library_source/<gid>.txt` 前几十行）与本地缓存版本；
3. 若 Gutenberg 换了源文本（排版本升级），重新跑 `python3 Scripts/import-library.py`
   并抽查首页首句（管线有守卫，标题页/插图块会被剥掉）；
4. 新增书目：先在此表登记证据链，再跑管线生成 `builtin_library_<world>.json`。

## 明确不收的书（反面清单）

| 书 | 原因 |
|---|---|
| 1984 / 动物农场（Orwell） | 美国版权至 2044/2040（TypeLit 书单里的反面教材） |
| 太阳照常升起（Hemingway） | 需逐版核查，收益低风险高 |
| 任何中文译本的外国作品 | 译本本身有版权（除非译者卒年 +50 已过且能证明美国公版，成本过高） |
| 朱自清 / 老舍 / 闻一多等近现代中文作家 | URAA 在美国恢复版权（卒年 +50 晚于 1996），中国公版 ≠ 美国公版 |
| 柯南·道尔 1923 年后的福尔摩斯短篇 | 美国版权拖到 2023 年才全部到期，本集只收 1892 年 12 篇 |

## 用户导入文本的边界

「设置 → 文库 → 导入整本文本」是本地工具：文本只落在本机
`~/Library/Application Support/TypeStarMac/LibraryPacks/`，不随应用分发、不上传。
应用侧界面已提示「请自行确认文本可自由使用」——与外部词包（VocabPacks）同一隐私与版权口径。
