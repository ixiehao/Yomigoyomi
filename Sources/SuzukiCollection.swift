import Foundation
import CryptoKit
import PDFKit

enum SuzukiCollection {
    static let source = URL(string: "https://www.suzuki.co.jp/osamugoroku/japanese/goroku_j.pdf")!
    static let count = 59

    struct ReadingPage: Sendable {
        let number: Int
        let paragraphs: [[String]]
    }

    private static var localFile: URL {
        let override = ProcessInfo.processInfo.environment["YOMIGOYOMI_DATA_DIR"]
        let directory = override.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL.applicationSupportDirectory.appending(path: "Yomigoyomi", directoryHint: .isDirectory)
        return directory.appending(path: "suzuki-osamu-goroku.pdf")
    }

    static var hasLocalSource: Bool { FileManager.default.fileExists(atPath: localFile.path) }

    static func install(_ data: Data) throws {
        guard (1_000_000...20_000_000).contains(data.count),
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == editionDigest,
              let document = PDFDocument(data: data), !document.isLocked, document.pageCount == count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try FileManager.default.createDirectory(at: localFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: localFile, options: .atomic)
    }

    static func itemID(_ page: Int) -> String { String(format: "suzuki-quote-%02d", page) }

    static func readPages(_ pages: [Int]) throws -> [ReadingPage] {
        let data = try ArticleImport.pdfData(at: localFile)
        guard let document = PDFDocument(data: data), !document.isLocked, document.pageCount == count else {
            throw ArticleImport.ImportError.unreadable
        }
        let texts = ArticleImport.pdfText(data: data, document: document, pages: pages, longestEdge: 2620)
        return zip(pages, texts).compactMap { page, result in
            guard let text = try? result.get(), text.contains(/[\p{Han}ぁ-ゖァ-ヺ]/) else { return nil }
            let lines = text.components(separatedBy: .newlines)
            let paragraphs = ArticleImport.annotatedParagraphs(ArticleImport.mergeWrappedLines(lines))
            return ReadingPage(number: page, paragraphs: paragraphs)
        }
    }

    static let editionDigest = "a6f78ceb85f5ab747cd859bedc84f89e3526f3940c7c272880a54ad3af5efe6d"
}
