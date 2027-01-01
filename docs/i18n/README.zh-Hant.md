<p align="center"><img src="../../website/assets/optimized/logo-208.webp" width="104" height="104" alt="從攤開的書頁上升起的朝陽"></p>

# YomiGoYomi · 読みごよみ · 日語每日一讀

[English](../../README.md) · [简体中文](README.zh-Hans.md) · 繁體中文

<p align="center"><img src="../promotion/yomigoyomi-overview-zh-Hant.webp" width="790" alt="YomiGoYomi — 輕鬆讀日語 把生詞留在語境中 假名注音、逐句朗讀與語境詞彙複習。"></p>

**每天 5 分鐘，輕鬆讀日語。**

「ごよみ」讓人聯想到日曆，「ご」也讓人想起數字 5。每天花 5 分鐘，讓日語閱讀成為習慣。

一款輕巧原生的 macOS 日語學習軟體。閱讀附有假名注音的日語原文，使用本機朗讀並逐句跟讀。隨手收藏生詞、搭配原句複習，並在閱讀日曆記錄每天的學習進度。

朗讀可使用 macOS 內建語音，也可以連接本機的 VOICEVOX，擴充角色音色與合成演唱功能。僅供日語學習使用。[造訪官網](https://ixiehao.github.io/Yomigoyomi/zh-hant/)

![日語文章閱讀畫面，顯示假名注音、朗讀控制、中文譯文與閱讀打卡](../../website/assets/optimized/v0.1.23/reader-zh-Hant.webp)

## 可以做什麼

- **按照自己的步調閱讀：** 閱讀日語短文與經典節選，依需要顯示假名注音和譯文。
- **聽讀與跟讀：** 使用日語朗讀、調整語速，並逐句跟讀練習。
- **用歌曲學日語：** 聆聽旋律、逐行練習歌詞；連接選用的 VOICEVOX 後可使用合成演唱。
- **收藏與複習：** 連同原句收藏生詞，在生詞簿複習，並用閱讀日曆記錄學習進度。
- **擴充自己的文庫：** 匯入文章和歌詞，或新增文章月刊；學習資料儲存在 Mac 本機。

## 安裝

下載對應的 Apple 晶片版或 Intel 版 DMG，開啟後將 YomiGoYomi 拖曳至「應用程式」。兩個版本皆需要 macOS 14 或更新版本。[下載最新版](https://github.com/ixiehao/Yomigoyomi/releases/latest)

## 開始使用

- **閱讀與跟讀。** 從「文庫」挑選青空文庫節選或短文，視需要開啟假名與譯文，使用「朗讀」或「跟讀」。在詞語上按右鍵即可加入生詞簿。
- **練習跟唱。** 在「歌詞」中選擇經典日語歌曲，匯入 TXT、HTML、PDF 或圖片歌詞，也可以開啟含同步歌詞的本機 MIDI。將游標移到某行即可播放、暫停或重聽該行。在「設定」中連接 VOICEVOX 後即可使用合成演唱。[VOICEVOX](https://voicevox.hiroshiba.jp/)
  - **想把這首日語歌自己唱下來？** 同作者的 [Sing Your Way Up](https://ixiehao.github.io/SingYourWayUp/zh/)（簡體中文官網）可匯入自己的音檔和歌詞，在本機對齊後逐句循環、放慢、降調，直到能把這一句唱好。免費開源，目前是 Apple 晶片 Mac（macOS 14 或更新版本）的預覽版。
- **匯入自己的材料。** 透過「檔案 → 匯入文章」加入 PDF、圖片、純文字或 HTML。閱讀記錄、生詞及匯入資料都儲存在本機。

安裝包內建少量經典示例。月刊單獨下載，在「文庫 → 匯入月刊」新增後可離線閱讀原文與譯文。 [2026 年 12 月號](../../library/Yomigoyomi-Library-2026-12.json) · [2027 年 1 月號](../../library/Yomigoyomi-Library-2027-01.json)

內建文章與歌曲附有離線譯文。自行匯入的內容可在閱讀頁點選「本機翻譯」。首次依需求下載模型，日譯英約 38 MB，日譯中約 75 MB。原文在本機處理，下載完成後可離線使用。

## 軟體截圖

**歌曲逐行練習**

![日語歌曲練習畫面，顯示假名注音、逐行播放與中文譯文](../../website/assets/optimized/v0.1.23/lyrics-zh-Hant.webp)

### 工具列

**朗讀**

![朗讀工具列，含語速、假名注音與譯文控制](../../website/assets/optimized/v0.1.23/reading-zh-Hant.webp)

**歌曲播放**

![歌曲播放工具列與演唱音色選擇](../../website/assets/optimized/v0.1.23/song-zh-Hant.webp)

**聲音選擇**

![設定中的日語朗讀聲音與試聽按鈕](../../website/assets/optimized/v0.1.23/voice-zh-Hant.webp)

## 從原始碼建置

使用 Xcode 命令列工具、Node.js 和 Python 3.9 或更新版本建置並檢查。

```sh
./scripts/check.sh
./scripts/build-mac.sh
open .build/Yomigoyomi.app
```

請參閱[開發文件](../README.md)與 [macOS 打包指南](../macos-packaging.md)。

## 授權

程式碼、原創圖示與文件採用 MIT 授權。閱讀材料、樂譜與字典各有對應的來源及授權說明。[MIT 授權](../../LICENSE) · [內容與出處](../content.md) · [字典授權](../dictionary.md)
