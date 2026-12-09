import Foundation

struct ReleaseCheck {
    static let repository = "ixiehao/Yomigoyomi"
    static let projectURL = URL(string: "https://github.com/\(repository)")!
    static let latestURL = projectURL.appending(path: "releases/latest")
    private static let apiURL = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!

    static func website(for locale: String) -> URL {
        let base = URL(string: "https://ixiehao.github.io/Yomigoyomi/")!
        let routes = ["zh-Hans": "zh-hans", "zh-Hant": "zh-hant", "ja": "ja"]
        return routes[locale].map { base.appending(path: $0, directoryHint: .isDirectory) } ?? base
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func latest(current: String, load: ((URLRequest) async throws -> (Data, URLResponse))? = nil) async -> [String: String] {
        guard version(current) != nil else { return ["key": "updateError"] }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let fetch = load ?? { request in try await session.data(for: request) }

        var head = URLRequest(url: latestURL)
        head.httpMethod = "HEAD"
        head.setValue("Yomigoyomi/\(current)", forHTTPHeaderField: "User-Agent")
        do {
            let (_, response) = try await fetch(head)
            if let http = response as? HTTPURLResponse {
                if let limited = rateLimit(http) { return limited }
                if (300..<400).contains(http.statusCode), let location = http.value(forHTTPHeaderField: "Location"),
                   let target = URL(string: location, relativeTo: latestURL)?.absoluteURL,
                   let tag = releaseTag(target) {
                    return classify(tag: tag, url: target, current: current)
                }
            }
        } catch {
            if Task.isCancelled { return ["key": "updateError"] }
        }

        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Yomigoyomi/\(current)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await fetch(request)
            guard let http = response as? HTTPURLResponse else { return ["key": "updateError"] }
            if let limited = rateLimit(http) { return limited }
            if http.statusCode == 404 { return ["key": "updateNone"] }
            guard http.statusCode == 200,
                  let release = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  release["draft"] as? Bool == false, release["prerelease"] as? Bool == false,
                  let tag = release["tag_name"] as? String,
                  let link = release["html_url"] as? String, let url = URL(string: link),
                  releaseTag(url) == tag else {
                return ["key": "updateError"]
            }
            return classify(tag: tag, url: url, current: current)
        } catch let error as URLError where error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
            return ["key": "updateOffline"]
        } catch {
            return ["key": "updateError"]
        }
    }

    static func releaseTag(_ url: URL) -> String? {
        let parts = url.pathComponents
        let repo = repository.split(separator: "/")
        guard url.scheme == "https", url.host?.lowercased() == "github.com",
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              parts.count == 6,
              parts[1].lowercased() == repo[0].lowercased(), parts[2].lowercased() == repo[1].lowercased(),
              parts[3] == "releases", parts[4] == "tag", version(parts[5]) != nil else { return nil }
        return parts[5]
    }

    static func classify(tag: String, url: URL, current: String) -> [String: String] {
        guard let remote = version(tag), let local = version(current) else { return ["key": "updateError"] }
        if !local.lexicographicallyPrecedes(remote) {
            return ["key": "updateCurrent", "version": current]
        }
        return ["key": "updateAvailable", "version": tag, "url": url.absoluteString]
    }

    private static func rateLimit(_ http: HTTPURLResponse) -> [String: String]? {
        guard http.statusCode == 429 || (http.statusCode == 403 &&
            (http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" ||
             http.value(forHTTPHeaderField: "Retry-After") != nil)) else { return nil }
        let now = Date().timeIntervalSince1970
        let retry = http.value(forHTTPHeaderField: "Retry-After")
        let dateFormat = DateFormatter()
        dateFormat.locale = Locale(identifier: "en_US_POSIX")
        dateFormat.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let retryAt = retry.flatMap { value in
            Double(value).map { now + $0 } ?? dateFormat.date(from: value)?.timeIntervalSince1970
        }
        let reset = http.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init)
        let expires = [retryAt, reset].compactMap { $0 }.filter { $0.isFinite && $0 > now }.max() ?? now + 60
        return ["key": "updateRateLimited", "retryAt": String(expires)]
    }

    private static func version(_ value: String) -> [Int]? {
        let tag = value.hasPrefix("v") ? value.dropFirst() : value[...]
        let components = tag.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 3, components.allSatisfy({ $0.wholeMatch(of: /0|[1-9][0-9]*/) != nil }) else {
            return nil
        }
        let numbers = components.compactMap { Int($0) }
        return numbers.count == 3 ? numbers : nil
    }
}
