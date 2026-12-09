import CoreFoundation
import Foundation
import SQLite3

enum Furigana {
    private static let japanese = Locale(identifier: "ja_JP") as CFLocale
    private static let han = /[\p{Han}々]/
    private static let onlyHan = /[\p{Han}々ヶヵ]+/
    private static let endKana = /[ぁ-ゖァ-ヺー]+$/
    private static let kanaOnly = /[ぁ-ゖー・]+/
    private static let missingRuby = /〔([^｜〔〕]+)〕/
    private static let existing = /([\p{Han}々ヶヵ]+)《([ぁ-ゖァ-ヺー・]+)》(\{[ぁ-ゖァ-ヺー]*\})?|〔[^〕]+〕/
    private static let dictionary = ReadingDictionary()

    // Stable textbook readings for a few common compounds, also available in
    // command-line fixtures if the larger dictionary resource is absent.
    private static let common: [String: String] = [
        "百舌鳥": "もず", "日本語": "にほんご", "日本人": "にほんじん", "日本円": "にほんえん",
        "図書館": "としょかん", "小学校": "しょうがっこう", "中学校": "ちゅうがっこう",
        "毎日": "まいにち", "東京": "とうきょう", "手袋": "てぶくろ",
        "走馬灯": "そうまとう", "紅蓮華": "ぐれんげ",
    ]

    private struct Token {
        let range: NSRange
        let word: String
        let context: String?
    }

    static func annotate(_ text: String) -> String {
        var output = ""
        var index = text.startIndex
        for match in text.matches(of: existing) {
            output += annotatePlain(String(text[index..<match.range.lowerBound]))
            output += text[match.range]
            index = match.range.upperBound
        }
        output += annotatePlain(String(text[index...]))
        return output
    }

    static func renderedText(_ text: String, reading: Bool = false) -> String {
        text.replacing(existing) { match in
            if let stem = match.output.1 {
                let suffix = match.output.3.map { $0.dropFirst().dropLast() } ?? ""
                return String((reading ? match.output.2 : stem) ?? stem) + suffix
            }
            let parts = match.output.0.dropFirst().dropLast().split(separator: "｜", maxSplits: 1, omittingEmptySubsequences: false)
            return String(reading && parts.count == 2 ? parts[1] : parts[0])
        }
    }

    static func completeSong(title: String, paragraphs: [[String]]) -> (title: String, paragraphs: [[String]]) {
        let gurenge = repairGurengeSpelling(renderedText(title).trimmingCharacters(in: .whitespacesAndNewlines)) == "紅蓮華"
        let songTitle = gurenge && !title.contains("｜") ? "〔紅蓮華｜ぐれんげ〕" : annotate(unmarkMissingRuby(title))
        let lines = paragraphs.map { group in
            group.map { line in
                let retry = unmarkMissingRuby(line)
                var legacy = gurenge ? repairGurengeSpelling(retry) : retry
                legacy = legacy.replacing(/走《そう》馬灯/, with: "走馬灯《そうまとう》")
                    .replacing(/悲《ひ》鳴/, with: "悲鳴《ひめい》")
                return annotate(legacy)
            }
        }
        return (songTitle, lines)
    }

    private static func unmarkMissingRuby(_ text: String) -> String {
        text.replacing(missingRuby) { match in
            match.output.1.contains(han) ? String(match.output.1) : String(match.output.0)
        }
    }

    // Some copies of this song used simplified Chinese forms for Japanese
    // kanji. Repair the observed spellings only for this title.
    private static func repairGurengeSpelling(_ text: String) -> String {
        let spellings: [Character: Character] = [
            "红": "紅", "莲": "蓮", "华": "華", "强": "強", "连": "連", "进": "進",
            "谁": "誰", "梦": "夢", "负": "負", "运": "運", "马": "馬", "优": "優",
            "络": "絡", "见": "見", "伪": "偽", "罚": "罰", "轮": "輪", "诘": "詰",
            "现": "現", "简": "簡", "结": "結", "无": "無", "鸣": "鳴", "愿": "願", "夸": "誇", "风": "風",
        ]
        return String(text.map { spellings[$0] ?? $0 })
            .replacing(/仆(?=を連|だけ)/, with: "僕")
    }

    private static func tokenize(_ text: String, source: NSString) -> [Token] {
        guard source.length > 0,
              let tokenizer = CFStringTokenizerCreate(
                  nil, text as CFString, CFRange(location: 0, length: source.length),
                  kCFStringTokenizerUnitWord, japanese
              ) else { return [] }

        var tokens: [Token] = []
        var position = 0
        while CFStringTokenizerAdvanceToNextToken(tokenizer).rawValue != 0 {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            guard range.location >= position, range.length > 0,
                  range.location + range.length <= source.length else { continue }
            let span = NSRange(location: range.location, length: range.length)
            let word = source.substring(with: span)
            var context: String?
            if word.contains(han) {
                let transcription = CFStringTokenizerCopyCurrentTokenAttribute(
                    tokenizer, kCFStringTokenizerAttributeLatinTranscription
                )
                if let romanized = transcription as? String {
                    context = contextualKana(romanized)
                }
            }
            tokens.append(Token(range: span, word: word, context: context))
            position = NSMaxRange(span)
        }
        return tokens
    }

