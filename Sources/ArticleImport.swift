import AppKit
import CryptoKit
import ImageIO
import os
import PDFKit
import UniformTypeIdentifiers
import Vision

enum ArticleImport {
    struct Content: Sendable {
        let title: String
        let label: String
        let text: String
        let isHTML: Bool
    }

    struct PDFSource: Sendable {
        let title: String
        let digest: String
        let pageCount: Int
        private let data: Data
        private let bookmarks: [PDFHeading]
        var group: String { String(digest.prefix(32)) }

        init(_ url: URL) throws {
            let data = try ArticleImport.pdfData(at: url)
            guard let document = PDFDocument(data: data), !document.isLocked, document.pageCount > 0 else {
                throw ImportError.unreadable
            }
            guard document.pageCount <= 60 else { throw ImportError.tooLarge }
            self.data = data
            title = url.deletingPathExtension().lastPathComponent
            digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            pageCount = document.pageCount
            bookmarks = PDFSections.bookmarks(in: document)
        }

        func layout(for pages: [Int]) throws -> [[PDFLine]] {
            guard let document = PDFDocument(data: data) else { throw ImportError.unreadable }
            return try ArticleImport.pdfLayout(data: data, document: document, pages: pages).map { try $0.get() }
        }

        func articles(from layout: [[PDFLine]]) throws -> [[String: Any]] {
            let sections = PDFSections.split(pages: layout, bookmarks: bookmarks, filename: title)
            guard !sections.isEmpty else { throw ImportError.empty }
            var pageSections: [Int: Int] = [:]
            var imported: [[String: Any]] = []
            for section in sections where section.text.contains(/[\p{Han}ぁ-ゖァ-ヺ]/) {
                let ordinal = pageSections[section.firstPage, default: 0]
                pageSections[section.firstPage] = ordinal + 1
                var entry = try ArticleImport.article(title: section.title, label: "PDF", raw: section.text)
                // Keep the old page ID when the detected section still covers just that page.
                if pageCount > 1 || sections.count > 1 {
                    let samePage = ordinal == 0 && section.firstPage == section.lastPage &&
                        !sections.contains { $0.firstPage == section.firstPage && $0.title != section.title }
                    entry["id"] = samePage ? "import-pdf-\(group)-\(section.firstPage)"
                        : "import-doc-\(group)-\(section.firstPage)-\(ordinal)"
                }
                entry["pdfGroup"] = group
                entry["pdfPage"] = section.firstPage
                entry["pdfEndPage"] = section.lastPage
                imported.append(entry)
            }
            guard !imported.isEmpty else { throw ImportError.noJapanese }
            return imported
        }

        func installSuzukiEdition() throws {
            try SuzukiCollection.install(data)
        }
    }

    static let types: [UTType] = [.pdf, .html, .plainText, .image]
    static let limit = 180_000
    private static let fileLimit = 64 * 1024 * 1024

    static func isPDF(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf" || UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true
    }

