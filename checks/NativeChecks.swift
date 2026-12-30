import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

@main
struct NativeChecks {
    private static func checkLocalTranslation() async throws {
        let long = String(repeating: "春がきた。", count: 80)
        let parts = LightTranslation.parts(long)
        check(parts.count > 1 && parts.allSatisfy { $0.count <= 220 && $0.hasSuffix("。") }
              && parts.joined() == long, "local machine translation splits long text at punctuation")

        guard let path = ProcessInfo.processInfo.environment["YOMIGOYOMI_TEST_TRANSLATION_CACHE"] else { return }
        let engine = LightTranslation(resources: URL(fileURLWithPath: "Resources/Translation"),
                                      cache: URL(fileURLWithPath: path))
        let fixture = ["空は青いです。", "今日は日本語の本を読みます。"]
        let english = try await engine.translate(fixture, to: .en)
        let simplified = try await engine.translate(fixture, to: .simplified)
        let traditional = try await engine.translate(fixture, to: .traditional)
        check(english.count == fixture.count && english[0].lowercased().contains("blue")
              && english[1].lowercased().contains("book"), "Bergamot Japanese to English preserves row order")
        check(simplified.count == fixture.count && simplified[0].contains("蓝") && simplified[1].contains("书"),
              "Bergamot Japanese to Simplified Chinese preserves row order")
        check(traditional.count == fixture.count && traditional[0].contains("藍") && traditional[1].contains("書"),
              "Bergamot Japanese to Traditional Chinese preserves row order")
        print("On-device translation: \(english) / \(simplified) / \(traditional)")
    }

    private static func checkMonthlyCatalogue() async throws {
        guard let directory = ProcessInfo.processInfo.environment["YOMIGOYOMI_TEST_MONTHLY_SITE"] else { return }
        let library = URL(fileURLWithPath: directory).appending(path: "library")
        func fixture(_ url: URL, limit: Int) async throws -> Data {
            check(url.host == "ixiehao.github.io" && url.path.hasPrefix("/Yomigoyomi/library/"),
                  "monthly downloads use the official library")
            let data = try Data(contentsOf: library.appending(path: url.lastPathComponent))
            check(data.count <= limit, "monthly downloads have an enforced size bound")
            return data
        }
        let issues = try await MonthlyLibrary.catalogue(fetch: fixture)
        check(!issues.isEmpty, "generated website contains a monthly issue")
        let newest = issues[0]
        let articles = try await MonthlyLibrary.articles(for: newest, fetch: fixture)
        check(articles.count == newest.articleCount, "downloads and validates generated monthly issue")
        do {
            _ = try await MonthlyLibrary.articles(for: newest) { url, limit in
                var data = try await fixture(url, limit: limit)
                data[0] ^= 1
                return data
            }
            check(false, "rejects a changed monthly download")
        } catch {
            check((error as? CocoaError)?.code == .fileReadCorruptFile, "rejects monthly issue with mismatched digest")
        }
        print("Monthly catalogue passed: \(issues.count) issues, newest \(newest.month), download and digest validation.")
    }

