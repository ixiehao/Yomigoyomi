import Foundation

struct Localization {
    static let options = [("system", ""), ("en", "English"), ("zh-Hans", "简体中文"),
                          ("zh-Hant", "繁體中文"), ("ja", "日本語")]
    static let choices = Set(options.map { $0.0 })

    let tables: [String: [String: String]] = {
        guard let url = Bundle.main.url(forResource: "localizations", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let tables = try? JSONDecoder().decode([String: [String: String]].self, from: data) else { return [:] }
        return tables
    }()

    func resolve(_ preference: String) -> String {
        if preference != "system", Self.choices.contains(preference) { return preference }
        for identifier in Locale.preferredLanguages {
            let value = identifier.lowercased().replacingOccurrences(of: "_", with: "-")
            if value.hasPrefix("zh") {
                return ["hant", "-tw", "-hk", "-mo"].contains(where: value.contains) ? "zh-Hant" : "zh-Hans"
            }
            if value == "ja" || value.hasPrefix("ja-") { return "ja" }
            if value == "en" || value.hasPrefix("en-") { return "en" }
        }
        return "en"
    }

    func text(_ key: String, locale: String) -> String {
        tables[locale]?[key] ?? tables["en"]?[key] ?? key
    }
}
