import CryptoKit
import Foundation
import JavaScriptCore
import zlib

actor LightTranslation {
    enum Failure: String, Error {
        case downloadFailed, error
    }

    enum Target: String {
        case en, simplified = "zh-Hans", traditional = "zh-Hant", japanese = "ja"

        var translateToChinese: Bool { self == .simplified || self == .traditional }
    }

    static let shared = LightTranslation()

    private struct Asset: Decodable, Sendable {
        let path: String
        let size: Int
        let sha256: String

        private var cacheName: String { sha256 + ".bin" }

        func materialize(in directory: URL) async throws -> Data {
            let file = directory.appending(path: cacheName)
            if let stored = try? Data(contentsOf: file, options: .mappedIfSafe), matches(stored) { return stored }
            let data = try await fetch()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return data
        }

        private func matches(_ data: Data) -> Bool {
            data.count == size && SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == sha256
        }

        private func fetch() async throws -> Data {
            let base = URL(string: "https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/")!
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.urlCredentialStorage = nil
            configuration.timeoutIntervalForRequest = 60
            configuration.timeoutIntervalForResource = 240
            let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            let (file, response) = try await session.download(from: base.appending(path: path))
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let length = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, length <= size + 1024 * 1024
            else { throw Failure.downloadFailed }
            let payload = try Data(contentsOf: file, options: .mappedIfSafe)
            let data = payload.starts(with: [0x1f, 0x8b]) ? try LightTranslation.inflateGzip(payload, size: size) : payload
            guard matches(data) else { throw Failure.downloadFailed }
            return data
        }
    }

    private struct Model: Decodable, Sendable {
        let model: Asset
        let lexicalShortlist: Asset
        let vocab: Asset?
        let srcVocab: Asset?
        let trgVocab: Asset?

        var files: [Asset] { [model, lexicalShortlist] + [vocab, srcVocab, trgVocab].compactMap { $0 } }
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private let resources: URL?
    private let cache: URL
    private var engine: JSContext?
    private var installed = Set<String>()
    private var downloads: [String: Task<[Data], Error>] = [:]

    init(resources: URL? = Bundle.main.resourceURL?.appending(path: "Translation"),
         cache: URL = (ProcessInfo.processInfo.environment["YOMIGOYOMI_DATA_DIR"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL.applicationSupportDirectory.appending(path: "Yomigoyomi")).appending(path: "Translation")) {
        self.resources = resources
        self.cache = cache
    }

    func translate(_ paragraphs: [String], to target: Target,
                   progress: @MainActor @Sendable (String) -> Void = { _ in }) async throws -> [String] {
        guard let resources else { throw Failure.error }
        let manifest = try JSONDecoder().decode([String: Model].self,
            from: Data(contentsOf: resources.appending(path: "models.json")))
        for pair in target.translateToChinese ? ["ja-en", "en-zh"] : ["ja-en"] {
            guard let model = manifest[pair] else { throw Failure.error }
            try await install(pair, model: model, progress: progress)
        }
        guard let engine else { throw Failure.error }
        var results = Array(repeating: [String](), count: paragraphs.count)
        let items = paragraphs.enumerated().flatMap { index, text in
            Self.parts(text).map { (index, $0) }
        }
        for start in stride(from: 0, to: items.count, by: 12) {
            try Task.checkCancellation()
            let batch = items[start..<min(start + 12, items.count)]
            let texts = batch.map(\.1)
            engine.exception = nil
            guard let values = engine.objectForKeyedSubscript("translateBatch")
                    .call(withArguments: [texts, target.translateToChinese])?.toArray() as? [String],
                  engine.exception == nil, values.count == texts.count else { throw Failure.error }
            for (entry, translation) in zip(batch, values) {
                let text = translation.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { throw Failure.error }
                results[entry.0].append(text)
            }
        }
        return results.map { segments in
            let text = segments.joined(separator: target.translateToChinese ? "" : " ")
            return target == .traditional ? text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text : text
        }
    }

    private func install(_ pair: String, model: Model, progress: @MainActor @Sendable (String) -> Void) async throws {
        if installed.contains(pair) { return }
        let assets = model.files
        guard assets.count == 3 || assets.count == 4 else { throw Failure.error }
        let task: Task<[Data], Error>
        if let existing = downloads[pair] {
            task = existing
        } else {
            let directory = cache
            task = Task.detached {
                try await withThrowingTaskGroup(of: (Int, Data).self) { group in
                    for (index, asset) in assets.enumerated() {
                        group.addTask { (index, try await asset.materialize(in: directory)) }
                    }
                    var result = [Int: Data]()
                    for try await (index, data) in group { result[index] = data }
                    return assets.indices.compactMap { result[$0] }
                }
            }
            downloads[pair] = task
        }
        if assets.contains(where: { !FileManager.default.fileExists(atPath: cache.appending(path: $0.sha256 + ".bin").path) }) {
            await progress("downloading")
        }
        let data: [Data]
        do {
            data = try await task.value
        } catch {
            downloads[pair] = nil
            throw Failure.downloadFailed
        }
        downloads[pair] = nil
        try Task.checkCancellation()
        if installed.contains(pair) { return }
        await progress("loading")
        try Task.checkCancellation()
        // Another request can install the model while the progress callback awaits the main actor.
        if installed.contains(pair) { return }
        guard data.count == assets.count else { throw Failure.error }
        let context = try engine ?? makeEngine()
        let buffers = try data.map { try Self.buffer($0, in: context) }
        context.exception = nil
        guard context.objectForKeyedSubscript("installModel")
            .call(withArguments: [pair, buffers[0], buffers[1], Array(buffers.dropFirst(2))])?.toBool() == true,
              context.exception == nil else { throw Failure.error }
        installed.insert(pair)
    }

    private func makeEngine() throws -> JSContext {
        guard let resources, let context = JSContext() else { throw Failure.error }
        let packed = try Data(contentsOf: resources.appending(path: "bergamot.wasm.gz"))
        let wasm = try Self.inflateGzip(packed, size: 5_241_884)
        context.setObject(try Self.buffer(wasm, in: context), forKeyedSubscript: "runtimeBytes" as NSString)
        for script in ["adapter.js", "bergamot.js"] {
            let code = try String(contentsOf: resources.appending(path: script), encoding: .utf8)
            context.evaluateScript(code)
            guard context.exception == nil else { throw Failure.error }
        }
        context.evaluateScript("runtimeBytes = undefined")
        engine = context
        return context
    }

    private static func buffer(_ data: Data, in context: JSContext) throws -> JSValue {
        let pointer = UnsafeMutableRawPointer.allocate(byteCount: data.count, alignment: 16)
        data.copyBytes(to: pointer.assumingMemoryBound(to: UInt8.self), count: data.count)
        guard let value = JSObjectMakeArrayBufferWithBytesNoCopy(context.jsGlobalContextRef, pointer, data.count,
            { address, _ in address?.deallocate() }, nil, nil) else { throw Failure.error }
        return JSValue(jsValueRef: value, in: context)
    }

    private static func inflateGzip(_ payload: Data, size: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, 31, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw Failure.error }
        defer { inflateEnd(&stream) }
        var output = Data(count: size)
        let status = output.withUnsafeMutableBytes { destination in
            payload.withUnsafeBytes { source in
                stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = UInt32(source.count)
                stream.next_out = destination.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = UInt32(destination.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.total_out == size, stream.avail_in == 0 else { throw Failure.error }
        return output
    }

    static func parts(_ text: String) -> [String] {
        let breaks: Set<Character> = ["。", "！", "？", "\n", "、", "，", "；", " "]
        var start = text.startIndex
        var result = [String]()
        while start < text.endIndex {
            var end = text.index(start, offsetBy: 220, limitedBy: text.endIndex) ?? text.endIndex
            if end < text.endIndex, let boundary = text[start..<end].lastIndex(where: { breaks.contains($0) }) {
                end = text.index(after: boundary)
            }
            let part = text[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            if !part.isEmpty { result.append(part) }
            start = end
        }
        return result
    }
}
