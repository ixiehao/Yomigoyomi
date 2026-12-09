import AppKit
import SwiftUI
import Translation

@MainActor
final class ArticleTranslation {
    private var requestID: String?
    private var availabilityTask: Task<Void, Never>?
    private var availabilityDeadline: Task<Void, Never>?
    private var sessionView: NSView?

    static func builtInTranslations() -> [String: Any] {
        var result: [String: Any] = [:]
        for name in ["translations", "specialty-translations", "song-translations"] {
            guard let resource = Bundle.main.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: resource),
                  let catalog = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            result.merge(catalog, uniquingKeysWith: { original, _ in original })
        }
        return result
    }

    func cancel() {
        requestID = nil
        availabilityTask?.cancel()
        availabilityTask = nil
        availabilityDeadline?.cancel()
        availabilityDeadline = nil
        sessionView?.removeFromSuperview()
        sessionView = nil
    }

    func translate(_ body: [String: Any], host: NSView, eventType: String = "translation", send: @escaping ([String: Any]) -> Void) {
        guard let id = body["requestID"] as? String, !id.isEmpty, id.count < 150 else { return }
        cancel()
        requestID = id

        let complete: (String, [String]) -> Void = { [weak self] status, paragraphs in
            guard let self, self.requestID == id else { return }
            self.cancel()
            send(["type": eventType, "requestID": id, "status": status, "paragraphs": paragraphs])
        }

        guard let locale = body["locale"] as? String, ["en", "zh-Hans", "zh-Hant"].contains(locale) else {
            complete("unsupported", [])
            return
        }
        guard let paragraphs = body["paragraphs"] as? [String], !paragraphs.isEmpty,
              paragraphs.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            complete("error", [])
            return
        }
        guard paragraphs.reduce(0, { $0 + $1.utf16.count }) <= 180_000 else {
            complete("tooLarge", [])
            return
        }
        guard #available(macOS 15, *) else {
            complete("unavailable", [])
            return
        }

        let source = Locale.Language(identifier: "ja")
        let requestedTarget = Locale.Language(identifier: locale)
        let allowDownload = body["allowDownload"] as? Bool == true

        availabilityDeadline = Task {
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { complete("error", []) }
        }
        availabilityTask = Task { [weak self, weak host] in
            let checker = LanguageAvailability()
            var target = requestedTarget
            var availability = await checker.status(from: source, to: target)
            let convertToTraditional = locale == "zh-Hant" && availability == .unsupported
            if convertToTraditional, !Task.isCancelled {
                target = Locale.Language(identifier: "zh-Hans")
                availability = await checker.status(from: source, to: target)
            }
            guard !Task.isCancelled, let self, self.requestID == id, let host else { return }
            self.availabilityDeadline?.cancel()
            self.availabilityDeadline = nil

            switch availability {
            case .installed, .supported:
                if availability == .supported, !allowDownload {
                    complete("needsDownload", [])
                    return
                }
                let sessionHost = NSHostingView(rootView: TranslationSessionHost(
                    source: source, target: target, locale: locale, paragraphs: paragraphs,
                    prepare: availability == .supported, convertToTraditional: convertToTraditional
                ) { status, translated in
                    complete(status, translated)
                })
                sessionHost.frame = NSRect(x: host.bounds.midX, y: host.bounds.midY, width: 1, height: 1)
                sessionHost.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
                self.sessionView = sessionHost
                host.addSubview(sessionHost)
            case .unsupported:
                complete("unsupported", [])
            @unknown default:
                complete("unavailable", [])
            }
        }
    }
}

@available(macOS 15, *)
@MainActor
private struct TranslationSessionHost: View {
    private struct ParagraphPart {
        let text: Substring
        let index: Int
    }

    let source: Locale.Language
    let target: Locale.Language
    let locale: String
    let paragraphs: [String]
    let prepare: Bool
    let convertToTraditional: Bool
    let complete: (String, [String]) -> Void

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .translationTask(.init(source: source, target: target)) { session in
                do {
                    if prepare { try await session.prepareTranslation() }
                    let result = try await translate(using: session)
                    if Task.isCancelled {
                        complete("error", [])
                    } else {
                        complete("success", result)
                    }
                } catch {
                    if TranslationError.unsupportedLanguagePairing ~= error
                        || TranslationError.unsupportedTargetLanguage ~= error
                        || TranslationError.unsupportedSourceLanguage ~= error {
                        complete("unsupported", [])
                    } else if await LanguageAvailability().status(from: source, to: target) == .supported {
                        complete("needsDownload", [])
                    } else {
                        complete("error", [])
                    }
                }
            }
    }

    private func translate(using session: TranslationSession) async throws -> [String] {
        let parts = paragraphs.enumerated().flatMap { index, paragraph in
            splitForTranslation(paragraph).map { ParagraphPart(text: $0, index: index) }
        }
        var result = Array(repeating: [String](), count: paragraphs.count)
        for start in stride(from: 0, to: parts.count, by: 20) {
            try Task.checkCancellation()
            let batch = parts[start..<min(start + 20, parts.count)]
            let translated = try await session.translations(from: batch.map {
                TranslationSession.Request(sourceText: String($0.text))
            })
            guard translated.count == batch.count else { throw TranslationError.internalError }
            for (part, response) in zip(batch, translated) {
                result[part.index].append(response.targetText)
            }
        }
        return try result.map { parts in
            let translated = parts.joined(separator: locale == "en" ? " " : "")
            guard convertToTraditional else { return translated }
            guard let traditional = translated.applyingTransform(StringTransform("Hans-Hant"), reverse: false) else {
                throw TranslationError.internalError
            }
            return traditional
        }
    }

    private func splitForTranslation(_ paragraph: String) -> [Substring] {
        let boundary: Set<Character> = ["。", "！", "？", "\n", " ", "、", "，", "；"]
        var parts: [Substring] = []
        var start = paragraph.startIndex
        while start < paragraph.endIndex {
            let limit = paragraph.index(start, offsetBy: 1_500, limitedBy: paragraph.endIndex)
                ?? paragraph.endIndex
            var end = limit
            if limit < paragraph.endIndex {
                let preferred = paragraph.index(start, offsetBy: 1_000)
                if let separator = paragraph[preferred..<limit].lastIndex(where: { boundary.contains($0) }) {
                    end = paragraph.index(after: separator)
                }
            }
            let part = paragraph[start..<end]
            if part.contains(where: { !$0.isWhitespace }) { parts.append(part) }
            start = end
        }
        return parts
    }
}
