import Foundation

struct ReleaseCheck {
    static let defaultRepository = "ixiehao/Yomigoyomi"

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func normalizedRepository(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9-]{0,38}\/[A-Za-z0-9_.-]{1,100}/) != nil,
              !value.hasSuffix("/."), !value.hasSuffix("/..") else { return nil }
        return value
    }

    static func latest(repository: String, current: String) async -> [String: String] {
        guard let repo = normalizedRepository(repository),
              let latest = URL(string: "https://github.com/\(repo)/releases/latest"),
              let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            return ["key": "updateMissing"]
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var head = URLRequest(url: latest)
        head.httpMethod = "HEAD"
        head.setValue("Yomigoyomi/\(current)", forHTTPHeaderField: "User-Agent")
        do {
            let (_, response) = try await session.data(for: head)
            if let http = response as? HTTPURLResponse {
                if let limited = rateLimit(http) { return limited }
                if (300..<400).contains(http.statusCode), let location = http.value(forHTTPHeaderField: "Location"),
                   let target = URL(string: location, relativeTo: latest)?.absoluteURL,
                   let tag = releaseTag(target, repository: repo) {
                    return classify(tag: tag, url: target, current: current)
                }
            }
        } catch {
            if Task.isCancelled { return ["key": "updateError"] }
        }

        var request = URLRequest(url: api)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Yomigoyomi/\(current)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return ["key": "updateError"] }
            if let limited = rateLimit(http) { return limited }
            if http.statusCode == 404 { return ["key": "updateNone"] }
            guard http.statusCode == 200,
                  let release = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  release["draft"] as? Bool == false, release["prerelease"] as? Bool == false,
                  let tag = release["tag_name"] as? String,
                  let link = release["html_url"] as? String, let url = URL(string: link),
                  releaseTag(url, repository: repo) == tag else {
                return ["key": "updateError"]
            }
            return classify(tag: tag, url: url, current: current)
        } catch {
            return ["key": "updateError"]
        }
    }

    static func releaseTag(_ url: URL, repository: String) -> String? {
        let parts = url.pathComponents
        let repo = repository.split(separator: "/")
        guard url.scheme == "https", url.host?.lowercased() == "github.com",
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              repo.count == 2, parts.count == 6,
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
        let delay = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
        let reset = http.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init)
        let expires = [now + 60, delay.map { now + $0 }, reset].compactMap { $0 }.max() ?? now + 60
        return ["key": "updateError", "retryAt": String(min(expires, now + 86400))]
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
