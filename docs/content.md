# 文章、语音与素材

首批书目位于 [Resources/articles.json](../Resources/articles.json)，新增文学节选和歌曲分别见 [classics.json](../Resources/classics.json) 和 [songs.json](../Resources/songs.json)。应用在阅读页保留作者、内容类型和对应来源。内置短读约 140–320 个日文字符，适合用几分钟做一轮朗读和复述。首批经典篇章附有浅显日语导读。新增的青空文库节选保留原文。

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

本批新增 320 部不同作品的短读，来自 38 位作者，包括小说、随笔和纪行。筛选使用青空文库官方书目中的作品、作者版权状态及初出信息。作品和作者均标记「著作権なし」，初出有可查的年份且不晚于 1930 年，作者于 1948 年或更早去世。使用新字新假名版本，排除了译作和多人署名条目。可从每篇的来源链接查看全文、底本和志愿录入校订记录。[青空文库文件规则](https://www.aozora.gr.jp/guide/kijyunn.html) · [日本文化厅保护期说明](https://www.bunka.go.jp/seisaku/chosakuken/hokaisei/kantaiheiyo_chosakuken/1411890.html)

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
| 紅葉 | 高野辰之作词，岡野貞一作曲。采用 1911 年《尋常小学唱歌》第二学年用的两节词及扫描页的主旋律。[原书扫描](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_2_4102/14_momiji/) · [单声部 MusicXML 交叉核对](https://futarine.jp/songs/momiji) |
| 海 | 词曲作者不详，采用以松原开头的 1913 年《尋常小学唱歌》第五学年用版本，与 1923 年教材数字谱交叉校核。[1913 年原书扫描](https://pub-376a97e98fdb4be69b3f7c9814318a9a.r2.dev/reshoka/jinjo_shogaku_shoka/grade_5_4100/6_umi/P015.jpg) · [1923 年册数字谱](https://tmdlang.github.io/reshoka/shoka_kyozai_shu_1923/grade_5_6/08_umi/) |
| 浦島太郎 | 词曲作者不详，采用 1911 年《尋常小学唱歌》第二学年用的五节词。[广岛大学馆藏](https://dc.lib.hiroshima-u.ac.jp/da/ja/4102) · [原书扫描与数字谱](https://tmdlang.github.io/reshoka/jinjo_shogaku_shoka/grade_2_4102/10_urashimataro/) |

出版年份及底本链接见上表与单曲来源。随包的 35 首曲目均使用 1923 年或更早的底本，数字转录按相应许可归属。新收录曲目沿用底本的歌词与单声部旋律，将旧字、旧假名和重文号按现代阅读习惯呈现。数字谱参考采用 MIT 许可的 Re:shōka 主旋律转录，许可声明随 App 分发。[Re:shōka 授权](https://github.com/TMDLang/reshoka#專案定位與授權) · [许可声明](../Resources/ReShoka-NOTICE.txt)

前 22 首内置歌曲附よみごよみ撰写的简体中文、繁体中文、英语逐句译文与简明日语，保留底本的分节与分行，供对照理解。译文按歌曲 ID 和当前歌词匹配，随 App 离线提供。0.1.14 新收录的唱歌沿用系统设备端翻译。[歌曲译文](../Resources/song-translations.json)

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

## 流行与动漫歌曲来源

曲目入口链接到正版歌词、出版乐谱与提供歌词显示的 MIDI 商品。MIDI 跟唱读取学习者选取的本机文件，播放伴奏并同步显示歌词。应用包只收录曲名、演唱者和来源链接。雅马哈数字商品限日本地区，使用以提供方条款为准。[雅马哈数据服务条款](https://sheetmusic.jp.yamaha.com/policies/terms-of-service)

| 歌曲 | 正版歌词 | 带歌词的 MIDI | 出版乐谱 |
| --- | --- | --- | --- |
| 紅蓮華 · LiSA ·《鬼灭之刃》片头 | [歌ネット](https://www.uta-net.com/song/270036/) | [雅马哈](https://sheetmusic.jp.yamaha.com/products/xc00143788gtapl) | [雅马哈钢琴弹唱谱](https://www.print-gakufu.com/score/detail/500455/) |
| すずめ feat. 十明 · RADWIMPS ·《铃芽之旅》主题曲 | [歌ネット](https://www.uta-net.com/song/325723/) | [雅马哈](https://sheetmusic.jp.yamaha.com/products/xc00222704gtapl) | [カノン钢琴弹唱谱](https://www.canon-score.com/scores/6047) |
| 君が好きだと叫びたい · BAAD ·《灌篮高手》片头 | [歌ネット](https://www.uta-net.com/song/6697/) | 待核实当前供货 | [河合出版社电视版谱](https://www.at-elise.com/elise/JPDPKA00172/) |
| 世界が終るまでは… · WANDS ·《灌篮高手》片尾 | [歌ネット](https://www.uta-net.com/song/7634/) | [雅马哈](https://sheetmusic.jp.yamaha.com/products/xc00284097krk_mid) | [ドレミ楽譜出版社旋律谱](https://www.at-elise.com/elise/JPDPDO03106/) |
| マリーゴールド · あいみょん | [歌ネット](https://www.uta-net.com/song/251631/) | [雅马哈](https://yamahamusicdata.jp/data/66181) | [全音楽譜出版社旋律谱](https://www.at-elise.com/elise/JPDPZO14135/) |

出版乐谱用于核对词曲与版本。MIDI 跟唱需要带同步歌词的 MIDI。现有的歌声合成入口支持带逐音符假名的 MusicXML。未取得单曲的再分发授权时，学习者根据相应条款使用个人文件。

## 新闻短读

以下是根据官方机构公开事实重新撰写的日语练习稿。日期按资料或事件时间注明，稿件随应用提供。

- 大阪樱花开花。[大阪管区气象台公告](https://www.data.jma.go.jp/osaka/topics/R08/20260326_sakurakaika.pdf)
- SLIM 月球着陆与月面任务结束。[JAXA 新闻稿](https://www.jaxa.jp/press/2024/08/20240826-1_j.html)
- 隼鸟二号和龙宫样本。[JAXA 宇宙科学研究所](https://curation.isas.jaxa.jp/sample-curation/ryugu/)
- 记录樱花满开。[日本气象厅](https://www.data.jma.go.jp/sakura/data/faq.html)

## 投稿约定

使用可再分发的内容，或按公开事实原创短文。每篇保留唯一且稳定的 `id`、作者或机构、原始链接和多个段落。经典新增稿件时核对原文、权利状态和出处。已分配的文章 ID 用于恢复每日记录，避免重命名或重用这些 ID。

假名用 `漢字《かんじ》`。送假名可写成 `読《よ》{む}`，右键会收藏完整的「読む」。需要整词注音时写作 `〔読み方｜よみかた〕`。可用 `〔ぶらぶら〕` 标记可直接收藏的假名词。每段是句子数组，应用按句朗读，在跟读模式下停顿。

## 其他素材

- 朝阳书页 Logo 由 [render-icon.swift](../scripts/render-icon.swift) 绘制。
- 界面操作图标来自 [Tabler Icons Outline 3.49.0](https://github.com/tabler/tabler-icons/tree/v3.49.0)，MIT 声明在 [Resources/Tabler-LICENSE.txt](../Resources/Tabler-LICENSE.txt)，随 App 分发。
- 朗读使用 macOS 已有的日语语音，应用安装包不包含合成声音文件。自动注音和 OCR 分别调用 macOS 的 Core Foundation 分词和 Vision 文字识别。

## 专业短读

首批专业篇目涉及再生制动、齿轮传动、血液循环和卫星定位，以官方或教学资料为事实来源。[专业篇目来源与学习设计](learning-design.md)
