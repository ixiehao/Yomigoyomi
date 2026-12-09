import Foundation
enum ReaderBackup {
    static let defaultCategories = Set(["classic", "songs", "news", "automotive", "mechanical", "medical", "technology"])
    static let invalid = CocoaError(.fileReadCorruptFile)

    static func isCategoryID(_ id: String) -> Bool {
        defaultCategories.contains(id) || id.wholeMatch(of: /category-[0-9a-f]{32}/) != nil
    }

    static func categories(_ value: Any?) throws -> [[String: Any]] {
        guard let value else { return [] }
        guard let rows = value as? [[String: Any]], rows.count <= 2000 else { throw invalid }
        var identifiers: Set<String> = []
        for category in rows {
            guard let id = category["id"] as? String, isCategoryID(id), identifiers.insert(id).inserted,
                  let name = category["name"] as? String, name.count <= 40,
                  let hidden = category["hidden"] as? Int, hidden == 0 || hidden == 1,
                  hidden == 1 || !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw invalid }
        }
        return rows
    }

    static func read(_ url: URL) throws -> [String: Any] {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 96 * 1024 * 1024,
              let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
            throw invalid
        }
        return object
    }

    static func preferences(_ source: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for key in ["ruby", "translation"] {
            if let value = source[key] as? Bool { result[key] = value }
        }
        if let value = source["speed"] as? Double, [0.75, 1, 1.25].contains(value) { result["speed"] = value }
        if let value = source["fontSize"] as? Int, (18...38).contains(value), value.isMultiple(of: 2) { result["fontSize"] = value }
        if let value = source["language"] as? String, Localization.choices.contains(value) { result["language"] = value }
        if let value = source["frequency"] as? String, ["relaxed", "standard", "intensive"].contains(value) {
            result["frequency"] = value
        }
        if let value = source["voice"] as? String, value.utf16.count <= 256 { result["voice"] = value }
        if let value = source["singerStyle"] as? String,
           value.isEmpty || Int(value).map({ $0 >= 0 && String($0) == value }) == true {
            result["singerStyle"] = value
        }
        return result
    }

    static func articles(_ value: Any?) throws -> [[String: Any]] {
        guard let entries = value as? [[String: Any]], entries.count <= 10000 else { throw invalid }
        var identifiers = Set<String>()
        for entry in entries {
            if let value = entry["scoreMIDI"] {
                guard let encoded = value as? String, encoded.utf8.count <= (MusicXMLAccompaniment.maximumMIDIBytes + 2) / 3 * 4,
                      let midi = Data(base64Encoded: encoded), midi.count <= MusicXMLAccompaniment.maximumMIDIBytes,
                      midi.count >= 14, midi.starts(with: "MThd".utf8) else { throw invalid }
            }
            if let value = entry["scoreTiming"] {
                guard entry["scoreMIDI"] != nil, let alignment = value as? [String: Any],
                      let times = alignment["times"] as? [Double], let lyrics = alignment["lyrics"] as? [String],
                      times.count == lyrics.count, lyrics.allSatisfy({ !$0.isEmpty && $0.utf16.count <= ArticleImport.limit }),
                      ScoreLyricAlignment.isOrdered(times, duration: 7200) else { throw invalid }
            }
            if let value = entry["scoreLicense"] {
                guard let license = value as? [String: String],
                      let name = license["name"], !name.isEmpty, name.count <= 100,
                      let url = license["url"], !url.isEmpty, url.count <= 4096, isSourceLink(url) else { throw invalid }
            }
            if let category = entry["libraryCategory"] as? String,
               category != "suzuki", category != "import", !isCategoryID(category) { throw invalid }
            let page = entry["facsimilePage"] as? Int
            if let page {
                guard (1...SuzukiCollection.count).contains(page), entry["id"] as? String == SuzukiCollection.itemID(page),
                      entry["sourceURL"] as? String == "\(SuzukiCollection.source.absoluteString)#page=\(page)" else {
                    throw invalid
                }
            }
            guard let id = entry["id"] as? String,
                  id.wholeMatch(of: /[A-Za-z0-9_-]{1,96}/) != nil, identifiers.insert(id).inserted,
                  let title = entry["title"] as? String, !title.isEmpty, title.count <= 1024,
                  let category = entry["category"] as? String, ["import", "classic", "news", "technical", "songs"].contains(category),
                  let author = entry["author"] as? String, author.count <= 1024,
                  let sourceTitle = entry["sourceTitle"] as? String, sourceTitle.count <= 1024,
                  let sourceURL = entry["sourceURL"] as? String, sourceURL.count <= 4096, isSourceLink(sourceURL),
                  let body = entry["paragraphs"] as? [[String]], (page != nil || !body.isEmpty), body.count <= 180000,
                  body.allSatisfy({ !$0.isEmpty && $0.allSatisfy { !$0.isEmpty } }),
                  let vocabulary = entry["vocabulary"] as? [String: String], vocabulary.count <= 10000 else {
                throw invalid
            }
            let count = body.lazy.flatMap { $0 }.reduce(0) { $0 + $1.utf16.count }
            guard count <= ArticleImport.limit * 4 else { throw invalid }
        }
        return entries
    }

    static func monthlyIssue(_ envelope: [String: Any]) throws -> [[String: Any]] {
        guard envelope["format"] as? String == "yomigoyomi-monthly", envelope["version"] as? Int == 1,
              let issue = envelope["issue"] as? String, issue.wholeMatch(of: /20[0-9]{2}-(0[1-9]|1[0-2])/) != nil,
              let revision = envelope["revision"] as? Int, (1...9999).contains(revision),
              let items = envelope["articles"] as? [[String: Any]], (1...120).contains(items.count) else { throw invalid }
        return try articles(items).map { item in
            guard let category = item["category"] as? String, ["classic", "news", "technical"].contains(category),
                  item["facsimilePage"] == nil, item["song"] == nil,
                  let paragraphs = item["paragraphs"] as? [[String]],
                  let translation = item["passageTranslation"] as? [String: Any] else { throw invalid }
            let source = paragraphs.map {
                $0.map { Furigana.renderedText($0) }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard translation["source"] as? [String] == source,
                  ["zh-Hans", "zh-Hant", "en", "ja"].allSatisfy({ locale in
                      guard let values = translation[locale] as? [String], values.count == source.count else { return false }
                      return values.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                  }) else { throw invalid }
            var entry = item
            entry.removeValue(forKey: "localRevision")
            entry["monthlyIssue"] = issue
            entry["monthlyRevision"] = revision
            return entry
        }
    }

    private static func isSourceLink(_ input: String) -> Bool {
        if input.isEmpty { return true }
        guard let parts = URLComponents(string: input) else { return false }
        return parts.scheme == "https" && parts.host != nil && parts.user == nil && parts.password == nil
    }
}
