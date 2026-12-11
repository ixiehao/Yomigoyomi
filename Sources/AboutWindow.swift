import AppKit
import SwiftUI

@MainActor
final class AboutWindow: NSWindow {
    private let model: AboutModel

    init(locale: String, localization: Localization) {
        model = AboutModel(locale: locale, localization: localization)
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        contentView = NSHostingView(rootView: AboutView(model: model))
        setContentSize(NSSize(width: 400, height: 302))
        title = model.text("about")
        center()
    }

    func update(locale: String) {
        model.locale = locale
        title = model.text("about")
    }
}

@MainActor
private final class AboutModel: ObservableObject {
    @Published var locale: String
    let localization: Localization
    init(locale: String, localization: Localization) {
        self.locale = locale
        self.localization = localization
    }
    func text(_ key: String) -> String { localization.text(key, locale: locale) }
}

private struct AboutView: View {
    @ObservedObject var model: AboutModel
    @State private var licenses = false
    @State private var copied = false
    private var version: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }
    private var build: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String }

    var body: some View {
        VStack(spacing: 13) {
            VStack(spacing: 5) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().aspectRatio(contentMode: .fit).frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text(AboutVersion.name).font(.system(size: 24, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                if let details = AboutVersion.details(version: version, build: build) {
                    HStack(spacing: 8) {
                        Text("\(model.text("aboutVersion")) \(details)").foregroundStyle(.secondary)
                        Button(model.text(copied ? "aboutCopied" : "aboutCopyVersion")) {
                            guard let value = AboutVersion.copyValue(version: version, build: build) else { return }
                            let board = NSPasteboard.general
                            board.clearContents()
                            copied = board.setString(value, forType: .string)
                        }.controlSize(.small)
                    }
                }
            }
            Text(model.text("aboutSummary"))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Link(model.text("aboutWebsite"), destination: ReleaseCheck.website(for: model.locale))
                Link(model.text("aboutSource"), destination: ReleaseCheck.projectURL)
                Link(model.text("aboutFeedback"), destination: ReleaseCheck.projectURL.appending(path: "issues"))
            }
            HStack(spacing: 8) {
                Text(model.text("aboutDeveloper")).foregroundStyle(.secondary)
                Link("ixiehao", destination: URL(string: "https://github.com/ixiehao")!)
                Button(model.text("aboutLicenses")) { licenses = true }.buttonStyle(.link)
            }.font(.caption)
        }
        .font(.callout).multilineTextAlignment(.center)
        .padding(.horizontal, 22).frame(width: 400, height: 302)
        .sheet(isPresented: $licenses) { AboutLicenses(model: model) }
        .task(id: copied) {
            if copied, (try? await Task.sleep(nanoseconds: 1_800_000_000)) != nil { copied = false }
        }
    }
}

private struct AboutLicenses: View {
    @ObservedObject var model: AboutModel
    @Environment(\.dismiss) private var dismiss
    private struct Resource: Identifiable {
        let name: String
        let links: [(String, String)]
        var id: String { name }
    }
    private let resources: [Resource] = [
        .init(name: "読みごよみ", links: [("MIT", "LICENSE")]),
        .init(name: "Tabler Icons", links: [("MIT", "Tabler-LICENSE.txt")]),
        .init(name: "Re:shōka", links: [("MIT", "ReShoka-NOTICE.txt")]),
        .init(name: "JMdict / EDRDG", links: [("EDRDG", "JMdict-LICENSE.html")]),
        .init(name: "Tomoshi / Japanese Wiktionary", links: [("CC BY-SA 4.0", "CC-BY-SA-4.0.txt"), ("NOTICE", "word-glosses-NOTICE.txt")]),
        .init(name: "Bergamot Translator", links: [("MPL 2.0", "Translation/MPL-2.0.txt"), ("NOTICE", "Translation/NOTICE.md")]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.text("aboutLicenses")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(resources) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).font(.headline)
                            HStack(spacing: 14) {
                                ForEach(item.links, id: \.1) { label, file in
                                    if let url = Bundle.main.resourceURL?.appending(path: file),
                                       FileManager.default.fileExists(atPath: url.path) {
                                        Button(label) { NSWorkspace.shared.open(url) }.buttonStyle(.link)
                                    } else {
                                        Text(label).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button(model.text("aboutClose")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .font(.callout).padding(22).frame(width: 400, height: 390, alignment: .leading)
    }
}
