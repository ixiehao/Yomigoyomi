import Foundation
import SQLite3

@MainActor
final class ReadingStorage {
    private var database: OpaquePointer?
    private let file: URL
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init() {
        let override = ProcessInfo.processInfo.environment["YOMIGOYOMI_DATA_DIR"]
        let folder = override.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL.applicationSupportDirectory.appending(path: "Yomigoyomi", directoryHint: .isDirectory)
        file = folder.appending(path: "reading.sqlite3")
    }

    deinit {
        if let database { sqlite3_close(database) }
    }

    func open(builtins: [[String: Any]]) throws {
        if database != nil { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        var connection: OpaquePointer?
        let status = sqlite3_open_v2(file.path, &connection, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard status == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw failure()
        }
        database = connection
        do {
            sqlite3_busy_timeout(connection, 3000)
            try run("BEGIN IMMEDIATE")
            try run("CREATE TABLE IF NOT EXISTS settings (id INTEGER PRIMARY KEY CHECK(id = 1), payload TEXT NOT NULL)")
            try run("CREATE TABLE IF NOT EXISTS library_categories (id TEXT PRIMARY KEY, name TEXT NOT NULL, hidden INTEGER NOT NULL DEFAULT 0)")
            try run("CREATE TABLE IF NOT EXISTS pdf_documents (document_id TEXT PRIMARY KEY, articles TEXT NOT NULL)")
            try run("CREATE TABLE IF NOT EXISTS feeds (url TEXT PRIMARY KEY, title TEXT NOT NULL)")
            try run("""
                CREATE TABLE IF NOT EXISTS midi_practice (
                    id TEXT PRIMARY KEY, title TEXT NOT NULL, bookmark TEXT NOT NULL
                )
                """)
            try run("""
                CREATE TABLE IF NOT EXISTS articles (
                    id TEXT PRIMARY KEY, category TEXT NOT NULL, rank INTEGER NOT NULL, payload TEXT NOT NULL,
                    hidden INTEGER NOT NULL DEFAULT 0, customized INTEGER NOT NULL DEFAULT 0
                )
                """)
            let columns = try rows("SELECT name FROM pragma_table_info('articles')")
            if !columns.contains("hidden") {
                try run("ALTER TABLE articles ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0")
            }
            if !columns.contains("customized") {
                try run("ALTER TABLE articles ADD COLUMN customized INTEGER NOT NULL DEFAULT 0")
            }
            try run("CREATE INDEX IF NOT EXISTS articles_rank ON articles(rank, id)")
            try seedCatalog(builtins)
            try run("COMMIT")
        } catch {
            _ = try? run("ROLLBACK")
            sqlite3_close(connection)
            database = nil
            throw error
        }
    }

    private func seedCatalog(_ builtins: [[String: Any]]) throws {
        try prepare("""
            INSERT INTO articles(id, category, rank, payload) VALUES (?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET category=excluded.category, rank=excluded.rank, payload=excluded.payload
            WHERE articles.customized=0 AND articles.category != 'import'
              AND (articles.category != excluded.category OR articles.rank != excluded.rank OR articles.payload != excluded.payload)
            """, []) { statement in
            for (rank, article) in builtins.enumerated() {
                guard let id = article["id"] as? String, let category = article["category"] as? String else { throw failure() }
                let payload = try encode(article)
                guard sqlite3_bind_text(statement, 1, id, -1, transient) == SQLITE_OK,
                      sqlite3_bind_text(statement, 2, category, -1, transient) == SQLITE_OK,
                      sqlite3_bind_int64(statement, 3, Int64(rank)) == SQLITE_OK,
                      sqlite3_bind_text(statement, 4, payload, -1, transient) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE,
                      sqlite3_reset(statement) == SQLITE_OK else { throw failure() }
            }
        }
    }

    func settings() throws -> [String: Any]? {
        let payload = try rows("SELECT payload FROM settings WHERE id=1").first
        return try payload.map(decode)
    }

    func articles() throws -> [[String: Any]] {
        try rows("SELECT payload FROM articles WHERE hidden=0 ORDER BY rank, id").map(decode)
    }

    func midiPractices() throws -> [[String: String]] {
        try prepare("SELECT id, title FROM midi_practice ORDER BY rowid DESC", []) { statement in
            var entries = [[String: String]]()
            var status = sqlite3_step(statement)
            while status == SQLITE_ROW {
                guard let id = sqlite3_column_text(statement, 0), let title = sqlite3_column_text(statement, 1) else {
                    throw failure()
                }
                entries.append(["id": String(cString: id), "title": String(cString: title)])
                status = sqlite3_step(statement)
            }
            guard status == SQLITE_DONE else { throw failure() }
            return entries
        }
    }

    func midiBookmark(id: String) throws -> Data? {
        try rows("SELECT bookmark FROM midi_practice WHERE id=?", [id]).first.flatMap { Data(base64Encoded: $0) }
    }

    func saveMIDIPractice(id: String, title: String, bookmark: Data) throws {
        try run("""
            INSERT INTO midi_practice(id, title, bookmark) VALUES(?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET title=excluded.title, bookmark=excluded.bookmark
            """, [id, title, bookmark.base64EncodedString()])
    }

    func removeMIDIPractice(id: String) throws {
        try run("DELETE FROM midi_practice WHERE id=?", [id])
    }

    func completeImportedSongRuby() throws {
        let revision = 2
        for payload in try rows("""
            SELECT payload FROM articles
            WHERE hidden=0 AND category='import'
              AND (json_extract(payload, '$.libraryCategory')='songs' OR json_type(payload, '$.importedScore')='object')
              AND COALESCE(json_extract(payload, '$.songRubyComplete'), 0) < CAST(? AS INTEGER)
            """, [String(revision)]) {
            var article = try decode(payload)
            guard let id = article["id"] as? String, let title = article["title"] as? String,
                  let paragraphs = article["paragraphs"] as? [[String]], !paragraphs.isEmpty else { continue }
            let completed = Furigana.completeSong(title: title, paragraphs: paragraphs)
            if var timing = article["scoreTiming"] as? [String: Any],
               let times = timing["times"] as? [Double], let savedLines = timing["lyrics"] as? [String],
               times.count == savedLines.count, completed.paragraphs != paragraphs {
                let previous = ScoreLyricAlignment.lyrics(in: paragraphs).map(\.text)
                let corrected = ScoreLyricAlignment.lyrics(in: completed.paragraphs).map(\.text)
                if previous.count == corrected.count && savedLines == Array(previous.prefix(times.count)) {
                    timing["lyrics"] = Array(corrected.prefix(times.count))
                    article["scoreTiming"] = timing
                }
            }
            article["title"] = completed.title
            article["paragraphs"] = completed.paragraphs
            article["songRubyComplete"] = revision
            try run("UPDATE articles SET payload=? WHERE id=? AND payload=?", [try encode(article), id, payload])
        }
    }

    func archive() throws -> [[String: Any]] {
        try rows("""
            SELECT CASE WHEN customized=1 THEN json_set(payload, '$.localRevision', json('true')) ELSE payload END
            FROM articles WHERE hidden=0 ORDER BY rank, id
            """).map(decode)
    }

    func save(_ state: [String: Any]) throws {
        guard (state["version"] as? Int) == 1 else { throw failure() }
        try run("""
            INSERT INTO settings(id, payload) VALUES (1, ?)
            ON CONFLICT(id) DO UPDATE SET payload=excluded.payload
            """, [try encode(state)])
    }

    func add(_ article: [String: Any]) throws -> Bool {
        guard let id = article["id"] as? String else { throw failure() }
        try run("""
            INSERT INTO articles(id, category, rank, payload)
            VALUES (?, 'import', (SELECT MAX(COALESCE(MAX(rank), 0) + 1, 10000) FROM articles), ?)
            ON CONFLICT(id) DO UPDATE SET hidden=0 WHERE articles.hidden=1
            """, [id, try encode(article)])
        return sqlite3_changes(database) > 0
    }

    enum LyricsImportResult: String {
        case added, moved, duplicate
    }

    func addLyrics(_ article: [String: Any]) throws -> LyricsImportResult {
        guard let id = article["id"] as? String, let verses = article["paragraphs"] as? [[String]] else { throw failure() }
        try run("BEGIN IMMEDIATE")
        do {
            let previous = try rows("""
                SELECT CASE WHEN hidden=1 THEN 'added'
                    WHEN json_extract(payload, '$.libraryCategory')='songs' THEN 'duplicate'
                    ELSE 'moved' END
                FROM articles WHERE id=?
                """, [id]).first
            let result: LyricsImportResult
            if let previous, let existing = LyricsImportResult(rawValue: previous) {
                result = existing
                if existing != .duplicate {
                    let paragraphs = String(decoding: try JSONEncoder().encode(verses), as: UTF8.self)
                    try run("""
                        UPDATE articles SET hidden=0,
                            payload=CASE
                                WHEN json_extract(payload, '$.libraryCategory')='songs' THEN payload
                                WHEN customized=0 THEN json_set(json_remove(payload, '$.songRubyComplete'),
                                    '$.libraryCategory', 'songs', '$.paragraphs', json(?))
                                ELSE json_set(payload, '$.libraryCategory', 'songs')
                            END
                        WHERE id=?
                        """, [paragraphs, id])
                }
            } else {
                _ = try add(article)
                result = .added
            }
            try run("COMMIT")
            return result
        } catch {
            _ = try? run("ROLLBACK")
            throw error
        }
    }

    func revise(id: String, paragraphs: [[String]]) throws {
        var article = try article(id: id)
        article["paragraphs"] = paragraphs
        try update(id: id, article: article)
    }

    func article(id: String) throws -> [String: Any] {
        guard let payload = try rows("SELECT payload FROM articles WHERE id=? AND hidden=0", [id]).first else {
            throw failure()
        }
        return try decode(payload)
    }

    func update(id: String, article: [String: Any]) throws {
        try run("UPDATE articles SET payload=?, customized=1 WHERE id=? AND hidden=0", [try encode(article), id])
    }

    func remove(id: String) throws {
        try run("UPDATE articles SET hidden=1 WHERE id=?", [id])
    }

    func hasLegacySuzukiPages() throws -> Bool {
        try !rows("SELECT id FROM articles WHERE id GLOB 'suzuki-quote-*' LIMIT 1").isEmpty
    }

    func restoreLegacySuzukiPages() throws -> Set<Int> {
        try run("UPDATE articles SET hidden=0 WHERE id GLOB 'suzuki-quote-*' AND hidden=1")
        return Set(try rows("""
            SELECT json_extract(payload, '$.facsimilePage') FROM articles
            WHERE id GLOB 'suzuki-quote-*' AND json_type(payload, '$.facsimilePage')='integer'
            """).compactMap(Int.init))
    }

    func applyBatch(_ ids: [String], category: String?) throws -> Int {
        let values = String(decoding: try JSONEncoder().encode(ids), as: UTF8.self)
        if let category {
            try run("""
                UPDATE articles SET payload=json_set(payload, '$.libraryCategory', ?), customized=1
                WHERE hidden=0 AND id IN (SELECT value FROM json_each(?))
                    AND json_extract(payload, '$.libraryCategory') IS NOT ?
                """, [category, values, category])
        } else {
            try run("UPDATE articles SET hidden=1 WHERE hidden=0 AND id IN (SELECT value FROM json_each(?))", [values])
        }
        return Int(sqlite3_changes(database))
    }

    func feeds() throws -> [[String: Any]] {
        try rows("SELECT json_object('url', url, 'title', title) FROM feeds ORDER BY rowid").map(decode)
    }

    func saveFeed(url: String, title: String) throws {
        try run("INSERT INTO feeds(url, title) VALUES (?, ?) ON CONFLICT(url) DO UPDATE SET title=excluded.title", [url, title])
    }

    func removeFeed(url: String) throws {
        try run("DELETE FROM feeds WHERE url=?", [url])
    }

    func restorePDF(group: String) throws -> (added: Int, duplicates: Int, latest: String)? {
        guard let json = try rows("SELECT articles FROM pdf_documents WHERE document_id=?", [group]).first,
              let ids = try? JSONDecoder().decode([String].self, from: Data(json.utf8)), !ids.isEmpty else { return nil }
        let restored = try rows("SELECT id FROM articles WHERE hidden=1 AND id IN (SELECT value FROM json_each(?))", [json])
        try run("UPDATE articles SET hidden=0 WHERE hidden=1 AND id IN (SELECT value FROM json_each(?))", [json])
        return (restored.count, ids.count - restored.count, restored.last ?? "")
    }

    func addPDF(_ entries: [[String: Any]], group: String) throws -> (added: Int, duplicates: Int, latest: String) {
        try run("BEGIN IMMEDIATE")
        do {
            var ids: [String] = []
            var latest = ""
            var added = 0
            for article in entries {
                guard let id = article["id"] as? String else { throw failure() }
                if try add(article) { added += 1; latest = id }
                ids.append(id)
            }
            let value = String(decoding: try JSONEncoder().encode(ids), as: UTF8.self)
            try run("INSERT OR REPLACE INTO pdf_documents(document_id, articles) VALUES (?, ?)", [group, value])
            try run("COMMIT")
            return (added, ids.count - added, latest)
        } catch {
            _ = try? run("ROLLBACK")
            throw error
        }
    }

    func suzukiPagesToRead() throws -> [Int] {
        let pages = try rows("""
            SELECT json_extract(payload, '$.facsimilePage') FROM articles
            WHERE id GLOB 'suzuki-quote-*' AND hidden=0 AND json_array_length(payload, '$.paragraphs')=0
            """).compactMap(Int.init)
        return pages.filter { (1...SuzukiCollection.count).contains($0) }.sorted()
    }

    func saveSuzukiPages(_ pages: [SuzukiCollection.ReadingPage]) throws {
        try run("BEGIN IMMEDIATE")
        do {
            for page in pages {
                let id = SuzukiCollection.itemID(page.number)
                let data = try JSONEncoder().encode(page.paragraphs)
                try run("""
                    UPDATE articles SET payload=json_set(payload, '$.paragraphs', json(?))
                    WHERE id=? AND hidden=0 AND json_array_length(payload, '$.paragraphs')=0
                    """, [String(decoding: data, as: UTF8.self), id])
            }
            try run("COMMIT")
        } catch {
            _ = try? run("ROLLBACK")
            throw error
        }
    }

    func categoryChanges() throws -> [[String: Any]] {
        try rows("SELECT json_object('id', id, 'name', name, 'hidden', hidden) FROM library_categories ORDER BY rowid").map(decode)
    }

    func setCategory(id: String, name: String, hidden: Bool) throws {
        try run("""
            INSERT INTO library_categories(id, name, hidden) VALUES (?, ?, CAST(? AS INTEGER))
            ON CONFLICT(id) DO UPDATE SET name=excluded.name, hidden=excluded.hidden
            """, [id, name, hidden ? "1" : "0"])
    }

    func merge(_ entries: [[String: Any]], categoryChanges: [[String: Any]] = [], monthly: Bool = false) throws -> Int {
        var added = 0
        try run("BEGIN IMMEDIATE")
        do {
            for category in categoryChanges {
                guard let id = category["id"] as? String, let name = category["name"] as? String else { throw failure() }
                try setCategory(id: id, name: name, hidden: (category["hidden"] as? Int ?? 0) != 0)
            }
            for article in entries {
                guard let id = article["id"] as? String, let category = article["category"] as? String else { throw failure() }
                var restored = article
                let revised = restored.removeValue(forKey: "localRevision") as? Bool == true
                try run("""
                    INSERT INTO articles(id, category, rank, payload, customized)
                    VALUES (?, ?, (SELECT MAX(COALESCE(MAX(rank), 0) + 1, 10000) FROM articles), ?, CAST(? AS INTEGER))
                    ON CONFLICT(id) DO UPDATE SET hidden=0, payload=excluded.payload, customized=excluded.customized
                    WHERE (
                        CAST(? AS INTEGER)=0 AND (articles.hidden=1 OR (
                            articles.category != 'import' AND articles.category=excluded.category
                            AND articles.customized=0 AND excluded.customized=1
                        ))
                    ) OR (
                        CAST(? AS INTEGER)=1 AND articles.hidden=0 AND articles.customized=0
                        AND articles.category=excluded.category
                        AND (
                            COALESCE(json_extract(articles.payload, '$.monthlyIssue'), '') < json_extract(excluded.payload, '$.monthlyIssue')
                            OR (
                                json_extract(articles.payload, '$.monthlyIssue')=json_extract(excluded.payload, '$.monthlyIssue')
                                AND COALESCE(json_extract(articles.payload, '$.monthlyRevision'), 0) < json_extract(excluded.payload, '$.monthlyRevision')
                            )
                        )
                    )
                    """, [id, category, try encode(restored), revised ? "1" : "0", monthly ? "1" : "0", monthly ? "1" : "0"])
                added += Int(sqlite3_changes(database))
            }
            try run("COMMIT")
            return added
        } catch {
            _ = try? run("ROLLBACK")
            throw error
        }
    }

    private func run(_ sql: String, _ values: [String] = []) throws {
        try prepare(sql, values) { statement in
            guard sqlite3_step(statement) == SQLITE_DONE else { throw failure() }
        }
    }

    private func rows(_ sql: String, _ values: [String] = []) throws -> [String] {
        try prepare(sql, values) { statement in
            var strings: [String] = []
            var result = sqlite3_step(statement)
            while result == SQLITE_ROW {
                guard let value = sqlite3_column_text(statement, 0) else { throw failure() }
                strings.append(String(cString: value))
                result = sqlite3_step(statement)
            }
            guard result == SQLITE_DONE else { throw failure() }
            return strings
        }
    }

    private func prepare<T>(_ sql: String, _ values: [String], _ operation: (OpaquePointer) throws -> T) throws -> T {
        guard let database else { throw failure() }
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &prepared, nil) == SQLITE_OK, let prepared else { throw failure() }
        defer { sqlite3_finalize(prepared) }
        for (index, value) in values.enumerated() {
            guard sqlite3_bind_text(prepared, Int32(index + 1), value, -1, transient) == SQLITE_OK else { throw failure() }
        }
        return try operation(prepared)
    }

    private func encode(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private func decode(_ string: String) throws -> [String: Any] {
        let decoded = try JSONSerialization.jsonObject(with: Data(string.utf8))
        guard let object = decoded as? [String: Any] else { throw failure() }
        return object
    }

    private func failure() -> NSError {
        let detail = database.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "数据库无法打开"
        return NSError(domain: "Yomigoyomi.Storage", code: Int(database.map(sqlite3_errcode) ?? SQLITE_CANTOPEN),
                       userInfo: [NSLocalizedDescriptionKey: detail])
    }
}
