import AudioToolbox
import Foundation

enum MusicXMLAccompaniment {
    static let maximumMIDIBytes = 512 * 1024

    private struct Sound {
        let pitch: UInt8
        let channel: UInt8
        let start: Double
        var duration: Double
    }

    private struct Voice: Hashable {
        let staff: String
        let number: String
        let pitch: UInt8
    }

    static func decode(_ data: Data) throws -> Data {
        try decode([data])
    }

    static func decode(_ documents: [Data]) throws -> Data {
        var sequence: MusicSequence?
        try check(NewMusicSequence(&sequence))
        guard let sequence else { throw MusicXMLImport.Issue.invalid }
        defer { DisposeMusicSequence(sequence) }
        var tempo: MusicTrack?
        try check(MusicSequenceGetTempoTrack(sequence, &tempo))
        try check(tempo.map { MusicTrackNewExtendedTempoEvent($0, 0, 120) } ?? -1)

        var totalNotes = 0
        var tracks: [MusicTrack] = []
        var scoreEnd = 0.0
        for data in documents {
            let parts = try MusicXMLImport.scoreRoot(data).elements(forName: "part")
            guard (1...16).contains(parts.count) else { throw MusicXMLImport.Issue.unsupported }
            var movementEnd = scoreEnd
            for (index, part) in parts.enumerated() {
                while tracks.count <= index {
                    var created: MusicTrack?
                    try check(MusicSequenceNewTrack(sequence, &created))
                    guard let created else { throw MusicXMLImport.Issue.invalid }
                    tracks.append(created)
                }
                let (notes, end) = try read(part, start: scoreEnd, tempoTrack: index == 0 ? tempo : nil)
                movementEnd = max(movementEnd, end)
                totalNotes += notes.count
                guard totalNotes <= 20_000 else { throw MusicXMLImport.Issue.unsupported }
                for note in notes {
                    var event = MIDINoteMessage(channel: note.channel, note: note.pitch, velocity: 76, releaseVelocity: 0,
                                                duration: Float32(note.duration))
                    try check(MusicTrackNewMIDINoteEvent(tracks[index], note.start, &event))
                }
            }
            scoreEnd = movementEnd
        }
        for track in tracks {
            try check(MusicTrackSetProperty(track, kSequenceTrackProperty_TrackLength, &scoreEnd,
                                           UInt32(MemoryLayout<MusicTimeStamp>.size)))
        }
        guard totalNotes > 0 else { throw MusicXMLImport.Issue.unsupported }
        var midi: Unmanaged<CFData>?
        try check(MusicSequenceFileCreateData(sequence, .midiType, .eraseFile, 480, &midi))
        guard let data = midi?.takeRetainedValue() as Data?, data.count <= maximumMIDIBytes else {
            throw MusicXMLImport.Issue.invalid
        }
        return data
    }

    private static func read(_ part: XMLElement, start movementStart: Double, tempoTrack: MusicTrack?) throws -> ([Sound], Double) {
        let child = MusicXMLImport.child
        var notes: [Sound] = []
        var tied: [Voice: Int] = [:]
        var divisions = 1.0
        var barBeats: Double?
        var start = movementStart
        for measure in part.elements(forName: "measure") {
            var position = 0.0
            var notePosition = 0.0
            var extent = 0.0
            for element in (measure.children ?? []).compactMap({ $0 as? XMLElement }) {
                switch element.name {
                case "attributes":
                    if let value = child("divisions", element).flatMap(Double.init) {
                        guard (1...1_000_000).contains(value) else { throw MusicXMLImport.Issue.invalid }
                        divisions = value
                    }
                    if let time = element.elements(forName: "time").first,
                       let beats = child("beats", time).flatMap(Double.init), let unit = child("beat-type", time).flatMap(Double.init),
                       (1...64).contains(beats), (1...64).contains(unit) {
                        barBeats = 4 * beats / unit
                    }
                case "direction", "sound":
                    guard let tempoTrack else { continue }
                    let sound = element.name == "sound" ? element : element.elements(forName: "sound").first
                    if let bpm = sound?.attribute(forName: "tempo")?.stringValue.flatMap(Double.init), (20...400).contains(bpm) {
                        try check(MusicTrackNewExtendedTempoEvent(tempoTrack, start + position, bpm))
                    }
                case "note", "backup", "forward":
                    if !element.elements(forName: "grace").isEmpty { continue }
                    guard let raw = child("duration", element).flatMap(Double.init), raw > 0,
                          (0...128).contains(raw / divisions) else { throw MusicXMLImport.Issue.invalid }
                    let beats = raw / divisions
                    if element.name == "backup" {
                        guard position + 0.0001 >= beats else { throw MusicXMLImport.Issue.invalid }
                        position = max(0, position - beats)
                        continue
                    }
                    if element.elements(forName: "chord").isEmpty {
                        notePosition = position
                        position += beats
                    }
                    extent = max(extent, notePosition + beats)
                    guard let pitch = element.elements(forName: "pitch").first,
                          let step = child("step", pitch), let offset = MusicXMLImport.pitchClasses[step],
                          let octave = child("octave", pitch).flatMap(Int.init), (-1...9).contains(octave),
                          let alter = Int(child("alter", pitch) ?? "0"), (-2...2).contains(alter),
                          let key = UInt8(exactly: (octave + 1) * 12 + offset + alter), key < 128 else { continue }
                    let voice = Voice(staff: child("staff", element) ?? "1", number: child("voice", element) ?? "1", pitch: key)
                    let ties = element.elements(forName: "tie").compactMap { $0.attribute(forName: "type")?.stringValue }
                    let onset = start + notePosition
                    let index: Int
                    if ties.contains("stop"), let previous = tied.removeValue(forKey: voice) {
                        notes[previous].duration = onset + beats - notes[previous].start
                        index = previous
                    } else {
                        index = notes.count
                        guard index < 20_000 else { throw MusicXMLImport.Issue.unsupported }
                        notes.append(Sound(pitch: key, channel: voice.staff == "1" ? 0 : 1, start: onset, duration: beats))
                    }
                    if ties.contains("start") { tied[voice] = index }
                default:
                    break
                }
            }
            let nominal = measure.attribute(forName: "implicit")?.stringValue == "yes" ? nil : barBeats
            start += max(extent, nominal ?? 0)
            guard start <= 1500 else { throw MusicXMLImport.Issue.unsupported }
        }
        return (notes, start)
    }

    private static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw MusicXMLImport.Issue.invalid }
    }
}
