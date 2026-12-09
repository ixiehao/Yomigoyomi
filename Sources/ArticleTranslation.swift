import Foundation

@MainActor
final class ArticleTranslation {
    private var task: Task<Void, Never>?
    private var operation: UUID?

    static func builtInTranslations() -> [String: Any] {
        var result: [String: Any] = [:]
        for name in ["translations", "song-translations"] {
            guard let resource = Bundle.main.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: resource),
                  let catalog = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            result.merge(catalog, uniquingKeysWith: { original, _ in original })
        }
        return result
    }

    func cancel() {
        task?.cancel()
        task = nil
        operation = nil
    }

    func translate(_ body: [String: Any], eventType: String = "translation", send: @escaping ([String: Any]) -> Void) {
        guard let id = body["requestID"] as? String, !id.isEmpty, id.count < 150 else { return }
        cancel()
        func reply(_ status: String, _ paragraphs: [String] = []) {
            send(["type": eventType, "requestID": id, "status": status, "paragraphs": paragraphs])
        }
        guard body["allowLocal"] as? Bool == true else { reply("ready"); return }
        guard let locale = body["locale"] as? String, let target = LightTranslation.Target(rawValue: locale) else {
            reply("unsupported")
            return
        }
        guard let paragraphs = body["paragraphs"] as? [String], !paragraphs.isEmpty,
              paragraphs.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            reply("error")
            return
        }
        guard paragraphs.count <= 512, paragraphs.reduce(0, { $0 + $1.utf16.count }) <= 40_000 else {
            reply("tooLarge")
            return
        }
        let operation = UUID()
        self.operation = operation
        task = Task { [weak self] in
            do {
                let result = try await LightTranslation.shared.translate(paragraphs, to: target) { [weak self] status in
                    guard self?.operation == operation else { return }
                    reply(status)
                }
                guard let self, self.operation == operation, !Task.isCancelled else { return }
                cancel()
                reply("success", result)
            } catch {
                guard let self, self.operation == operation, !Task.isCancelled else { return }
                cancel()
                reply((error as? LightTranslation.Failure)?.rawValue ?? "error")
            }
        }
    }
}
