import Foundation

/// Where every text is in the strings.xml of each language: values, values-fr, values-de… read as one run of bytes.
struct AndroidLayout: FileLayout {
    private enum Kind: String { case string, plurals, array = "string-array" }

    private struct Slot {
        let range: Range<Int>
        /// <string name="x"/>: the text needs the tag opened.
        let isClosed: Bool
    }

    private struct Element {
        let kind: Kind
        let name: String
        var range: Range<Int>
        var slots: [[String]: Slot] = [:]
        var order: [[String]] = []
        var comment: String?
        var id: String { kind.rawValue + "/" + name }
    }

    private struct Document {
        var elements: [String: Element] = [:]
        var order: [String] = []
        /// Where </resources> begins.
        var end = 0
        var spaces = Escapes.Spaces.plain
    }

    private var documents: [String: Document] = [:]
    private var source = ""
    /// Texts with tags inside show as they are written; in the others < and & are plain characters.
    private var markup: Set<String> = []

    static func parse(_ bytes: [UInt8], parts: [TextFile.Part]) throws -> TextFile.Parsed {
        guard let first = parts.first else { throw TextFileError.notATranslationTable }
        var layout = AndroidLayout()
        layout.source = first.language
        var start = 0
        for part in parts {
            layout.documents[part.language] = try read(ByteReader(bytes, start..<(start + part.count)))
            start += part.count
        }
        for document in layout.documents.values {
            for element in document.elements.values where element.slots.values.contains(where: { bytes[$0.range].contains(UInt8(ascii: "<")) }) {
                layout.markup.insert(element.id)
            }
        }
        var entries: [TextEntry] = []
        let base = layout.documents[layout.source] ?? Document()
        for id in base.order {
            guard let element = base.elements[id] else { continue }
            let versions = layout.documents.compactMapValues { $0.elements[id] }
            var forms = element.order
            for part in parts.dropFirst() { for form in versions[part.language]?.order ?? [] where !forms.contains(form) { forms.append(form) } }
            for form in forms {
                var values: [String: String] = [:]
                for (language, version) in versions {
                    if let slot = version.slots[form], !slot.isClosed { values[language] = decode(bytes[slot.range], isMarkup: layout.markup.contains(id)) }
                }
                // "@string/other" only points to another text.
                if let value = values[layout.source], value.hasPrefix("@"), value.contains("/"), !value.contains(" ") { continue }
                entries.append(TextEntry(key: element.name, variation: form, values: values, states: [:], comment: element.comment, isStale: false,
                                         otherForms: Set(versions.filter { $0.value.slots[form] == nil && element.kind == .plurals }.keys)))
            }
        }
        return .init(sourceLanguage: layout.source, languages: parts.map(\.language), entries: entries, layout: layout)
    }

    // MARK: Reading

    private static func read(_ whole: ByteReader) throws -> Document {
        var reader = whole
        var document = Document()
        document.spaces = Escapes.Spaces(reader.bytes[reader.start..<reader.end])
        var comment: String?
        var isInside = false
        while true {
            try reader.skipToTag()
            if reader.isNext("<!--") {
                let start = reader.at + 4
                try reader.skip(past: "-->")
                comment = isInside ? reader.text(start..<(reader.at - 3)).trimmingCharacters(in: .whitespacesAndNewlines) : nil
                continue
            }
            if reader.isNext("<?") { try reader.skip(past: "?>"); continue }
            if reader.isNext("<!") { try reader.skip(past: ">"); continue }
            if reader.isNext("</") {
                if reader.isNext("</resources") {
                    document.end = reader.at
                    return document
                }
                try reader.skip(past: ">")
                continue
            }
            let start = reader.at
            let tag = try openTag(&reader)
            if tag.name == "resources" {
                isInside = true
                if tag.isClosed { throw TextFileError.notATranslationTable }
                continue
            }
            guard isInside, let kind = Kind(rawValue: tag.name), let name = tag.attributes["name"] else {
                comment = nil
                continue
            }
            var element = Element(kind: kind, name: name, range: start..<start, comment: comment)
            comment = nil
            if kind == .string {
                element.slots[[]] = try slot(&reader, tag)
                element.order = [[]]
            } else if !tag.isClosed {
                var count = 0
                while true {
                    try reader.skipToTag()
                    if reader.isNext("<!--") { try reader.skip(past: "-->"); continue }
                    if reader.isNext("</") { try reader.skip(past: ">"); break }
                    let item = try openTag(&reader)
                    count += 1
                    let form = kind == .plurals ? ["plural", item.attributes["quantity"] ?? "other"] : ["array", String(count)]
                    let found = try slot(&reader, item)
                    if element.slots[form] == nil { element.order.append(form) }
                    element.slots[form] = found
                }
            }
            element.range = start..<reader.at
            guard tag.attributes["translatable"] != "false", document.elements[element.id] == nil else { continue }
            document.order.append(element.id)
            document.elements[element.id] = element
        }
    }

