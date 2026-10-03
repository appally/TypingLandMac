# 文库馆真实书封（Resources/BookCovers）

文学馆 20 本公版名著使用**初版真实封面/扉页书影**，随应用内置分发。
运行时零网络请求；`BookCoverAssets` 按 world id 加载 `cover_lib<id>.jpg`，
缺图回落程序化布面装帧（`BookCoverArt`）。

## 版权立场

全部图片为 **1929 年前在美国出版的二维作品的忠实复制品**，作品本体与
复制品均属公有领域（Wikimedia Commons 逐张标注 Public domain；Internet
Archive 扫描件同 Gutenberg 文本同一批公版馆藏）。与 `builtin_library_*.json`
的 `license_note`（正文版权依据）分开记账：正文管文字，本清单管书封图。

各版本说明：1813《傲慢与偏见》与 1847 两部勃朗特、1818《弗兰肯斯坦》的
真初版为**无字素布装帧**（书名只在书脊），故 P&P 用 1894 孔雀版装帧、
勃朗特/雪莱三本用初版扉页书影（带化名署名，信息面更完整）；其余均为
初版（或同版装帧的早期印次）封面。

## 清单（world id ↔ 图源）

| id | 书名 | 图内容 | 来源 | 许可 |
|----|------|--------|------|------|
| 20 | 爱丽丝梦游仙境 | 1865 初版封面（Tenniel 压花） | [Commons](https://commons.wikimedia.org/wiki/File:Alice%27s_Adventures_in_Wonderland_cover_(1865).jpg) | PD |
| 21 | 爱丽丝镜中奇遇 | 1872 初版布面装帧 | [IA](https://archive.org/details/carroll-1872-through-the-looking-glass) | PD |
| 22 | 彼得·潘 | 1911 初版封面（F. Bedford 画） | [Commons](https://commons.wikimedia.org/wiki/File:Peter_and_Wendy_(1911),_cover.jpg) | PD |
| 23 | 绿野仙踪 | 1900 初版封面（W.W. Denslow 画） | [Commons](https://commons.wikimedia.org/wiki/File:The_Wonderful_Wizard_of_Oz_first_edition_cover.jpg) | PD |
| 24 | 秘密花园 | 1911 初版封面（Houghton 馆藏扫描） | [Commons](https://commons.wikimedia.org/wiki/File:Houghton_AC85_B9345_911s_-_Secret_Garden,_1911_-_cover.jpg) | PD |
| 25 | 柳林风声 | 1908 初版封面（G. Robertson 画） | [Commons](https://commons.wikimedia.org/wiki/File:The_Wind_in_the_Willows_cover.jpg) | PD |
| 26 | 金银岛 | Cassell 1886 布面装帧 | [IA](https://archive.org/details/treasureislandstev) | PD |
| 27 | 格林童话精选 | 1914 图画纸面封面 | [IA](https://archive.org/details/grimmsfairytales00grim_1) | PD |
| 28 | 傲慢与偏见 | 1894 孔雀版装帧（H. Thomson 画） | [Commons](https://commons.wikimedia.org/wiki/File:Pp1894-000-00.jpg) | PD |
| 29 | 双城记 | 1859 连载本封套（Phiz 画） | [Commons](https://commons.wikimedia.org/wiki/File:Cover_for_A_Tale_of_Two_Cities,_by_Phiz.jpeg) | PD |
| 30 | 福尔摩斯探案集 | 1892 初版封面（蓝布 + Strand 插画） | [Commons](https://commons.wikimedia.org/wiki/File:Adventures_of_sherlock_holmes.jpg) | PD |
| 31 | 弗兰肯斯坦 | 1818 初版扉页书影 | [Commons](https://commons.wikimedia.org/wiki/File:Christie%27s_auction_scan_of_Frankenstein_1818.jpg) | PD |
| 36 | 汤姆·索亚历险记 | 1876 初版装帧（金印星徽；1881 印次） | [IA](https://archive.org/details/adventurestomsa01twaigoog) | PD |
| 37 | 小妇人 | 1868 初版卷一布面装帧 | [IA](https://archive.org/details/littlewomenormeg01alco) | PD |
| 38 | 绿山墙的安妮 | 1908 初版封面（贴画肖像） | [IA](https://archive.org/details/anneofgreengable00mont_11) | PD |
| 39 | 德古拉 | 1897 初版封面（黄布，大英图书馆扫描） | [Commons](https://commons.wikimedia.org/wiki/File:Dracula-First-Edition-1897.jpg) | PD |
| 44 | 圣诞颂歌 | 1843 初版布面封面（烫金花环） | [Commons](https://commons.wikimedia.org/wiki/File:Charles_Dickens-A_Christmas_Carol-Cloth-First_Edition_1843.jpg) | PD |
| 45 | 简·爱 | 1847 初版扉页书影（Currer Bell） | [Commons](https://commons.wikimedia.org/wiki/File:Jane_Eyre_title_page.jpg) | PD |
| 46 | 呼啸山庄 | 1847 初版扉页书影（Ellis Bell，Houghton 馆藏） | [Commons](https://commons.wikimedia.org/wiki/File:Houghton_Lowell_1238.5_(A)_-_Wuthering_Heights,_1847.jpg) | PD |
| 47 | 了不起的盖茨比 | 1925 初版封面（F. Cugat 画，2021 随书入公版） | [Commons](https://commons.wikimedia.org/wiki/File:The_Great_Gatsby_Cover_1925_Retouched.jpg) | PD |

## 复现

`Scripts/fetch-book-covers.py` 内置上表图源与逐张裁切规格，可重新下载
并生成同样的 `cover_lib*.jpg`（去馆藏贴纸/照片黑边 → 等比缩放 ≤980×1450
→ JPEG q85）。处理规格变更时先改脚本再跑，保持清单与产物一致。

## 约定

- 图源只收**公版初版（或同版装帧）**，不抓现代出版社封面（现代装帧设计
  仍受版权保护，App Store 分发有风险）。
- 新增文库书：正文包 + 本表 + `BookCoverAssetTests.libraryWorldIds` 三处同步。
- 真封面上不叠加书名排印；徽章/试读签必须垫黑底衬（`BookCoverArt.realCover`）。
