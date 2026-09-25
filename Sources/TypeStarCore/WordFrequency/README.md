# WordFrequency 资源目录

`wordfreq_top12k.json`：英文词 → Zipf 频率（top 12000，2 位小数），
由 `Scripts/make-wordfreq-resource.py` 从 wordfreq 项目导出，
供 `Sources/TypeStarCore/WordFrequency.swift` 运行时查询词频层级。

- 数据来源：wordfreq（github.com/rspeer/wordfreq）——代码 Apache-2.0，
  **数据 CC BY-SA 4.0**。随应用分发本文件即视为署名；
  本文件为 wordfreq 数据的衍生数据，同样以 CC BY-SA 4.0 共享。
- 词表 NGSL（New General Service List，Browne, Culligan & Phillips，
  CC BY-SA 4.0，newgeneralservicelist.com）仅用于构建期覆盖率统计，
  不随应用分发。
