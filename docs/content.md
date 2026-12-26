# 文章、语音与素材

首批书目位于 [Resources/articles.json](../Resources/articles.json)，扩充文学节选的原文资料和歌曲分别见 [classics.json](../Resources/classics.json) 和 [songs.json](../Resources/songs.json)。应用在阅读页保留作者、内容类型和对应来源。内置短读约 140–320 个日文字符，适合用几分钟做一轮朗读和复述。首批经典篇章附有浅显日语导读。新增的青空文库节选保留原文。

## 安装包和文章月刊

安装包随附精选经典示例、经典歌曲和对应的简体中文、繁体中文、英语与简明日语译文。扩充文库以独立月刊提供。学习者下载月刊后，在「文库 → 导入月刊」添加，原文、译文、来源和学习记录都保存在本机。升级会保留旧版已入库的文章。

月刊按 `library/Yomigoyomi-Library-YYYY-MM.json` 命名。每篇保留来源、稳定的篇目 ID 和与原文段落对应的完整译文。修订同一期时递增 `revision`，不要改变原有篇目 ID。提交新月刊前检查来源、许可和译文。官网构建会收集并按月份列出文件，文库发布可以独立于应用发布。[2026 年 12 月号](../library/Yomigoyomi-Library-2026-12.json) · [2027 年 1 月号](../library/Yomigoyomi-Library-2027-01.json)

2027 年 1 月号收 10 篇冬季短读，按新年与寒冬的实际时序编排：初詣、七草粥、成人の日、箱根駅伝、大寒为时事短读，雪の結晶、結露と換気、静電気、初日の出、オリオン座为技术短读。每篇 167–202 个日文字符，四段、每段两句，附简体中文、繁体中文、英语和简明日语译文。来源页为各机构官网公开资料；正文依官方事实重写，不引用原文句子。

## 青空文库经典

