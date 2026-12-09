import Foundation

enum MusicXMLImport {
    enum Issue: String, Error {
        case invalid = "scoreInvalid"
        case lyrics = "scoreLyricsRequired"
        case unsupported = "scoreUnsupported"
        case link = "scoreLinkInvalid"
        case download = "scoreDownloadFailed"
    }

    private static let sizeLimit = 4 * 1024 * 1024
    static let pitchClasses = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
    private static let vowelGroups = [
        "あぁかがさざただなはばぱまやゃらわゎ",
        "いぃきぎしじちぢにひびぴみりゐ",
        "うぅくぐすずつづぬふぶぷむゆゅるゔ",
        "えぇけげせぜてでねへべぺめれゑ",
        "おぉこごそぞとどのほぼぽもよょろを",
    ]

    static func read(_ url: URL) throws -> SingingScore {
        try decode(contents(of: url))
    }

    static func contents(of url: URL) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: sizeLimit + 1), data.count <= sizeLimit else { throw Issue.invalid }
        return data
    }

    static func download(_ link: String, configuration: URLSessionConfiguration = .ephemeral) async throws -> SingingScore {
        guard let url = ReadingFeed.url(link) else { throw Issue.link }
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration, delegate: ScoreRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.expectedContentLength <= sizeLimit else { throw Issue.download }
        guard http.mimeType != "text/html" else { throw Issue.link }
        var data = Data()
        for try await byte in stream {
            guard data.count < sizeLimit else { throw Issue.download }
            data.append(byte)
        }
        return try decode(data)
    }

    static func scoreRoot(_ data: Data) throws -> XMLElement {
        guard let document = try? XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever),
              let root = document.rootElement(), root.name == "score-partwise" else { throw Issue.invalid }
        return root
    }

    static func decode(_ data: Data) throws -> SingingScore {
        let root = try scoreRoot(data)
        guard let part = root.elements(forName: "part").first(where: { part in
            part.elements(forName: "measure").contains { measure in
                measure.elements(forName: "note").contains { !texts(in: $0).isEmpty }
            }
        }) else { throw Issue.lyrics }

        var divisions = 1.0
        var tempo = 120.0
        var lastVowel: Character?
        var verse: String?
        var phrases: [[[Double]]] = []
        var lyrics: [String] = []
        var notes: [[Double]] = []
        var syllables: [String] = []
        var phraseBeats = 0.0
        var heldPitch: Int?
        var continueVowel = false

        func finishPhrase() {
            if !syllables.isEmpty {
                phrases.append(notes)
                lyrics.append(syllables.joined(separator: " "))
            }
            notes.removeAll(keepingCapacity: true)
            syllables.removeAll(keepingCapacity: true)
            phraseBeats = 0
        }

        for measure in part.elements(forName: "measure") {
            for element in (measure.children ?? []).compactMap({ $0 as? XMLElement }) {
                switch element.name {
                case "attributes":
                    if let raw = child("divisions", in: element) {
                        guard let value = Double(raw), value.isFinite, value > 0 else { throw Issue.invalid }
                        divisions = value
                    }
                case "direction", "sound":
                    let sound = element.name == "sound" ? element : element.elements(forName: "sound").first
                    guard !["dacapo", "dalsegno", "tocoda"].contains(where: { sound?.attribute(forName: $0) != nil }) else {
                        throw Issue.unsupported
                    }
                    if let raw = sound?.attribute(forName: "tempo")?.stringValue {
                        guard let value = Double(raw), (40...240).contains(value) else { throw Issue.unsupported }
                        tempo = value
                    }
                case "backup", "forward":
                    throw Issue.unsupported
                case "barline":
                    guard !has("repeat", in: element), !has("ending", in: element) else { throw Issue.unsupported }
                case "note":
                    if has("grace", in: element) { continue }
                    guard !has("chord", in: element), let duration = child("duration", in: element).flatMap(Double.init) else {
                        throw Issue.unsupported
                    }
                    let beats = duration / divisions * 120 / tempo
                    guard (0.0625...8).contains(beats) else { throw Issue.unsupported }
                    if has("rest", in: element) {
                        guard heldPitch == nil else { throw Issue.unsupported }
                        if !syllables.isEmpty {
                            if notes.count < 32 && phraseBeats + beats <= 24 {
                                notes.append([0, beats])
                                phraseBeats += beats
                            }
                            if beats >= 1 || phraseBeats >= 24 { finishPhrase() }
                        }
                        continueVowel = false
                        continue
                    }
                    guard let pitch = element.elements(forName: "pitch").first, let step = child("step", in: pitch),
                          let offset = pitchClasses[step], let octave = child("octave", in: pitch).flatMap(Int.init),
                          (-1...9).contains(octave),
                          let alter = Int(child("alter", in: pitch) ?? "0"), (-2...2).contains(alter) else {
                        throw Issue.unsupported
                    }
                    let midi = (octave + 1) * 12 + offset + alter
                    guard (36...96).contains(midi) else { throw Issue.unsupported }
                    let ties = element.elements(forName: "tie").compactMap { $0.attribute(forName: "type")?.stringValue }
                    if ties.contains("stop") {
                        guard heldPitch == midi, let previous = notes.indices.last,
                              notes[previous][1] + beats <= 8, phraseBeats + beats <= 24 else { throw Issue.unsupported }
                        notes[previous][1] += beats
                        phraseBeats += beats
                        heldPitch = ties.contains("start") ? midi : nil
                        continue
                    }
                    guard heldPitch == nil else { throw Issue.unsupported }
                    if notes.count == 32 || phraseBeats + beats > 24 { finishPhrase() }
                    let words = texts(in: element)
                    if verse == nil { verse = words.first.map(lyricNumber) }
                    let word = words.first { lyricNumber($0) == verse }
                    let raw = word?.elements(forName: "text").compactMap(\.stringValue).joined() ?? ""
                    let extend = element.elements(forName: "lyric")
                        .first { lyricNumber($0) == verse }?.elements(forName: "extend").first
                    let extensionType = extend?.attribute(forName: "type")?.stringValue
                    let vocal = raw.isEmpty && (continueVowel || extend != nil) ? lastVowel.map(String.init) ?? "" : raw
                    let morae = try pronunciation(vocal, lastVowel: &lastVowel)
                    if extensionType == "stop" { continueVowel = false }
                    else if extend != nil { continueVowel = true }
                    else if !raw.isEmpty { continueVowel = false }
                    notes.append([Double(midi), beats])
                    syllables.append(morae)
                    phraseBeats += beats
                    heldPitch = ties.contains("start") ? midi : nil
                    if heldPitch == nil && (has("end-line", in: word) || has("end-paragraph", in: word)) { finishPhrase() }
                default:
                    break
                }
            }
        }
        guard heldPitch == nil else { throw Issue.unsupported }
        finishPhrase()
        let score = SingingScore(bpm: 120, phrases: phrases, vocals: [lyrics])
        guard (try? score.clips(speed: 1, frameRate: 93.75)) != nil else { throw Issue.unsupported }
        return score
    }

    private static func texts(in note: XMLElement) -> [XMLElement] {
        note.elements(forName: "lyric").filter { child("text", in: $0)?.isEmpty == false }
    }

    private static func lyricNumber(_ element: XMLElement) -> String {
        element.attribute(forName: "number")?.stringValue ?? "1"
    }

    static func child(_ name: String, in element: XMLElement) -> String? {
        element.elements(forName: name).first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func has(_ name: String, in element: XMLElement?) -> Bool {
        element?.elements(forName: name).isEmpty == false
    }

    private static func pronunciation(_ text: String, lastVowel: inout Character?) throws -> String {
        let kana = (text.applyingTransform(.hiraganaToKatakana, reverse: true) ?? text)
            .precomposedStringWithCanonicalMapping
        var morae: [String] = []
        for character in kana {
            if character.isWhitespace || "、。，．・,.!?！？".contains(character) { continue }
            if character == "ー", let lastVowel {
                morae.append(String(lastVowel))
                continue
            }
            guard String(character).wholeMatch(of: /[ぁ-ゖ]/) != nil else { throw Issue.lyrics }
            if "ゃゅょぁぃぅぇぉゎ".contains(character), let last = morae.last, last.count == 1 {
                morae[morae.count - 1].append(character)
            } else {
                morae.append(String(character))
            }
            if let index = vowelGroups.firstIndex(where: { $0.contains(character) }) {
                lastVowel = Array("あいうえお")[index]
            }
        }
        guard (1...3).contains(morae.count), kana.utf8.count <= 128 else { throw Issue.lyrics }
        return morae.joined(separator: "/")
    }
}

private final class ScoreRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, ReadingFeed.url(url.absoluteString) != nil else { return nil }
        return request
    }
}
