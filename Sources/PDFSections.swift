import Foundation
import PDFKit

struct PDFLine: Sendable {
    let text: String
    let top: CGFloat
    let height: CGFloat
}

struct PDFHeading: Sendable {
    let page: Int
    let top: CGFloat?
    let title: String
}

struct PDFSection: Sendable {
    let title: String
    let firstPage: Int
    let lastPage: Int
    let text: String
}

enum PDFSections {
    private static let chapter = /(?i)^(?:第\s*[0-9一二三四五六七八九十百〇零IVXLCDM]+\s*[章節話部篇編巻]|(?:chapter|part|section)\s+[0-9ivxlcdm]+\b)/
    private static let numberedHeading = /^(?:[0-9]{1,3}(?:\.[0-9]{1,3})*\.?\s+\S|§\s*[0-9])/
    private static let datedHeading = /^[12][0-9]{3}\s*(?:年|[〜~–.\/-]|$)/

    static func bookmarks(in document: PDFDocument) -> [PDFHeading] {
        guard var root = document.outlineRoot else { return [] }
        // Some generators put the whole book under one outer bookmark.
        while root.numberOfChildren == 1, let child = root.child(at: 0), child.numberOfChildren > 1 {
            root = child
        }
        var bookmarks: [PDFHeading] = []
        var previous: PDFHeading?
        for index in 0..<root.numberOfChildren {
            guard let outline = root.child(at: index),
                  let destination = outline.destination ?? (outline.action as? PDFActionGoTo)?.destination,
                  let page = destination.page,
                  let title = outline.label?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { continue }
            let bounds = page.bounds(for: .cropBox)
            let point = destination.point.y
            let top = point.isFinite && point > bounds.minY && point <= bounds.maxY
                ? (bounds.maxY - point) / bounds.height : nil
            let entry = PDFHeading(page: document.index(for: page) + 1, top: top, title: title)
            if let previous, entry.page < previous.page || (entry.page == previous.page &&
                ((entry.top ?? 0) - (previous.top ?? 0)) < 0.025) { continue }
            bookmarks.append(entry)
            previous = entry
        }
        return bookmarks.count == 1 && bookmarks[0].page == 1 ? [] : bookmarks
    }

    static func split(pages: [[PDFLine]], bookmarks: [PDFHeading], filename: String) -> [PDFSection] {
        let recurring = recurringMargins(pages)
        let pages = pages.map { lines in lines.filter { line in
            let zone = marginKey(line)
            return !recurring.contains(zone) && !(line.top > 0.88 && line.text.wholeMatch(of: /[-–— ]*[0-9０-９]+[-–— ]*/) != nil)
        } }
        let heights = pages.flatMap { $0 }.filter { $0.height > 0 && $0.text.count >= 12 }.map(\.height).sorted()
        let typical = heights.isEmpty ? 0 : heights[heights.count / 2]
        var finished: [PDFSection] = []
        var title = filename
        var firstPage = 1
        var lastPage = 1
        var text: [String] = []
        var hasHeading = false

        func start(_ heading: String, at page: Int) {
            if !text.isEmpty {
                finished.append(PDFSection(title: title, firstPage: firstPage, lastPage: lastPage,
                                           text: text.joined(separator: "\n")))
            }
            title = heading
            firstPage = page
            lastPage = page
            text = []
            hasHeading = true
        }

        for (offset, lines) in pages.enumerated() where !lines.isEmpty {
            let page = offset + 1
            let boundaries = bookmarks.isEmpty
                ? inferredHeadings(lines, typical: typical)
                : markedHeadings(lines, bookmarks: bookmarks.filter { $0.page == page })
            for (index, line) in lines.enumerated() {
                if let boundary = boundaries[index], !boundary.isEmpty, !hasHeading || key(boundary) != key(title) {
                    start(boundary, at: page)
                }
                if !text.isEmpty, index > 0 {
                    let previous = lines[index - 1]
                    if line.top - previous.top > max(previous.height, line.height) * 1.85 { text.append("") }
                }
                if text.isEmpty && !hasHeading { firstPage = page }
                text.append(line.text)
                lastPage = page
            }
        }
        if !text.isEmpty {
            finished.append(PDFSection(title: title, firstPage: firstPage, lastPage: lastPage,
                                       text: text.joined(separator: "\n")))
        }
        return finished
    }

