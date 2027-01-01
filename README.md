<p align="center"><img src="website/assets/optimized/logo-208.webp" width="104" height="104" alt="Sunrise over an open book"></p>

# YomiGoYomi · 読みごよみ · 日语每日一读

English · [简体中文](docs/i18n/README.zh-Hans.md) · [繁體中文](docs/i18n/README.zh-Hant.md)

<p align="center"><img src="docs/promotion/yomigoyomi-overview-en.webp" width="790" alt="YomiGoYomi — Read Japanese with furigana, sentence audio and vocabulary in context."></p>

**Five minutes a day. Read Japanese with ease.**

“Goyomi” evokes a calendar, and “go” brings to mind the number five. Take five minutes each day to make Japanese reading a habit.

YomiGoYomi is a lightweight, native macOS app for learning Japanese. Read with furigana, listen to Japanese read aloud on your Mac, and practice shadowing one sentence at a time. Save words in context, review them, and track your daily reading in the calendar.

Use the built-in macOS voices for reading, or connect your local VOICEVOX engine for more character voices and singing. [Official website](https://ixiehao.github.io/Yomigoyomi/)

![Reading a Japanese story with furigana, read-aloud controls, an English translation, and a reading check-in](website/assets/optimized/v0.1.23/reader-en.webp)

## What you can do

- **Read at your pace:** Explore short readings and classic excerpts with optional furigana and translations.
- **Listen and practice:** Hear Japanese read aloud, adjust the speed, and repeat sentences with shadowing.
- **Learn through songs:** Listen to melodies and practice lyrics line by line; optional VOICEVOX adds singing voices.
- **Remember what you read:** Save words with their original sentences, review them, and track reading in the calendar.
- **Bring your own material:** Import articles and lyrics, or add readings from the monthly library. Your study data stays on your Mac.

## Install

Download the Apple silicon or Intel DMG, open it, and drag YomiGoYomi into Applications. Both versions require macOS 14 or later. [Download the latest release](https://github.com/ixiehao/Yomigoyomi/releases/latest)

## Getting started

- **Read and listen.** Pick a reading from the Library, including Aozora Bunko excerpts and short articles. Turn on furigana or translations as needed, use Read aloud or Shadowing, and right-click words to save them for review.
- **Sing along.** Open Lyrics to practice a classic Japanese song, import lyrics from TXT, HTML, PDFs or images, or open a local MIDI with timed lyrics. Hover over a line to play, pause, or replay it. Connect VOICEVOX in Settings to enable synthesized singing. [VOICEVOX](https://voicevox.hiroshiba.jp/)
  - **Want to sing the song yourself?** [Sing Your Way Up](https://ixiehao.github.io/SingYourWayUp/) is a free, open-source Mac app from the same developer that helps you practise your own recording line by line: import your audio and lyrics, loop a line, slow it down and lower the key. It is a preview for Apple silicon Macs running macOS 14 or later.
- **Import your own readings.** Use **File → Import Articles** to add PDFs, images, text, or HTML. Reading history, saved words, and imported materials are stored on your Mac.

The installer includes a small selection of classic readings. The monthly library is available separately. Choose **Library → Import Monthly Issue** to add an issue and keep its readings and translations on your Mac. [December 2026 issue](library/Yomigoyomi-Library-2026-12.json) · [January 2027 issue](library/Yomigoyomi-Library-2027-01.json)

Every bundled reading and song includes an offline translation. For imported text, choose **Translate on This Mac**. The first download is about 38 MB for English or 75 MB for Chinese. Translation runs on your Mac and works offline after setup.

## Screenshots

**Practice a song**

![Japanese song practice with furigana, line playback controls, and an English translation](website/assets/optimized/v0.1.23/lyrics-en.webp)

### Toolbars

**Read aloud**

![Reading toolbar with playback speed, furigana, and translation controls](website/assets/optimized/v0.1.23/reading-en.webp)

**Play a song**

![Song toolbar with singing, melody playback, and a singing voice selector](website/assets/optimized/v0.1.23/song-en.webp)

**Choose a reading voice**

![Japanese reading voice selector and Preview button in Settings](website/assets/optimized/v0.1.23/voice-en.webp)

## Build from source

Build and check with the Xcode command-line tools, Node.js, and Python 3.9 or later.

```sh
./scripts/check.sh
./scripts/build-mac.sh
open .build/Yomigoyomi.app
```

See the [developer guide](docs/README.md) and [macOS packaging guide](docs/macos-packaging.md).

## License

The code, original logo, and documentation use the MIT License. Readings, scores, and dictionaries have their own source and license information. [MIT License](LICENSE) · [Content and credits](docs/content.md) · [Dictionary licenses](docs/dictionary.md)
