import Foundation
import AudioToolbox

enum MIDIPracticeError: String, Error {
    case format = "midiInvalid"
    case lyrics = "midiNoLyrics"
}

struct MIDIPracticeFile: Sendable {
    struct Line: Sendable {
        let seconds: Double
        let text: String
    }

    let playback: Data
    let lines: [Line]

    init(url: URL) throws {
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }
        let limit = 4 * 1024 * 1024
        guard let data = try reader.read(upToCount: limit + 1), data.count <= limit else { throw MIDIPracticeError.format }
        try self.init(data: data)
    }

    init(data: Data) throws {
        var file = MIDICursor(bytes: Array(data))
        guard try file.label() == "MThd" else { throw MIDIPracticeError.format }
        var header = try file.chunk()
        let format = try header.integer(2)
        let trackCount = try header.integer(2)
        let division = try header.integer(2)
        guard format <= 1, (1...96).contains(trackCount), (1..<0x8000).contains(division) else {
            throw MIDIPracticeError.format
        }

        var normal = [MIDIEvents]()
        var karaoke = [MIDIEvents]()
        var playbackEnd = file.position
        while !file.isAtEnd {
            let type = try file.label()
            var chunk = try file.chunk()
            switch type {
            case "MTrk":
                guard normal.count < trackCount, karaoke.isEmpty else { throw MIDIPracticeError.format }
                normal.append(try readMIDIEvents(&chunk))
                playbackEnd = file.position
            case "XFKM":
                karaoke.append(try readMIDIEvents(&chunk))
            default:
                break
            }
        }
        guard normal.count == trackCount else { throw MIDIPracticeError.format }
        let extendedLyrics = karaoke.filter { !$0.lyrics.isEmpty }
        let ordinaryLyrics = extendedLyrics.isEmpty ? normal : extendedLyrics
        var selected = ordinaryLyrics.max { $0.lyrics.count < $1.lyrics.count }
        var isKAR = false
        if selected?.lyrics.isEmpty != false, normal.contains(where: \.hasKARHeader) {
            // Karaoke MIDI stores syllables as text events and marks the file with @KMIDI.
            // Only read those events when the marker is present to avoid treating comments as lyrics.
            selected = normal.map { track in
                var candidate = track
                candidate.lyrics = track.textEvents.filter { event in
                    let bytes = event.bytes
                    return !(bytes.count >= 2 && bytes[bytes.startIndex] == 0x40
                        && (0x41...0x5a).contains(bytes[bytes.index(after: bytes.startIndex)]))
                }
                return candidate
            }.max { $0.lyrics.count < $1.lyrics.count }
            isKAR = true
        }
        guard let selected, !selected.lyrics.isEmpty else { throw MIDIPracticeError.lyrics }

        let timing = normal.flatMap(\.tempos).enumerated()
            .sorted { ($0.element.tick, $0.offset) < ($1.element.tick, $1.offset) }
            .map(\.element)
        var iterator = timing.makeIterator()
        var nextTempo = iterator.next()
        var tempo = 0.5
        var origin = 0
        var elapsed = 0.0
        var lines = [Line]()
        var line = ""
        var start = 0.0

        func finishLine() {
            let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { lines.append(Line(seconds: start, text: text)) }
            line = ""
        }

        let isXF = selected.isXF || !extendedLyrics.isEmpty
        let encoding = (selected.isJapanese || (isXF && normal.contains(where: \.isJapanese))) ? String.Encoding.shiftJIS : .utf8
        var escaped = false
        for event in selected.lyrics {
            while let change = nextTempo, change.tick <= event.tick {
                elapsed += Double(change.tick - origin) / Double(division) * tempo
                origin = change.tick
                tempo = Double(change.microseconds) / 1_000_000
                nextTempo = iterator.next()
            }
            let seconds = elapsed + Double(event.tick - origin) / Double(division) * tempo
            guard seconds.isFinite, seconds < 7200, lines.count < 4000 else { throw MIDIPracticeError.format }
            guard let text = String(data: event.bytes, encoding: encoding)
                ?? String(data: event.bytes, encoding: .shiftJIS) else { throw MIDIPracticeError.lyrics }
            if isXF, text.hasPrefix("{#"), text.hasSuffix("}") { continue }
            for character in text {
                if isXF && !escaped && character == "\\" {
                    escaped = true
                    continue
                }
                if character.isNewline || (isXF && !escaped && "/%<".contains(character))
                    || (isKAR && "/\\".contains(character)) {
                    finishLine()
                } else if !character.isASCIIControl {
                    if line.isEmpty { start = seconds }
                    guard line.count < 512 else { throw MIDIPracticeError.lyrics }
                    line.append(isXF && !escaped && "^>".contains(character) ? " " : character)
                }
                escaped = false
            }
        }
        finishLine()
        guard !lines.isEmpty else { throw MIDIPracticeError.lyrics }

        self.playback = Data(data.prefix(playbackEnd))
        self.lines = lines
    }
}

