import Foundation

// The desktop engine synthesizes locally. Never follow redirects or use a proxy.
enum VoiceVox {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = ["HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0]
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration, delegate: VoiceVoxConnection(), delegateQueue: nil)
    }()

    private struct Speaker: Decodable {
        struct Style: Decodable { let id: Int; let name: String; let type: String? }
        let name: String
        let styles: [Style]
    }

    struct SingingUnavailable: Error {}

    struct SingingStyle: Sendable {
        let id: Int
        let name: String
    }

    struct Singer: Sendable {
        let name: String
        let teacher: Int
        let style: Int
        let frameRate: Double

        func render(_ clip: SingingScore.Clip) async throws -> Data {
            let query = try await VoiceVox.songRequest("sing_frame_audio_query", style: teacher, data: JSONEncoder().encode(clip))
            return try await VoiceVox.songRequest("frame_synthesis", style: style, data: query)
        }
    }

    private struct EngineManifest: Decodable {
        let frameRate: Double
        enum CodingKeys: String, CodingKey { case frameRate = "frame_rate" }
    }

    static func singer(styleID: Int?) async throws -> Singer {
        do {
            async let catalog = singingCatalog(from: requestSingers())
            async let manifest = send(URLRequest(url: endpoint("engine_manifest"), timeoutInterval: 4))
            let (teacher, styles) = try await catalog
            guard let teacher, let style = styles.first(where: { $0.id == styleID }) ?? styles.first else {
                throw SingingUnavailable()
            }
            let frameRate = try JSONDecoder().decode(EngineManifest.self, from: await manifest).frameRate
            return Singer(name: style.name, teacher: teacher, style: style.id, frameRate: frameRate)
        } catch {
            try Task.checkCancellation()
            throw SingingUnavailable()
        }
    }

    private static func requestSingers() async throws -> Data {
        try await send(URLRequest(url: endpoint("singers"), timeoutInterval: 4))
    }

    static func singingStyles() async throws -> [SingingStyle] {
        let (teacher, styles) = try await singingCatalog(from: requestSingers())
        return teacher == nil ? [] : styles
    }

    static func singingCatalog(from data: Data) throws -> (teacher: Int?, styles: [SingingStyle]) {
        let speakers = try JSONDecoder().decode([Speaker].self, from: data)
        let teacher = speakers.flatMap(\.styles).first { $0.type == "singing_teacher" || $0.type == "sing" }
        let styles = speakers.flatMap { speaker in
            var singers = speaker.styles.filter { $0.type == "frame_decode" }
            if let normal = singers.firstIndex(where: { $0.name == "ノーマル" }), normal != 0 {
                let preferred = singers.remove(at: normal)
                singers.insert(preferred, at: 0)
            }
            return singers.map { SingingStyle(id: $0.id, name: "\(speaker.name) · \($0.name)") }
        }
        return (teacher?.id, styles)
    }

    private static func songRequest(_ path: String, style: Int, data: Data) async throws -> Data {
        let speaker = URLQueryItem(name: "speaker", value: String(style))
        var request = URLRequest(url: endpoint(path, items: [speaker]), timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        return try await send(request)
    }

    static func styleID(_ voice: String?) -> Int? {
        guard let voice, voice.hasPrefix("voicevox:"), let id = Int(voice.dropFirst("voicevox:".count)), id >= 0 else { return nil }
        return id
    }

    static func voices() async throws -> [[String: String]] {
        let request = URLRequest(url: endpoint("speakers"), timeoutInterval: 3)
        return try speakingVoices(from: await send(request))
    }

    static func version() async throws -> String {
        let data = try await send(URLRequest(url: endpoint("version"), timeoutInterval: 3))
        let version = try JSONDecoder().decode(String.self, from: data)
        guard version.utf8.count <= 64, version.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw URLError(.cannotParseResponse)
        }
        return version
    }

    static func speakingVoices(from data: Data) throws -> [[String: String]] {
        let speakers = try JSONDecoder().decode([Speaker].self, from: data)
        return speakers.flatMap { speaker in
            speaker.styles.filter { style in
                style.type == nil || style.type == "talk" || style.type == "streaming_talk"
            }.map { style in
                ["id": "voicevox:\(style.id)", "name": "\(speaker.name) · \(style.name)", "quality": "voiceVoxQuality"]
            }
        }
    }

    static func synthesis(text: String, style: Int, speed: Double, delay: Double,
                          leadingSilence: Double = 0) async throws -> Data {
        let speaker = URLQueryItem(name: "speaker", value: String(style))
        var query = URLRequest(url: endpoint("audio_query", items: [speaker, URLQueryItem(name: "text", value: text)]), timeoutInterval: 8)
        query.httpMethod = "POST"
        let input = try await send(query)
        let settings = try speechSettings(from: input, speed: speed, delay: delay, leadingSilence: leadingSilence)
        var synth = URLRequest(url: endpoint("synthesis", items: [speaker]), timeoutInterval: 40)
        synth.httpMethod = "POST"
        synth.setValue("application/json", forHTTPHeaderField: "Content-Type")
        synth.httpBody = settings
        return try await send(synth)
    }

    static func speechSettings(from input: Data, speed: Double, delay: Double, leadingSilence: Double) throws -> Data {
        guard var settings = try JSONSerialization.jsonObject(with: input) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        settings["speedScale"] = speed
        settings["postPhonemeLength"] = max(0.1, delay)
        if leadingSilence > 0 {
            settings["prePhonemeLength"] = max(settings["prePhonemeLength"] as? Double ?? 0, leadingSilence)
        }
        return try JSONSerialization.data(withJSONObject: settings)
    }

    private static func endpoint(_ path: String, items: [URLQueryItem] = []) -> URL {
        var components = URLComponents()
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = 50021
        components.path = "/" + path
        if !items.isEmpty { components.queryItems = items }
        return components.url!
    }

    private static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let reply = response as? HTTPURLResponse, (200..<300).contains(reply.statusCode),
              data.count <= 32 * 1024 * 1024 else { throw URLError(.badServerResponse) }
        return data
    }
}

private final class VoiceVoxConnection: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