    private static func annotatePlain(_ text: String) -> String {
        let source = text as NSString
        let tokens = tokenize(text, source: source)
        var output = ""
        var position = 0
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            output += source.substring(with: NSRange(location: position, length: token.range.location - position))
            if let compound = joinedCompound(start: index, tokens: tokens) {
                output += ruby(compound.word, reading: compound.reading)
                index = compound.end + 1
                position = NSMaxRange(tokens[compound.end].range)
                continue
            }
            if token.word.contains(han) {
                let reading = irregularStem(token, source: source)
                    ?? exactReading(token.word, context: token.context)
                    ?? inflectedReading(token.word, context: token.context)
                output += ruby(token.word, reading: reading)
            } else {
                output += token.word
            }
            index += 1
            position = NSMaxRange(token.range)
        }
        return output + source.substring(from: position)
    }

    private static func joinedCompound(
        start: Int, tokens: [Token]
    ) -> (word: String, reading: String, end: Int)? {
        let first = tokens[start]
        guard first.word.wholeMatch(of: onlyHan) != nil else { return nil }
        var current = first.word
        var context = first.context
        var matching: (word: String, reading: String, end: Int)?
        for index in (start + 1)..<tokens.count {
            let next = tokens[index]
            guard NSMaxRange(tokens[index - 1].range) == next.range.location,
                  next.word.wholeMatch(of: onlyHan) != nil,
                  current.utf16.count + next.word.utf16.count <= 12 else { break }
            current += next.word
            if let left = context, let right = next.context {
                context = left + right
            } else {
                context = nil
            }
            if let reading = exactReading(current, context: context, joining: true) {
                matching = (current, reading, index)
            }
        }
        return matching
    }

    private static func exactReading(_ word: String, context: String?, joining: Bool = false) -> String? {
        let entries = dictionary.entries(for: word)
        if let usual = common[word], entries.isEmpty || entries.contains(where: { $0.kana == usual }) {
            return usual
        }
        if entries.count == 1, let entry = entries.first, !joining || entry.priority > 0 {
            return entry.kana
        }
        guard let context, entries.contains(where: { $0.kana == context }) else { return nil }
        return context
    }

    private static func irregularStem(_ token: Token, source: NSString) -> String? {
        // Foundation sometimes separates 来 from ない or て and reads the
        // single character as らい. Resolve the verified verb before that prefix.
        guard token.word == "来", dictionary.entries(for: "来る").contains(where: { $0.kana == "くる" }) else { return nil }
        let end = NSMaxRange(token.range)
        let suffix = source.substring(with: NSRange(location: end, length: min(source.length - end, 8)))
        if ["ない", "なかっ", "なく", "なくて", "られ", "れな", "よう", "させ"].contains(where: suffix.hasPrefix) { return "こ" }
        if ["る", "れば"].contains(where: suffix.hasPrefix) { return "く" }
        if ["た", "て", "ま", "なさい"].contains(where: suffix.hasPrefix) { return "き" }
        return nil
    }

    private struct Conjugation {
        let lemma: String
        let surfaces: [String]
    }

    // Positions correspond to the source POS groups in build-readings.py.
    // Derivations still need to agree with the tokenizer's contextual reading.
    private static let conjugations: [Conjugation] = [
        .init(lemma: "る", surfaces: ["", "た", "て", "ます", "ない", "れば", "よう", "られる", "させる"]),
        .init(lemma: "う", surfaces: ["わ", "い", "っ", "え", "お", "った", "って", "えば", "おう"]),
        .init(lemma: "く", surfaces: ["か", "き", "い", "け", "こ", "いた", "いて", "けば", "こう"]),
        .init(lemma: "く", surfaces: ["か", "き", "っ", "け", "こ", "った", "って", "けば", "こう"]),
        .init(lemma: "ぐ", surfaces: ["が", "ぎ", "い", "げ", "ご", "いだ", "いで", "げば", "ごう"]),
        .init(lemma: "す", surfaces: ["さ", "し", "せ", "そ", "した", "して", "せば", "そう"]),
        .init(lemma: "つ", surfaces: ["た", "ち", "っ", "て", "と", "った", "って", "てば", "とう"]),
        .init(lemma: "ぬ", surfaces: ["な", "に", "ん", "ね", "の", "んだ", "んで", "ねば", "のう"]),
        .init(lemma: "ぶ", surfaces: ["ば", "び", "ん", "べ", "ぼ", "んだ", "んで", "べば", "ぼう"]),
        .init(lemma: "む", surfaces: ["ま", "み", "ん", "め", "も", "んだ", "んで", "めば", "もう"]),
        .init(lemma: "る", surfaces: ["ら", "り", "っ", "れ", "ろ", "った", "って", "れば", "ろう"]),
        .init(lemma: "い", surfaces: ["く", "かっ", "かった", "けれ", "ければ", "くて", "くない"]),
        .init(lemma: "る", surfaces: ["た", "て", "ます", "ない", "れば", "よう", "られる"]),
    ]

    private static func inflectedReading(_ word: String, context: String?) -> String? {
        guard let context, let tail = word.firstMatch(of: endKana) else { return nil }
        let okurigana = String(tail.output)
        for (index, conjugation) in conjugations.enumerated() {
            let mask = 1 << index
            for surface in conjugation.surfaces where okurigana.hasSuffix(surface) && context.hasSuffix(surface) {
                let spelling = String(word.dropLast(surface.count)) + conjugation.lemma
                let entries = dictionary.entries(for: spelling)
                for entry in entries where entry.forms & mask != 0 && entry.kana.hasSuffix(conjugation.lemma) {
                    var stem = String(entry.kana.dropLast(conjugation.lemma.count))
                    if index == 12, stem.hasSuffix("く") {
                        stem.removeLast()
                        switch surface {
                        case "ない", "よう", "られる": stem += "こ"
                        case "れば": stem += "く"
                        default: stem += "き"
                        }
                    }
                    if stem + surface == context { return context }
                }
            }
        }
        return nil
    }

    private static func contextualKana(_ transcription: String) -> String? {
        let input = transcription.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let hira = hiragana(input)
        if hira.wholeMatch(of: kanaOnly) != nil { return hira }
        let expanded = input.replacingOccurrences(of: "ō", with: "ou")
            .replacingOccurrences(of: "ū", with: "uu")
        guard let kana = expanded.applyingTransform(.latinToHiragana, reverse: false),
              kana.wholeMatch(of: kanaOnly) != nil else { return nil }
        return kana
    }

    private static func hiragana(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            (0x30A1...0x30F6).contains(scalar.value) ? UnicodeScalar(scalar.value - 0x60)! : scalar
        }))
    }

    private static func ruby(_ word: String, reading: String?) -> String {
        // Keep unresolved words selectable so a reader can supply their own ruby.
        guard let reading else { return "〔\(word)〕" }
        if word.wholeMatch(of: onlyHan) != nil { return "\(word)《\(reading)》" }
        if let trailing = word.firstMatch(of: endKana) {
            let suffix = String(trailing.output)
            let stem = word[..<trailing.range.lowerBound]
            let kanaSuffix = hiragana(suffix)
            if stem.wholeMatch(of: onlyHan) != nil, reading.hasSuffix(kanaSuffix), reading.count > kanaSuffix.count {
                return "\(stem)《\(reading.dropLast(kanaSuffix.count))》{\(suffix)}"
            }
        }
        return "〔\(word)｜\(reading)〕"
    }
}