private extension Character {
    var isASCIIControl: Bool { asciiValue.map { $0 < 32 || $0 == 127 } ?? false }
}

private struct MIDIEvents {
    var tempos: [(tick: Int, microseconds: Int)] = []
    var lyrics: [(tick: Int, bytes: Data)] = []
    var textEvents: [(tick: Int, bytes: Data)] = []
    var hasKARHeader = false
    var isXF = false
    var isJapanese = false
}

private func readMIDIEvents(_ stream: inout MIDICursor) throws -> MIDIEvents {
    var result = MIDIEvents()
    var tick = 0
    var runningStatus = 0
    var captureLyrics = true
    while !stream.isAtEnd {
        tick += try stream.variable()
        guard tick <= 0x7FFF_FFFF else { throw MIDIPracticeError.format }
        var status = try stream.peek()
        if status >= 0x80 {
            _ = try stream.integer(1)
            runningStatus = status < 0xF0 ? status : 0
        } else {
            guard runningStatus != 0 else { throw MIDIPracticeError.format }
            status = runningStatus
        }
        switch status {
        case 0x80...0xEF:
            let type = status & 0xF0
            try stream.skip(type == 0xC0 || type == 0xD0 ? 1 : 2)
        case 0xF0, 0xF7:
            let length = try stream.variable()
            try stream.skip(length)
        case 0xFF:
            let event = try stream.integer(1)
            let length = try stream.variable()
            let range = try stream.consume(length)
            switch event {
            case 0x01:
                if length <= 1024, result.textEvents.count < 60_000 {
                    let text = Data(stream.bytes[range])
                    if text.starts(with: Array("@KMIDI".utf8)) { result.hasKARHeader = true }
                    result.textEvents.append((tick, text))
                }
            case 0x05 where captureLyrics:
                guard length <= 1024, result.lyrics.count < 60_000 else { throw MIDIPracticeError.lyrics }
                result.lyrics.append((tick, Data(stream.bytes[range])))
            case 0x07 where length <= 80:
                let cue = String(decoding: stream.bytes[range], as: UTF8.self)
                if cue.hasPrefix("$Lyrc:") {
                    result.isXF = true
                    result.isJapanese = cue.hasSuffix(":JP")
                }
                if cue.hasPrefix("&") { captureLyrics = cue != "&x" }
            case 0x2F:
                return result
            case 0x51 where length == 3:
                let microseconds = stream.bytes[range].reduce(0) { ($0 << 8) + Int($1) }
                guard microseconds > 0 else { throw MIDIPracticeError.format }
                result.tempos.append((tick, microseconds))
            default:
                break
            }
        default:
            throw MIDIPracticeError.format
        }
    }
    return result
}

private struct MIDICursor {
    let bytes: [UInt8]
    private(set) var position: Int
    private let end: Int

    init(bytes: [UInt8], start: Int = 0, end: Int? = nil) {
        self.bytes = bytes
        position = start
        self.end = end ?? bytes.count
    }

    var isAtEnd: Bool { position == end }

    mutating func consume(_ count: Int) throws -> Range<Int> {
        guard count <= end - position else { throw MIDIPracticeError.format }
        let range = position..<(position + count)
        position += count
        return range
    }

    mutating func skip(_ count: Int) throws { _ = try consume(count) }

    func peek() throws -> Int {
        guard !isAtEnd else { throw MIDIPracticeError.format }
        return Int(bytes[position])
    }

    mutating func integer(_ width: Int) throws -> Int {
        let range = try consume(width)
        return bytes[range].reduce(0) { ($0 << 8) + Int($1) }
    }

    mutating func variable() throws -> Int {
        var value = 0
        for _ in 0..<4 {
            let next = try integer(1)
            value = (value << 7) | (next & 127)
            if next < 128 { return value }
        }
        throw MIDIPracticeError.format
    }

    mutating func label() throws -> String {
        let range = try consume(4)
        return String(decoding: bytes[range], as: UTF8.self)
    }

    mutating func chunk() throws -> MIDICursor {
        let length = try integer(4)
        let range = try consume(length)
        return MIDICursor(bytes: bytes, start: range.lowerBound, end: range.upperBound)
    }
}

@MainActor
final class MIDIPracticePlayer {
    private var player: MusicPlayer?
    private var sequence: MusicSequence?
    private var duration = 0.0
    private var ticks: Task<Void, Never>?
    var onProgress: ((Double, Bool) -> Void)?
    var onError: (() -> Void)?

