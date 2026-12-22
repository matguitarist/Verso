import Foundation

/// Where every text is in a C# file that holds one Dictionary<string, string> per language: En, Fr…
struct CSharpLayout: FileLayout {
    private struct Item {
        /// From the bracket to the comma, when there is one.
        let start: Int
        let value: Range<Int>
        let text: String
        let end: Int
        let hasComma: Bool
        let comment: String?
    }

    private struct Table {
        var items: [String: Item] = [:]
        var order: [String] = []
        /// Just after the opening brace.
        var start = 0
    }

    private var tables: [String: Table] = [:]
    private var spaces = Escapes.Spaces.plain

    static func looksRight(_ bytes: [UInt8]) -> Bool { ((try? parse(bytes))?.languages.count ?? 0) > 1 }

    static func parse(_ bytes: [UInt8]) throws -> TextFile.Parsed {
        var layout = CSharpLayout()
        layout.spaces = Escapes.Spaces(bytes)
        var languages: [String] = []
        let text = String(decoding: bytes, as: UTF8.self)
        for match in text.matches(of: /Dictionary\s*<\s*string\s*,\s*string\s*>\s+([A-Z][A-Za-z]+)\s*=\s*new\b[^{;"]*\{/) {
            guard let language = language(String(match.output.1)), layout.tables[language] == nil else { continue }
            var reader = ByteReader(bytes)
            reader.at = text.utf8.distance(from: text.startIndex, to: match.range.upperBound)
            layout.tables[language] = try table(&reader)
            languages.append(language)
        }
        guard let source = languages.contains("en") ? "en" : languages.first, let base = layout.tables[source] else { throw TextFileError.notATranslationTable }
        let entries = base.order.map { key in
            TextEntry(key: key, variation: [], values: layout.tables.compactMapValues { $0.items[key]?.text }, states: [:],
                      comment: base.items[key]?.comment, isStale: false, otherForms: [])
        }
        return .init(sourceLanguage: source, languages: [source] + languages.filter { $0 != source }, entries: entries, layout: layout)
    }

    /// "Fr" or "French" → "fr"; nil for a table that isn't a language.
    private static func language(_ name: String) -> String? {
        name.count == 2 ? name.lowercased() : GodotResourceLayout.languages[name.lowercased()]
    }

    /// Reads ["key"] = "text", and { "key", "text" }, up to the closing brace.
    private static func table(_ reader: inout ByteReader) throws -> Table {
        var table = Table(start: reader.at)
        var comment: String?
        while true {
            reader.skipSpace()
            guard !reader.isAtEnd else { throw reader.damaged }
            if reader.isNext("}") { return table }
            if let words = try skipComment(&reader) { comment = words; continue }
            let start = reader.at
            let isPair = reader.isNext("{")
            guard isPair || reader.isNext("[") else { throw reader.damaged }
            reader.at += 1
            let key = try expression(&reader)
            reader.at += 1  // ] or ,
            if !isPair {
                reader.skipSpace()
                guard reader.isNext("=") else { throw reader.damaged }
                reader.at += 1
            }
            let value = try expression(&reader)
            if isPair { reader.at += 1 }
            var end = reader.at
            reader.skipSpace()
            let hasComma = reader.isNext(",")
            if hasComma { reader.at += 1; end = reader.at } else { reader.at = end }
            if let name = key.text, let text = value.text {
                // Written twice, C# keeps the last.
                if table.items[name] == nil { table.order.append(name) }
                table.items[name] = Item(start: start, value: value.range, text: text, end: end, hasComma: hasComma, comment: comment)
            }
            comment = nil
        }
    }

    private static func skipComment(_ reader: inout ByteReader) throws -> String? {
        let start = reader.at
        if reader.isNext("//") {
            while !reader.isAtEnd, reader.bytes[reader.at] != 0x0A { reader.at += 1 }
            return reader.text(start..<reader.at).trimmingCharacters(in: CharacterSet(charactersIn: "/").union(.whitespacesAndNewlines))
        }
        if reader.isNext("/*") {
            try reader.skip(past: "*/")
            return reader.text((start + 2)..<(reader.at - 2)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    /// Reads up to the comma or bracket that ends it. The text is nil when it is more than string literals added together.
    private static func expression(_ reader: inout ByteReader) throws -> (range: Range<Int>, text: String?) {
        reader.skipSpace()
        let start = reader.at
        var end = start, depth = 0
        var text = "", isPlain = true, literals = 0, sums = 0
        while true {
            reader.skipSpace()
            guard !reader.isAtEnd else { throw reader.damaged }
            if try skipComment(&reader) != nil { continue }
            if reader.isNext("\"\"\"") {
                // A raw string: its indent rules are left to C#.
                reader.at += 3
                try reader.skip(past: "\"\"\"")
                isPlain = false
            } else if reader.isNext("\"") {
                let range = try reader.quoted()
                text += Escapes.decode(reader.text(range))
                literals += 1
            } else if reader.isNext("@\"") {
                reader.at += 1
                var pieces: [String] = []
                repeat {
                    reader.at += 1
                    let from = reader.at
                    try reader.skip(past: "\"")
                    pieces.append(reader.text(from..<(reader.at - 1)))
                } while reader.isNext("\"")
                text += pieces.joined(separator: "\"")
                literals += 1
            } else {
                let byte = reader.bytes[reader.at]
                if depth == 0, [UInt8(ascii: ","), UInt8(ascii: "]"), UInt8(ascii: "}")].contains(byte) {
                    return (start..<end, isPlain && literals == sums + 1 ? text : nil)
                }
                if [UInt8(ascii: "("), UInt8(ascii: "["), UInt8(ascii: "{")].contains(byte) { depth += 1 }
                if [UInt8(ascii: ")"), UInt8(ascii: "]"), UInt8(ascii: "}")].contains(byte) { depth -= 1 }
                if byte == UInt8(ascii: "+") { sums += 1 } else { isPlain = false }
                reader.at += 1
            }
            end = reader.at
        }
    }

    // MARK: Editing

    func splices(for edit: TextEdit, in bytes: [UInt8]) throws -> [Splice] {
        guard let table = tables[edit.language] else { throw TextFileError.unsupported(edit.key) }
        if let item = table.items[edit.key] {
            return item.text == edit.value ? [] : [Splice(range: item.value, bytes: Array(literal(edit.value).utf8))]
        }
        guard let base = tables.values.first(where: { $0.items[edit.key] != nil }),
              let place = base.order.firstIndex(of: edit.key) else { throw TextFileError.noSuchText(edit.key) }
        let line = "[\(literal(edit.key))] = \(literal(edit.value)),"
        var reader = ByteReader(bytes)
        guard let before = base.order[..<place].last(where: { table.items[$0] != nil }).flatMap({ table.items[$0] }) else {
            let indent = table.order.first.flatMap { table.items[$0] }.map { reader.indent(at: $0.start) } ?? "        "
            return [Splice(range: table.start..<table.start, bytes: Array(("\n" + indent + line).utf8))]
        }
        let indent = reader.indent(at: before.start)
        var end = before.end
        if before.hasComma {
            // A comment at the end of the line stays with its text.
            reader.at = end
            while reader.isNext(" ") { reader.at += 1 }
            if reader.isNext("//") {
                while !reader.isAtEnd, !reader.isNext("\n"), !reader.isNext("\r") { reader.at += 1 }
                end = reader.at
            }
        }
        return [Splice(range: end..<end, bytes: Array(((before.hasComma ? "" : ",") + "\n" + indent + line).utf8))]
    }

    private func literal(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: out += spaces.write(scalar) ?? String(scalar)
            }
        }
        return out + "\""
    }
}
