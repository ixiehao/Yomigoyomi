import Foundation

struct SingingScore: Codable, Sendable {
    let bpm: Double
    let phrases: [[[Double]]]
    let vocals: [[String]]

    struct Note: Encodable, Sendable {
        let key: Int?
        let frames: Int
        let lyric: String

        enum CodingKeys: String, CodingKey {
            case key, frames = "frame_length", lyric
        }
    }

    struct Clip: Encodable, Sendable {
        let notes: [Note]
        let seconds: Double

        enum CodingKeys: String, CodingKey { case notes }
    }

    func clips(speed: Double, frameRate: Double) throws -> [Clip] {
        let invalid = CocoaError(.fileReadCorruptFile)
        guard (40...200).contains(bpm), (0.65...1.3).contains(speed),
              (60...200).contains(frameRate), !phrases.isEmpty,
              (1...24).contains(vocals.count), vocals.allSatisfy({ $0.count == phrases.count }),
              vocals.count * phrases.count <= 160 else { throw invalid }
        for phrase in phrases {
            guard (1...64).contains(phrase.count), phrase.contains(where: { $0.first ?? 0 > 0 }),
                  phrase.allSatisfy({ note in
                      note.count == 2 && (note[0] == 0 || ((36...96).contains(note[0]) && note[0].rounded() == note[0]))
                          && (0.0625...8).contains(note[1])
                  }),
                  phrase.reduce(0, { $0 + $1[1] }) <= 24 else { throw invalid }
        }

        let secondsPerBeat = 60 / (bpm * speed)
        var clips: [Clip] = []
        for lyrics in vocals {
            for (index, phrase) in phrases.enumerated() {
                let slots = lyrics[index].split(separator: " ")
                let pitched = phrase.filter { $0[0] != 0 }.count
                guard slots.count == pitched, lyrics[index].utf8.count <= 768 else { throw invalid }

                var seconds = 0.15
                var frame = Int((seconds * frameRate).rounded())
                var notes = [Note(key: nil, frames: frame, lyric: "")]
                func append(key: Int?, lyric: String, duration: Double) {
                    seconds += duration
                    let next = max(frame + 1, Int((seconds * frameRate).rounded()))
                    notes.append(Note(key: key, frames: next - frame, lyric: lyric))
                    frame = next
                }
                var syllable = 0
                for note in phrase {
                    let duration = note[1] * secondsPerBeat
                    if note[0] == 0 {
                        append(key: nil, lyric: "", duration: duration)
                    } else {
                        let morae = slots[syllable].split(separator: "/", omittingEmptySubsequences: false)
                        guard (1...3).contains(morae.count),
                              morae.allSatisfy({ $0.wholeMatch(of: #/[ぁ-ゖァ-ヺ]{1,2}/#) != nil }) else { throw invalid }
                        for mora in morae {
                            append(key: Int(note[0]), lyric: String(mora), duration: duration / Double(morae.count))
                        }
                        syllable += 1
                    }
                }
                let musicalDuration = seconds - 0.15
                append(key: nil, lyric: "", duration: 0.1)
                clips.append(Clip(notes: notes, seconds: musicalDuration))
            }
        }
        return clips
    }
}
