<p align="center"><img src="../../website/assets/optimized/logo-208.webp" width="104" height="104" alt="从摊开的书页上升起的朝阳"></p>

# YomiGoYomi · 読みごよみ · 日语每日一读

[English](../../README.md) · 简体中文 · [繁體中文](README.zh-Hant.md)

<p align="center"><img src="../promotion/yomigoyomi-overview-zh-Hans.webp" width="790" alt="YomiGoYomi — 轻松读日语 把生词留在语境中 假名注音、逐句朗读和语境词汇复习。"></p>

**每天 5 分钟，轻松读日语。**

「ごよみ」让人联想到日历，「ご」也让人想起数字 5。每天花 5 分钟，让日语阅读成为习惯。

一款轻量原生的 macOS 日语学习软件。读带假名注音的日语原文，听本机朗读，逐句跟读。随手收藏生词、结合原句复习，并在阅读日历里记录每天的学习进度。

朗读可使用 macOS 内置语音，也可以连接本机的 VOICEVOX，扩展人物音色和合成演唱功能。仅供日语学习使用。[访问官网](https://ixiehao.github.io/Yomigoyomi/zh-hans/)

![日语文章阅读界面，展示假名注音、朗读控制、中文译文和阅读打卡](../../website/assets/optimized/v0.1.23/reader-zh-Hans.webp)

## 可以做什么

- **按自己的节奏阅读：** 阅读日语短文和经典节选，按需显示假名注音和译文。
- **听读与跟读：** 使用日语朗读，调整语速，并逐句跟读练习。
- **用歌曲学日语：** 听旋律、逐行练习歌词；连接可选的 VOICEVOX 后可使用合成演唱。
- **收藏与复习：** 连同原句收藏生词，在生词本复习，并用阅读日历记录学习进度。
- **扩充自己的文库：** 导入文章和歌词，或添加文章月刊；学习资料保存在 Mac 本机。

## 安装

下载对应的 Apple 芯片版或 Intel 版 DMG，打开后将 YomiGoYomi 拖到「应用程序」。两个版本均要求 macOS 14 或更高版本。[下载最新版](https://github.com/ixiehao/Yomigoyomi/releases/latest)

## 开始使用

- **阅读与跟读。** 从「文库」挑选青空文库节选或短文，按需开启假名和译文，使用「朗读」或「跟读」。右键词语可加入生词本。
- **练习跟唱。** 在「歌词」中选择经典日语歌曲，导入 TXT、HTML、PDF 或图片歌词，也可以打开带同步歌词的本机 MIDI。鼠标移到某行即可播放、暂停或重听这一行。在「设置」中连接 VOICEVOX 后即可使用合成演唱。[VOICEVOX](https://voicevox.hiroshiba.jp/)
  - **想把这首日语歌自己唱下来？** 同作者的 [Sing Your Way Up（歌王练成记）](https://ixiehao.github.io/SingYourWayUp/zh/) 可导入自己的音频和歌词，在本机对齐后逐句循环、放慢、降调，直到能把这一句唱下来。免费开源，目前是 Apple 芯片 Mac（macOS 14 或更高版本）的预览版。
- **导入自己的材料。** 通过「文件 → 导入文章」添加 PDF、图片、纯文本或 HTML。阅读记录、生词和导入资料都保存在本机。

安装包内置少量经典示例。月刊单独下载，在「文库 → 导入月刊」添加后可离线阅读原文和译文。 [2026 年 12 月号](../../library/Yomigoyomi-Library-2026-12.json) · [2027 年 1 月号](../../library/Yomigoyomi-Library-2027-01.json)

内置文章和歌曲随附离线译文。自己导入的内容可在阅读页点击「本地翻译」。首次按需下载模型，日译英约 38 MB，日译中约 75 MB。原文在本机处理，下载完成后可离线使用。

## 软件截图

**歌曲逐行练习**

![日语歌曲练习界面，展示假名注音、逐行播放和中文译文](../../website/assets/optimized/v0.1.23/lyrics-zh-Hans.webp)

### 工具条

**朗读**

![朗读工具条，带语速、假名注音和译文控制](../../website/assets/optimized/v0.1.23/reading-zh-Hans.webp)

**歌曲播放**

![歌曲播放工具条和演唱音色选择](../../website/assets/optimized/v0.1.23/song-zh-Hans.webp)

**声音选择**

![设置中的日语朗读声音和试听按钮](../../website/assets/optimized/v0.1.23/voice-zh-Hans.webp)

## 从源码构建

使用 Xcode 命令行工具、Node.js 和 Python 3.9 或更高版本构建并检查。

```sh
./scripts/check.sh
./scripts/build-mac.sh
open .build/Yomigoyomi.app
```

参见[开发文档](../README.md)和 [macOS 打包指南](../macos-packaging.md)。

## 许可

代码、原创图标和文档采用 MIT 许可。阅读材料、乐谱和词典各有对应的出处和许可说明。[MIT 许可](../../LICENSE) · [内容与署名](../content.md) · [词典许可](../dictionary.md)
