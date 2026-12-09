import CryptoKit
import Foundation

enum MonthlyLibrary {
    struct Issue: Decodable {
        let month: String
        let revision: Int
        let articleCount: Int
        let size: Int
        let sha256: String

        var url: URL { MonthlyLibrary.baseURL.appending(path: "Yomigoyomi-Library-\(month).json") }

        var valid: Bool {
            month.wholeMatch(of: /20[0-9]{2}-(0[1-9]|1[0-2])/) != nil
                && (1...9999).contains(revision)
                && (1...120).contains(articleCount)
                && (1...MonthlyLibrary.maximumIssueSize).contains(size)
                && sha256.wholeMatch(of: /[0-9a-f]{64}/) != nil
        }
    }

    private struct Catalogue: Decodable {
        let version: Int
        let issues: [Issue]
    }

    private static let baseURL = ReleaseCheck.website(for: "en").appending(path: "library")
    private static let maximumIssueSize = 8 * 1024 * 1024

    static func catalogue(fetch: (URL, Int) async throws -> Data = download) async throws -> [Issue] {
        let data = try await fetch(baseURL.appending(path: "index.json"), 128 * 1024)
        let catalogue = try JSONDecoder().decode(Catalogue.self, from: data)
        guard catalogue.version == 1, catalogue.issues.allSatisfy(\.valid),
              Set(catalogue.issues.map(\.month)).count == catalogue.issues.count else { throw ReaderBackup.invalid }
        return catalogue.issues.sorted { $0.month > $1.month }
    }

    static func articles(for issue: Issue, fetch: (URL, Int) async throws -> Data = download) async throws -> [[String: Any]] {
        guard issue.valid else { throw ReaderBackup.invalid }
        let data = try await fetch(issue.url, issue.size)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == issue.size, digest == issue.sha256,
              let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              payload["issue"] as? String == issue.month, payload["revision"] as? Int == issue.revision else {
            throw ReaderBackup.invalid
        }
        let entries = try ReaderBackup.monthlyIssue(payload)
        guard entries.count == issue.articleCount else { throw ReaderBackup.invalid }
        return entries
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func download(_ url: URL, limit: Int) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 45
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.expectedContentLength <= Int64(limit) else { throw ReaderBackup.invalid }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw ReaderBackup.invalid }
            data.append(byte)
        }
        return data
    }
}
