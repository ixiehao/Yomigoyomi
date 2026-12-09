import AudioToolbox
import Foundation

enum ScoreLyricAlignment {
    static let maximumLines = 160
    static let minimumGap = 0.05

    struct Note: Sendable {
        let start: Double
        let end: Double
        let pitch: UInt8
        let channel: UInt8
    }

    struct Lyric: Sendable {
        let text: String
        let morae: Int
    }

    enum Issue: String, Error {
        case insufficient = "scoreAlignInsufficient"
        case changed = "scoreAlignChanged"
        case time = "scoreAlignInvalidTime"
    }

    static func lyrics(in paragraphs: [[String]]) -> [Lyric] {
        paragraphs.flatMap { $0 }.compactMap { raw -> Lyric? in
            let text = Furigana.renderedText(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.contains(where: { $0.isLetter }) else { return nil }
            let reading = Furigana.renderedText(raw, reading: true)
            // Small ゃ/ゅ/ょ share a mora with the preceding kana. Small っ and
            // long vowels have their own positions. A Han character still visible
            // after furigana resolution is estimated as two morae.
            let kana = reading.matches(of: /[ぁ-ゖァ-ヺー]/).count
            let combined = zip(reading, reading.dropFirst()).filter { previous, current in
                ("ぁ"..."ゖ").contains(previous) || ("ァ"..."ヺ").contains(previous)
                    ? "ぁぃぅぇぉゃゅょゎァィゥェォャュョヮ".contains(current) : false
            }.count
            let han = reading.matches(of: /[\p{Han}々]/).count
            let latin = reading.lowercased().matches(of: /[aeiouy]+/).count
            return Lyric(text: text, morae: min(96, max(1, kana - combined + 2 * han + latin)))
        }
    }

    static func isOrdered(_ times: [Double], duration: Double) -> Bool {
        (1...maximumLines).contains(times.count)
            && times.allSatisfy { $0.isFinite && $0 >= 0 && $0 < duration }
            && zip(times, times.dropFirst()).allSatisfy { pair in pair.1 - pair.0 >= minimumGap - 0.0001 }
    }

    static func draft(midi: Data, lyrics: [Lyric], duration: Double) throws -> [Double] {
        let melody = try melody(in: midi)
        guard let times = align(lyrics, melody: melody), isOrdered(times, duration: duration) else { throw Issue.insufficient }
        return times
    }

    // Compare competing phrase boundaries near the expected mora count. Gaps
    // and sustained notes are evidence for a new phrase, not proof of a lyric.
    static func align(_ lyrics: [Lyric], melody: [Note]) -> [Double]? {
        guard !lyrics.isEmpty, melody.count >= 3 else { return nil }
        let count = melody.count
        var estimatedMorae = 0
        let usable = lyrics.prefix(maximumLines).prefix { line in
            estimatedMorae += line.morae
            return estimatedMorae <= Int(Double(count) * 1.24)
        }
        guard !usable.isEmpty else { return nil }
        let gaps = melody.indices.map { index in
            index == 0 ? 0.0 : min(1.15, max(0, melody[index].start - melody[index - 1].end) * 2.6
                + min(0.48, (melody[index - 1].end - melody[index - 1].start) * 0.38))
        } + [0.0]

        var previous = Array(repeating: Double.infinity, count: count + 1)
        for index in 0...min(24, count / 4) {
            previous[index] = Double(index) * 0.13 - gaps[index]
        }
        var parents: [[Int]] = []
        for lyric in usable {
            let expected = lyric.morae
            let minimum = max(1, Int(Double(expected) * 0.65))
            let maximum = max(minimum, Int((Double(expected) * 1.4).rounded(.up)))
            var next = Array(repeating: Double.infinity, count: count + 1)
            var parent = Array(repeating: -1, count: count + 1)
            for start in 0..<count where previous[start].isFinite && start + minimum <= count {
                for end in (start + minimum)...min(count, start + maximum) {
                    let deviation = Double(end - start - expected) / Double(max(expected, 4))
                    let cost = previous[start] + 6 * deviation * deviation - gaps[end]
                    if cost < next[end] {
                        next[end] = cost
                        parent[end] = start
                    }
                }
            }
            parents.append(parent)
            previous = next
        }
        let incomplete = usable.count < lyrics.count
        let endPenalty = incomplete ? 0.08 : 0.025
        guard var boundary = (0...count).filter({ previous[$0].isFinite }).min(by: {
            previous[$0] + Double(count - $0) * endPenalty < previous[$1] + Double(count - $1) * endPenalty
        }) else { return nil }
        var starts: [Double] = []
        for row in parents.reversed() {
            boundary = row[boundary]
            guard boundary >= 0 else { return nil }
            starts.append(melody[boundary].start)
        }
        return starts.reversed()
    }

    private static func melody(in data: Data) throws -> [Note] {
        var loaded: MusicSequence?
        guard NewMusicSequence(&loaded) == noErr, let sequence = loaded else { throw Issue.insufficient }
        defer { DisposeMusicSequence(sequence) }
        var count: UInt32 = 0
        guard MusicSequenceFileLoadData(sequence, data as CFData, .midiType, []) == noErr,
              MusicSequenceGetTrackCount(sequence, &count) == noErr, count <= 16 else { throw Issue.insufficient }
        var notes: [Note] = []
        for index in 0..<count {
            var track: MusicTrack?
            guard MusicSequenceGetIndTrack(sequence, index, &track) == noErr, let track else { continue }
            try appendNotes(from: track, in: sequence, to: &notes)
        }
        // New scans preserve treble and lower staves on separate channels.
        // Older scans are still usable by keeping the upper note at each onset.
        let upper = notes.contains(where: { $0.channel == 1 }) ? notes.filter { $0.channel == 0 } : notes
        var lead: [Note] = []
        for note in upper.sorted(by: { ($0.start, -Int($0.pitch)) < ($1.start, -Int($1.pitch)) }) {
            guard let last = lead.last else {
                lead.append(note)
                continue
            }
            if note.start - last.start < 0.035 {
                if note.pitch > last.pitch { lead[lead.count - 1] = note }
            } else if note.pitch >= last.pitch || note.start >= last.end - 0.025 {
                lead.append(note)
            }
        }
        return lead
    }

    private static func appendNotes(from track: MusicTrack, in sequence: MusicSequence, to notes: inout [Note]) throws {
        var created: MusicEventIterator?
        guard NewMusicEventIterator(track, &created) == noErr, let iterator = created else { throw Issue.insufficient }
        defer { DisposeMusicEventIterator(iterator) }
        var hasEvent = DarwinBoolean(false)
        while MusicEventIteratorHasCurrentEvent(iterator, &hasEvent) == noErr, hasEvent.boolValue {
            var beats: MusicTimeStamp = 0
            var kind: MusicEventType = 0
            var pointer: UnsafeRawPointer?
            var size: UInt32 = 0
            guard MusicEventIteratorGetEventInfo(iterator, &beats, &kind, &pointer, &size) == noErr else { throw Issue.insufficient }
            if kind == kMusicEventType_MIDINoteMessage, let pointer, size == MemoryLayout<MIDINoteMessage>.size {
                let note = pointer.load(as: MIDINoteMessage.self)
                var start = 0.0
                var end = 0.0
                if MusicSequenceGetSecondsForBeats(sequence, beats, &start) == noErr,
                   MusicSequenceGetSecondsForBeats(sequence, beats + Double(note.duration), &end) == noErr,
                   start.isFinite, end.isFinite, end - start >= 0.04 {
                    guard notes.count < 20_000 else { throw Issue.insufficient }
                    notes.append(Note(start: start, end: end, pitch: note.note, channel: note.channel))
                }
            }
            guard MusicEventIteratorNextEvent(iterator) == noErr else { throw Issue.insufficient }
        }
    }
}