    static func extract(_ url: URL) throws -> Content {
        let file = url.lastPathComponent
        let title = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension.lowercased()
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let type = UTType(filenameExtension: ext)
        guard (attributes[.size] as? NSNumber)?.intValue ?? 0 <= fileLimit else {
            throw ImportError.tooLarge
        }
        if ext == "pdf" || type?.conforms(to: .pdf) == true {
            return Content(title: title, label: "PDF", text: try readPDF(url), isHTML: false)
        }
        let knownImages = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "webp", "bmp", "gif", "avif", "jp2"]
        if knownImages.contains(ext) || type?.conforms(to: .image) == true {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 3200,
                  ] as CFDictionary) else { throw ImportError.unreadable }
            return Content(title: title, label: "图片 OCR", text: try recognize(image), isHTML: false)
        }
        let isHTML = type?.conforms(to: .html) == true || ["html", "htm", "xhtml"].contains(ext)
        guard isHTML || ["txt", "md", "markdown", "text"].contains(ext) || type?.conforms(to: .plainText) == true else { throw ImportError.unsupported(file) }
        let data = try Data(contentsOf: url)
        let encodings = [String.Encoding.utf8, .shiftJIS, .japaneseEUC]
        let text: String
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let unicode = String(data: data, encoding: .utf16) {
            text = unicode
        } else if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8
        } else {
            let converted = NSString.stringEncoding(for: data, encodingOptions: [
                .suggestedEncodingsKey: encodings.map { $0.rawValue },
                .useOnlySuggestedEncodingsKey: true,
            ], convertedString: nil, usedLossyConversion: nil)
            let used = String.Encoding(rawValue: converted)
            guard let decoded = String(data: data, encoding: used) else { throw ImportError.unreadable }
            text = decoded
        }
        guard text.utf16.count <= (isHTML ? 1_500_000 : limit) else { throw ImportError.tooLarge }
        return Content(title: title, label: isHTML ? "HTML" : "文本", text: text, isHTML: isHTML)
    }

    static func article(title: String, label: String, raw: String, asLyrics: Bool = false) throws -> [String: Any] {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ImportError.empty }
        guard text.utf16.count <= limit else { throw ImportError.tooLarge }
        guard text.contains(/[\p{Han}ぁ-ゖァ-ヺ]/) else { throw ImportError.noJapanese }
        let digest = SHA256.hash(data: Data(text.precomposedStringWithCanonicalMapping.utf8))
        let id = "import-" + digest.prefix(16).map { String(format: "%02x", $0) }.joined()
        let lines = text.components(separatedBy: .newlines)
        let paragraphs: [[String]]
        if asLyrics {
            paragraphs = annotatedVerses(lines)
        } else {
            let blocks = label == "PDF" || label == "图片 OCR" ? mergeWrappedLines(lines) : lines
            paragraphs = annotatedParagraphs(blocks)
        }
        var article: [String: Any] = [
            "id": id, "title": Furigana.annotate(String(title.prefix(140))), "category": "import",
            "author": "", "sourceTitle": "本地导入 · \(label)", "sourceType": label, "sourceURL": "",
            "paragraphs": paragraphs,
            "vocabulary": [String: String](),
        ]
        if asLyrics { article["libraryCategory"] = "songs" }
        return article
    }

    private static func annotatedVerses(_ lines: [String]) -> [[String]] {
        var verses: [[String]] = []
        var verse: [String] = []
        for line in lines {
            let lyric = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !lyric.isEmpty else {
                if !verse.isEmpty {
                    verses.append(verse)
                    verse = []
                }
                continue
            }
            verse.append(Furigana.annotate(lyric))
        }
        if !verse.isEmpty { verses.append(verse) }
        return verses
    }

    static func annotatedParagraphs(_ paragraphs: [String]) -> [[String]] {
        paragraphs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { paragraph in
                let marker = "\u{001e}"
                return paragraph.replacingOccurrences(
                    of: #"(?<=[。！？])(?=[^」』）】。！？])|(?<=[。！？][」』）】])(?=[^」』）】。！？])"#,
                    with: marker, options: .regularExpression
                ).components(separatedBy: marker).map(Furigana.annotate)
            }
    }

    static func mergeWrappedLines(_ lines: [String]) -> [String] {
        var paragraphs: [String] = []
        var current = ""
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !current.isEmpty { paragraphs.append(current) }
                current = ""
                continue
            }
            if !current.isEmpty, current.contains(/[。！？][」』）】]?$/) {
                paragraphs.append(current)
                current = ""
            }
            if let left = current.last, let right = line.first,
               left.isASCII, right.isASCII, left.isLetter, right.isLetter {
                current += " "
            }
            current += line
        }
        if !current.isEmpty { paragraphs.append(current) }
        return paragraphs
    }

    static func pdfData(at url: URL) throws -> Data {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: fileLimit + 1) else { throw ImportError.unreadable }
        guard data.count <= fileLimit else { throw ImportError.tooLarge }
        return data
    }

    private static func readPDF(_ url: URL) throws -> String {
        let data = try pdfData(at: url)
        guard let document = PDFDocument(data: data), !document.isLocked, document.pageCount > 0 else {
            throw ImportError.unreadable
        }
        guard document.pageCount <= 60 else { throw ImportError.tooLarge }
        let pages = try pdfText(data: data, document: document, pages: Array(1...document.pageCount)).map { try $0.get() }
        let text = pages.joined(separator: "\n\n")
        guard text.utf16.count <= limit else { throw ImportError.tooLarge }
        return text
    }

    // Only rasterize pages without readable Japanese. Own the Core Graphics document per
    // worker and cap concurrency so large scans can share CPU and memory with the reader.
    static func pdfText(data: Data, document: PDFDocument, pages: [Int], longestEdge: Int = 2400) -> [Result<String, Error>] {
        pdfLayout(data: data, document: document, pages: pages, longestEdge: longestEdge).map { result in
            result.map { lines in
                var previous: PDFLine?
                var text: [String] = []
                for line in lines {
                    if let previous, line.top - previous.top > max(previous.height, line.height) * 1.85 { text.append("") }
                    text.append(line.text)
                    previous = line
                }
                return text.joined(separator: "\n")
            }
        }
    }

    private static func pdfLayout(data: Data, document: PDFDocument, pages: [Int], longestEdge: Int = 2400) -> [Result<[PDFLine], Error>] {
        let layers = pages.map { document.page(at: $0 - 1).map(textLines) ?? [] }
        let scans = layers.indices.filter { layers[$0].isEmpty }
        guard !scans.isEmpty else { return layers.map { .success($0) } }
        let results = OSAllocatedUnfairLock(initialState: layers.map { Result<[PDFLine], Error>.success($0) })
        let workers = min(scans.count, 3)
        DispatchQueue.concurrentPerform(iterations: workers) { worker in
            let pdf = CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init)
            for offset in stride(from: worker, to: scans.count, by: workers) {
                let index = scans[offset]
                let text = autoreleasepool { Result {
                    guard let page = pdf?.page(at: pages[index]) else { throw ImportError.unreadable }
                    return try recognizedLines(raster(page, longestEdge: longestEdge))
                } }
                results.withLock { $0[index] = text }
            }
        }
        return results.withLock { $0 }
    }

    private static func textLines(_ page: PDFPage) -> [PDFLine] {
        guard let text = page.string, text.contains(/[\p{L}\p{N}]/) else { return [] }
        let bounds = page.bounds(for: .cropBox)
        let selections = page.selection(for: bounds)?.selectionsByLine() ?? []
        let lines = selections.compactMap { line -> PDFLine? in
            guard let text = line.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
                  bounds.height > 0 else { return nil }
            let rect = line.bounds(for: page)
            return PDFLine(text: text, top: (bounds.maxY - rect.maxY) / bounds.height, height: rect.height / bounds.height)
        }
        return lines.isEmpty ? text.split(whereSeparator: \.isNewline).map { PDFLine(text: String($0), top: 0, height: 0) } : lines
    }

    private static func raster(_ page: CGPDFPage, longestEdge: Int) throws -> CGImage {
        let bounds = page.getBoxRect(.cropBox)
        let rotated = !page.rotationAngle.isMultiple(of: 180)
        let size = rotated ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        let edge = max(size.width, size.height)
        guard edge.isFinite, size.width > 0, size.height > 0 else { throw ImportError.unreadable }
        let scale = CGFloat(longestEdge) / edge
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        let target = CGRect(x: 0, y: 0, width: width, height: height)
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                     bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw ImportError.unreadable }
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(target)
        canvas.concatenate(page.getDrawingTransform(.cropBox, rect: target, rotate: 0, preserveAspectRatio: true))
        canvas.drawPDFPage(page)
        guard let image = canvas.makeImage() else { throw ImportError.unreadable }
        return image
    }

    static func recognize(_ image: CGImage) throws -> String {
        let lines = try recognizedLines(image)
        var text: [String] = []
        var previous: PDFLine?
        for line in lines {
            if let previous, line.top - previous.top > max(previous.height, line.height) * 1.85 { text.append("") }
            text.append(line.text)
            previous = line
        }
        return text.joined(separator: "\n")
    }

    private static func recognizedLines(_ image: CGImage) throws -> [PDFLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ja-JP", "en-US"]
        request.usesLanguageCorrection = true
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            throw ImportError.ocr
        }
        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            let bounds = observation.boundingBox
            return PDFLine(text: text, top: 1 - bounds.maxY, height: bounds.height)
        }
    }

    enum ImportError: LocalizedError {
        case unsupported(String), tooLarge, unreadable, empty, noJapanese, ocr

        var key: String {
            switch self {
            case .unsupported: return "importUnsupported"
            case .tooLarge: return "importSize"
            case .unreadable: return "importUnreadable"
            case .empty: return "importEmpty"
            case .noJapanese: return "importJapanese"
            case .ocr: return "importOCR"
            }
        }

        var errorDescription: String? {
            switch self {
            case .unsupported(let file): return "暂不支持这种格式（\(file)）。"
            case .tooLarge: return "文件过大。每份 PDF 最多 60 页，正文最多约 18 万字。"
            case .unreadable: return "文件无法读取，可能已损坏、加密或使用了不支持的编码。"
            case .empty: return "没有提取到文字。扫描件或图片可以换用更清晰的版本。"
            case .noJapanese: return "没有检测到日文文字。"
            case .ocr: return "本机文字识别失败。"
            }
        }
    }
}
