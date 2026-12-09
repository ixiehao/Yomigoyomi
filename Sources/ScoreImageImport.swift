import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ScoreImageImport {
    static let applicationKey = "YomigoyomiAudiverisApplication"
    static let download = URL(string: "https://github.com/Audiveris/audiveris/releases/latest")!
    static let maximumPages = 60

    enum Issue: String, Error {
        case invalidImage = "scoreImageInvalid"
        case recognition = "scoreImageFailed"
    }

    static func executable(in application: URL) -> URL? {
        guard let bundle = Bundle(url: application), bundle.bundleIdentifier == "org.audiveris.app",
              let executable = bundle.executableURL, FileManager.default.isExecutableFile(atPath: executable.path) else {
            return nil
        }
        return executable
    }

    static func read(_ images: [URL], using executable: URL) throws -> [Data] {
        guard (1...maximumPages).contains(images.count) else { throw Issue.invalidImage }
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appending(path: "Yomigoyomi-score-\(UUID().uuidString)", directoryHint: .isDirectory)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: directory) }
        let input = directory.appending(path: images.count == 1 ? "score.png" : "score.tiff")
        try writeImages(images.sorted(by: pageOrder), to: input)

        let process = Process()
        let completion = DispatchSemaphore(value: 0)
        process.executableURL = executable
        process.currentDirectoryURL = directory
        process.arguments = ["-batch", "-export", "-constant", "org.audiveris.omr.sheet.BookManager.useCompression=false",
                             "-output", directory.path, "--", input.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in completion.signal() }
        do { try process.run() } catch { throw Issue.recognition }
        if completion.wait(timeout: .now() + 90 + Double(images.count - 1) * 40) == .timedOut {
            if process.isRunning { process.terminate() }
            _ = completion.wait(timeout: .now() + 2)
            throw Issue.recognition
        }
        guard process.terminationStatus == 0 else { throw Issue.recognition }
        let scores = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "xml" && $0.lastPathComponent.hasPrefix("score") }
            .sorted(by: pageOrder)
        guard !scores.isEmpty else {
            throw Issue.recognition
        }
        return try scores.map(MusicXMLImport.contents)
    }

    static func pageOrder(_ left: URL, _ right: URL) -> Bool {
        let order = left.lastPathComponent.localizedStandardCompare(right.lastPathComponent)
        return order == .orderedSame ? left.path < right.path : order == .orderedAscending
    }

    private static func writeImages(_ images: [URL], to url: URL) throws {
        let format: UTType = images.count == 1 ? .png : .tiff
        guard let output = CGImageDestinationCreateWithURL(url as CFURL, format.identifier as CFString, images.count, nil) else {
            throw Issue.invalidImage
        }
        for image in images {
            try autoreleasepool {
                CGImageDestinationAddImage(output, try bitmap(image), nil)
            }
        }
        guard CGImageDestinationFinalize(output) else { throw Issue.invalidImage }
    }

    static func bitmap(_ image: URL) throws -> CGImage {
        guard let size = try image.resourceValues(forKeys: [.fileSizeKey]).fileSize, (1...32 * 1024 * 1024).contains(size),
              let source = CGImageSourceCreateWithURL(image as CFURL, nil),
              let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 5000,
              ] as CFDictionary) else {
            throw Issue.invalidImage
        }
        return bitmap
    }
}
