import Foundation

enum AboutVersion {
    static let name = "読みごよみ"
    static func details(version: String?, build: String?) -> String? {
        let version = version?.trimmingCharacters(in: .whitespacesAndNewlines)
        let build = build?.trimmingCharacters(in: .whitespacesAndNewlines)
        let actualVersion = version.flatMap { $0.isEmpty ? nil : $0 }
        let actualBuild = build.flatMap { $0.isEmpty ? nil : $0 }
        guard let value = actualVersion ?? actualBuild else { return nil }
        if let actualVersion, let actualBuild, actualBuild != actualVersion {
            return "\(actualVersion) (\(actualBuild))"
        }
        return value
    }
    static func copyValue(version: String?, build: String?) -> String? {
        details(version: version, build: build).map { "\(name) \($0)" }
    }
}