| 作品 | 作者 | 来源 |
| --- | --- | --- |
| 手袋を買いに | 新美南吉 | [青空文库](https://www.aozora.gr.jp/cards/000121/files/637_13341.html) |
| ごん狐 | 新美南吉 | [青空文库](https://www.aozora.gr.jp/cards/000121/files/628_14895.html) |
| 蜘蛛の糸 | 芥川龍之介 | [青空文库](https://www.aozora.gr.jp/cards/000879/files/92_14545.html) |
| 注文の多い料理店 | 宮沢賢治 | [青空文库](https://www.aozora.gr.jp/cards/000081/files/43754_17659.html) |
| 走れメロス | 太宰治 | [青空文库](https://www.aozora.gr.jp/cards/000035/files/1567_14913.html) |

以上节选使用青空文库收录的作品。原作者均于 1948 年或更早去世。原文、底本和志愿录入校订信息见各来源页。项目补充假名和词义，并调整节选的分句以便朗读。导读部分由项目按场景改写或解释。青空文库的文件使用条件见[收录文件处理规则](https://www.aozora.gr.jp/guide/kijyunn.html)。仓库的 MIT 许可适用于项目原创代码、Logo、注释与新闻练习稿，各来源作品适用其自身权利状态。

### 扩充书目

青空文库节选包括小说、随笔和纪行。筛选使用青空文库官方书目中的作品、作者版权状态及初出信息。作品和作者均标记「著作権なし」，初出有可查的年份且不晚于 1930 年，作者于 1948 年或更早去世。使用新字新假名版本，排除了译作和多人署名条目。可从每篇的来源链接查看全文、底本和志愿录入校订记录。[青空文库文件规则](https://www.aozora.gr.jp/guide/kijyunn.html) · [日本文化厅保护期说明](https://www.bunka.go.jp/seisaku/chosakuken/hokaisei/kantaiheiyo_chosakuken/1411890.html)

新增篇目保留来源注音，其余按 JMdict 核对补注。部分难以确定读音的字词留待查证。排版保留节选内的段落和句子，省略卷首标题等版式内容。原始版本、初出、输入者和校对者记录在每篇 `provenance` 字段。上线到具有不同保护期的地区前，按目的地规则复核。

复现当前书目需要 macOS、Python 3.9+、Swift 和仓库附带的读音索引。在项目根目录运行以下命令，最后一行输出待核对的候选文件。

```sh
mkdir -p .build/catalog
python3 scripts/build-classics.py .build/catalog .build/catalog/classics-source.json --manifest Resources/classics.json
swiftc -enable-bare-slash-regex -parse-as-library Sources/Furigana.swift Tools/AnnotateClassics.swift -O -lsqlite3 -o .build/catalog/annotate-classics
.build/catalog/annotate-classics .build/catalog/classics-source.json .build/catalog/classics.json
```

## 经典歌曲

| 歌曲 | 文字与旋律依据 |
| --- | --- |
| さくらさくら | 日本古谣，使用 1888 年《箏曲集》歌词。旋律依据同版主旋律，移至易练习的音域。[原词](https://ja.wikisource.org/wiki/さくらさくら) · [原谱](https://dl.ndl.go.jp/pid/857651/1/22) |
| 故郷 | 高野辰之作词（1947 年去世），岡野貞一作曲（1941 年去世），1914 年初刊《尋常小学唱歌》第六学年用。[初版和主旋律](https://ja.wikisource.org/wiki/故郷_(童謡)) |
| 春が来た | 同为高野辰之和岡野貞一作品，1910 年初刊。以国立台湾图书馆藏《公學校唱歌》的原书扫描与 Re:shōka 的单声部数字谱相互参照。[原书和数字谱](https://tmdlang.github.io/reshoka/kogakko_shoka/grade_2/15_haru_ga_kita/) |
| 荒城の月 | 土井晩翠作词（1952 年去世），瀧廉太郎作曲（1903 年去世），初刊于 1901 年《中学唱歌》。[歌词和版本信息](https://ja.wikisource.org/wiki/荒城の月) · [单声部参照](https://dl.ndl.go.jp/pid/1275847/1/29) |
| 雪 | 词曲作者不详。初刊于 1911 年《尋常小学唱歌》第二学年用。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_2_4102/17_yuki/) |
| かたつむり | 词曲作者不详。初刊于 1911 年《尋常小学唱歌》第一学年用。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_1_4103/6_katatsumuri/) |
| 茶摘 | 词曲作者不详。初刊于 1912 年《尋常小学唱歌》第三学年用。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_3_4079/3_chatsumi/) |
| 虫のこえ | 词曲作者不详。1910 年初刊，采用 1912 年《尋常小学唱歌》第三学年用的歌词与旋律。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_3_4079/8_mushi_no_koe/) |
| 春の小川 | 高野辰之作词，岡野貞一作曲。采用 1912 年《尋常小学唱歌》第四学年用的三段词。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_4_4080/1_haru_no_ogawa/) |
| 朧月夜 | 高野辰之作词，岡野貞一作曲。初刊于 1914 年《尋常小学唱歌》第六学年用。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_6_4078/3_oborozukiyo/) |
| 兎と亀 | 石原和三郎作词（1922 年去世），納所弁次郎作曲（1936 年去世）。1901 年初刊《幼年唱歌》，参照 1923 年《新編小學校・公學校唱歌教材集》版本。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/shoka_kyozai_shu_1923/grade_1_2/34_usagi_to_kame/) |
| 桃太郎 | 作词者不详，岡野貞一作曲。采用 1911 年《尋常小学唱歌》第一学年用的六段词。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_1_4103/9_momotaro/) |
| 鳩 | 词曲作者不详，采用 1911 年《尋常小学唱歌》第一学年用的两节词和主旋律。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_1_4103/2_hato/) · [国立国会图书馆同名歌曲辨析](https://crd.ndl.go.jp/reference/entry/reference/show?id=1000242895) |
| 池の鯉 | 词曲作者不详，采用 1911 年同册两节词，并按扫描谱排入句末反复。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_1_4103/11_ike_no_koi/) |
| 富士山 | 巌谷小波作词（1933 年去世），作曲者不详。采用 1911 年《尋常小学唱歌》第二学年用的两节词和谱。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_2_4102/12_fujisan/) · [词作者资料](https://id.ndl.go.jp/auth/ndlna/00694983) |
| 冬景色 | 词曲作者不详，采用 1913 年《尋常小学唱歌》第五学年用的三节词。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_5_4100/13_fuyugeshiki/) |
| 村の鍛冶屋 | 词曲作者不详，采用 1912 年《尋常小学唱歌》第四学年用的四节词。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_4_4080/16_mura_no_kajiya/) · [国立国会图书馆歌词校勘](https://crd.ndl.go.jp/reference/detail?page=ref_view&id=1000011833) |
| 月 | 词曲作者不详，采用 1911 年《尋常小学唱歌》第一学年用的三节词。[原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_1_4103/15_tsuki/) |
| 一月一日 | 千家尊福作词（1918 年去世），上真行作曲（1937 年去世）。1893 年公布，采用 1915 年《公学校唱歌集》收录的两节词，含 1913 年修订后的第二节。[国立公文书馆](https://www.archives.go.jp/exhibition/digital/meiji/contents3_06/) · [该版本原书扫描与数字谱](https://tmdlang.github.io/reshoka/kogakko_shokashu_1915/4_08_ichigatsu_ichijitsu/) |
| 紅葉 | 高野辰之作词，岡野貞一作曲。采用 1911 年《尋常小学唱歌》第二学年用的两节词及扫描页的主旋律。[广岛大学馆藏](https://dc.lib.hiroshima-u.ac.jp/da/ja/4102) · [原书扫描](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_2_4102/14_momiji/) · [单声部 MusicXML 交叉核对](https://futarine.jp/songs/momiji) |
| 海 | 词曲作者不详，采用以松原开头的 1913 年《尋常小学唱歌》第五学年用版本，与 1923 年教材数字谱交叉校核。[国立国会图书馆书目](https://ndlsearch.ndl.go.jp/books/R100000109-I000016927) · [1913 年原书扫描](https://pub-376a97e98fdb4be69b3f7c9814318a9a.r2.dev/reshoka/jinjo_shogaku_shoka/grade_5_4100/6_umi/P015.jpg) · [1923 年册数字谱](https://tmdlang.github.io/reshoka/shoka_kyozai_shu_1923/grade_5_6/08_umi/) |
| 浦島太郎 | 词曲作者不详，采用 1911 年《尋常小学唱歌》第二学年用的五节词。[广岛大学馆藏](https://dc.lib.hiroshima-u.ac.jp/da/ja/4102) · [原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_2_4102/10_urashimataro/) |

出版年份及底本链接见上表与单曲来源。随包曲目使用 1923 年或更早的底本，数字转录按相应许可归属。新收录曲目沿用底本的歌词与单声部旋律，将旧字、旧假名和重文号按现代阅读习惯呈现。上表 22 首中的 18 首与下方新增 13 首的旋律依据 MIT 许可的 Re:shōka 主旋律转录，均在 `songs.json` 中带 `scoreLicense`，应用详情页显示许可链接，许可声明随 App 分发；上表其余 4 首（さくらさくら、故郷、荒城の月、紅葉）的旋律依据各自链接的公版底本或公开数字谱，不带 Re:shōka 许可标注。[Re:shōka 授权](https://github.com/TMDLang/reshoka#專案定位與授權) · [许可声明](../Resources/ReShoka-NOTICE.txt)

内置歌曲均附読みごよみ整理的简体中文、繁体中文、英语逐句译文与简明日语。译文保留曲库使用的分节与分行，按歌曲 ID 和歌词匹配，随 App 离线提供。[歌曲译文](../Resources/song-translations.json)

应用用本机 VOICEVOX 歌声引擎演唱。曲库保存逐音节的歌词、音高和时值，歌声随播放位置高亮，逐句跟唱会插入练习停顿。「听旋律」可独立使用，也能在歌声引擎不可用时继续练习。安装包随附公版原词、旋律与练习标注，歌声在用户的 Mac 上合成。导出或发布音频时遵循相应角色使用条款。[VOICEVOX 演唱接口](https://github.com/VOICEVOX/voicevox_engine#歌声合成)

### 新增 13 首《尋常小学唱歌》

收录 Re:shōka 主旋律转录的 13 首旧版唱歌。使用 [TmdSwift](https://github.com/TMDLang/TmdSwift/tree/641f5dabd7d43907a9b58176d3ee801a98def2b6) 导出并展开反复，歌词保留谱本历史假名，显示分句与演唱分段对齐。详情底部可查看单曲出处与乐谱许可。[Re:shōka 授权](https://github.com/TMDLang/reshoka#專案定位與授權) · [MIT 许可声明](../Resources/ReShoka-NOTICE.txt)

| 曲目 | 谱本与单曲出处 |
| --- | --- |
| 秋 | [尋常小学唱歌（1914）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_6_4078/9_aki/) |
| 雨 | [尋常小学唱歌（1911）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_2_4102/7_ame/) |
| 藤の花 | [尋常小学唱歌（1912）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_4_4080/6_fuji_no_hana/) |
| 花咲爺 | [尋常小学唱歌（1911）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_1_4103/20_hanasakajii/) |
| 雲雀 | [尋常小学唱歌（1911）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_2_4102/4_hibari/) |
| 菊の花 | [尋常小学唱歌（1911）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_1_4103/14_kiku_no_hana/) |
| 雲 | [尋常小学唱歌（1912）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_4_4080/9_kumo/) |
| 港 | [尋常小学唱歌（1912）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_3_4079/19_minato/) |
| 村祭 | [尋常小学唱歌（1912）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_3_4079/9_muramatsuri/) |
| 虹 | [尋常小学唱歌（1912）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_3_4079/7_niji/) |
| 四季の雨 | [尋常小学唱歌（1914）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_6_4078/12_shiki_no_ame/) |
| 梅に鶯 | [尋常小学唱歌（1911）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_2_4102/18_ume_ni_uguisu/) |
| 夜の梅 | [尋常小学唱歌（1914）](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_6_4078/17_yoru_no_ume/) |

## 本机歌词导入与 MIDI 跟唱

「歌词」支持手动录入，以及从 TXT、HTML、PDF 和图片导入。扫描版 PDF 和图片的文字在本机识别。带同步歌词的 MIDI 可通过「导入本机 MIDI」打开，播放伴奏并同步显示歌词。歌声合成支持带逐音符假名的 MusicXML。

## 新闻短读

以下是根据官方机构公开事实重新撰写的日语练习稿。日期按资料或事件时间注明，稿件随应用提供。

- 大阪樱花开花。[大阪管区气象台公告](https://www.data.jma.go.jp/osaka/topics/R08/20260326_sakurakaika.pdf)
- SLIM 月球着陆与月面任务结束。[JAXA 新闻稿](https://www.jaxa.jp/press/2024/08/20240826-1_j.html)
- 隼鸟二号和龙宫样本。[JAXA 宇宙科学研究所](https://curation.isas.jaxa.jp/sample-curation/ryugu/)
- 记录樱花满开。[日本气象厅](https://www.data.jma.go.jp/sakura/data/faq.html)

## 投稿约定

使用可再分发的内容，或按公开事实原创短文。每篇保留唯一且稳定的 `id`、作者或机构、原始链接和多个段落。经典新增稿件时核对原文、权利状态和出处。已分配的文章 ID 用于恢复每日记录，避免重命名或重用这些 ID。

假名用 `漢字《かんじ》`。送假名可写成 `読《よ》{む}`，右键会收藏完整的「読む」。需要整词注音时写作 `〔読み方｜よみかた〕`。可用 `〔ぶらぶら〕` 标记可直接收藏的假名词。每段是句子数组，应用按句朗读，在跟读模式下停顿。

### 歌曲和文章的假名注音

新增或修改歌曲、示例文章、经典节选和月刊时，必须同时核对词语读音和注音位置。按上下文、词典及原始资料确认读法；可以可靠分配的读音，分别放在对应汉字上，如「青《あお》空《ぞら》」「着《き》物《もの》」。连浊、促音和送假名要按该词的实际读法处理；不能为了平均排版而平均切分。对「紅葉《もみじ》」「今日《きょう》」等无法可靠逐字对应的词保留整体注音，必要时只拆到可确定的词素，例如「山《やま》紅葉《もみじ》」。注音不得改变原文、整词读音、词语选择或演唱歌词。

提交前针对新增或改动的内容运行以下检查。输入可以是歌曲、文章数组、单篇文章或月刊 JSON；检查标题和正文中多汉字注音，列出尚未审核的词并返回非零状态。歌曲库的检查也包含在 `./scripts/check.sh` 中；新词须先人工确认，不得仅为通过检查而机械加入记录。

```sh
node scripts/review-ruby.cjs Resources/songs.json
node scripts/review-ruby.cjs path/to/new-articles-or-monthly.json
```

能可靠拆分时，在 [reading.js](../Resources/Web/reading.js) 的 `knownRubyAlignments` 登记「原词|完整读音」及各段对应；不能可靠拆分时维持整体。两种情况都要在 [ruby-reviewed.json](../checks/ruby-reviewed.json) 登记审核后的期望结果。运行检查并在阅读和歌曲界面核对注音位置、朗读与整词选择。现有文章库的标题和正文摘要记录在 [ruby-legacy-articles.json](../checks/ruby-legacy-articles.json)，仅用于识别尚未逐篇复核的历史内容，不代表已通过注音审核。自动检查会对新增文章和正文或标题有变更的文章执行注音审核，包括月刊；不要把新内容加入历史豁免记录。未知词不会自动推测拆分。

## 其他素材

- 朝阳书页 Logo 由 [render-icon.swift](../scripts/render-icon.swift) 绘制。
- 界面操作图标来自 [Tabler Icons Outline 3.49.0](https://github.com/tabler/tabler-icons/tree/v3.49.0)，MIT 声明在 [Resources/Tabler-LICENSE.txt](../Resources/Tabler-LICENSE.txt)，随 App 分发。
- 2026-12-12 对照 [3.57.0](https://github.com/tabler/tabler-icons/releases/tag/v3.57.0)：现有 20 个图标中，仅未引用的 `calendar` 形状有变化；正在使用的图标及新增的 `player-stop` 形状一致，故继续固定 3.49.0。停止播放使用 `player-stop`，关闭和取消使用 `x`。
- 朗读使用 macOS 已有的日语语音，应用安装包不包含合成声音文件。自动注音和 OCR 分别调用 macOS 的 Core Foundation 分词和 Vision 文字识别。
- 导入内容的本机翻译使用开源 Bergamot 引擎（MPL-2.0），随包的运行时与模型清单声明见 [Translation/MPL-2.0.txt](../Resources/Translation/MPL-2.0.txt) 和 [Translation/NOTICE.md](../Resources/Translation/NOTICE.md)。模型在首次使用时从 Mozilla 的固定发布地址下载。[Bergamot 项目](https://github.com/browsermt/bergamot-translator)

## 来源与许可校验

每篇随包文章、经典节选和月刊文章都须填写作者、来源标题与来源链接；青空文库节选另需完整的 `provenance`。每首歌曲须填写作者、底本和来源链接；采用 Re:shōka 数字谱的曲目须带 MIT `scoreLicense`。来源链接须在本页或[学习设计](learning-design.md)中列出，月刊文件名须在本页登记；上述许可与署名文件必须存在、在文档中引用并由 [build-mac.sh](../scripts/build-mac.sh) 随包分发。

提交前运行以下检查；[check.sh](../scripts/check.sh) 已包含此步骤。

```sh
node checks/provenance.test.cjs
```

## 专业短读

首批专业篇目涉及再生制动、齿轮传动、血液循环和卫星定位，以官方或教学资料为事实来源。[专业篇目来源与学习设计](learning-design.md)