    private struct Tag {
        var name = ""
        var attributes: [String: String] = [:]
        var isClosed = false
    }

    private static func word(_ reader: inout ByteReader) -> String {
        let start = reader.at
        let stops: [UInt8] = [0x20, 0x09, 0x0A, 0x0D, UInt8(ascii: ">"), UInt8(ascii: "/"), UInt8(ascii: "=")]
        while !reader.isAtEnd, !stops.contains(reader.bytes[reader.at]) { reader.at += 1 }
        return reader.text(start..<reader.at)
    }

    private static func openTag(_ reader: inout ByteReader) throws -> Tag {
        reader.at += 1
        var tag = Tag()
        tag.name = word(&reader)
        while true {
            reader.skipSpace()
            if reader.isNext("/>") { reader.at += 2; tag.isClosed = true; return tag }
            if reader.isNext(">") { reader.at += 1; return tag }
            let name = word(&reader)
            reader.skipSpace()
            guard !name.isEmpty, reader.isNext("=") else { throw reader.damaged }
            reader.at += 1
            reader.skipSpace()
            guard reader.isNext("\"") || reader.isNext("'") else { throw reader.damaged }
            let quote = reader.bytes[reader.at]
            let start = reader.at + 1
            reader.at = start
            while !reader.isAtEnd, reader.bytes[reader.at] != quote { reader.at += 1 }
            guard !reader.isAtEnd else { throw reader.damaged }
            tag.attributes[name] = reader.text(start..<reader.at)
            reader.at += 1
        }
    }

    /// The content of the element whose tag was just read, up to its own closing tag.
    private static func slot(_ reader: inout ByteReader, _ tag: Tag) throws -> Slot {
        if tag.isClosed { return Slot(range: (reader.at - 2)..<reader.at, isClosed: true) }
        let start = reader.at
        var depth = 0
        while true {
            try reader.skipToTag()
            if reader.isNext("<![CDATA[") { try reader.skip(past: "]]>"); continue }
            if reader.isNext("<!--") { try reader.skip(past: "-->"); continue }
            if reader.isNext("</") {
                let end = reader.at
                try reader.skip(past: ">")
                if depth == 0 { return Slot(range: start..<end, isClosed: false) }
                depth -= 1
            } else {
                let inner = try openTag(&reader)
                if !inner.isClosed { depth += 1 }
            }
        }
    }

    // MARK: Text

    /// The end of a tag or a CDATA block that begins here.
    private static func tagEnd(_ s: [Unicode.Scalar], _ at: Int) -> Int {
        let data = Array("<![CDATA[".unicodeScalars)
        if s[at...].starts(with: data) {
            var i = at + data.count
            while i + 2 < s.count, !(s[i] == "]" && s[i + 1] == "]" && s[i + 2] == ">") { i += 1 }
            return min(i + 3, s.count)
        }
        return (s[at...].firstIndex(of: ">") ?? s.count - 1) + 1
    }

    static func decode(_ raw: ArraySlice<UInt8>, isMarkup: Bool) -> String {
        let s = Array(String(decoding: raw, as: UTF8.self).unicodeScalars)
        var out = String.UnicodeScalarView()
        var at = 0, isQuoted = false, space = false
        // Runs of spaces and line breaks count for one space, and none at the ends, unless they are in quotes.
        func add(_ text: [Unicode.Scalar]) {
            if space, !out.isEmpty { out.append(" ") }
            space = false
            out.append(contentsOf: text)
        }
        while at < s.count {
            switch s[at] {
            case "<" where isMarkup:
                let end = tagEnd(s, at)
                add(Array(s[at..<end]))
                at = end
            case "\\":
                let (piece, next) = Escapes.read(s, at)
                add(Array(piece.unicodeScalars))
                at = next
            case "\"":
                if !isQuoted { add([]) }
                isQuoted.toggle()
                at += 1
            case " ", "\n", "\t", "\r":
                if isQuoted { add([s[at]]) } else { space = true }
                at += 1
            case "&" where !isMarkup:
                if let end = s[at...].prefix(12).firstIndex(of: ";"), let scalar = entity(String(String.UnicodeScalarView(s[(at + 1)..<end]))) {
                    add([scalar])
                    at = end + 1
                } else {
                    add([s[at]])
                    at += 1
                }
            default:
                add([s[at]])
                at += 1
            }
        }
        return String(out)
    }

