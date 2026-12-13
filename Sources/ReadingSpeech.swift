import AVFoundation
import Foundation

@MainActor
final class ReadingSpeech {
    private enum Stage: String {
        case idle, speaking, follow, paused, pausedFollow
    }

    var onUpdate: (([String: Any]) -> Void)?
    private var worker: SpeechProcess?
    private var items: [String] = []
    private var current = 0
    private var sequence = 0
    private var delay: Task<Void, Never>?
    private var follow = false
    private var speed = 1.0
    private var source = "article"
    private var request: Int?
    private var activeVoice: String?
    private var stage = Stage.idle
    private var voiceVoxVoices: [[String: String]] = []

    private var japaneseVoices: [AVSpeechSynthesisVoice] {
        let systemID = AVSpeechSynthesisVoice(language: "ja-JP")?.identifier
        return AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ja") }
            .sorted { lhs, rhs in
                if lhs.quality != rhs.quality { return lhs.quality.rawValue > rhs.quality.rawValue }
                let lhsIsSystem = lhs.identifier == systemID
                let rhsIsSystem = rhs.identifier == systemID
                if lhsIsSystem != rhsIsSystem { return lhsIsSystem }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    func voices() -> [[String: String]] {
        japaneseVoices.map { voice in
            let quality = voice.quality == .premium ? "voicePremium" : voice.quality == .enhanced ? "voiceEnhanced" : "voiceDefault"
            return ["id": voice.identifier, "name": voice.name, "quality": quality]
        } + voiceVoxVoices
    }

    func connectVoiceVox() async -> Bool {
        let voices = try? await VoiceVox.voices()
        guard !Task.isCancelled else { return false }
        voiceVoxVoices = voices ?? []
        return !voiceVoxVoices.isEmpty
    }

    func play(items: [String], start: Int, speed: Double, follow: Bool, source: String, voice: String, request: Int? = nil) {
        cancelPlayback()
        self.source = source
        self.request = request
        guard items.indices.contains(start), items.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            publish()
            return
        }
        self.items = items
        current = start
        self.follow = follow
        setSpeed(speed)
        if VoiceVox.styleID(voice) != nil {
            activeVoice = voice
        } else {
            let voices = japaneseVoices
            activeVoice = (voices.first(where: { $0.identifier == voice }) ?? voices.first
                           ?? AVSpeechSynthesisVoice(language: "ja-JP"))?.identifier
        }
        guard activeVoice != nil else {
            publish(error: "voiceUnavailable")
            return
        }
        do {
            try startWorkerIfNeeded()
            speak()
        } catch {
            clearPlayback()
            publish(error: "speechPlaybackError")
        }
    }

    func setSpeed(_ factor: Double) {
        guard factor.isFinite else { return }
        speed = min(max(factor, 0.65), 1.3)
    }

    func pause() {
        switch stage {
        case .speaking:
            post(["action": "pause"])
        case .follow:
            delay?.cancel()
            delay = nil
            stage = .pausedFollow
            publish()
        default: break
        }
    }

    func resume() {
        switch stage {
        case .paused: post(["action": "resume"])
        case .pausedFollow: waitForFollow()
        default: break
        }
    }

    func stop() {
        cancelPlayback()
        publish()
    }

    func shutdown() {
        clearPlayback()
        discardWorker()
    }

    private func startWorkerIfNeeded() throws {
        guard worker == nil else { return }
        let process = try SpeechProcess()
        let identity = process.identity
        process.onEvent = { [weak self] event in self?.handle(event, from: identity) }
        process.onExit = { [weak self] in
            guard let self, self.worker?.identity == identity else { return }
            let wasPlaying = self.stage != .idle
            self.shutdown()
            if wasPlaying { self.publish(error: "speechPlaybackError") }
        }
        try process.start()
        worker = process
    }

    private func cancelPlayback() {
        let wasPlaying = stage != .idle
        clearPlayback()
        if wasPlaying {
            do { try worker?.send(["action": "stop"]) }
            catch { discardWorker() }
        }
    }

    private func clearPlayback() {
        delay?.cancel()
        delay = nil
        items = []
        stage = .idle
        activeVoice = nil
    }

    private func discardWorker() {
        worker?.close()
        worker = nil
    }

    private func speak() {
        guard items.indices.contains(current), let activeVoice else {
            clearPlayback()
            publish()
            return
        }
        sequence += 1
        stage = .speaking
        publish()
        post([
            "action": "speak", "id": sequence, "text": items[current], "voice": activeVoice,
            "factor": speed, "delay": source == "word" ? 0.3 : (follow ? 0 : 0.16),
            "leadingSilence": source == "word" ? 0.4 : 0,
        ])
    }

    private func waitForFollow() {
        stage = .follow
        publish()
        let seconds = min(9, max(2.5, Double(items[current].count) * 0.17 / speed))
        delay = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            self.current += 1
            self.speak()
        }
    }

    private func post(_ message: [String: Any]) {
        do {
            guard let worker else { throw CocoaError(.fileNoSuchFile) }
            try worker.send(message)
        } catch {
            shutdown()
            publish(error: "speechPlaybackError")
        }
    }

    private func handle(_ event: SpeechProcess.Event, from identity: UUID) {
        guard worker?.identity == identity, sequence == event.id, stage != .idle else { return }
        switch event.type {
        case "finished":
            if follow {
                waitForFollow()
            } else {
                current += 1
                speak()
            }
        case "paused":
            stage = .paused
            publish()
        case "resumed":
            stage = .speaking
            publish()
        case "error":
            clearPlayback()
            publish(error: "speechPlaybackError")
        case "voicevoxUnavailable":
            clearPlayback()
            publish(error: "voiceVoxUnavailable")
        default: break
        }
    }

    private func publish(error: String? = nil) {
        onUpdate?([
            "type": "speech",
            "stage": stage.rawValue,
            "index": stage == .idle ? -1 : current,
            "source": source,
            "error": error ?? NSNull(), "request": request as Any? ?? NSNull(),
        ])
    }
}

@MainActor
private final class SpeechProcess {
    struct Event: Decodable {
        let type: String
        let id: Int
    }

    let identity = UUID()
    var onEvent: ((Event) -> Void)?
    var onExit: (() -> Void)?
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let writer = DispatchQueue(label: "app.yomigoyomi.speech.input")
    private var buffer = Data()

    init() throws {
        let url = Bundle.main.bundleURL.appending(path: "Contents/Helpers/YomigoyomiSpeech")
        guard FileManager.default.isExecutableFile(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }
        process.executableURL = url
        process.standardInput = input
        process.standardOutput = output
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    func start() throws {
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { self?.receive(chunk) }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.onExit?() }
        }
        try process.run()
    }

    func send(_ command: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: command)
        let handle = input.fileHandleForWriting
        writer.async { [weak self] in
            do {
                try handle.write(contentsOf: data + Data([10]))
            } catch {
                DispatchQueue.main.async { self?.onExit?() }
            }
        }
    }

    func close() {
        process.terminationHandler = nil
        output.fileHandleForReading.readabilityHandler = nil
        onEvent = nil
        onExit = nil
        if process.isRunning { process.terminate() }
        let handle = input.fileHandleForWriting
        writer.async { try? handle.close() }
    }

    private func receive(_ chunk: Data) {
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: 10) {
            let line = buffer.prefix(upTo: newline)
            if let event = try? JSONDecoder().decode(Event.self, from: Data(line)) {
                buffer.removeSubrange(...newline)
                onEvent?(event)
            } else {
                buffer.removeSubrange(...newline)
            }
        }
    }
}