    func open(_ data: Data) throws -> Double {
        close()
        var loaded: MusicSequence?
        guard NewMusicSequence(&loaded) == noErr, let loaded else { throw MIDIPracticeError.format }
        sequence = loaded
        do {
            try check(MusicSequenceFileLoadData(loaded, data as CFData, .midiType, []))
            let duration = try length(of: loaded)
            guard duration > 0, duration < 7200 else { throw MIDIPracticeError.format }
            var engine: MusicPlayer?
            guard NewMusicPlayer(&engine) == noErr, let engine else { throw MIDIPracticeError.format }
            player = engine
            try check(MusicPlayerSetSequence(engine, loaded))
            self.duration = duration
            return duration
        } catch {
            close()
            throw error
        }
    }

    func toggle(until boundary: Double? = nil) {
        guard let player, let sequence else { return }
        if isPlaying(player) {
            pause()
            return
        }
        let elapsed = position(player, sequence)
        let start = elapsed >= duration ? 0 : elapsed
        let target = boundary.flatMap { $0 >= start + 0.04 && $0 <= duration ? $0 : nil }
        play(from: start == elapsed ? nil : start, until: target)
    }

    func play(from start: Double? = nil, until target: Double? = nil) {
        guard let player, let sequence else { return }
        if let start, !setPosition(start, player: player, sequence: sequence) { onError?(); return }
        if let target, !target.isFinite || target > duration || target <= position(player, sequence) {
            onError?()
            return
        }
        guard MusicPlayerStart(player) == noErr else {
            onError?()
            return
        }
        ticks?.cancel()
        ticks = Task { [weak self] in
            while !Task.isCancelled, let self, let player = self.player, let sequence = self.sequence {
                let seconds = position(player, sequence)
                let running = isPlaying(player) && seconds < duration
                if let target, seconds >= target {
                    MusicPlayerStop(player)
                    seek(target)
                    return
                }
                if !running { MusicPlayerStop(player) }
                onProgress?(min(seconds, duration), running)
                guard running else { return }
                try? await Task.sleep(for: .milliseconds(target == nil ? 125 : 25))
            }
        }
    }

    func pause() {
        guard let player, let sequence else { return }
        MusicPlayerStop(player)
        ticks?.cancel()
        onProgress?(position(player, sequence), false)
    }

    func seek(_ seconds: Double) {
        guard let player, let sequence, setPosition(seconds, player: player, sequence: sequence) else { return }
        onProgress?(position(player, sequence), isPlaying(player))
    }

    private func setPosition(_ seconds: Double, player: MusicPlayer, sequence: MusicSequence) -> Bool {
        guard seconds.isFinite else { return false }
        var beats = 0.0
        return MusicSequenceGetBeatsForSeconds(sequence, min(max(0, seconds), duration), &beats) == noErr
            && MusicPlayerSetTime(player, beats) == noErr
    }

    func setRate(_ rate: Double) {
        guard let player, (0.65...1.3).contains(rate) else { return }
        MusicPlayerSetPlayRateScalar(player, rate)
    }

    func close() {
        ticks?.cancel()
        ticks = nil
        if let player {
            MusicPlayerStop(player)
            DisposeMusicPlayer(player)
        }
        if let sequence { DisposeMusicSequence(sequence) }
        player = nil
        sequence = nil
    }

    private func length(of sequence: MusicSequence) throws -> Double {
        var count: UInt32 = 0
        var endsAt = 0.0
        try check(MusicSequenceGetTrackCount(sequence, &count))
        for index in 0..<count {
            var track: MusicTrack?
            try check(MusicSequenceGetIndTrack(sequence, index, &track))
            guard let track else { continue }
            var beats = 0.0
            var size = UInt32(MemoryLayout<MusicTimeStamp>.size)
            try check(MusicTrackGetProperty(track, kSequenceTrackProperty_TrackLength, &beats, &size))
            endsAt = max(endsAt, beats)
        }
        var seconds = 0.0
        try check(MusicSequenceGetSecondsForBeats(sequence, endsAt, &seconds))
        return seconds
    }

    private func position(_ player: MusicPlayer, _ sequence: MusicSequence) -> Double {
        var beats = 0.0
        var seconds = 0.0
        guard MusicPlayerGetTime(player, &beats) == noErr,
              MusicSequenceGetSecondsForBeats(sequence, beats, &seconds) == noErr else { return 0 }
        return seconds
    }

    private func isPlaying(_ player: MusicPlayer) -> Bool {
        var playing = DarwinBoolean(false)
        return MusicPlayerIsPlaying(player, &playing) == noErr && playing.boolValue
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr { throw MIDIPracticeError.format }
    }
}

