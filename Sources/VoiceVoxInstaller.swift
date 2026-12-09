import AppKit
import CryptoKit
import Foundation

struct VoiceVoxInstaller: Sendable {
    static let bundleID = "jp.hiroshiba.voicevox"
    static let releasePage = URL(string: "https://github.com/VOICEVOX/voicevox/releases/tag/0.26.3")!
    private static let maxSize: Int64 = 160 * 1024 * 1024

    let url: URL
    let digest: String

    static func release(for architecture: String) -> Self? {
        let digest: String
        switch architecture {
        case "arm64": digest = "0afe6aea2576fbb604fbf06a22314d445fc5a136dfdd2b618ed8b5d14be7ea6a"
        case "x64": digest = "0a9ba0a91b67dd926cb9244d869675c31866385b290587d504aa3deaa1143fc7"
        default: return nil
        }
        // Checksums are pinned to the DMGs published in the upstream 0.26.3 asset list.
        let url = URL(string: "https://github.com/VOICEVOX/voicevox/releases/download/0.26.3/VOICEVOX.0.26.3-\(architecture).dmg")!
        return Self(url: url, digest: digest)
    }

    static var current: Self {
        #if arch(arm64)
        release(for: "arm64")!
        #else
        var appleSilicon: Int32 = 0
        var size = MemoryLayout<Int32>.size
        _ = sysctlbyname("hw.optional.arm64", &appleSilicon, &size, nil, 0)
        return release(for: appleSilicon == 1 ? "arm64" : "x64")!
        #endif
    }

    @MainActor
    static var installedApp: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    static func acceptsDownload(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.user == nil, url.password == nil, url.port == nil else { return false }
        if url.host == "github.com" {
            return url.path.hasPrefix("/VOICEVOX/voicevox/releases/download/")
        }
        return ["release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(url.host ?? "")
    }

    func download(to folder: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL {
        let files = FileManager.default
        let destination = folder.appending(path: url.lastPathComponent)
        if verify(destination) { return destination }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 600
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        let transfer = VoiceVoxDownload(maxSize: Self.maxSize, progress: progress)
        let session = URLSession(configuration: configuration, delegate: transfer, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (temporary, response) = try await session.download(from: url, delegate: transfer)
        defer { try? files.removeItem(at: temporary) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, Self.acceptsDownload(http.url),
              verify(temporary) else { throw URLError(.cannotDecodeContentData) }
        try Task.checkCancellation()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let quarantine = "0081;\(String(Int(Date().timeIntervalSince1970), radix: 16));Yomigoyomi;"
        let marked = quarantine.withCString { value in
            setxattr(temporary.path, "com.apple.quarantine", value, quarantine.utf8.count, 0, 0) == 0
        }
        guard marked else { throw CocoaError(.fileWriteNoPermission) }
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: temporary, options: [.usingNewMetadataOnly])
        } else {
            try files.moveItem(at: temporary, to: destination)
        }
        return destination
    }

    func verify(_ file: URL) -> Bool {
        guard let attributes = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              attributes.isRegularFile == true, attributes.isSymbolicLink == false,
              let size = attributes.fileSize, size > 0, size <= Self.maxSize,
              let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        var sha = SHA256()
        do {
            while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty {
                try Task.checkCancellation()
                sha.update(data: data)
            }
            return sha.finalize().map { String(format: "%02x", $0) }.joined() == digest
        } catch { return false }
    }
}

private final class VoiceVoxDownload: NSObject, URLSessionDownloadDelegate, Sendable {
    let maxSize: Int64
    let progress: @Sendable (Int) -> Void

    init(maxSize: Int64, progress: @escaping @Sendable (Int) -> Void) {
        self.maxSize = maxSize
        self.progress = progress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesWritten <= maxSize, totalBytesExpectedToWrite <= maxSize else { downloadTask.cancel(); return }
        if totalBytesExpectedToWrite > 0 { progress(Int(totalBytesWritten * 100 / totalBytesExpectedToWrite)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        VoiceVoxInstaller.acceptsDownload(request.url) ? request : nil
    }
}