    private static func entity(_ name: String) -> Unicode.Scalar? {
        switch name {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        default:
            if name.hasPrefix("#x") { return UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init) }
            if name.hasPrefix("#") { return UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init) }
            return nil
        }
    }

    static func encode(_ text: String, isMarkup: Bool, spaces: Escapes.Spaces) -> String {
        let s = Array(text.unicodeScalars)
        var out = "", at = 0
        while at < s.count {
            switch s[at] {
            case "<" where isMarkup:
                let end = tagEnd(s, at)
                out.unicodeScalars.append(contentsOf: s[at..<end])
                at = end
                continue
            case "<": out += "&lt;"
            case "&" where !isMarkup: out += "&amp;"
            case "\\": out += "\\\\"
            case "'": out += "\\'"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            case "@" where at == 0, "?" where at == 0: out += "\\" + String(s[at])
            // Android drops a space at an end, and all but one in a row.
            case " " where at == 0 || at == s.count - 1 || s[at - 1] == " ": out += "\\u0020"
            default: out += spaces.write(s[at]) ?? String(s[at])
            }
            at += 1
        }
        return out
    }

    // MARK: Editing

    func splices(for edit: TextEdit, in bytes: [UInt8]) throws -> [Splice] {
        guard let document = documents[edit.language], let base = documents[source] else { throw TextFileError.unsupported(edit.key) }
        let kind: Kind = switch edit.variation.first {
        case "plural": .plurals
        case "array": .array
        default: .string
        }
        let id = kind.rawValue + "/" + edit.key
        let isMarkup = markup.contains(id)
        let text = Self.encode(edit.value, isMarkup: isMarkup, spaces: document.spaces)
        if isMarkup {
            // The prefix is declared at the top of the file, not here.
            let plain = text.replacingOccurrences(of: "xliff:", with: "")
            guard XMLParser(data: Data("<x>\(plain)</x>".utf8)).parse() else { throw TextFileError.badTags }
        }
        let reader = ByteReader(bytes)
        guard let element = document.elements[id] else {
            guard let place = base.order.firstIndex(of: id) else { throw TextFileError.noSuchText(edit.key) }
            if kind == .array { throw TextFileError.unsupported(edit.key) }
            // After the text that comes before it in the source, or at the end.
            let before = base.order[..<place].last { document.elements[$0] != nil }.flatMap { document.elements[$0] }
            let sample = before ?? document.order.first.flatMap { document.elements[$0] }
            let indent = sample.map { reader.indent(at: $0.range.lowerBound) } ?? "    "
            let lines = switch kind {
            case .plurals: "<plurals name=\"\(edit.key)\">\n\(indent)\(indent)\(item(edit, text))\n\(indent)</plurals>"
            default: "<string name=\"\(edit.key)\">\(text)</string>"
            }
            if let before { return [Splice(range: before.range.upperBound..<before.range.upperBound, bytes: Array(("\n" + indent + lines).utf8))] }
            return [Splice(range: document.end..<document.end, bytes: Array((indent + lines + "\n").utf8))]
        }
        if let slot = element.slots[edit.variation] {
            if slot.isClosed {
                return edit.value.isEmpty ? [] : [Splice(range: slot.range, bytes: Array((">" + text + (kind == .string ? "</string>" : "</item>")).utf8))]
            }
            // The same words may be written another way: leave them.
            if Self.decode(bytes[slot.range], isMarkup: isMarkup) == edit.value { return [] }
            return [Splice(range: slot.range, bytes: Array(text.utf8))]
        }
        guard kind == .plurals, let last = element.order.last.flatMap({ element.slots[$0] }), !last.isClosed else { throw TextFileError.unsupported(edit.key) }
        let end = last.range.upperBound + "</item>".utf8.count
        let indent = reader.indent(at: element.range.lowerBound)
        return [Splice(range: end..<end, bytes: Array(("\n" + indent + indent + item(edit, text)).utf8))]
    }

    private func item(_ edit: TextEdit, _ text: String) -> String { "<item quantity=\"\(edit.variation.last ?? "other")\">\(text)</item>" }

    // MARK: Folders

    /// "values-fr" → "fr", "values-pt-rBR" → "pt-BR", "values-b+sr+Latn" → "sr-Latn"; nil for "values-night" or "values-v31".
    static func language(of folder: String) -> String? {
        guard folder.hasPrefix("values-") else { return nil }
        let name = folder.dropFirst("values-".count)
        if name.hasPrefix("b+") { return name.dropFirst(2).replacingOccurrences(of: "+", with: "-") }
        guard let match = name.wholeMatch(of: /([a-z]{2,3})(?:-r([A-Z]{2}))?/), match.1 != "car" else { return nil }
        return String(match.1) + (match.2.map { "-" + $0 } ?? "")
    }

    /// The same file in each language's folder, English (values) first.
    static func files(for url: URL) -> [(language: String, folder: String)] {
        let resources = url.deletingLastPathComponent().deletingLastPathComponent()
        let folders = ((try? FileManager.default.contentsOfDirectory(atPath: resources.path)) ?? []).sorted()
        return [("en", "values")] + folders.compactMap { folder in
            let file = resources.appending(path: folder).appending(path: url.lastPathComponent)
            guard let language = language(of: folder), language != "en", FileManager.default.fileExists(atPath: file.path) else { return nil }
            return (language, folder)
        }
    }
}

private extension ByteReader {
    mutating func skipToTag() throws {
        let from = at
        while at < end, bytes[at] != UInt8(ascii: "<") { at += 1 }
        if at >= end { at = from; throw damaged }
    }
}
