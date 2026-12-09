import Foundation
import SQLite3

@MainActor
final class WordGlosses {
    private let database: OpaquePointer?
    private let lookup: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private static let columns = ["zh-Hans": "hans", "zh-Hant": "hant", "en": "english", "ja": "japanese"]

    init() {
        let bundle = Bundle.main
        let url = bundle.url(forResource: "word-glosses", withExtension: "sqlite")
            ?? (bundle.bundleURL.pathExtension == "app" ? nil : URL(fileURLWithPath: "Resources/word-glosses.sqlite"))
        var connection: OpaquePointer?
        var query: OpaquePointer?
        if let url, sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
           sqlite3_prepare_v2(connection, """
             SELECT CASE ?3 WHEN 'hans' THEN hans WHEN 'hant' THEN hant WHEN 'english' THEN english ELSE japanese END AS gloss
             FROM forms JOIN meanings USING(id)
             WHERE surface=?1 AND (?2='' OR EXISTS(SELECT 1 FROM json_each(meanings.kana) WHERE value=?2))
               AND length(gloss)>0
             ORDER BY priority, id LIMIT 1
             """, -1, &query, nil) == SQLITE_OK {
            database = connection
            lookup = query
        } else {
            sqlite3_finalize(query)
            sqlite3_close(connection)
            database = nil
            lookup = nil
        }
    }

    deinit {
        sqlite3_finalize(lookup)
        sqlite3_close(database)
    }

    func meaning(for word: String, reading: String, locale: String) -> String? {
        guard let lookup, let column = Self.columns[locale], (1...40).contains(word.utf16.count),
              reading.utf16.count <= 60 else { return nil }
        let normalized = (reading.applyingTransform(.hiraganaToKatakana, reverse: true) ?? reading)
            .precomposedStringWithCanonicalMapping
        sqlite3_reset(lookup)
        sqlite3_bind_text(lookup, 1, word.precomposedStringWithCanonicalMapping, -1, transient)
        sqlite3_bind_text(lookup, 2, normalized, -1, transient)
        sqlite3_bind_text(lookup, 3, column, -1, transient)
        guard sqlite3_step(lookup) == SQLITE_ROW, let result = sqlite3_column_text(lookup, 0) else { return nil }
        return String(cString: result)
    }
}