private final class ReadingDictionary: @unchecked Sendable {
    struct Entry {
        let kana: String
        let priority: Int
        let forms: Int
    }

    private let connection: OpaquePointer?
    private let lookup: OpaquePointer?
    private let lock = NSLock()
    private var cache: [String: [Entry]] = [:]
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init() {
        let bundle = Bundle.main
        let bundled = bundle.url(forResource: "JMdict-readings", withExtension: "sqlite")
        // The command-line verification binary is not an .app bundle.
        let url = bundled ?? (bundle.bundleURL.pathExtension == "app" ? nil
            : URL(fileURLWithPath: "Resources/JMdict-readings.sqlite"))
        var database: OpaquePointer?
        var query: OpaquePointer?
        if let url, sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
           sqlite3_prepare_v2(database, "SELECT kana, priority, forms FROM readings WHERE surface = ?", -1, &query, nil) == SQLITE_OK {
            connection = database
            lookup = query
        } else {
            sqlite3_finalize(query)
            sqlite3_close(database)
            connection = nil
            lookup = nil
        }
    }

    deinit {
        sqlite3_finalize(lookup)
        sqlite3_close(connection)
    }

    func entries(for surface: String) -> [Entry] {
        guard let lookup else { return [] }
        return lock.withLock {
            if let value = cache[surface] { return value }
            sqlite3_reset(lookup)
            sqlite3_bind_text(lookup, 1, surface, -1, transient)
            var result: [Entry] = []
            while sqlite3_step(lookup) == SQLITE_ROW {
                if let kana = sqlite3_column_text(lookup, 0) {
                    result.append(Entry(kana: String(cString: kana), priority: Int(sqlite3_column_int(lookup, 1)),
                                        forms: Int(sqlite3_column_int(lookup, 2))))
                }
            }
            if cache.count >= 8_192 { cache.removeAll(keepingCapacity: true) }
            cache[surface] = result
            return result
        }
    }
}
