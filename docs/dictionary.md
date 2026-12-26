# 日语注音词典

应用在本机使用 [JMdict](https://www.edrdg.org/wiki/JMdict-EDICT_Dictionary_Project.html) 核对自动注音。随应用分发的数据库由 EDRDG 于 2026-12-08 生成的 JMdict 英文版提取，包括 224,022 种书面词形与 239,236 对词形和读音。应用只提取词形、读音、频率标记和用于还原活用的词性信息，无需联网，也不会上传正在阅读的内容。

原文已有的假名与人工修正优先保留。自动注音先核对整词，避免把「百舌鳥（もず）」拆成三个字来猜读音。多音词结合系统分词和语境，候选必须能在词典或可验证的活用形式中查到。专名、生僻词及语境无法确定的读音可能留空，可以通过右键补充或修正。

## 来源与许可

This app uses material from the JMdict dictionary files. These files are the property of the Electronic Dictionary Research and Development Group (EDRDG), and are used in conformance with the Group's licence. Copyright belongs to James William Breen and the Electronic Dictionary Research and Development Group.

`JMdict-readings.sqlite` is an adaptation of JMdict and is distributed under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). The selection retains written forms containing kanji and compatible modern readings, drops obsolete readings and senses, normalizes katakana readings to hiragana, and adds indexes and inflection flags. EDRDG does not endorse this application.

[随包许可文件](../Resources/JMdict-LICENSE.html) · [随包项目说明](../Resources/JMdict-DOCUMENTATION.html) · [EDRDG 官方许可](https://www.edrdg.org/edrdg/licence.html) · [官方词典文件](https://www.edrdg.org/pub/Nihongo/JMdict_e.gz)

词典数据库、上述许可与署名文件由 `./scripts/check.sh` 中的 `checks/provenance.test.cjs` 检查存在、在文档引用并随安装包分发。

## 维护词典快照

发布新版本前，以 EDRDG 当前的 `JMdict_e.gz` 替换词典快照。发布间隔较长时也应定期检查更新。下列命令从已下载的原始 XML 压缩文件生成数据库，并执行注音和导入校验。

```sh
python3 scripts/build-readings.py /path/to/JMdict_e.gz Resources/JMdict-readings.sqlite
./scripts/check.sh
```

当前快照的 SHA-256 为 `79b5fc23d04a55d24261bf1cecc41a7ac4953103444b880924a1a420dba93e15`。数据库的 `metadata` 表也记录了来源、快照日期、校验和及许可。原始压缩包用于复现构建，安装包使用提取出的 SQLite 词典。

## 离线词义

右键查词和生词本可按词形及词语读音取得简体中文、繁体中文、英语或日语释义。随包的 `word-glosses.sqlite` 取自 Tomoshi 开放词典的常用条目和少量补充词，精选释义并移除例句。资料出自 JMdict（EDRDG）、Tomoshi（Y1Z）与日语维基词典贡献者，衍生数据库按 [CC BY-SA 4.0](../Resources/CC-BY-SA-4.0.txt) 随 App 分发。[数据快照](https://github.com/tomoshi-app/tomoshi-dict-data/releases/tag/v2026-11-16) · [完整署名](../Resources/word-glosses-NOTICE.txt) · [生成脚本](../scripts/build-word-glosses.py)
