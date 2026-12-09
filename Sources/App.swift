import AppKit
import CryptoKit
import WebKit
import UniformTypeIdentifiers

@main
struct Yomigoyomi {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = ReaderApp()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
private final class ReaderWebView: WKWebView, NSMenuItemValidation {
    var appearanceChanged: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        appearanceChanged?()
    }

    @objc func undo(_ sender: Any?) { undoManager?.undo() }
    @objc func redo(_ sender: Any?) { undoManager?.redo() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undo(_:)): return undoManager?.canUndo == true
        case #selector(redo(_:)): return undoManager?.canRedo == true
        default: return validateUserInterfaceItem(menuItem)
        }
    }
}

@MainActor
final class ReaderApp: NSObject, NSApplicationDelegate, NSWindowDelegate, WKScriptMessageHandler, WKNavigationDelegate, NSToolbarDelegate, NSMenuItemValidation {
    private static let navigationItem = NSToolbarItem.Identifier("app.yomigoyomi.toolbar.navigation")
    private static let settingsItem = NSToolbarItem.Identifier("app.yomigoyomi.toolbar.settings")
    private static let navigationCommands: [(command: String, shortcut: String)] = [
        ("today", "1"), ("library", "2"), ("lyrics", "5"), ("calendar", "3"), ("words", "4"),
    ]
    private static let compactLabels = [
        "today": "navTodayCompact", "calendar": "navCalendarCompact", "words": "navWordsCompact",
    ]
    private static let titlebarControlsAndInsets: CGFloat = 182
    private static let navigationFont = NSFont.systemFont(ofSize: 15, weight: .medium)
    private static let compactNavigationFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    private struct NavigationLayout {
        let font: NSFont
        let titles: [String]
        let widths: [CGFloat]
        let labelWidth: CGFloat
        let minimumPadding: CGFloat

        init(_ titles: [String], font: NSFont, minimumPadding: CGFloat) {
            self.font = font
            self.titles = titles
            widths = titles.map { ceil(($0 as NSString).size(withAttributes: [.font: font]).width) }
            labelWidth = widths.reduce(0, +)
            self.minimumPadding = minimumPadding
        }

        var minimumWidth: CGFloat { labelWidth + minimumPadding * CGFloat(titles.count) }
    }

    private weak var navigationControl: NSSegmentedControl?
    private var navigationTitles: [String] = []
    private var navigationLayouts: [NavigationLayout] = []
    private var brandWidth: CGFloat = 0
    private var navigationSelection = "today"
    private var window: NSWindow!
    private var webView: WKWebView!
    private let speech = ReadingSpeech()
    private let singing = SingingPlayback()
    private let midiPractice = MIDIPracticePlayer()
    private var midiRequest: Int?
    private struct ScoreTimingDraft {
        let id: String
        let encodedMIDI: String
        let lyrics: [String]
        let alignmentCount: Int
        let duration: Double
    }
    private var scoreTimingDraft: ScoreTimingDraft?
    private var importingScore = false
    private var scoreDownload: Task<Void, Never>?
    private var monthlyDownload: Task<Void, Never>?
    private enum ImportedSongScore: Sendable {
        case singing(SingingScore)
        case accompaniment(Data, numbered: NumberedSummary? = nil)
    }
    private struct NumberedSummary: Sendable {
        let pages: Int
        let measures: Int
        let key: Int
        let tempo: Int
        let beats: Int
        let denominator: Int
    }
    private let storage = ReadingStorage()
    private var builtins: [[String: Any]] = []
    private var importing = false
    private var importingSuzuki = false
    private var ready = false
    private var language = "system"
    private var locale = "en"
    private weak var aboutWindow: NSWindow?
    private var updateTask: Task<Void, Never>?
    private var startupUpdateChecked = false
    private var updateStatus: [String: String]?
    private var availableRelease: [String: String]?
    private var showMenuUpdateResult = false
    private let releaseBackoffKey = "YomigoyomiReleaseCheckRetryAt"
    private let dismissedReleaseKey = "YomigoyomiDismissedRelease"
    private var dependencyTask: Task<Void, Never>?
    private var dependencyReport: DependencyReport?
    private struct DependencyReport {
        var speaking: Bool
        var singing: Bool
        var voiceVoxVersion: String?
        var scanner: Bundle?
    }
    private let localization = Localization()
    private let articleTranslation = ArticleTranslation()
    private let wordTranslation = ArticleTranslation()
    private lazy var wordGlosses = WordGlosses()
    private var feedTasks: [String: Task<Void, Never>] = [:]
    private var feedCache: [String: ReadingFeed] = [:]
    private var importingFeedEntries: Set<String> = []
    private var voiceVoxConnection: (task: Task<Void, Never>, launchIfNeeded: Bool)?
    private var voiceVoxInstall: Task<Void, Never>?
    private var voiceVoxProgress: (id: UUID, percent: Int)?

    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private func localized(_ key: String) -> String {
        localization.text(key, locale: locale)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        locale = localization.resolve(language)
        configureMenu()
        let controller = WKUserContentController()
        controller.add(self, name: "reader")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.websiteDataStore = .nonPersistent()
        let reader = ReaderWebView(frame: .zero, configuration: configuration)
        reader.appearanceChanged = { [weak self] in self?.publishPalette() }
        webView = reader
        webView.navigationDelegate = self
        webView.underPageBackgroundColor = .windowBackgroundColor
        NotificationCenter.default.addObserver(self, selector: #selector(publishPalette),
                                               name: NSColor.systemColorsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(systemLocaleChanged),
                                               name: NSLocale.currentLocaleDidChangeNotification, object: nil)

        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1328, height: 862)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: min(1280, screen.width - 32), height: min(820, screen.height - 42)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = "読みごよみ"
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.contentMinSize = NSSize(width: 520, height: 585)
        window.delegate = self
        window.contentView = webView
        window.addTitlebarAccessoryViewController(makeBrandAccessory())
        window.toolbar = makeToolbar()
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("ReaderWindow-Wide")
        if !window.setFrameUsingName("ReaderWindow-Wide") {
            window.center()
        }
        layoutNavigation()
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()

        speech.onUpdate = { [weak self] event in self?.send(event) }
        singing.onUpdate = { [weak self] event in self?.send(event) }
        midiPractice.onProgress = { [weak self] position, playing in
            guard let self, let request = midiRequest else { return }
            send(["type": "midiProgress", "request": request, "position": position, "playing": playing])
        }
        midiPractice.onError = { [weak self] in
            guard let self, let request = midiRequest else { return }
            sendMIDIError("midiPlaybackError", request: request)
        }

