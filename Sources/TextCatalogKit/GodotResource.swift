import Foundation

/// Where the words of a Godot .tres file are: resources with a property per language, such as english and french.
struct GodotResourceLayout: FileLayout {
    static let languages = ["english": "en", "french": "fr", "german": "de", "spanish": "es", "italian": "it", "portuguese": "pt", "dutch": "nl",
                            "polish": "pl", "russian": "ru", "japanese": "ja", "korean": "ko", "chinese": "zh"]

    private struct Section {
        var values: [String: (range: Range<Int>, text: String)] = [:]
    }

    private var sections: [String: Section] = [:]

    static func looksRight(_ data: Data) -> Bool { data.range(of: Data("\nenglish = \"".utf8)) != nil }

    static func parse(_ bytes: [UInt8]) throws -> TextFile.Parsed {
        var reader = ByteReader(bytes)
        var found: [(name: String?, section: Section)] = []
        var owner = ""
        var seen: Set<String> = ["en", "fr"]
        while true {
            reader.skipSpace()
            if reader.isAtEnd { break }
            if reader.isNext(";") {
                while !reader.isAtEnd, reader.bytes[reader.at] != 0x0A { reader.at += 1 }
            } else if reader.isNext("[") {
                let start = reader.at
                try skipValue(&reader)
                let header = reader.text(start..<reader.at)
                // [resource] is the file itself; the others have an id.
                let id = header.firstMatch(of: /\sid="([^"]*)"/).map { String($0.output.1) } ?? ""
                found.append((header.hasPrefix("[resource") ? nil : id, Section()))
            } else {
                let start = reader.at
                while !reader.isAtEnd, reader.bytes[reader.at] != UInt8(ascii: "="), reader.bytes[reader.at] != 0x0A { reader.at += 1 }
                guard reader.isNext("="), !found.isEmpty else { throw reader.damaged }
                let name = reader.text(start..<reader.at).trimmingCharacters(in: .whitespaces)
                reader.at += 1
                while reader.isNext(" ") { reader.at += 1 }
                let value = reader.at
                try skipValue(&reader)
                let text = reader.text(value..<reader.at)
                if found[found.count - 1].name == nil, name == "id" { owner = text.trimmingCharacters(in: CharacterSet(charactersIn: "&\"")) }
                if let language = languages[name], text.hasPrefix("\""), text.hasSuffix("\""), text.count > 1 {
                    found[found.count - 1].section.values[language] = (value..<reader.at, Escapes.decode(text.dropFirst().dropLast(), longDigits: 6))
                    seen.insert(language)
                }
            }
        }
        var layout = GodotResourceLayout()
        var entries: [TextEntry] = []
        for (name, section) in found {
            guard let english = section.values["en"], !english.text.isEmpty else { continue }
            let key = [owner, name ?? ""].filter { !$0.isEmpty }.joined(separator: "/")
            guard layout.sections[key] == nil else { continue }
            layout.sections[key] = section
            let values = section.values.mapValues(\.text).filter { !$0.value.isEmpty }
            entries.append(TextEntry(key: key, variation: [], values: values, states: [:], comment: nil, isStale: false, otherForms: []))
        }
        guard !entries.isEmpty else { throw TextFileError.notATranslationTable }
        return .init(sourceLanguage: "en", languages: ["en"] + seen.subtracting(["en"]).sorted(), entries: entries, layout: layout)
    }

    /// Moves to the end of the line, further when a string or a bracket is still open.
    private static func skipValue(_ reader: inout ByteReader) throws {
        var depth = 0
        while !reader.isAtEnd {
            switch reader.bytes[reader.at] {
            case 0x22:
                _ = try reader.quoted()
                continue
            case UInt8(ascii: "("), UInt8(ascii: "["), UInt8(ascii: "{"): depth += 1
            case UInt8(ascii: ")"), UInt8(ascii: "]"), UInt8(ascii: "}"): depth -= 1
            case 0x0A, 0x0D: if depth <= 0 { return }
            default: break
            }
            reader.at += 1
        }
        if depth > 0 { throw reader.damaged }
    }

    func splices(for edit: TextEdit, in bytes: [UInt8]) throws -> [Splice] {
        guard let section = sections[edit.key], let english = section.values["en"] else { throw TextFileError.noSuchText(edit.key) }
        // As Godot writes it: a line break stays one.
        let text = "\"" + edit.value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        if let value = section.values[edit.language] {
            return value.text == edit.value ? [] : [Splice(range: value.range, bytes: Array(text.utf8))]
        }
        guard let name = Self.languages.first(where: { $0.value == edit.language })?.key else { throw TextFileError.unsupported(edit.key) }
        return [Splice(range: english.range.upperBound..<english.range.upperBound, bytes: Array("\n\(name) = \(text)".utf8))]
    }
}
