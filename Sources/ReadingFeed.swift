import CryptoKit
import Foundation

struct ReadingFeed: Sendable {
    struct Entry: Sendable {
        var id: String
        var title: String
        var link: String
        var text: String
        var isHTML: Bool

        var summary: [String: String] { ["id": id, "title": title, "link": link] }
    }

    let title: String
    let entries: [Entry]

    static func url(_ text: String, relativeTo base: URL? = nil) -> URL? {
        guard text.utf8.count <= 4096,
              let candidate = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: base)?.absoluteURL,
              var components = URLComponents(url: candidate, resolvingAgainstBaseURL: true),
              components.scheme?.lowercased() == "https", let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else { return nil }
        components.fragment = nil
        return components.url
    }

    static func fetch(_ url: URL) async throws -> ReadingFeed {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration, delegate: FeedRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(from: url)
        let limit = 2 * 1024 * 1024
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              http.expectedContentLength <= limit else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return try parse(data, url: url, base: http.url ?? url)
    }

    static func parse(_ data: Data, url: URL, base: URL? = nil) throws -> ReadingFeed {
        let parser = XMLParser(data: data)
        let reader = FeedXML(source: url, base: base ?? url)
        parser.delegate = reader
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        guard parser.parse(), reader.isFeed else { throw URLError(.cannotParseResponse) }
        return ReadingFeed(title: reader.title.isEmpty ? url.host ?? "RSS" : reader.title, entries: reader.entries)
    }
}

private final class FeedRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let url = request.url, ReadingFeed.url(url.absoluteString) != nil else { return nil }
        return request
    }
}

private final class FeedXML: NSObject, XMLParserDelegate {
    private let source: URL
    private let base: URL
    private var path: [String] = []
    private var entryDepth: Int?
    private var capture: (name: String, depth: Int, text: String, html: Bool)?
    private var fields: [String: (text: String, html: Bool)] = [:]
    private var seen: Set<String> = []
    private var skipDepth: Int?
    private(set) var isFeed = false
    private(set) var title = ""
    private(set) var entries: [ReadingFeed.Entry] = []

    init(source: URL, base: URL) { self.source = source; self.base = base }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        path.append(name)
        if path.count == 1 { isFeed = ["rss", "feed", "RDF"].contains(name) }
        if path.count > 64 { parser.abortParsing(); return }
        if capture != nil {
            if ["script", "style", "iframe", "object"].contains(name) && skipDepth == nil { skipDepth = path.count }
            if skipDepth == nil, ["p", "br", "li", "div"].contains(name) { capture?.text += "\n" }
            return
        }
        if entryDepth == nil, entries.count < 100, ["item", "entry"].contains(name) {
            entryDepth = path.count
            fields = [:]
        } else if let entryDepth, path.count == entryDepth + 1 {
            if name == "link", let href = attributes["href"] {
                if (attributes["rel"] ?? "alternate") == "alternate", fields["link"] == nil { fields["link"] = (href, false) }
                return
            }
            if ["title", "link", "guid", "id", "encoded", "description", "content", "summary"].contains(name) {
                let html = ["encoded", "description"].contains(name) || attributes["type"] == "html"
                capture = (name, path.count, "", html)
            }
        } else if name == "title" && (path == ["feed", "title"] || path == ["rss", "channel", "title"]) {
            capture = (name, path.count, "", false)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if skipDepth == nil, let capture, capture.text.utf16.count < ArticleImport.limit {
            self.capture?.text += string
        }
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        self.parser(parser, foundCharacters: String(decoding: block, as: UTF8.self))
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if skipDepth == path.count { skipDepth = nil }
        if let capture, capture.depth == path.count {
            let text = capture.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if entryDepth != nil, !text.isEmpty { fields[capture.name] = (text, capture.html) }
            else if capture.name == "title" { title = String(text.prefix(180)) }
            self.capture = nil
        } else if entryDepth == path.count {
            let link = fields["link"].flatMap { ReadingFeed.url($0.text, relativeTo: base)?.absoluteString } ?? ""
            let headline = String((fields["title"]?.text ?? "").prefix(200))
            let content = fields["encoded"] ?? fields["content"] ?? fields["description"] ?? fields["summary"]
            if !headline.isEmpty || content != nil {
                let key = fields["guid"]?.text ?? fields["id"]?.text ?? (link.isEmpty ? headline : link)
                let digest = SHA256.hash(data: Data((source.absoluteString + "\n" + key).utf8))
                let id = "rss-" + digest.prefix(16).map { String(format: "%02x", $0) }.joined()
                if seen.insert(id).inserted {
                    entries.append(.init(id: id, title: headline.isEmpty ? (base.host ?? "RSS") : headline,
                                         link: link, text: content?.text ?? "", isHTML: content?.html ?? false))
                }
            }
            entryDepth = nil
        }
        path.removeLast()
    }
}
