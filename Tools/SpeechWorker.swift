import AVFoundation
import Foundation

private struct SpeechRequest: Decodable, Sendable {
    let action: String
    let id: Int?
    let text: String?
    let voice: String?
    let factor: Double?
    let delay: Double?
    let leadingSilence: Double?
}

@main
@MainActor
final class SpeechWorker: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private lazy var synthesizer: AVSpeechSynthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        return synthesizer
    }()
    private var current: (id: Int, utterance: ObjectIdentifier)?
    private var neuralID: Int?
    private var neuralTask: Task<Void, Never>?
    private var neuralPaused = false
    private var player: AVAudioPlayer?

    static func main() {
        let worker = SpeechWorker()
        DispatchQueue.global(qos: .userInitiated).async {
            let decoder = JSONDecoder()
            while let line = readLine() {
                guard let request = try? decoder.decode(SpeechRequest.self, from: Data(line.utf8)) else { continue }
                DispatchQueue.main.async { worker.apply(request) }
            }
            DispatchQueue.main.async { exit(0) }
        }
        let keepAlive = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in }
        RunLoop.main.run()
        withExtendedLifetime(keepAlive) {}
    }

    private func apply(_ request: SpeechRequest) {
        switch request.action {
        case "speak":
            guard current == nil, neuralID == nil, let id = request.id, let text = request.text else {
                if let id = request.id { report("error", id: id) }
                return
            }
            let factor = min(max(request.factor ?? 1, 0.65), 1.3)
            if let style = VoiceVox.styleID(request.voice) {
                speakNeural(text, style: style, id: id, factor: factor, delay: request.delay ?? 0,
                            leadingSilence: request.leadingSilence ?? 0)
                return
            }
            guard let selected = request.voice.flatMap(AVSpeechSynthesisVoice.init(identifier:))
                ?? AVSpeechSynthesisVoice(language: "ja-JP") else { report("error", id: id); return }
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = selected
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(factor * 0.94)
            utterance.postUtteranceDelay = request.delay ?? 0
            current = (id, ObjectIdentifier(utterance))
            synthesizer.speak(utterance)
        case "pause":
            if let neuralID, !neuralPaused {
                neuralPaused = true
                player?.pause()
                report("paused", id: neuralID)
            } else if let current, synthesizer.pauseSpeaking(at: .immediate) { report("paused", id: current.id) }
        case "resume":
            if let neuralID, neuralPaused {
                neuralPaused = false
                if let player, !player.play() { finishNeural("error", id: neuralID); return }
                report("resumed", id: neuralID)
            } else if let current, synthesizer.continueSpeaking() { report("resumed", id: current.id) }
        case "stop":
            stop()
        default: break
        }
    }

    private func speakNeural(_ text: String, style: Int, id: Int, factor: Double, delay: Double,
                             leadingSilence: Double) {
        neuralID = id
        neuralTask = Task {
            do {
                let audio = try await VoiceVox.synthesis(text: text, style: style, speed: factor, delay: delay,
                                                         leadingSilence: leadingSilence)
                guard !Task.isCancelled, neuralID == id else { return }
                let output = try AVAudioPlayer(data: audio)
                output.delegate = self
                player = output
                output.prepareToPlay()
                if !neuralPaused, !output.play() { finishNeural("error", id: id) }
            } catch {
                guard !Task.isCancelled else { return }
                finishNeural("voicevoxUnavailable", id: id)
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor in
            guard let active = self.player, ObjectIdentifier(active) == identity, let neuralID else { return }
            finishNeural(flag ? "finished" : "error", id: neuralID)
        }
    }

    private func finishNeural(_ type: String, id: Int) {
        guard neuralID == id else { return }
        player = nil
        neuralID = nil
        neuralTask = nil
        neuralPaused = false
        report(type, id: id)
    }

    private func stop() {
        neuralTask?.cancel()
        neuralTask = nil
        neuralID = nil
        neuralPaused = false
        player?.stop()
        player = nil
        if current != nil {
            current = nil
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func report(_ type: String, id: Int) {
        guard let data = try? JSONSerialization.data(withJSONObject: ["type": type, "id": id]) else { return }
        try? FileHandle.standardOutput.write(contentsOf: data + Data([10]))
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let identity = ObjectIdentifier(utterance)
        Task { @MainActor in finish("finished", identity: identity) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let identity = ObjectIdentifier(utterance)
        Task { @MainActor in finish("error", identity: identity) }
    }

    private func finish(_ type: String, identity: ObjectIdentifier) {
        guard let current, current.utterance == identity else { return }
        self.current = nil
        report(type, id: current.id)
    }
}