        guard let resources = Bundle.main.resourceURL?.appending(path: "Web") else {
            showResourcesError()
            return
        }
        let index = resources.appending(path: "index.html")
        guard FileManager.default.fileExists(atPath: index.path) else {
            showResourcesError()
            return
        }
        builtins = ["articles", "songs"].flatMap { name -> [[String: Any]] in
            guard let catalog = Bundle.main.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: catalog),
                  let items = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
            return items
        }
        webView.loadFileURL(index, allowingReadAccessTo: resources)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidBecomeActive(_ notification: Notification) {
        if ready && navigationSelection == "settings" { connectVoiceVox(launchIfNeeded: false) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        ready = false
        speech.shutdown()
        singing.stop()
        midiPractice.close()
        articleTranslation.cancel()
        wordTranslation.cancel()
        monthlyDownload?.cancel()
        voiceVoxInstall?.cancel()
        voiceVoxConnection?.task.cancel()
        updateTask?.cancel()
        dependencyTask?.cancel()
        for task in feedTasks.values { task.cancel() }
        NotificationCenter.default.removeObserver(self)
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "reader")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.isFileURL == true,
              let body = message.body as? [String: Any], let action = body["action"] as? String else { return }

        switch action {
        case "ready":
            openReader()
        case "save":
            guard let state = body["state"] as? [String: Any] else { return }
            if let preference = state["language"] as? String { setLanguage(preference) }
            do {
                try storage.save(state)
                send(["type": "saved", "error": NSNull()])
            } catch {
                send(["type": "saved", "key": "storageSave", "error": localized("storageSave")])
            }
        case "copyText":
            guard let text = body["text"] as? String, (1...40).contains(text.utf16.count) else { return }
            copyToPasteboard(text)
        case "viewChanged":
            let view = body["view"] as? String ?? "today"
            let origin = body["previewOrigin"] as? String
            updateNavigation(view: view, previewOrigin: origin)
        case "import", "importLyrics":
            chooseFiles(forLyrics: action == "importLyrics")
        case "midiImport", "midiOpen", "midiOpenScore", "midiSaveAlignment", "midiToggle", "midiPlayLine", "midiPause", "midiSeek", "midiRate", "midiClose", "midiRemove":
            handleMIDI(action, body: body)
        case "importSongScore", "importNumberedScore":
            guard let id = body["id"] as? String else { return }
            chooseSongScore(id: id, numbered: action == "importNumberedScore")
        case "downloadSongScore":
            guard let id = body["id"] as? String, let link = body["url"] as? String else { return }
            downloadSongScore(id: id, link: link)
        case "cancelScoreDownload":
            scoreDownload?.cancel()
        case "useBundledScore":
            guard let id = body["id"] as? String, let source = body["source"] as? String,
                  !importingScore, scoreDownload == nil,
                  let song = builtins.first(where: { $0["id"] as? String == source && $0["category"] as? String == "songs" }),
                  let score = singingScore(for: song) else { return }
            saveSongScore(score, id: id)
        case "importLibrary":
            importBackup(.library)
        case "importMonthly":
            showMonthlyLibrary()
        case "exportLibrary":
            exportBackup(.library)
        case "importSettings":
            importBackup(.settings)
        case "exportSettings":
            exportBackup(.settings, preferences: body["preferences"] as? [String: Any])
        case "saveArticle":
            saveArticle(body)
        case "saveCategory", "deleteCategory":
            updateLibraryCategory(body, removing: action == "deleteCategory")
        case "moveArticles", "deleteArticles":
            updateSelectedArticles(body, removing: action == "deleteArticles")
        case "listFeeds", "addFeed", "refreshFeed", "removeFeed", "importFeedEntry":
            handleFeed(action, body: body)
        case "deleteArticle":
            guard let id = body["id"] as? String else { return }
            do {
                try storage.remove(id: id)
                publishArticles(["deleted": id])
            } catch {
                publishNotice("cannotSave")
            }
        case "revise":
            guard let id = body["id"] as? String else { return }
            do {
                if let title = body["title"] as? String, !title.isEmpty, title.count <= 1024 {
                    var article = try storage.article(id: id)
                    article["title"] = title
                    try storage.update(id: id, article: article)
                } else if let paragraphs = body["paragraphs"] as? [[String]] {
                    try storage.revise(id: id, paragraphs: paragraphs)
                } else { return }
                publishArticles(["revised": id])
            } catch {
                publishNotice("cannotSave")
            }
        case "refreshVoices":
            connectVoiceVox(launchIfNeeded: false)
        case "openSpeechSettings":
            openSpeechSettings()
        case "connectVoiceVox":
            connectVoiceVox(launchIfNeeded: true)
        case "installVoiceVox":
            installVoiceVox()
        case "cancelVoiceVoxInstall":
            voiceVoxInstall?.cancel()
        case "checkUpdates":
            checkUpdates()
        case "dismissUpdate":
            if let tag = availableRelease?["version"], body["version"] as? String == tag {
                UserDefaults.standard.set(tag, forKey: dismissedReleaseKey)
                publishUpdate()
            }
        case "translate":
            guard body["locale"] as? String == locale else { return }
            articleTranslation.translate(body) { [weak self] event in self?.send(event) }
        case "cancelTranslation":
            articleTranslation.cancel()
        case "translateWord":
            guard let values = body["paragraphs"] as? [String], values.count == 1,
                  let word = values.first, (1...40).contains(word.utf16.count), body["locale"] as? String == locale,
                  let request = body["requestID"] as? String, request.count < 150 else { return }
            let reading = body["reading"] as? String ?? ""
            if let meaning = wordGlosses.meaning(for: word, reading: reading, locale: locale) {
                wordTranslation.cancel()
                send(["type": "wordTranslation", "requestID": request, "status": "success", "paragraphs": [meaning]])
            } else {
                wordTranslation.translate(body, eventType: "wordTranslation") { [weak self] event in self?.send(event) }
            }
        case "lookupSavedWords":
            guard let words = body["words"] as? [[String: String]], (1...64).contains(words.count),
                  body["locale"] as? String == locale else { return }
            let meanings = words.compactMap { entry -> [String: String]? in
                guard let word = entry["word"], let reading = entry["reading"],
                      let meaning = wordGlosses.meaning(for: word, reading: reading, locale: locale) else { return nil }
                return ["word": word, "reading": reading, "meaning": meaning]
            }
            send(["type": "savedWordMeanings", "locale": locale, "meanings": meanings])
        case "cancelWordTranslation":
            wordTranslation.cancel()
        case "play":
            singing.stop()
            let source = body["source"] as? String ?? "article"
            speech.play(
                items: body["items"] as? [String] ?? [],
                start: body["start"] as? Int ?? 0,
                speed: body["speed"] as? Double ?? 1,
                follow: body["follow"] as? Bool ?? false,
                source: ["word", "preview", "lyricLine"].contains(source) ? source : "article",
                voice: body["voice"] as? String ?? "", request: body["request"] as? Int
            )
        case "setSpeed":
            if let speed = body["speed"] as? Double {
                speech.setSpeed(speed)
                singing.setSpeed(speed)
            }
        case "sing":
            guard let request = body["request"] as? Int, let id = body["id"] as? String else { return }
            guard let article = try? storage.article(id: id), let score = singingScore(for: article) else {
                send(["type": "singing", "request": request, "stage": "idle", "error": "songSynthesisFailed"])
                return
            }
            speech.stop()
            let styleID = (body["singerStyle"] as? String).flatMap { Int($0) }
            singing.play(score, speed: body["speed"] as? Double ?? 1, follow: body["follow"] as? Bool ?? false,
                         request: request, styleID: styleID, singleLine: body["line"] as? Int)
        case "pause":
            speech.pause()
            singing.pause()
        case "resume":
            speech.resume()
            singing.resume()
        case "stop":
            speech.stop()
            singing.stop()
        default: break
        }
    }

    private func singingScore(for article: [String: Any]) -> SingingScore? {
        let category = article["category"] as? String
        guard category == "songs" || category == "import",
              let raw = article[category == "songs" ? "song" : "importedScore"] as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let score = try? JSONDecoder().decode(SingingScore.self, from: data) else { return nil }
        if category == "songs" {
            guard let paragraphs = article["paragraphs"] as? [[String]], paragraphs.count == score.vocals.count,
                  paragraphs.allSatisfy({ $0.count == score.phrases.count }) else { return nil }
        }
        return score
    }

    private func openSpeechSettings() {
        let namespace = if #available(macOS 26, *) { "com.apple.Accessibility-Settings.extension" }
            else { "com.apple.preference.universalaccess" }
        let settings = URL(string: "x-apple.systempreferences:\(namespace)?SpokenContent")!
        if !NSWorkspace.shared.open(settings) {
            NSWorkspace.shared.open(URL(string: "https://support.apple.com/guide/mac-help/spch638/mac")!)
        }
    }

    private func connectVoiceVox(launchIfNeeded: Bool) {
        if let connection = voiceVoxConnection {
            guard launchIfNeeded && !connection.launchIfNeeded else { return }
            connection.task.cancel()
        }
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled { voiceVoxConnection = nil }
            }
            let installed = VoiceVoxInstaller.installedApp
            var connected = await speech.connectVoiceVox()
            if !connected, launchIfNeeded, !Task.isCancelled, let installed {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                if (try? await NSWorkspace.shared.openApplication(at: installed, configuration: configuration)) != nil {
                    let clock = ContinuousClock()
                    let deadline = clock.now + .seconds(24)
                    while !connected && !Task.isCancelled && clock.now < deadline {
                        do { try await clock.sleep(for: .seconds(2)) }
                        catch { break }
                        connected = await speech.connectVoiceVox()
                    }
                }
            }
            let singers = (try? await VoiceVox.singingStyles()) ?? []
            guard !Task.isCancelled else { return }
            send(["type": "voices", "voices": speech.voices(),
                  "singers": singers.map { ["id": String($0.id), "name": $0.name] },
                  "voicevoxReady": connected, "voicevoxInstalled": installed != nil])
        }
        voiceVoxConnection = (task, launchIfNeeded)
    }

    private func installVoiceVox() {
        guard voiceVoxInstall == nil else { return }
        let installer = VoiceVoxInstaller.current
        let folder = URL.cachesDirectory.appending(path: "Yomigoyomi/VOICEVOX", directoryHint: .isDirectory)
        let id = UUID()
        voiceVoxProgress = (id, 0)
        send(["type": "voicevoxInstall", "status": "downloading", "percent": 0])
        voiceVoxInstall = Task { [self] in
            defer { voiceVoxInstall = nil; voiceVoxProgress = nil }
            do {
                let image = try await installer.download(to: folder) { [weak self] percent in
                    Task { @MainActor in
                        guard let self, let progress = self.voiceVoxProgress, progress.id == id, percent > progress.percent else { return }
                        self.voiceVoxProgress = (id, percent)
                        self.send(["type": "voicevoxInstall", "status": "downloading", "percent": percent])
                    }
                }
                voiceVoxProgress = nil
                try Task.checkCancellation()
                guard NSWorkspace.shared.open(image) else { throw CocoaError(.fileReadNoPermission) }
                send(["type": "voicevoxInstall", "status": "opened"])
            } catch {
                if Task.isCancelled {
                    send(["type": "voicevoxInstall", "status": "cancelled"])
                } else {
                    send(["type": "voicevoxInstall", "status": "failed", "release": VoiceVoxInstaller.releasePage.absoluteString])
                }
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if url.isFileURL {
            decisionHandler(.allow)
            return
        }
        if navigationAction.navigationType == .linkActivated, url.scheme == "https" {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        speech.stop()
        singing.stop()
        midiRequest = nil
        midiPractice.close()
        articleTranslation.cancel()
        wordTranslation.cancel()
        webView.reload()
    }

    private func openReader() {
        var state: [String: Any]?
        var articles = builtins
        var categoryChanges: [[String: Any]] = []
        var issue: String?
        do {
            try storage.open(builtins: builtins)
            try storage.completeImportedSongRuby()
            state = try storage.settings()
            articles = try storage.articles()
            categoryChanges = try storage.categoryChanges()
        } catch {
            issue = "storageOpen"
        }
        ready = false
        setLanguage(state?["language"] as? String ?? "system")
        ready = true
        send([
            "type": "initial", "state": state as Any? ?? NSNull(), "articles": articles,
            "categoryChanges": categoryChanges,
            "midiPractices": (try? storage.midiPractices()) ?? [],
            "locale": locale, "language": language, "strings": localization.tables[locale] ?? [:],
            "palette": palette(), "voices": speech.voices(), "version": currentVersion,
            "nativeToolbar": window.toolbar != nil, "weekStart": Calendar.current.firstWeekday,
            "region": Locale.current.region?.identifier ?? "",
            "translations": ArticleTranslation.builtInTranslations(),
            "error": issue.map(localized) as Any? ?? NSNull(),
            "key": issue as Any? ?? NSNull(),
        ])
        publishUpdate()
        if !startupUpdateChecked {
            startupUpdateChecked = true
            checkUpdates(automatically: true)
        }
        if issue == nil { migrateLegacyPDF() }
    }

    @objc private func systemLocaleChanged() {
        let oldLocale = locale
        setLanguage(language)
        if oldLocale == locale, ready { publishLocale() }
    }

    private func publishLocale() {
        send(["type": "locale", "locale": locale, "language": language,
              "strings": localization.tables[locale] ?? [:], "weekStart": Calendar.current.firstWeekday,
              "region": Locale.current.region?.identifier ?? ""])
    }

    private func setLanguage(_ input: String) {
        let preference = Localization.choices.contains(input) ? input : "system"
        let resolved = localization.resolve(preference)
        guard language != preference || locale != resolved else { return }
        language = preference
        locale = resolved
        configureMenu()
        refreshNavigation()
        if aboutWindow?.isVisible == true { showAbout() }
        if ready { publishLocale() }
    }

    @objc private func publishPalette() {
        guard ready else { return }
        send(["type": "palette", "palette": palette()])
    }

    private func palette() -> [String: String] {
        var colors: [String: String] = [:]
        webView.effectiveAppearance.performAsCurrentDrawingAppearance {
            let entries: [(String, NSColor)] = [
                ("background", .windowBackgroundColor), ("surface", .controlBackgroundColor),
                ("text", .labelColor), ("secondaryText", .secondaryLabelColor), ("separator", .separatorColor),
                ("accent", .controlAccentColor), ("selection", .selectedContentBackgroundColor),
            ]
            for (key, color) in entries {
                guard let rgb = color.usingColorSpace(.sRGB) else { continue }
                let red = Int((rgb.redComponent * 255).rounded())
                let green = Int((rgb.greenComponent * 255).rounded())
                let blue = Int((rgb.blueComponent * 255).rounded())
                colors[key] = "rgba(\(red), \(green), \(blue), \(rgb.alphaComponent))"
            }
        }
        return colors
    }

    private func send(_ event: [String: Any]) {
        webView?.callAsyncJavaScript(
            "window.Yomigoyomi.receive(event)",
            arguments: ["event": event], in: nil, in: .page, completionHandler: nil
        )
    }

    @objc private func chooseFiles() {
        chooseFiles(forLyrics: false)
    }

    private func chooseFiles(forLyrics: Bool) {
        guard !importing, let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.title = localized(forLyrics ? "importLyrics" : "importArticles")
        panel.message = localized(forLyrics ? "lyricsImportPrompt" : "importPrompt")
        panel.allowedContentTypes = ArticleImport.types
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK else { return }
            self?.importFiles(panel.urls, asLyrics: forLyrics)
        }
    }

    private func handleMIDI(_ action: String, body: [String: Any]) {
        let id = body["id"] as? String ?? ""
        if action == "midiRemove" {
            do {
                try storage.removeMIDIPractice(id: id)
                publishMIDIList()
            } catch {
                publishNotice("cannotSave")
            }
            return
        }
        guard let request = body["request"] as? Int else { return }
        switch action {
        case "midiImport", "midiOpen", "midiOpenScore":
            midiPractice.close()
            scoreTimingDraft = nil
            midiRequest = request
            if action == "midiImport" {
                chooseMIDIFile(request: request)
            } else if action == "midiOpenScore" {
                openScoreMIDI(id: id, title: body["title"] as? String, editing: body["align"] as? Bool == true, request: request)
            } else {
                do {
                    guard let bookmark = try storage.midiBookmark(id: id) else { throw CocoaError(.fileNoSuchFile) }
                    var stale = false
                    let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                      relativeTo: nil, bookmarkDataIsStale: &stale)
                    let title = try storage.midiPractices().first { $0["id"] == id }?["title"] ?? url.deletingPathExtension().lastPathComponent
                    openMIDIFile(url, id: id, title: title, request: request, saveReference: stale)
                } catch {
                    sendMIDIError("midiMissing", request: request)
                }
            }
        case "midiToggle" where request == midiRequest:
            speech.stop()
            singing.stop()
            midiPractice.toggle(until: body["until"] as? Double)
        case "midiPlayLine" where request == midiRequest:
            guard let end = body["until"] as? Double else { return }
            midiPractice.play(from: body["seconds"] as? Double, until: end)
        case "midiPause" where request == midiRequest:
            midiPractice.pause()
        case "midiSaveAlignment" where request == midiRequest:
            saveScoreTiming(body["times"] as? [Double] ?? [], request: request)
        case "midiSeek" where request == midiRequest:
            if let seconds = body["seconds"] as? Double { midiPractice.seek(seconds) }
        case "midiRate" where request == midiRequest:
            if let rate = body["rate"] as? Double { midiPractice.setRate(rate) }
        case "midiClose" where request == midiRequest:
            midiRequest = nil
            scoreTimingDraft = nil
            midiPractice.close()
        default:
            break
        }
    }

    private func openScoreMIDI(id: String, title: String?, editing: Bool, request: Int) {
        Task {
            guard midiRequest == request else { return }
            do {
                let article = try storage.article(id: id)
                guard let encoded = article["scoreMIDI"] as? String,
                      let data = Data(base64Encoded: encoded), data.count <= MusicXMLAccompaniment.maximumMIDIBytes
                else { throw MIDIPracticeError.format }
                let lyrics = ScoreLyricAlignment.lyrics(in: article["paragraphs"] as? [[String]] ?? [])
                let original = lyrics.map(\.text)
                let duration = try midiPractice.open(data)
                let saved = article["scoreTiming"] as? [String: Any]
                let savedTimes = saved?["times"] as? [Double] ?? []
                let applies = ScoreLyricAlignment.isOrdered(savedTimes, duration: duration)
                    && saved?["lyrics"] as? [String] == Array(original.prefix(savedTimes.count))
                var times = applies ? savedTimes : []
                if editing && times.isEmpty {
                    times = try await Task.detached(priority: .userInitiated) {
                        try ScoreLyricAlignment.draft(midi: data, lyrics: lyrics, duration: duration)
                    }.value
                }
                guard midiRequest == request else { return }
                if editing {
                    scoreTimingDraft = ScoreTimingDraft(id: id, encodedMIDI: encoded, lyrics: original,
                                                        alignmentCount: times.count, duration: duration)
                }
                let lines = zip(times, original).map { ["seconds": $0.0, "text": $0.1] as [String: Any] }
                send(["type": "midiReady", "request": request, "title": String((title ?? article["title"] as? String ?? "").prefix(140)),
                      "duration": duration, "lines": lines, "editing": editing, "score": true, "lyricCount": original.count])
            } catch {
                guard midiRequest == request else { return }
                midiPractice.close()
                sendMIDIError((error as? ScoreLyricAlignment.Issue)?.rawValue ?? "midiInvalid", request: request)
            }
        }
    }

    private func saveScoreTiming(_ times: [Double], request: Int) {
        guard let draft = scoreTimingDraft else { return }
        do {
            var article = try storage.article(id: draft.id)
            let lyrics = ScoreLyricAlignment.lyrics(in: article["paragraphs"] as? [[String]] ?? []).map(\.text)
            guard article["scoreMIDI"] as? String == draft.encodedMIDI, draft.lyrics == lyrics else {
                throw ScoreLyricAlignment.Issue.changed
            }
            guard times.count == draft.alignmentCount, ScoreLyricAlignment.isOrdered(times, duration: draft.duration) else {
                throw ScoreLyricAlignment.Issue.time
            }
            article["scoreTiming"] = ["times": times, "lyrics": Array(lyrics.prefix(times.count))]
            try storage.update(id: draft.id, article: article)
            scoreTimingDraft = nil
            publishArticles(["scoreTimingSaved": draft.id])
            send(["type": "midiAlignmentSaved", "request": request])
        } catch {
            sendMIDIError((error as? ScoreLyricAlignment.Issue)?.rawValue ?? "cannotSave", request: request)
        }
    }

    private func chooseMIDIFile(request: Int) {
        guard let window, window.attachedSheet == nil else {
            sendMIDIError("midiInvalid", request: request)
            return
        }
        let panel = NSOpenPanel()
        panel.title = localized("midiImport")
        panel.allowedContentTypes = [UTType.midi, UTType(filenameExtension: "kar")].compactMap { $0 }
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] result in
            guard let self, midiRequest == request else { return }
            guard result == .OK, let url = panel.url else {
                send(["type": "midiCancelled", "request": request])
                return
            }
            let path = url.standardizedFileURL.path
            let id = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
            let title = String(url.deletingPathExtension().lastPathComponent.prefix(140))
            openMIDIFile(url, id: id, title: title, request: request, saveReference: true)
        }
    }

    private func openMIDIFile(_ url: URL, id: String, title: String, request: Int, saveReference: Bool) {
        Task {
            do {
                let file = try await Task.detached(priority: .userInitiated) {
                    try MIDIPracticeFile(url: url)
                }.value
                guard midiRequest == request else { return }
                let duration = try midiPractice.open(file.playback)
                if saveReference {
                    let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
                    try storage.saveMIDIPractice(id: id, title: title, bookmark: bookmark)
                    publishMIDIList()
                }
                send(["type": "midiReady", "request": request, "title": title, "duration": duration,
                      "lines": file.lines.map { ["seconds": $0.seconds, "text": $0.text] }])
            } catch {
                guard midiRequest == request else { return }
                midiPractice.close()
                let missing = (error as NSError).code == NSFileReadNoSuchFileError
                sendMIDIError(missing ? "midiMissing" : (error as? MIDIPracticeError)?.rawValue ?? "midiInvalid", request: request)
            }
        }
    }

    private func publishMIDIList() {
        if let entries = try? storage.midiPractices() { send(["type": "midiList", "entries": entries]) }
    }

    private func sendMIDIError(_ key: String, request: Int) {
        send(["type": "midiError", "key": key, "request": request])
    }

    private func chooseSongScore(id: String, numbered: Bool) {
        guard !importingScore, scoreDownload == nil, let window, window.attachedSheet == nil,
              let article = try? storage.article(id: id), article["category"] as? String == "import" else { return }
        let panel = NSOpenPanel()
        panel.title = localized(numbered ? "scoreNumberedImport" : "scoreImport")
        panel.message = localized(numbered ? "scoreNumberedPrompt" : "scorePrompt")
        panel.allowedContentTypes = numbered ? [.image] : [UTType(filenameExtension: "musicxml"), .xml, .image].compactMap { $0 }
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let self, !panel.urls.isEmpty else { return }
            let chosen = panel.urls
            let xml = chosen.filter { ["musicxml", "xml"].contains($0.pathExtension.lowercased()) }
            if numbered {
                self.importSongScore(chosen, id: id, numbered: true)
            } else if xml.count == 1 && chosen.count == 1 {
                self.importSongScore(chosen, id: id)
            } else if !xml.isEmpty || chosen.count > ScoreImageImport.maximumPages {
                self.publishNotice("scoreChoosePages")
            } else if let executable = self.scoreImageExecutable() {
                self.importSongScore(chosen, id: id, scanner: executable)
            } else {
                self.chooseScoreImageScanner(for: chosen, id: id)
            }
        }
    }

    private func scoreImageExecutable() -> URL? {
        scoreImageScanner()?.executable
    }

    private func scoreImageScanner() -> (bundle: Bundle, executable: URL)? {
        let savedPath = UserDefaults.standard.string(forKey: ScoreImageImport.applicationKey)
        let application = FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
            .map { $0.appending(path: "Audiveris.app") }
        return ((savedPath.map { [URL(fileURLWithPath: $0, isDirectory: true)] } ?? []) + application)
            .lazy.compactMap { path in
                guard let executable = ScoreImageImport.executable(in: path), let bundle = Bundle(url: path) else { return nil }
                return (bundle, executable)
            }.first
    }

    private func chooseScoreImageScanner(for images: [URL], id: String) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = localized("scoreScannerRequired")
        alert.informativeText = localized("scoreScannerHelp")
        alert.addButton(withTitle: localized("scoreScannerChoose"))
        alert.addButton(withTitle: localized("scoreScannerGet"))
        alert.addButton(withTitle: localized("cancel"))
        alert.beginSheetModal(for: window) { [weak self] result in
            if result == .alertSecondButtonReturn {
                NSWorkspace.shared.open(ScoreImageImport.download)
            } else if result == .alertFirstButtonReturn, let self {
                let panel = NSOpenPanel()
                panel.title = self.localized("scoreScannerChoose")
                panel.allowedContentTypes = [.applicationBundle]
                panel.canChooseDirectories = false
                panel.beginSheetModal(for: window) { [weak self] result in
                    guard let self, result == .OK, let url = panel.url else { return }
                    guard let executable = ScoreImageImport.executable(in: url) else {
                        self.publishNotice("scoreScannerInvalid")
                        return
                    }
                    UserDefaults.standard.set(url.path, forKey: ScoreImageImport.applicationKey)
                    self.importSongScore(images, id: id, scanner: executable)
                }
            }
        }
    }

    private func importSongScore(_ urls: [URL], id: String, scanner: URL? = nil, numbered: Bool = false) {
        guard !importingScore, scoreDownload == nil, let first = urls.first else { return }
        importingScore = true
        let scanning = scanner != nil || numbered
        if scanning { send(["type": "scoreScan", "id": id, "running": true, "pages": urls.count]) }
        Task {
            defer {
                importingScore = false
                if scanning { send(["type": "scoreScan", "id": id, "running": false]) }
            }
            do {
                let numberedHeader: NumberedScoreImport.Header?
                if numbered {
                    guard let firstPage = urls.min(by: ScoreImageImport.pageOrder) else { return }
                    let suggested = await Task.detached(priority: .userInitiated) {
                        NumberedScoreImport.suggestedHeader(firstPage)
                    }.value
                    guard let confirmed = await confirmNumberedHeader(suggested) else { return }
                    numberedHeader = confirmed
                } else {
                    numberedHeader = nil
                }
                let result = try await Task.detached(priority: .userInitiated) { () throws -> ImportedSongScore in
                    if let numberedHeader {
                        let score = try NumberedScoreImport.recognize(urls, header: numberedHeader)
                        let header = score.header
                        return .accompaniment(try MusicXMLAccompaniment.decode(score.xml()), numbered: NumberedSummary(
                            pages: urls.count, measures: score.measures.count, key: header.tonic, tempo: header.tempo,
                            beats: header.beats, denominator: header.denominator))
                    }
                    let scores = try scanner.map { try ScoreImageImport.read(urls, using: $0) } ?? [MusicXMLImport.contents(of: first)]
                    if scores.count == 1, let data = scores.first {
                        do { return .singing(try MusicXMLImport.decode(data)) }
                        catch let issue as MusicXMLImport.Issue
                            where issue == .lyrics || (scanner != nil && issue == .unsupported) {}
                    }
                    return .accompaniment(try MusicXMLAccompaniment.decode(scores))
                }.value
                switch result {
                case .singing(let score):
                    saveSongScore(score, id: id)
                case .accompaniment(let data, let summary):
                    var article = try storage.article(id: id)
                    guard article["category"] as? String == "import" else { throw CocoaError(.fileNoSuchFile) }
                    article["scoreMIDI"] = data.base64EncodedString()
                    article.removeValue(forKey: "scoreTiming")
                    article.removeValue(forKey: "scoreNumbered")
                    if let summary {
                        article["scoreNumbered"] = ["pages": summary.pages, "measures": summary.measures, "key": summary.key,
                                                   "tempo": summary.tempo, "beats": summary.beats, "denominator": summary.denominator]
                    }
                    try storage.update(id: id, article: article)
                    publishArticles(["scoreImported": id, "scoreAccompaniment": true])
                }
            } catch {
                let key = (error as? ScoreImageImport.Issue)?.rawValue
                    ?? (error as? NumberedScoreImport.Issue)?.rawValue
                    ?? (error as? MusicXMLImport.Issue)?.rawValue ?? "scoreInvalid"
                publishNotice(key)
            }
        }
    }

    private func confirmNumberedHeader(_ suggested: NumberedScoreImport.Header) async -> NumberedScoreImport.Header? {
        guard let window else { return nil }
        let key = NSPopUpButton()
        key.addItems(withTitles: NumberedScoreImport.Header.keyNames.map { "1=\($0)" })
        key.selectItem(at: suggested.tonic - 60)
        let tempo = NSTextField(string: String(suggested.tempo))
        tempo.setAccessibilityLabel(localized("scoreNumberedTempo"))
        let meter = NSPopUpButton()
        let signatures = ["2/2", "2/4", "3/4", "4/4", "5/4", "6/4", "3/8", "5/8", "6/8", "7/8", "9/8", "12/8"]
        let suggestedMeter = "\(suggested.beats)/\(suggested.denominator)"
        meter.addItems(withTitles: signatures.contains(suggestedMeter) ? signatures : signatures + [suggestedMeter])
        meter.selectItem(withTitle: suggestedMeter)
        let form = NSGridView(views: [
            [NSTextField(labelWithString: localized("scoreNumberedKey")), key],
            [NSTextField(labelWithString: localized("scoreNumberedTempo")), tempo],
            [NSTextField(labelWithString: localized("scoreNumberedMeter")), meter]
        ])
        form.rowSpacing = 8
        form.columnSpacing = 12
        tempo.widthAnchor.constraint(greaterThanOrEqualToConstant: 76).isActive = true
        let alert = NSAlert()
        alert.messageText = localized("scoreNumberedConfirm")
        alert.informativeText = localized("scoreNumberedConfirmHelp")
        alert.accessoryView = form
        alert.addButton(withTitle: localized("scoreNumberedAnalyze"))
        alert.addButton(withTitle: localized("cancel"))
        let response = await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        guard response == .alertFirstButtonReturn else { return nil }
        guard let bpm = Int(tempo.stringValue.trimmingCharacters(in: .whitespaces)), (30...399).contains(bpm),
              let parts = meter.titleOfSelectedItem?.split(separator: "/").compactMap({ Int($0) }),
              parts.count == 2 else {
            publishNotice("scoreNumberedInvalidTempo")
            return nil
        }
        return NumberedScoreImport.Header(tonic: 60 + key.indexOfSelectedItem, tempo: bpm, beats: parts[0], denominator: parts[1])
    }

    private func downloadSongScore(id: String, link: String) {
        guard !importingScore, scoreDownload == nil,
              let article = try? storage.article(id: id), article["category"] as? String == "import" else {
            send(["type": "scoreError", "id": id, "key": "scoreDownloadFailed"])
            return
        }
        scoreDownload = Task { [self] in
            defer { scoreDownload = nil }
            do {
                let score = try await MusicXMLImport.download(link)
                try Task.checkCancellation()
                saveSongScore(score, id: id)
            } catch {
                guard !Task.isCancelled else { return }
                send(["type": "scoreError", "id": id, "key": (error as? MusicXMLImport.Issue)?.rawValue ?? "scoreDownloadFailed"])
            }
        }
    }

    private func saveSongScore(_ score: SingingScore, id: String) {
        do {
            var article = try storage.article(id: id)
            guard article["category"] as? String == "import" else { throw CocoaError(.fileWriteInvalidFileName) }
            article["importedScore"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(score))
            article.removeValue(forKey: "scoreLyricLines")
            try storage.update(id: id, article: article)
            publishArticles(["scoreImported": id])
        } catch {
            send(["type": "scoreError", "id": id, "key": "cannotSave"])
        }
    }

    private func importFiles(_ files: [URL], asLyrics: Bool = false) {
        guard !files.isEmpty, !importing else { return }
        importing = true
        Task {
            defer { importing = false }
            do {
                try storage.open(builtins: builtins)
            } catch {
                send(["type": "importError", "key": "storageOpen", "error": localized("storageOpen"), "lyrics": asLyrics])
                return
            }
            var added = 0
            var moved = 0
            var duplicates = 0
            var errors: [[String: String]] = []
            var latest = ""
            for (index, file) in files.enumerated() {
                send(["type": "importProgress", "file": file.lastPathComponent,
                      "current": index + 1, "total": files.count, "lyrics": asLyrics])
                do {
                    if !asLyrics, ArticleImport.isPDF(file) {
                        let result = try await importPDF(file)
                        added += result.added
                        duplicates += result.duplicates
                        if !result.latest.isEmpty { latest = result.latest }
                        errors += result.errors
                        continue
                    }
                    let content = try await Task.detached { try ArticleImport.extract(file) }.value
                    var raw = content.text
                    if content.isHTML {
                        let extracted = try await webView.callAsyncJavaScript(
                            "return window.Yomigoyomi.parseHTML(html, preserveStanzas)",
                            arguments: ["html": content.text, "preserveStanzas": asLyrics], in: nil, contentWorld: .page
                        )
                        raw = extracted as? String ?? ""
                    }
                    let input = raw
                    let article = try await Task.detached {
                        try ArticleImport.article(title: content.title, label: content.label, raw: input, asLyrics: asLyrics)
                    }.value
                    let id = article["id"] as? String ?? ""
                    if asLyrics {
                        switch try storage.addLyrics(article) {
                        case .added:
                            added += 1
                            latest = id
                        case .moved:
                            moved += 1
                            latest = id
                        case .duplicate:
                            duplicates += 1
                        }
                    } else if try storage.add(article) {
                        added += 1
                        latest = id
                    } else {
                        duplicates += 1
                    }
                } catch {
                    let key = (error as? ArticleImport.ImportError)?.key ?? "importUnreadable"
                    errors.append(["file": file.lastPathComponent, "key": key])
                }
            }
            publishArticles([
                "added": added, "moved": moved, "duplicates": duplicates, "latest": latest, "lyrics": asLyrics,
                "issues": errors,
                "errors": errors.map { "\($0["file"] ?? "") · \(localized($0["key"] ?? "importUnreadable"))" },
            ])
        }
    }

    private struct PDFImportResult {
        var added = 0
        var duplicates = 0
        var latest = ""
        var errors: [[String: String]] = []
    }

    private func importPDF(_ file: URL) async throws -> PDFImportResult {
        let source = try await Task.detached { try ArticleImport.PDFSource(file) }.value
        let filename = file.lastPathComponent
        var result = PDFImportResult()
        if let saved = try storage.restorePDF(group: source.group) {
            return PDFImportResult(added: saved.added, duplicates: saved.duplicates, latest: saved.latest)
        }
        if source.digest == SuzukiCollection.editionDigest, try storage.hasLegacySuzukiPages() {
            var existing: Set<Int>
            if !importingSuzuki {
                importingSuzuki = true
                defer { importingSuzuki = false }
                try await Task.detached { try source.installSuzukiEdition() }.value
                existing = try storage.restoreLegacySuzukiPages()
                let legacy = try storage.suzukiPagesToRead()
                if try await convertLegacyPages(legacy, filename: filename) != legacy.count {
                    result.errors.append(["file": filename, "key": "importOCR"])
                }
            } else {
                existing = try storage.restoreLegacySuzukiPages()
            }
            if existing.count == source.pageCount {
                result.duplicates = existing.count
                return result
            }
        }

        var layout: [[PDFLine]] = []
        var offset = 0
        while offset < source.pageCount {
            send(["type": "pdfProgress", "file": filename, "current": offset,
                  "total": source.pageCount])
            let end = min(source.pageCount, offset + 6)
            let pages = Array((offset + 1)...end)
            layout += try await Task.detached(priority: .utility) { try source.layout(for: pages) }.value
            offset = end
        }
        send(["type": "pdfProgress", "file": filename, "current": offset, "total": source.pageCount])
        let pages = layout
        let entries = try await Task.detached(priority: .utility) { try source.articles(from: pages) }.value
        let saved = try storage.addPDF(entries, group: source.group)
        result.added = saved.added
        result.duplicates = saved.duplicates
        result.latest = saved.latest
        return result
    }

    private func showMonthlyLibrary() {
        guard !importing, monthlyDownload == nil, let window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = localized("monthlyTitle")
        alert.informativeText = localized("monthlyIntroduction")
        let download = alert.addButton(withTitle: localized("monthlyDownload"))
        download.isEnabled = false
        alert.addButton(withTitle: localized("monthlyChooseFile"))
        let cancel = alert.addButton(withTitle: localized("cancel"))
        cancel.keyEquivalent = "\u{1b}"

        let picker = NSPopUpButton()
        picker.setAccessibilityLabel(localized("monthlyChooseIssue"))
        picker.addItem(withTitle: localized("monthlyLoading"))
        picker.isEnabled = false
        picker.frame = NSRect(x: 0, y: 0, width: 280, height: 28)
        alert.accessoryView = picker

        var issues = [MonthlyLibrary.Issue]()
        let listing = Task { [weak self] in
            guard let self else { return }
            do {
                let available = try await MonthlyLibrary.catalogue()
                guard !Task.isCancelled else { return }
                issues = available
                picker.removeAllItems()
                if available.isEmpty {
                    picker.addItem(withTitle: localized("monthlyNoIssues"))
                    return
                }
                picker.addItems(withTitles: available.map { self.monthlyLabel($0) })
                picker.isEnabled = true
                download.isEnabled = true
            } catch {
                guard !Task.isCancelled else { return }
                picker.removeAllItems()
                picker.addItem(withTitle: localized("monthlyUnavailable"))
            }
        }

        alert.beginSheetModal(for: window) { [weak self] response in
            listing.cancel()
            guard let self else { return }
            if response == .alertFirstButtonReturn, issues.indices.contains(picker.indexOfSelectedItem) {
                downloadMonthlyIssue(issues[picker.indexOfSelectedItem])
            } else if response == .alertSecondButtonReturn {
                // Present the next sheet after AppKit has dismissed this one.
                DispatchQueue.main.async { [weak self] in self?.importBackup(.monthly) }
            }
        }
    }

    private func monthlyLabel(_ issue: MonthlyLibrary.Issue) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "yyyy-MM"
        let display = DateFormatter()
        display.locale = Locale(identifier: locale)
        display.timeZone = parser.timeZone
        display.setLocalizedDateFormatFromTemplate("yMMMM")
        let date = parser.date(from: issue.month).map { display.string(from: $0) } ?? issue.month
        return localized("monthlyIssueLabel").replacingOccurrences(of: "{0}", with: date)
            .replacingOccurrences(of: "{1}", with: String(issue.articleCount))
    }

    private func downloadMonthlyIssue(_ issue: MonthlyLibrary.Issue) {
        guard monthlyDownload == nil else { return }
        publishNotice("monthlyDownloading")
        monthlyDownload = Task { [weak self] in
            guard let self else { return }
            defer { monthlyDownload = nil }
            do {
                let entries = try await MonthlyLibrary.articles(for: issue)
                try Task.checkCancellation()
                try mergeLibrary(entries, monthly: true)
            } catch {
                if !Task.isCancelled { publishNotice("monthlyDownloadFailed") }
            }
        }
    }

    private func mergeLibrary(_ articles: [[String: Any]], categoryChanges: [[String: Any]] = [], monthly: Bool) throws {
        let added = try storage.merge(articles, categoryChanges: categoryChanges, monthly: monthly)
        publishArticles(["added": added, "duplicates": articles.count - added,
                         "latest": "", "errors": [String]()])
        migrateLegacyPDF()
    }

    private enum BackupKind: String {
        case settings, library, monthly

        var format: String { "yomigoyomi-\(rawValue)" }
        var importKey: String {
            switch self {
            case .settings: "importSettings"
            case .library: "importLibrary"
            case .monthly: "importMonthly"
            }
        }
        var exportKey: String { self == .settings ? "exportSettings" : "exportLibrary" }
    }

    private func importBackup(_ kind: BackupKind) {
        guard !importing, let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.title = localized(kind.importKey)
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let url = panel.url, let self else { return }
            do {
                let envelope = try ReaderBackup.read(url)
                guard envelope["format"] as? String == kind.format, envelope["version"] as? Int == 1 else {
                    throw ReaderBackup.invalid
                }
                if kind == .settings {
                    guard let values = envelope["preferences"] as? [String: Any] else { throw ReaderBackup.invalid }
                    let preferences = ReaderBackup.preferences(values)
                    guard !preferences.isEmpty else { throw ReaderBackup.invalid }
                    send(["type": "settingsImported", "preferences": preferences])
                } else {
                    let monthly = kind == .monthly
                    let articles = try monthly ? ReaderBackup.monthlyIssue(envelope) : ReaderBackup.articles(envelope["articles"])
                    let changes = try monthly ? [] : ReaderBackup.categories(envelope["categories"])
                    try mergeLibrary(articles, categoryChanges: changes, monthly: monthly)
                }
            } catch {
                publishNotice(kind == .monthly ? "invalidMonthly" : "invalidArchive")
            }
        }
    }

    private func exportBackup(_ kind: BackupKind, preferences: [String: Any]? = nil) {
        guard !importing, let window, window.attachedSheet == nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.title = localized(kind.exportKey)
        panel.nameFieldStringValue = "Yomigoyomi-\(kind.rawValue).json"
        panel.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let url = panel.url, let self else { return }
            do {
                var envelope: [String: Any] = ["format": kind.format, "version": 1]
                if kind == .settings {
                    let values = try preferences ?? storage.settings() ?? [:]
                    envelope["preferences"] = ReaderBackup.preferences(values)
                } else {
                    envelope["articles"] = try storage.archive()
                    envelope["categories"] = try storage.categoryChanges()
                }
                let data = try JSONSerialization.data(withJSONObject: envelope, options: [.prettyPrinted, .sortedKeys])
                try data.write(to: url, options: .atomic)
                publishNotice("exportComplete")
            } catch {
                publishNotice("cannotExport")
            }
        }
    }

    private func migrateLegacyPDF() {
        guard !importingSuzuki, SuzukiCollection.hasLocalSource,
              let pending = try? storage.suzukiPagesToRead(), !pending.isEmpty else { return }
        importingSuzuki = true
        Task {
            defer { importingSuzuki = false }
            do {
                let saved = try await convertLegacyPages(pending)
                send(["type": "legacyPDFProgress", "finished": true, "failed": saved != pending.count])
            } catch {
                send(["type": "legacyPDFProgress", "finished": true, "failed": true])
            }
        }
    }

    private func convertLegacyPages(_ pending: [Int], filename: String? = nil) async throws -> Int {
        var processed = 0
        var saved = 0
        while processed < pending.count {
            var event: [String: Any] = ["type": filename == nil ? "legacyPDFProgress" : "pdfProgress",
                                        "current": processed, "total": pending.count]
            if let filename { event["file"] = filename }
            send(event)
            let next = min(processed + (processed == 0 ? 1 : 6), pending.count)
            let pages = Array(pending[processed..<next])
            let converted = try await Task.detached(priority: .utility) { try SuzukiCollection.readPages(pages) }.value
            try storage.saveSuzukiPages(converted)
            saved += converted.count
            processed = next
            publishArticles(["pdfBatch": true])
        }
        return saved
    }

    private func saveArticle(_ message: [String: Any]) {
        let title = (message["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let body = message["body"] as? String ?? ""
        let id = message["id"] as? String ?? ""
        let requestedCategory = message["libraryCategory"] as? String
        let selectedCategory = requestedCategory.flatMap { $0 == "import" || ReaderBackup.isCategoryID($0) ? $0 : nil }
        guard !title.isEmpty else {
            publishNotice("articleRequired")
            return
        }
        do {
            if !id.isEmpty {
                var article = try storage.article(id: id)
                let facsimile = article["facsimilePage"] != nil
                guard facsimile || !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    publishNotice("articleRequired")
                    return
                }
                if let selectedCategory { article["libraryCategory"] = selectedCategory }
                if message["titleChanged"] as? Bool != false {
                    article["title"] = Furigana.annotate(String(title.prefix(140)))
                }
                if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   message["bodyChanged"] as? Bool != false {
                    article["customized"] = true
                    let lyrics = article["category"] as? String == "songs" || article["libraryCategory"] as? String == "songs"
                        || article["importedScore"] != nil
                    let revised = try ArticleImport.article(title: title, label: "manual", raw: body, asLyrics: lyrics)
                    article["paragraphs"] = revised["paragraphs"]
                    article.removeValue(forKey: "scoreTiming")
                    article["vocabulary"] = [String: String]()
                    article.removeValue(forKey: "vocabularyTranslations")
                    article.removeValue(forKey: "song")
                    article.removeValue(forKey: "songRubyComplete")
                }
                try storage.update(id: id, article: article)
                publishArticles(["revised": id, "edit": true])
            } else {
                guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    publishNotice("articleRequired")
                    return
                }
                var article = try ArticleImport.article(title: title, label: "manual", raw: body, asLyrics: selectedCategory == "songs")
                if let selectedCategory { article["libraryCategory"] = selectedCategory }
                var added = 0
                var moved = 0
                if selectedCategory == "songs" {
                    switch try storage.addLyrics(article) {
                    case .added: added = 1
                    case .moved: moved = 1
                    case .duplicate: break
                    }
                } else if try storage.add(article) {
                    added = 1
                }
                publishArticles([
                    "added": added, "moved": moved, "duplicates": 1 - added - moved,
                    "latest": article["id"] ?? "", "errors": [String](), "edit": true,
                    "lyrics": selectedCategory == "songs",
                ])
            }
        } catch {
            publishNotice((error as? ArticleImport.ImportError)?.key ?? "cannotSave")
        }
    }

    private func updateLibraryCategory(_ message: [String: Any], removing: Bool) {
        let original = message["id"] as? String ?? ""
        let newID = "category-" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        let id = original.isEmpty && !removing ? newID : original
        let name = (message["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard ReaderBackup.isCategoryID(id), removing || (!name.isEmpty && name.count <= 40) else {
            send(["type": "categoryError", "key": "categoryInvalid"])
            return
        }
        do {
            let changes = try storage.categoryChanges()
            if !original.isEmpty {
                let previous = changes.first { $0["id"] as? String == id }
                guard ReaderBackup.defaultCategories.contains(id) || previous != nil,
                      (previous?["hidden"] as? Int ?? 0) == 0 else { throw ReaderBackup.invalid }
            }
            if !removing, changes.contains(where: { row in
                row["id"] as? String != id && row["hidden"] as? Int == 0 &&
                    (row["name"] as? String)?.localizedCaseInsensitiveCompare(name) == .orderedSame
            }) {
                send(["type": "categoryError", "key": "categoryDuplicate"])
                return
            }
            try storage.setCategory(id: id, name: removing ? "" : name, hidden: removing)
            publishArticles(["categoryEdited": true])
        } catch {
            send(["type": "categoryError", "key": "cannotSave"])
        }
    }

    private func updateSelectedArticles(_ body: [String: Any], removing: Bool) {
        do {
            guard let ids = body["ids"] as? [String], (1...10000).contains(ids.count),
                  ids.allSatisfy({ $0.wholeMatch(of: /[A-Za-z0-9_-]{1,96}/) != nil }) else { throw ReaderBackup.invalid }
            let category = body["category"] as? String
            if !removing {
                guard let category else { throw ReaderBackup.invalid }
                let change = try storage.categoryChanges().first { $0["id"] as? String == category }
                guard category == "import" || (ReaderBackup.isCategoryID(category) &&
                    (change?["hidden"] as? Int ?? 0) == 0 && (change != nil || ReaderBackup.defaultCategories.contains(category))) else {
                    throw ReaderBackup.invalid
                }
            }
            let count = try storage.applyBatch(ids, category: removing ? nil : category)
            publishArticles(["batchCount": count, "batchDeleted": removing])
        } catch {
            send(["type": "batchError", "key": "cannotSave"])
        }
    }

    private func publishFeeds() throws {
        send(["type": "feeds", "feeds": try storage.feeds()])
    }

    private func handleFeed(_ action: String, body: [String: Any]) {
        do {
            if action == "listFeeds" { try publishFeeds(); return }
            guard let input = body["url"] as? String, let url = ReadingFeed.url(input) else {
                send(["type": "feedError", "key": "feedInvalid"])
                return
            }
            let address = url.absoluteString
            let listed = try storage.feeds()
            let subscribed = listed.contains { $0["url"] as? String == address }
            switch action {
            case "addFeed", "refreshFeed":
                guard action == "addFeed" || subscribed, feedTasks[address] == nil else { return }
                guard subscribed || listed.count + feedTasks.count < 50 else {
                    send(["type": "feedError", "key": "feedLimit"]); return
                }
                // Keep one refresh at a time so feed status and article selection stay together.
                guard feedTasks.isEmpty else { return }
                send(["type": "feedLoading", "url": address])
                feedTasks[address] = Task {
                    do {
                        let feed = try await ReadingFeed.fetch(url)
                        try Task.checkCancellation()
                        try storage.saveFeed(url: address, title: feed.title)
                        feedCache = [address: feed]
                        try publishFeeds()
                        send(["type": "feedEntries", "url": address, "entries": feed.entries.map(\.summary)])
                    } catch {
                        if !Task.isCancelled { send(["type": "feedError", "key": "feedFetchError"]) }
                    }
                    feedTasks.removeValue(forKey: address)
                }
            case "removeFeed":
                guard subscribed else { return }
                feedTasks[address]?.cancel()
                feedCache.removeValue(forKey: address)
                try storage.removeFeed(url: address)
                try publishFeeds()
                send(["type": "feedRemoved", "url": address])
            case "importFeedEntry":
                guard subscribed, let feed = feedCache[address], let id = body["id"] as? String,
                      let entry = feed.entries.first(where: { $0.id == id }), importingFeedEntries.insert(id).inserted else { return }
                Task {
                    defer { importingFeedEntries.remove(id) }
                    do {
                        let plain: String
                        if entry.isHTML {
                            plain = try await webView.callAsyncJavaScript("return window.Yomigoyomi.parseHTML(html)",
                                arguments: ["html": entry.text], in: nil, contentWorld: .page) as? String ?? ""
                        } else {
                            plain = entry.text
                        }
                        let result = try await Task.detached {
                            var article = try ArticleImport.article(title: entry.title, label: "RSS", raw: plain)
                            article["id"] = entry.id
                            article["sourceURL"] = entry.link
                            article["sourceTitle"] = feed.title
                            return article
                        }.value
                        let added = try storage.add(result)
                        publishArticles(["feedImport": true])
                        send(["type": "feedSaved", "id": id, "added": added])
                    } catch {
                        send(["type": "feedError", "id": id,
                              "key": (error as? ArticleImport.ImportError)?.key ?? "cannotSave"])
                    }
                }
            default: break
            }
        } catch {
            send(["type": "feedError", "key": "cannotSave"])
        }
    }

    private func publishArticles(_ details: [String: Any]) {
        do {
            var event = details
            event["type"] = "articles"
            try storage.completeImportedSongRuby()
            event["articles"] = try storage.articles()
            event["categoryChanges"] = try storage.categoryChanges()
            send(event)
        } catch {
            publishNotice("storageOpen")
        }
    }

    private func publishNotice(_ key: String) {
        send(["type": "notice", "key": key])
    }

    private func checkUpdates(automatically: Bool = false) {
        if !automatically {
            updateStatus = ["key": "updateWorking"]
            publishUpdate()
        }
        guard updateTask == nil else { return }
        let backoff = UserDefaults.standard.double(forKey: releaseBackoffKey)
        if backoff > Date().timeIntervalSince1970 {
            finishUpdate(["key": "updateRateLimited"])
            return
        }
        updateTask = Task {
            let result = await ReleaseCheck.latest(current: currentVersion)
            guard !Task.isCancelled else { return }
            finishUpdate(result)
        }
    }

    private func finishUpdate(_ result: [String: String]) {
        updateTask = nil
        if let value = result["retryAt"], let time = Double(value) {
            UserDefaults.standard.set(time, forKey: releaseBackoffKey)
        }
        let previous = availableRelease
        switch result["key"] {
        case "updateAvailable": availableRelease = result
        case "updateCurrent", "updateNone": availableRelease = nil
        default: break
        }
        if previous != availableRelease { configureMenu() }
        if updateStatus?["key"] == "updateWorking" { updateStatus = result }
        publishUpdate()
        presentMenuUpdateResult()
    }

    private func publishUpdate() {
        let dismissed = UserDefaults.standard.string(forKey: dismissedReleaseKey)
        send(["type": "update", "status": updateStatus as Any? ?? NSNull(),
              "release": availableRelease as Any? ?? NSNull(),
              "showBanner": availableRelease.map { $0["version"] != dismissed } ?? false])
    }

    @objc private func checkUpdatesFromMenu() {
        guard canUseReaderCommands else { return }
        showMenuUpdateResult = true
        checkUpdates()
    }

    private func presentMenuUpdateResult() {
        guard showMenuUpdateResult, let window, window.attachedSheet == nil,
              let key = updateStatus?["key"], key != "updateWorking" else { return }
        showMenuUpdateResult = false
        let alert = NSAlert()
        alert.messageText = localized("updates")
        alert.informativeText = localized(key).replacingOccurrences(of: "{0}", with: updateStatus?["version"] ?? "")
        let releaseURL = availableRelease?["url"].flatMap(URL.init(string:))
        if releaseURL != nil { alert.addButton(withTitle: localized("updateLink")) }
        alert.addButton(withTitle: localized("done"))
        alert.beginSheetModal(for: window) { result in
            if result == .alertFirstButtonReturn, let releaseURL { NSWorkspace.shared.open(releaseURL) }
        }
    }

    func windowDidEndSheet(_ notification: Notification) {
        presentMenuUpdateResult()
        presentDependencyReport()
    }

    @objc private func viewAvailableRelease() {
        if let link = availableRelease?["url"], let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    @objc private func checkDependencies() {
        guard canUseReaderCommands, dependencyTask == nil, dependencyReport == nil else { return }
        dependencyTask = Task {
            async let voices = try? VoiceVox.voices()
            async let singers = try? VoiceVox.singingStyles()
            async let version = try? VoiceVox.version()
            let (speaking, singing, engineVersion) = await (voices, singers, version)
            guard !Task.isCancelled else { return }
            dependencyTask = nil
            dependencyReport = DependencyReport(speaking: !(speaking ?? []).isEmpty, singing: !(singing ?? []).isEmpty,
                                                voiceVoxVersion: engineVersion, scanner: scoreImageScanner()?.bundle)
            presentDependencyReport()
        }
    }

    private func presentDependencyReport() {
        guard let report = dependencyReport, let window, window.attachedSheet == nil else { return }
        dependencyReport = nil
        let voiceVersion = report.voiceVoxVersion.map { "VOICEVOX \($0)" } ?? "VOICEVOX"
        let voiceStatus = if report.speaking && report.singing { "dependenciesVoiceBoth" }
            else if report.speaking { "dependenciesVoiceRead" }
            else if report.singing { "dependenciesVoiceSing" }
            else { "dependenciesVoiceUnavailable" }
        let scoreStatus: String
        if let scanner = report.scanner {
            let version = scanner.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            scoreStatus = ["Audiveris", version, localized("dependenciesScoreFound")].compactMap { $0 }.joined(separator: " ")
        } else {
            scoreStatus = "Audiveris · \(localized("dependenciesScoreMissing"))"
        }
        let alert = NSAlert()
        alert.messageText = localized("dependenciesTitle")
        alert.informativeText = "\(voiceVersion) · \(localized(voiceStatus))\n\n\(scoreStatus)"
        alert.addButton(withTitle: localized("done"))
        let needsVoiceSettings = !report.speaking || !report.singing
        if needsVoiceSettings { alert.addButton(withTitle: localized("nativeSettings")) }
        if report.scanner == nil { alert.addButton(withTitle: localized("scoreScannerGet")) }
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertSecondButtonReturn, needsVoiceSettings {
                self?.send(["type": "command", "name": "settings"])
            } else if report.scanner == nil, response == (needsVoiceSettings ? .alertThirdButtonReturn : .alertSecondButtonReturn) {
                NSWorkspace.shared.open(ScoreImageImport.download)
            }
        }
    }

    private func showResourcesError() {
        let alert = NSAlert()
        alert.messageText = localized("catalogMissing")
        alert.runModal()
        NSApplication.shared.terminate(nil)
    }

    private func makeToolbar() -> NSToolbar {
        measureNavigationLabels()
        let toolbar = NSToolbar(identifier: "app.yomigoyomi.reading-toolbar")
        toolbar.delegate = self
        toolbar.autosavesConfiguration = false
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconOnly
        return toolbar
    }

    private func makeBrandAccessory() -> NSTitlebarAccessoryViewController {
        let name = NSTextField(labelWithString: "読みごよみ")
        name.font = .systemFont(ofSize: 15, weight: .semibold)
        let image = NSImageView()
        image.image = Bundle.main.url(forResource: "Logo", withExtension: "png", subdirectory: "Web")
            .flatMap(NSImage.init(contentsOf:))
        image.imageScaling = .scaleProportionallyUpOrDown
        image.setAccessibilityElement(false)
        image.translatesAutoresizingMaskIntoConstraints = false
        image.widthAnchor.constraint(equalToConstant: 30).isActive = true
        image.heightAnchor.constraint(equalToConstant: 30).isActive = true
        let brand = NSStackView(views: image.image == nil ? [name] : [image, name])
        brand.orientation = .horizontal
        brand.alignment = .centerY
        brand.spacing = 7
        brand.frame.size = brand.fittingSize
        brandWidth = brand.frame.width
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .left
        accessory.view = brand
        return accessory
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.navigationItem, .flexibleSpace, Self.settingsItem]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if identifier == Self.settingsItem {
            let item = NSToolbarItem(itemIdentifier: identifier)
            let label = localized("settings")
            let icon = Bundle.main.url(forResource: "settings", withExtension: "svg", subdirectory: "Web/icons")
                .flatMap(NSImage.init(contentsOf:)) ?? NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)!
            icon.size = NSSize(width: 19, height: 19)
            icon.isTemplate = true
            let button = NSButton(image: icon, target: self, action: #selector(openSettings))
            button.isBordered = false
            button.toolTip = label
            button.setAccessibilityLabel(label)
            button.widthAnchor.constraint(equalToConstant: 34).isActive = true
            button.heightAnchor.constraint(equalToConstant: 30).isActive = true
            item.label = label
            item.view = button
            item.visibilityPriority = .user
            return item
        }
        guard identifier == Self.navigationItem else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = localized("nav")
        item.visibilityPriority = .high
        let control = NSSegmentedControl(labels: navigationTitles,
                                         trackingMode: .selectOne, target: self,
                                         action: #selector(navigateFromToolbar(_:)))
        control.segmentStyle = .automatic
        control.controlSize = .large
        control.font = Self.navigationFont
        control.segmentDistribution = .fit
        control.selectedSegment = Self.navigationCommands.firstIndex { $0.command == navigationSelection } ?? -1
        control.setAccessibilityLabel(localized("nav"))
        for (index, title) in navigationTitles.enumerated() {
            control.setToolTip(title, forSegment: index)
        }
        item.view = control
        navigationControl = control
        return item
    }

    private func refreshNavigation() {
        if let settings = window?.toolbar?.items.first(where: { $0.itemIdentifier == Self.settingsItem }),
           let button = settings.view as? NSButton {
            let label = localized("settings")
            settings.label = label
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }
        guard let control = navigationControl else { return }
        measureNavigationLabels()
        for (index, title) in navigationTitles.enumerated() {
            control.setToolTip(title, forSegment: index)
        }
        control.setAccessibilityLabel(localized("nav"))
        layoutNavigation()
        if let item = window?.toolbar?.items.first(where: { $0.itemIdentifier == Self.navigationItem }) {
            item.label = localized("nav")
        }
    }

    func windowDidResize(_ notification: Notification) {
        layoutNavigation()
    }

    private func measureNavigationLabels() {
        navigationTitles = Self.navigationCommands.map { localized($0.command) }
        let compactTitles = Self.navigationCommands.map { command, _ in
            localized(Self.compactLabels[command] ?? command)
        }
        navigationLayouts = [
            NavigationLayout(navigationTitles, font: Self.navigationFont, minimumPadding: 8),
            NavigationLayout(navigationTitles, font: Self.compactNavigationFont, minimumPadding: 6),
            NavigationLayout(compactTitles, font: Self.compactNavigationFont, minimumPadding: 6),
        ]
    }

    private func layoutNavigation() {
        guard let window, let toolbar = window.toolbar, let control = navigationControl else { return }
        let availableWidth = window.frame.width - brandWidth - Self.titlebarControlsAndInsets
        guard let layout = navigationLayouts.first(where: { $0.minimumWidth <= availableWidth }) ?? navigationLayouts.last else { return }
        let segmentCount = CGFloat(layout.titles.count)
        let padding = min(26, max(layout.minimumPadding, floor((availableWidth - layout.labelWidth) / segmentCount)))
        var resized = false
        if control.font != layout.font {
            control.font = layout.font
            resized = true
        }
        for (index, title) in layout.titles.enumerated() {
            if control.label(forSegment: index) != title {
                control.setLabel(title, forSegment: index)
                resized = true
            }
            let segmentWidth = layout.widths[index] + padding
            if control.width(forSegment: index) != segmentWidth {
                control.setWidth(segmentWidth, forSegment: index)
                resized = true
            }
        }
        let navigationWidth = layout.labelWidth + padding * segmentCount
        let centered: Set<NSToolbarItem.Identifier> =
            window.frame.width >= navigationWidth + 2 * (brandWidth + 94) ? [Self.navigationItem] : []
        if toolbar.centeredItemIdentifiers != centered {
            toolbar.centeredItemIdentifiers = centered
        }
        if resized {
            control.invalidateIntrinsicContentSize()
            control.frame.size = control.fittingSize
        }
    }

    private func updateNavigation(view: String, previewOrigin: String?) {
        navigationSelection = view == "preview" ? previewOrigin ?? view : view
        navigationControl?.selectedSegment = Self.navigationCommands.firstIndex { $0.command == navigationSelection } ?? -1
    }

    @objc private func navigateFromToolbar(_ control: NSSegmentedControl) {
        guard canUseReaderCommands, Self.navigationCommands.indices.contains(control.selectedSegment) else { return }
        send(["type": "command", "name": Self.navigationCommands[control.selectedSegment].command])
    }

    @objc private func openSettings() {
        guard canUseReaderCommands else { return }
        send(["type": "command", "name": "settings"])
    }

    private func copyToPasteboard(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    @objc private func showAbout() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.paragraphSpacing = 4
        let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .paragraphStyle: paragraph]
        let credits = NSMutableAttributedString()
        func append(_ text: String, link: URL? = nil) {
            var attributes = style
            if let link {
                attributes[.link] = link
                attributes[.foregroundColor] = NSColor.linkColor
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            credits.append(NSAttributedString(string: text, attributes: attributes))
        }
        let project = ReleaseCheck.projectURL
        append("\(localized("aboutSummary"))\n\(localized("learningUseOnly"))\n\n")
        append("\(localized("aboutDeveloper")) · ixiehao\n")
        append(localized("aboutWebsite") + "\n", link: ReleaseCheck.website(for: locale))
        append(localized("aboutSource") + "\n", link: project)
        append(localized("aboutFeedback") + "\n", link: project.appending(path: "issues"))
        append(localized("aboutLicense") + "\n\n", link: project.appending(path: "blob/main/LICENSE"))
        append(localized("aboutPrivacy"))

        let app = NSApplication.shared
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        app.orderFrontStandardAboutPanel(options: [
            .applicationName: "Yomigoyomi · 読みごよみ",
            .applicationVersion: currentVersion,
            .version: currentVersion == build ? "" : build,
            .credits: credits,
        ])
        if let panel = app.keyWindow, panel !== window { aboutWindow = panel }
    }

    @objc private func openProjectWebsite() { NSWorkspace.shared.open(ReleaseCheck.website(for: locale)) }

    private var canUseReaderCommands: Bool {
        ready && window?.attachedSheet == nil
    }

    private func configureMenu() {
        let menu = NSMenu()
        let app = submenu("読みごよみ", in: menu)
        app.addItem(withTitle: localized("about"), action: #selector(showAbout), keyEquivalent: "").target = self
        app.addItem(.separator())
        addCommand("nativeSettings", command: "settings", shortcut: ",", to: app)
        app.addItem(.separator())
        let services = submenu(localized("services"), in: app)
        app.addItem(.separator())
        app.addItem(withTitle: localized("hide"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: localized("hideOthers"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: localized("showAll"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: localized("quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = submenu(localized("file"), in: menu)
        addCommand("newArticle", command: "newArticle", shortcut: "n", to: file)
        file.addItem(withTitle: localized("importMenu"), action: #selector(chooseFiles as () -> Void), keyEquivalent: "o").target = self
        file.addItem(withTitle: localized("closeWindow"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.addItem(.separator())
        file.addItem(withTitle: localized("importLibrary"), action: #selector(importLibraryFromMenu), keyEquivalent: "").target = self
        file.addItem(withTitle: localized("exportLibrary"), action: #selector(exportLibraryFromMenu), keyEquivalent: "").target = self

        let edit = submenu(localized("edit"), in: menu)
        edit.addItem(withTitle: localized("editUndo"), action: #selector(ReaderWebView.undo(_:)), keyEquivalent: "z")
        edit.addItem(withTitle: localized("editRedo"), action: #selector(ReaderWebView.redo(_:)), keyEquivalent: "z")
            .keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: localized("editCut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: localized("copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: localized("editPaste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: localized("selectAll"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let reading = submenu(localized("view"), in: menu)
        for (command, shortcut) in Self.navigationCommands {
            addCommand(command, command: command, shortcut: shortcut, to: reading)
        }
        reading.addItem(.separator())
        addCommand("toggleRuby", command: "ruby", shortcut: "k", to: reading)
        addCommand("toggleTranslation", command: "translation", shortcut: "", to: reading)
        addCommand("fontLarger", command: "fontLarger", shortcut: "=", to: reading)
        addCommand("fontSmaller", command: "fontSmaller", shortcut: "-", to: reading)
        addCommand("fontDefault", command: "fontDefault", shortcut: "0", to: reading)
        reading.addItem(.separator())
        addCommand("speechToggle", command: "play", shortcut: "", to: reading)
        addCommand("follow", command: "follow", shortcut: "", to: reading)
        addCommand("stop", command: "stop", shortcut: "", to: reading)
        reading.addItem(.separator())
        let fullScreen = reading.addItem(withTitle: localized("enterFullScreen"), action: #selector(toggleReaderFullScreen), keyEquivalent: "f")
        fullScreen.target = self
        fullScreen.keyEquivalentModifierMask = [.command, .control]

        let languages = submenu(localized("language"), in: menu)
        for (choice, name) in Localization.options {
            let item = languages.addItem(withTitle: name.isEmpty ? localized("system") : name,
                                         action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice
            item.state = choice == language ? .on : .off
        }

        let windows = submenu(localized("window"), in: menu)
        windows.addItem(withTitle: localized("minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: localized("zoomWindow"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windows.addItem(.separator())
        windows.addItem(withTitle: localized("bringAllToFront"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")

        let help = submenu(localized("help"), in: menu)
        help.addItem(withTitle: localized("checkUpdates"), action: #selector(checkUpdatesFromMenu), keyEquivalent: "").target = self
        help.addItem(withTitle: localized("checkDependencies"), action: #selector(checkDependencies), keyEquivalent: "").target = self
        if availableRelease != nil {
            help.addItem(withTitle: localized("updateLink"), action: #selector(viewAvailableRelease), keyEquivalent: "").target = self
        }
        help.addItem(.separator())
        help.addItem(withTitle: localized("aboutWebsite"), action: #selector(openProjectWebsite), keyEquivalent: "").target = self
        NSApplication.shared.mainMenu = menu
        NSApplication.shared.servicesMenu = services
        NSApplication.shared.windowsMenu = windows
        NSApplication.shared.helpMenu = help
    }

    private func submenu(_ title: String, in menu: NSMenu) -> NSMenu {
        let item = NSMenuItem()
        let child = NSMenu(title: title)
        item.submenu = child
        menu.addItem(item)
        return child
    }

    private func addCommand(_ key: String, command: String, shortcut: String, to menu: NSMenu) {
        let item = menu.addItem(withTitle: localized(key), action: #selector(menuCommand(_:)), keyEquivalent: shortcut)
        item.target = self
        item.representedObject = command
    }

    @objc private func menuCommand(_ item: NSMenuItem) {
        guard canUseReaderCommands, let name = item.representedObject as? String else { return }
        send(["type": "command", "name": name])
    }

    @objc private func selectLanguage(_ item: NSMenuItem) {
        guard canUseReaderCommands, let choice = item.representedObject as? String else { return }
        send(["type": "command", "name": "language", "value": choice])
    }

    @objc private func toggleReaderFullScreen() {
        guard canUseReaderCommands else { return }
        window.toggleFullScreen(nil)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(menuCommand(_:)):
            if let name = menuItem.representedObject as? String,
               Self.navigationCommands.contains(where: { $0.command == name }) {
                menuItem.state = name == navigationSelection ? .on : .off
            }
            return canUseReaderCommands
        case #selector(toggleReaderFullScreen):
            menuItem.title = localized(window?.styleMask.contains(.fullScreen) == true ? "exitFullScreen" : "enterFullScreen")
            return canUseReaderCommands
        case #selector(chooseFiles as () -> Void):
            return canUseReaderCommands && !importing
        case #selector(selectLanguage(_:)), #selector(importLibraryFromMenu), #selector(exportLibraryFromMenu):
            return canUseReaderCommands
        case #selector(checkUpdatesFromMenu):
            return canUseReaderCommands && !showMenuUpdateResult
        case #selector(checkDependencies):
            return canUseReaderCommands && dependencyTask == nil && dependencyReport == nil
        default:
            return true
        }
    }

    @objc private func importLibraryFromMenu() { importBackup(.library) }
    @objc private func exportLibraryFromMenu() { exportBackup(.library) }
}