    @MainActor
    static func main() async throws {
        let fixtures = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try await checkLocalTranslation()
        try await checkMonthlyCatalogue()
        try await checkOfficialUpdates()
        let voiceVoxSample = Data("""
            [{"name":"テスト音声","styles":[
              {"id":1,"name":"旧版"},
              {"id":2,"name":"トーク","type":"talk"},
              {"id":3,"name":"新版","type":"streaming_talk"},
              {"id":4,"name":"ハミング","type":"frame_decode"},
              {"id":5,"name":"歌","type":"sing"}
            ]}]
            """.utf8)
        let voiceVoxStyles = try VoiceVox.speakingVoices(from: voiceVoxSample)
        check(voiceVoxStyles.compactMap { $0["id"] } == ["voicevox:1", "voicevox:2", "voicevox:3"],
              "VOICEVOX accepts legacy and streaming speaking styles and excludes singing styles")
        let (teacher, singers) = try VoiceVox.singingCatalog(from: voiceVoxSample)
        check(teacher == 5 && singers.map(\.id) == [4], "singing picker includes only synthesis-capable styles")
        let query = Data(#"{"prePhonemeLength":0.1,"postPhonemeLength":0.1,"accent_phrases":[{"moras":[{"text":"フ"},{"text":"シ"},{"text":"ギ"}]}]}"#.utf8)
        let padded = try VoiceVox.speechSettings(from: query, speed: 0.75, delay: 0.3, leadingSilence: 0.4)
        let paddedQuery = try JSONSerialization.jsonObject(with: padded) as! [String: Any]
        check(paddedQuery["prePhonemeLength"] as? Double == 0.4 && paddedQuery["postPhonemeLength"] as? Double == 0.3
              && paddedQuery["speedScale"] as? Double == 0.75 && paddedQuery["accent_phrases"] != nil,
              "short-word synthesis keeps all moras and includes leading and trailing audio")
        let ordinary = try VoiceVox.speechSettings(from: query, speed: 1, delay: 0.16, leadingSilence: 0)
        let ordinaryQuery = try JSONSerialization.jsonObject(with: ordinary) as! [String: Any]
        check(ordinaryQuery["prePhonemeLength"] as? Double == 0.1 && ordinaryQuery["postPhonemeLength"] as? Double == 0.16,
              "article speech retains its ordinary timing")
        let scoreXML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
            <score-partwise version="4.0">
              <part-list><score-part id="P1"><part-name>Voice</part-name></score-part></part-list>
              <part id="P1"><measure number="1">
                <attributes><divisions>2</divisions></attributes>
                <direction><sound tempo="120"/></direction>
                <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>
                  <lyric number="1"><text>キョ</text></lyric></note>
                <note><pitch><step>D</step><alter>1</alter><octave>4</octave></pitch><duration>3</duration>
                  <lyric number="1"><text>う</text></lyric></note>
                <note><rest/><duration>2</duration></note>
                <direction><sound tempo="60"/></direction>
                <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><tie type="start"/>
                  <lyric><text>は</text></lyric></note>
                <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><tie type="stop"/></note>
              </measure></part>
            </score-partwise>
            """
        let importedScore = try MusicXMLImport.decode(Data(scoreXML.utf8))
        check(importedScore.vocals == [["きょ う", "は"]], "imports local kana lyric and normalizes katakana")
        check(importedScore.phrases == [[[60, 0.5], [63, 1.5], [0, 1]], [[64, 2]]],
              "uses MusicXML duration and tempo, preserves rests, and joins tied notes")
        let scoreClips = try importedScore.clips(speed: 1, frameRate: 93.75)
        check(scoreClips.map { $0.notes.compactMap(\.key) } == [[60, 63], [64]], "local score uses the existing singing engine")
        try Data(scoreXML.utf8).write(to: fixtures.appending(path: "practice.musicxml"))
        let midi = midiFixture()
        let practice = try MIDIPracticeFile(data: midi)
        check(practice.lines.map(\.text) == ["あめ", "そら"], "reads Shift-JIS XF karaoke and handles line controls")
        check(practice.lines.map(\.seconds) == [0, 0.5], "MIDI lyric positions use the score tempo")
        check(practice.playback.count < midi.count, "playback receives the standard MIDI chunks")
        check((try? MIDIPracticeFile(data: Data(midi.dropLast()))) == nil, "rejects a truncated XF chunk")
        check((try? MIDIPracticeFile(data: practice.playback)) == nil, "reports missing lyrics in instrumental MIDI")
        try midi.write(to: fixtures.appending(path: "MIDI練習.mid"))
        let kar = karFixture(marked: true)
        let karPractice = try MIDIPracticeFile(data: kar)
        check(karPractice.lines.map(\.text) == ["あめ", "そら"]
              && karPractice.lines.map(\.seconds) == [0, 0.5],
              "reads UTF-8 KAR text-event lyrics at their timed positions")
        check((try? MIDIPracticeFile(data: karFixture(marked: false))) == nil,
              "ordinary MIDI text without the karaoke marker is not treated as lyrics")
        try kar.write(to: fixtures.appending(path: "KAR練習.kar"))
        let midiPlayer = MIDIPracticePlayer()
        let karDuration = try midiPlayer.open(karPractice.playback)
        check(karDuration >= 0.5, "macOS playback opens a KAR file")
        let midiDuration = try midiPlayer.open(practice.playback)
        check(midiDuration >= 1, "macOS playback opens the imported MIDI")
        var reachedLyricEnd = false
        midiPlayer.onProgress = { seconds, playing in
            if !playing && abs(seconds - 0.35) < 0.01 { reachedLyricEnd = true }
        }
        midiPlayer.onError = {
            check(false, "starts real MIDI playback (requires a macOS environment with working Core Audio)")
        }
        midiPlayer.play(from: 0.1, until: 0.35)
        for _ in 0..<40 {
            if reachedLyricEnd { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        check(reachedLyricEnd, "single-line MIDI playback stops at the selected lyric boundary")
        midiPlayer.close()
        print("Real MIDI playback passed: KAR and MIDI opened; selected lyric stopped at 0.35 seconds.")
        let pianoXML = """
            <score-partwise><part id="P1"><measure number="1">
              <attributes><divisions>2</divisions><time><beats>2</beats><beat-type>4</beat-type></time></attributes>
              <direction><sound tempo="60"/></direction>
              <note><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration><staff>1</staff></note>
              <note><chord/><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration><staff>1</staff></note>
              <backup><duration>4</duration></backup>
              <note><pitch><step>G</step><octave>3</octave></pitch><duration>4</duration><staff>2</staff></note>
            </measure></part></score-partwise>
            """
        let accompaniment = try MusicXMLAccompaniment.decode(Data(pianoXML.utf8))
        let accompanimentDuration = try midiPlayer.open(accompaniment)
        check(abs(accompanimentDuration - 2) < 0.01, "chords and both staves play together at the printed tempo")
        check((try? MIDIPracticeFile(data: accompaniment)) == nil, "instrumental scores do not claim timed lyrics")
        midiPlayer.close()
        let combined = try MusicXMLAccompaniment.decode([Data(pianoXML.utf8), Data(pianoXML.utf8)])
        let combinedDuration = try midiPlayer.open(combined)
        check(abs(combinedDuration - 4) < 0.01, "separate recognized sheets play in sequence")
        midiPlayer.close()

        let numberedFirst = fixtures.appending(path: "Page-2.png")
        let numberedLast = fixtures.appending(path: "Page-10.png")
        try numberedPage(["1", "2", "3", "0"], at: numberedFirst)
        try numberedPage(["5", "6", "5", "1"], at: numberedLast)
        let numbered = try NumberedScoreImport.recognize([numberedLast, numberedFirst], header: .defaultValue)
        check(numbered.measures.count == 2 && numbered.measures[0].map(\.pitch) == [72, 62, 64, nil],
              "recognizes numbered melody, an octave dot, and a rest in filename order")
        check(numbered.measures.flatMap { $0 }.allSatisfy { $0.ticks == 8 }, "numbered quarter notes retain their durations")
        let melody = try MusicXMLAccompaniment.decode(numbered.xml())
        let melodyDuration = try midiPlayer.open(melody)
        check(abs(melodyDuration - 4) < 0.01, "numbered melody can be played through macOS")
        let lines = ScoreLyricAlignment.lyrics(in: [["あおい", "さくら"]])
        let times = try ScoreLyricAlignment.draft(midi: melody, lyrics: lines, duration: melodyDuration)
        check(times == [0, 2], "the lyric alignment detects the phrase break in a numbered score")
        check(!ScoreLyricAlignment.isOrdered(times.reversed(), duration: melodyDuration), "reversed lyric times cannot be saved")
        midiPlayer.close()
        struct BuiltinSong: Decodable { let song: SingingScore }
        let songData = try Data(contentsOf: URL(fileURLWithPath: "Resources/songs.json"))
        let songs = try JSONDecoder().decode([BuiltinSong].self, from: songData)
        for entry in songs {
            let score = entry.song
            for speed in [0.75, 1, 1.25] {
                let lineCount = score.vocals.count * score.phrases.count
                let clips = try score.clips(speed: speed, frameRate: 93.75)
                check(clips.count == lineCount, "each lyric line has a singing clip")
                check(clips.allSatisfy { $0.notes.first?.key == nil && $0.notes.last?.key == nil },
                      "singing scores are padded with rest notes")
                let excerptedPitches = clips.flatMap { $0.notes.compactMap(\.key) }
                check(excerptedPitches.count >= score.phrases.flatMap { $0 }.filter { $0[0] > 0 }.count * score.vocals.count,
                      "syllable subdivisions retain pitched notes")
            }
        }
        let sentence = "明日は晴れ。東京に行きます。手袋を買います。"
        let html = fixtures.appending(path: "HTML試読.html")
        let txt = fixtures.appending(path: "日記.txt")
        try Data(sentence.utf8).write(to: txt)
        try Data("""
            <!doctype html><html lang="ja"><head><title>Sample</title></head><body>
            <nav>このナビは取り込まない</nav><main><p>今日は<ruby>東京<rt>とうきょう</rt></ruby>で本を読みました。</p>
            <p>明日も図書館に行きます。</p><script>throw "imported JavaScript should never run";</script></main></body></html>
            """.utf8).write(to: html)
        let png = fixtures.appending(path: "画像の日本語.png")
        let textPDF = fixtures.appending(path: "文字のPDF.pdf")
        let scannedPDF = fixtures.appending(path: "スキャンのPDF.pdf")
        let rect = CGRect(x: 0, y: 0, width: 960, height: 215)
        let bitmap = CGContext(data: nil, width: Int(rect.width), height: Int(rect.height), bitsPerComponent: 8,
                               bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paint("日本語の本を毎日読みます。", on: bitmap, rect: rect)
        let image = bitmap.makeImage()!
        let writer = CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(writer, image, nil)
        precondition(CGImageDestinationFinalize(writer))
        try pdf(textPDF, rect: rect) { paint("新しい日本語の物語を読みます。", on: $0, rect: rect) }
        try pdf(scannedPDF, rect: rect) { $0.draw(image, in: rect) }

        check(Furigana.annotate("東京に行きます。").contains("東京《とうきょう》"), "automatic ruby")
        check(Furigana.annotate("日本《にっぽん》へ行く").contains("日本《にっぽん》"), "preserve source ruby")
        let oldSongTitle = "〔红莲〕〔华〕"
        let oldSongVerses = [
            ["〔强〕くなる", "〔仆〕を〔连〕れて〔进〕め", "〔谁〕かの〔梦〕"],
            ["走《そう》〔马灯〕", "悲《ひ》〔鸣〕の风《かぜ》", "〔日本｜にっぽん〕"],
        ]
        let correctedVerses = [
            ["強《つよ》{く}なる", "僕《ぼく》を連《つ》{れ}て進《すす》{め}", "誰《だれ》かの夢《ゆめ》"],
            ["走馬灯《そうまとう》", "悲鳴《ひめい》の風《かぜ》", "〔日本｜にっぽん〕"],
        ]
        let repair = Furigana.completeSong(title: oldSongTitle, paragraphs: oldSongVerses)
        check(repair.title == "〔紅蓮華｜ぐれんげ〕" && repair.paragraphs == correctedVerses,
              "recover old simplified lyrics and preserve existing readings")
        check(Furigana.completeSong(title: "別の曲", paragraphs: [["〔梦〕"]]).paragraphs == [["〔梦〕"]],
              "song-specific spelling repairs do not rewrite other lyrics")
        let wordGlosses = WordGlosses()
        check(wordGlosses.meaning(for: "雨", reading: "アメ", locale: "zh-Hans")?.contains("雨天") == true,
              "look up simplified Chinese gloss offline using either kana script")
        check(wordGlosses.meaning(for: "雨", reading: "あめ", locale: "zh-Hant")?.contains("陰雨天氣") == true
              && wordGlosses.meaning(for: "雨", reading: "あめ", locale: "en")?.hasPrefix("rain") == true
              && wordGlosses.meaning(for: "雨", reading: "あめ", locale: "ja")?.contains("しずく") == true,
              "all interface locales have offline glosses")
        check(wordGlosses.meaning(for: "雨", reading: "べつ", locale: "en") == nil,
              "a conflicting reading does not return the wrong homograph")
        let plain = try ArticleImport.extract(txt)
        check(plain.text == sentence && plain.label == "文本", "plain text extraction")
        let web = try ArticleImport.extract(html)
        check(web.isHTML && web.text.contains("<ruby>"), "HTML extraction")
        let pdfText = try ArticleImport.extract(textPDF)
        check(pdfText.text.contains("物語"), "PDF text layer")
        if CommandLine.arguments.contains("--ocr") {
            let recognizedImage = try ArticleImport.extract(png)
            let recognizedPDF = try ArticleImport.extract(scannedPDF)
            check(recognizedImage.text.contains("毎日"), "image OCR")
            check(recognizedPDF.text.contains("日本語"), "scanned PDF OCR")
            let document = PDFDocument(url: textPDF)!
            let scan = PDFDocument(url: scannedPDF)!
            document.insert(scan.page(at: 0)!, at: 0)
            let mixedPDF = fixtures.appending(path: "混在.pdf")
            check(document.write(to: mixedPDF), "mixed PDF fixture")
            let lyricInputs = try [png, scannedPDF, mixedPDF].map(ArticleImport.extract)
            for input in lyricInputs {
                let lyric = try ArticleImport.article(title: input.title, label: input.label, raw: input.text, asLyrics: true)
                let verses = lyric["paragraphs"] as? [[String]]
                check(lyric["libraryCategory"] as? String == "songs" && verses?.first?.first?.contains("日本語") == true,
                      "recognizes lyrics in an image or PDF and routes them into the lyrics collection")
                if input.title == "混在" {
                    check(verses?.count == 2 && verses?.last?.first?.contains("物語") == true,
                          "keeps two PDF pages together with a verse break")
                }
            }
            let mixed = try ArticleImport.PDFSource(mixedPDF)
            let pages = try mixed.articles(from: mixed.layout(for: [1, 2]))
            let body = pages.compactMap { ($0["paragraphs"] as? [[String]])?.flatMap { $0 }.joined() }
            check(pages.count == 1 && body[0].contains("毎日") && body[0].contains("物語"),
                  "mixed scan and text pages combine without a chapter break")
            check(pages[0]["pdfPage"] as? Int == 1 && pages[0]["pdfEndPage"] as? Int == 2,
                  "merged PDF article retains its source page range")
        }

        let samples: [[PDFLine]] = [
            [.init(text: "第一章 はじまり", top: 0.12, height: 0.05), .init(text: "雨が降ってきました。", top: 0.24, height: 0.02)],
            [.init(text: "川の水も増えていきます。", top: 0.13, height: 0.02),
             .init(text: "第二章 川を渡る", top: 0.44, height: 0.05), .init(text: "橋を探しました。", top: 0.55, height: 0.02)],
            [.init(text: "ようやく村へ着きました。", top: 0.14, height: 0.02)],
        ]
        let sections = PDFSections.split(pages: samples, bookmarks: [], filename: "練習")
        check(sections.count == 2 && sections[0].lastPage == 2 && sections[0].text.contains("川の水")
              && sections[1].firstPage == 2 && sections[1].lastPage == 3, "chapter boundaries can be inside a page")
        let bookmarked = PDFSections.split(pages: samples, bookmarks: [.init(page: 2, top: 0.44, title: "川を渡る")], filename: "練習")
        check(bookmarked.count == 2 && bookmarked[1].title == "川を渡る", "bookmarks provide section titles and positions")
        let feedURL = URL(string: "https://example.invalid/rss.xml")!
        let rss = try ReadingFeed.parse(Data("""
            <rss version="2.0"><channel><title>日報</title><item><guid>one</guid><title>雨</title>
            <link>/news/1</link><description><![CDATA[<p>今日は雨です。</p>]]></description></item></channel></rss>
            """.utf8), url: feedURL)
        check(rss.title == "日報" && rss.entries[0].isHTML && rss.entries[0].link == "https://example.invalid/news/1", "RSS item is parsed with an HTTPS source")
        let atom = try ReadingFeed.parse(Data("""
            <feed xmlns="http://www.w3.org/2005/Atom"><title>新報</title><entry><id>test</id><title>東京</title>
            <link href="javascript:alert(1)"/><summary>東京のニュース。</summary></entry></feed>
            """.utf8), url: feedURL)
        check(atom.entries[0].link.isEmpty && atom.entries[0].text == "東京のニュース。", "Atom extracts plain content without unsafe links")

        let article = try ArticleImport.article(title: plain.title, label: plain.label, raw: plain.text)
        let paragraphs = article["paragraphs"] as? [[String]]
        check(paragraphs?.first?.count == 3, "sentence splitting")
        check(paragraphs?.first?[2].contains("手袋《てぶくろ》") == true, "imported annotation")
        let db = ReadingStorage()
        try db.open(builtins: [])
        let first = try db.add(article)
        let duplicate = try db.add(article)
        check(first && !duplicate, "SQLite duplicate handling")
        let id = article["id"] as! String
        try db.revise(id: id, paragraphs: [["手袋《てぶくろ》です。"]])
        try db.save(["version": 1, "ruby": false])
        let restarted = ReadingStorage()
        try restarted.open(builtins: [])
        let saved = try restarted.settings()
        let loaded = try restarted.articles()
        check(saved?["ruby"] as? Bool == false, "settings persist")
        check(loaded.first?["paragraphs"] as? [[String]] == [["手袋《てぶくろ》です。"]], "article revision persists")
        let catalogURL = URL(fileURLWithPath: "Resources/articles.json")
        let catalogData = try Data(contentsOf: catalogURL)
        let catalog = try ReaderBackup.articles(JSONSerialization.jsonObject(with: catalogData))
        check(catalog.count == 13 && catalog.contains { $0["id"] as? String == "tech-regenerative-braking" },
              "article archive accepts the public reading catalog")
        let merged = try restarted.merge(catalog)
        check(merged == catalog.count, "merging catalog and local articles")
        let archive = try restarted.archive()
        check(archive.count == catalog.count + 1, "archive contains imported and built-in articles")
        let validated = try ReaderBackup.articles(archive)
        check(validated.count == archive.count, "archive round trip")
        let issueURL = URL(fileURLWithPath: "library/Yomigoyomi-Library-2026-12.json")
        var monthlyEnvelope = try ReaderBackup.read(issueURL)
        let monthly = try ReaderBackup.monthlyIssue(monthlyEnvelope)
        check(monthly.count == 11, "validates all December content and translations")
        let importedIssue = try restarted.merge(monthly, monthly: true)
        let sameIssue = try restarted.merge(monthly, monthly: true)
        check(importedIssue == 11 && sameIssue == 0, "the first monthly import upgrades existing entries without duplicates")
        let editedID = "aozora-000752"
        try restarted.revise(id: editedID, paragraphs: [["私が直した本文です。"]])
        try restarted.remove(id: "aozora-000042")
        monthlyEnvelope["revision"] = 2
        let newerIssue = try ReaderBackup.monthlyIssue(monthlyEnvelope)
        let reapplied = try restarted.merge(newerIssue, monthly: true)
        let downgrade = try restarted.merge(monthly, monthly: true)
        let monthlyRestart = ReadingStorage()
        try monthlyRestart.open(builtins: [])
        let manualEntry = try monthlyRestart.article(id: editedID)
        let revisedEntry = try monthlyRestart.article(id: "aozora-000689")
        let preservedSelection = try monthlyRestart.articles()
        check(reapplied == 9 && downgrade == 0 && manualEntry["paragraphs"] as? [[String]] == [["私が直した本文です。"]],
              "newer monthly issues preserve local edits and reject downgrades")
        check(!preservedSelection.contains { $0["id"] as? String == "aozora-000042" }
              && revisedEntry["monthlyRevision"] as? Int == 2 && revisedEntry["passageTranslation"] != nil,
              "monthly translations, version, and hidden state survive reopening")
        var incomplete = monthlyEnvelope["articles"] as! [[String: Any]]
        incomplete[0].removeValue(forKey: "passageTranslation")
        monthlyEnvelope["articles"] = incomplete
        check((try? ReaderBackup.monthlyIssue(monthlyEnvelope)) == nil, "rejects issues missing a supplied translation")
        let legacy: [[String: Any]] = (1...3).map { page in
            ["id": SuzukiCollection.itemID(page), "category": "import", "paragraphs": [[String]](), "facsimilePage": page]
        }
        _ = try restarted.merge(legacy)
        try restarted.remove(id: SuzukiCollection.itemID(3))
        let pending = try restarted.suzukiPagesToRead()
        check(pending == [1, 2], "migration skips deleted Suzuki articles")
        let editedPage = [["修正した本文です。"]]
        try restarted.revise(id: SuzukiCollection.itemID(2), paragraphs: editedPage)
        let recognized = (1...3).map { SuzukiCollection.ReadingPage(number: $0, paragraphs: [["本文《ほんぶん》です。"]]) }
        try restarted.saveSuzukiPages(recognized)
        let migrated = try restarted.articles().filter { $0["facsimilePage"] != nil }
        check(migrated.count == 2 && migrated.first?["paragraphs"] as? [[String]] == recognized[0].paragraphs
              && migrated.last?["paragraphs"] as? [[String]] == editedPage, "migration saves text and preserves article edits")
        let categoryID = "category-00000000000000000000000000000001"
        try restarted.setCategory(id: categoryID, name: "旅行", hidden: false)
        try restarted.setCategory(id: categoryID, name: "旅", hidden: false)
        try restarted.setCategory(id: "mechanical", name: "", hidden: true)
        let categoryBackup = try ReaderBackup.categories(restarted.categoryChanges())
        check(categoryBackup.count == 2 && categoryBackup.first?["name"] as? String == "旅"
              && categoryBackup.last?["hidden"] as? Int == 1, "library categories persist and archive together")
        let moved = try restarted.applyBatch([id, SuzukiCollection.itemID(1), "missing"], category: categoryID)
        let movedArticle = try restarted.article(id: id)
        check(moved == 2 && movedArticle["libraryCategory"] as? String == categoryID, "batch move updates visible articles and ignores missing ones")
        try restarted.saveFeed(url: feedURL.absoluteString, title: rss.title)
        let feeds = try restarted.feeds()
        check(feeds.count == 1 && feeds.first?["title"] as? String == rss.title, "feed subscriptions are stored locally")
        let preferences = ReaderBackup.preferences(["language": "ja", "fontSize": 30, "words": ["private"],
                                                  "repository": "owner/repo", "singerStyle": "3003"])
        check(preferences["language"] as? String == "ja" && preferences["fontSize"] as? Int == 30
                && preferences["singerStyle"] as? String == "3003" && preferences["words"] == nil
                && preferences["repository"] == nil,
              "preferences preserve the singer and ignore the obsolete update repository")
        let oldSongID = "import-test-legacy-song-ruby"
        let savedTimes = [0.0, 1.0]
        let scoreMIDI = accompaniment.base64EncodedString()
        let didAddSong = try restarted.add([
            "id": oldSongID, "category": "import", "libraryCategory": "songs", "title": oldSongTitle,
            "paragraphs": oldSongVerses, "songRubyComplete": 1, "scoreMIDI": scoreMIDI,
            "scoreTiming": ["times": savedTimes, "lyrics": Array(ScoreLyricAlignment.lyrics(in: oldSongVerses).prefix(2).map(\.text))],
        ])
        check(didAddSong, "seed a song already marked as checked by the old version")
        try restarted.completeImportedSongRuby()
        let reopened = ReadingStorage()
        try reopened.open(builtins: [])
        try reopened.completeImportedSongRuby()
        let fixedSong = try reopened.article(id: oldSongID)
        let fixedTiming = fixedSong["scoreTiming"] as? [String: Any]
        check(fixedSong["title"] as? String == repair.title && fixedSong["paragraphs"] as? [[String]] == correctedVerses,
              "older completion markers are retried and repaired lyrics persist after reopening")
        check(fixedSong["scoreMIDI"] as? String == scoreMIDI && fixedTiming?["times"] as? [Double] == savedTimes
                && fixedTiming?["lyrics"] as? [String] == Array(ScoreLyricAlignment.lyrics(in: correctedVerses).prefix(2).map(\.text)),
              "the spelling upgrade retains MIDI and existing lyric alignment")
        print("Article extraction, automatic ruby, SQLite, and persistence passed.")
    }

    private static func checkOfficialUpdates() async throws {
        let release = ReleaseCheck.projectURL.appending(path: "releases/tag/v0.1.18")
        let foreign = "https://github.com/another/project/releases/tag/v0.1.18"
        func response(_ request: URLRequest, _ code: Int, headers: [String: String] = [:],
                      body: Data = Data()) -> (Data, URLResponse) {
            (body, HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!)
        }

        let newer = await ReleaseCheck.latest(current: "0.1.9") { request in
            check(request.url == ReleaseCheck.latestURL && request.httpMethod == "HEAD", "update uses the official release URL")
            return response(request, 302, headers: ["Location": release.absoluteString])
        }
        check(newer == ["key": "updateAvailable", "version": "v0.1.18", "url": release.absoluteString],
              "numeric version check accepts the official stable tag")
        let current = await ReleaseCheck.latest(current: "0.1.18") { request in
            response(request, 302, headers: ["Location": release.absoluteString])
        }
        check(current["key"] == "updateCurrent", "matching package version is current")

        for prerelease in [false, true] {
            let fallback = await ReleaseCheck.latest(current: "0.1.9") { request in
                if request.httpMethod == "HEAD" { return response(request, 302, headers: ["Location": foreign]) }
                check(request.url?.host == "api.github.com", "invalid redirect falls back to the official API")
                let body = try JSONSerialization.data(withJSONObject: ["draft": false, "prerelease": prerelease,
                    "tag_name": "v0.1.18", "html_url": release.absoluteString])
                return response(request, 200, body: body)
            }
            check(fallback["key"] == (prerelease ? "updateError" : "updateAvailable"), "API rejects prereleases")
        }
        let noRelease = await ReleaseCheck.latest(current: "0.1.9") { request in response(request, 404) }
        check(noRelease["key"] == "updateNone", "no stable release is reported separately")
        let offline = await ReleaseCheck.latest(current: "0.1.9") { _ in throw URLError(.notConnectedToInternet) }
        check(offline["key"] == "updateOffline", "offline status is reported separately")
        let limited = await ReleaseCheck.latest(current: "0.1.9") { request in
            check(request.httpMethod == "HEAD", "rate limiting avoids a second request")
            return response(request, 429, headers: ["Retry-After": "120"])
        }
        check(limited["key"] == "updateRateLimited" && (Double(limited["retryAt"] ?? "") ?? 0) > Date().timeIntervalSince1970 + 100,
              "rate limit honors the retry time")
        check(AboutVersion.copyValue(version: "0.1.23", build: "25") == "読みごよみ 0.1.23 (25)", "about version includes the distinct build")
        check(AboutVersion.copyValue(version: "0.1.23", build: "0.1.23") == "読みごよみ 0.1.23", "about version omits a duplicate build")
        check(AboutVersion.copyValue(version: "0.1.23", build: nil) == "読みごよみ 0.1.23", "about version works without a build")
        check(AboutVersion.copyValue(version: nil, build: "25") == "読みごよみ 25", "about version falls back to the build")
        check(AboutVersion.copyValue(version: nil, build: nil) == nil, "about version does not invent missing metadata")
        check(ReleaseCheck.website(for: "zh-Hans").absoluteString == "https://ixiehao.github.io/Yomigoyomi/zh-hans/"
              && ReleaseCheck.website(for: "en").absoluteString == "https://ixiehao.github.io/Yomigoyomi/",
              "about links target the selected website language")
    }

    private static func midiFixture() -> Data {
        func chunk(_ name: String, _ bytes: [UInt8]) -> [UInt8] {
            Array(name.utf8) + [0, 0, 0, UInt8(bytes.count)] + bytes
        }
        let header = chunk("MThd", [0, 0, 0, 1, 0, 96])
        let track = chunk("MTrk", [
            0, 0xff, 0x51, 3, 0x07, 0xa1, 0x20, 0, 0x90, 60, 95, 96, 0x80, 60, 0,
            0, 0x90, 64, 95, 96, 0x80, 64, 0, 0, 0xff, 0x2f, 0,
        ])
        let cue = Array("$Lyrc:1:0:JP".utf8)
        let first = Array("<あめ/".data(using: .shiftJIS)!)
        let second = Array("そら".data(using: .shiftJIS)!)
        let karaoke = chunk("XFKM", [0, 0xff, 7, UInt8(cue.count)] + cue
            + [0, 0xff, 5, UInt8(first.count)] + first + [96, 0xff, 5, UInt8(second.count)] + second)
        return Data(header + track + karaoke)
    }

    private static func karFixture(marked: Bool) -> Data {
        func chunk(_ name: String, _ bytes: [UInt8]) -> [UInt8] {
            Array(name.utf8) + [0, 0, 0, UInt8(bytes.count)] + bytes
        }
        func text(_ value: String, delta: UInt8 = 0) -> [UInt8] {
            let bytes = Array(value.utf8)
            return [delta, 0xff, 1, UInt8(bytes.count)] + bytes
        }
        let header = chunk("MThd", [0, 1, 0, 2, 0, 96])
        let marker = marked ? text("@KMIDI KARAOKE FILE") : text("ordinary note")
        let metadata = chunk("MTrk", marker + [0, 0x90, 60, 95, 96, 0x80, 60, 0, 0, 0xff, 0x2f, 0])
        let lyrics = text("@LJPN") + text("\\あめ") + text("/そら", delta: 96)
            + [0, 0xff, 0x2f, 0]
        return Data(header + metadata + chunk("MTrk", lyrics))
    }

    private static func check(_ condition: @autoclosure () -> Bool, _ name: String) {
        if !condition() {
            FileHandle.standardError.write(Data("Failed: \(name)\n".utf8))
            exit(1)
        }
    }

    private static func paint(_ text: String, on context: CGContext, rect: CGRect) {
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        let type = CTFontCreateWithName("HiraginoSans-W5" as CFString, 44, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): type,
            NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        context.textPosition = CGPoint(x: 45, y: 100)
        CTLineDraw(line, context)
    }

    private static func numberedPage(_ notes: [String], at url: URL) throws {
        let rect = CGRect(x: 0, y: 0, width: 720, height: 260)
        let context = CGContext(data: nil, width: 720, height: 260, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(rect)
        context.setFillColor(gray: 0, alpha: 1)
        for x in [90, 630] { context.fill(CGRect(x: x, y: 68, width: 4, height: 100)) }
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 48, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font
        ]
        for (index, digit) in notes.enumerated() {
            let x = 140 + 125 * index
            context.textPosition = CGPoint(x: x, y: 103)
            let text = NSAttributedString(string: digit, attributes: attributes)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
        }
        if notes.first == "1" { context.fillEllipse(in: CGRect(x: 150, y: 149, width: 7, height: 7)) }
        let writer = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(writer, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(writer))
    }

    private static func pdf(_ file: URL, rect: CGRect, render: (CGContext) -> Void) throws {
        var box = rect
        let context = CGContext(file as CFURL, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        render(context)
        context.endPDFPage()
        context.closePDF()
    }
}
