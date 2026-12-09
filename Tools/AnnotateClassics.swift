import Foundation

@main
enum AnnotateClassics {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3 else {
            FileHandle.standardError.write(Data("Usage: annotate-classics input.json output.json\n".utf8))
            exit(2)
        }
        let input = try Data(contentsOf: URL(fileURLWithPath: args[1]))
        guard var works = try JSONSerialization.jsonObject(with: input) as? [[String: Any]] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        for index in works.indices {
            guard let title = works[index]["title"] as? String,
                  let paragraphs = works[index]["paragraphs"] as? [[String]] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            works[index]["title"] = Furigana.annotate(title)
            works[index]["paragraphs"] = paragraphs.map { $0.map(Furigana.annotate) }
        }
        let data = try JSONSerialization.data(withJSONObject: works, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try (data + Data([0x0A])).write(to: URL(fileURLWithPath: args[2]), options: .atomic)
    }
}