    private static func markedHeadings(_ lines: [PDFLine], bookmarks: [PDFHeading]) -> [Int: String] {
        var boundaries: [Int: String] = [:]
        for mark in bookmarks {
            let matching = lines.firstIndex { key($0.text) == key(mark.title) }
            let positioned = mark.top.flatMap { top in lines.firstIndex { $0.top >= top - 0.02 } }
            let index = matching ?? positioned ?? 0
            if boundaries[index] == nil { boundaries[index] = mark.title }
        }
        return boundaries
    }

    private static func inferredHeadings(_ lines: [PDFLine], typical: CGFloat) -> [Int: String] {
        let heights = lines.filter { $0.height > 0 && $0.text.count >= 12 }.map(\.height).sorted()
        let body = heights.count >= 4 ? heights[heights.count / 2] : typical
        let dated = lines.first?.text.precomposedStringWithCompatibilityMapping.prefixMatch(of: datedHeading) != nil
        let datedStart = dated ? lines.indices.dropFirst().prefix(4).first { index in
            guard index + 1 < lines.count else { return false }
            let line = lines[index]
            let previous = lines[index - 1]
            return line.height > 0 && line.height >= lines[0].height * 1.08 &&
                line.top - previous.top > max(previous.height * 1.65, line.height * 1.12)
        } : nil
        var result: [Int: String] = [:]
        var endOfHeading = -1
        for (index, line) in lines.enumerated() {
            guard index > endOfHeading, line.text.count <= 90 else { continue }
            let letter = line.text.precomposedStringWithCompatibilityMapping
            let explicit = letter.prefixMatch(of: chapter) != nil
            let enlarged = body > 0 && line.height >= body * 1.29
            let atOpening = index < 5 && line.top - lines[0].top < 0.25
            let separated = index == 0 || line.top - lines[index - 1].top >= max(line.height, lines[index - 1].height) * 1.45
            let numbered = letter.prefixMatch(of: numberedHeading) != nil
            let datedTitle = index == datedStart
            guard explicit || datedTitle || (datedStart == nil && (atOpening || numbered) && enlarged && separated &&
                !line.text.contains(/[。！？]$/)) else { continue }
            var last = index
            while last + 1 < lines.count, last - index < 3, enlarged || datedTitle {
                let next = lines[last + 1]
                guard next.height >= line.height * 0.85, next.text.count <= 60,
                      next.top - lines[last].top < line.height * 2.05,
                      next.text.precomposedStringWithCompatibilityMapping.prefixMatch(of: chapter) == nil else { break }
                last += 1
            }
            let title = lines[index...last].map(\.text).joined(separator: " ")
            let start = explicit || numbered ? index : (datedTitle || index <= 1 ? 0 : index)
            if result[start] == nil { result[start] = title }
            endOfHeading = last
        }
        return result
    }

    private static func key(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }.lowercased()
    }

    private static func marginKey(_ line: PDFLine) -> String {
        if line.top < 0.085 { return "top:" + key(line.text) }
        if line.top > 0.90 { return "bottom:" + key(line.text) }
        return ""
    }

    private static func recurringMargins(_ pages: [[PDFLine]]) -> Set<String> {
        var occurrences: [String: Int] = [:]
        for page in pages {
            for item in Set(page.map(marginKey)).subtracting([""]) { occurrences[item, default: 0] += 1 }
        }
        return Set(occurrences.filter { $0.value >= max(3, (pages.count + 1) / 2) }.keys)
    }
}
