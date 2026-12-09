import AVFoundation
import Foundation

@MainActor
final class SingingPlayback: NSObject, AVAudioPlayerDelegate {
    var onUpdate: (([String: Any]) -> Void)?
    private var loading: Task<Void, Never>?
    private var ahead: Task<Data, Error>?
    private var player: AVAudioPlayer?
    private var request: Int?
    private var singer: VoiceVox.Singer?
    private var clips: [SingingScore.Clip] = []
    private var line = 0
    private var end = 0
    private var follow = false
    private var paused = false
    private var speed = 1.0
    private var renderedSpeed = 1.0

    func play(_ score: SingingScore, speed: Double, follow: Bool, request: Int, styleID: Int?, singleLine: Int? = nil) {
        stop()
        self.request = request
        self.follow = follow
        self.speed = 1
        let firstLine = singleLine ?? 0
        line = firstLine
        setSpeed(speed)
        renderedSpeed = self.speed
        let initialSpeed = renderedSpeed
        publish(stage: "preparing")
        loading = Task { [weak self] in
            do {
                let singer = try await VoiceVox.singer(styleID: styleID)
                let clips = try score.clips(speed: initialSpeed, frameRate: singer.frameRate)
                guard let self, !Task.isCancelled, self.request == request else { return }
                guard clips.indices.contains(firstLine) else { finish(error: "songSynthesisFailed"); return }
                self.singer = singer
                self.clips = clips
                self.end = singleLine == nil ? clips.count : firstLine + 1
                prefetch(firstLine)
                beginLine(firstLine)
            } catch {
                guard let self, !Task.isCancelled, self.request == request else { return }
                finish(error: error is VoiceVox.SingingUnavailable ? "songEngineRequired" : "songSynthesisFailed")
            }
        }
    }

    func setSpeed(_ factor: Double) {
        guard factor.isFinite else { return }
        speed = min(max(factor, 0.65), 1.3)
    }

    func pause() {
        guard let player, player.isPlaying else { return }
        player.pause()
        paused = true
        publish(stage: "paused")
    }

    func resume() {
        guard paused, let player else { return }
        guard player.play() else { finish(error: "songSynthesisFailed"); return }
        paused = false
        publish(stage: "playing")
    }

    func stop() {
        loading?.cancel()
        loading = nil
        ahead?.cancel()
        ahead = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        request = nil
        singer = nil
        clips = []
        line = 0
        paused = false
    }

    private func prefetch(_ index: Int) {
        guard let singer, index < end, clips.indices.contains(index) else { return }
        let clip = clips[index]
        ahead = Task { try await singer.render(clip) }
    }

    private func beginLine(_ index: Int) {
        guard index < end, clips.indices.contains(index) else { finish(); return }
        guard let request, let ahead else { finish(error: "songSynthesisFailed"); return }
        line = index
        publish(stage: "preparing")
        loading = Task { [weak self] in
            do {
                let data = try await ahead.value
                guard let self, !Task.isCancelled, self.request == request else { return }
                self.ahead = nil
                let player = try AVAudioPlayer(data: data)
                player.delegate = self
                // Apply a new speed at the next lyric without discarding prefetched audio.
                player.enableRate = true
                player.rate = Float(self.speed / self.renderedSpeed)
                self.player = player
                guard player.play() else { finish(error: "songSynthesisFailed"); return }
                publish(stage: "playing")
                prefetch(index + 1)
            } catch {
                guard let self, !Task.isCancelled, self.request == request else { return }
                finish(error: "songSynthesisFailed")
            }
        }
    }

    private func advance() {
        let playbackRate = Double(player?.rate ?? 1)
        player = nil
        guard follow, let request else { beginLine(line + 1); return }
        publish(stage: "follow")
        let next = line + 1
        let gap = clips[line].seconds / playbackRate + 0.55
        loading = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(gap)) }
            catch { return }
            guard let self, self.request == request else { return }
            beginLine(next)
        }
    }

    private func finish(error: String? = nil) {
        publish(stage: "idle", error: error)
        stop()
    }

    private func publish(stage: String, error: String? = nil) {
        guard let request else { return }
        onUpdate?([
            "type": "singing", "request": request, "stage": stage, "index": stage == "idle" ? -1 : line,
            "singer": singer?.name ?? "", "error": error ?? NSNull(),
        ])
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor in
            guard let active = self.player, ObjectIdentifier(active) == identity else { return }
            if flag { self.advance() }
            else { self.finish(error: "songSynthesisFailed") }
        }
    }
}
