import Foundation

/// Where everything is in an .xcstrings file, and how the file is written (indent, colons, line ends).
struct CatalogLayout: Sendable {
    private var root: JSONNode
    private var strings: [String: JSONNode]
    private var colon = " : "
    private var indent = "  "
    private var newline = "\n"
    private var escapesSlashes = false

    static func parse(_ bytes: [UInt8]) throws -> TextFile.Parsed {
        let root = try JSONScanner.parse(bytes)
        guard let strings = root["strings"], case .object = strings.kind else { throw TextFileError.notATranslationTable }
        let source = root["sourceLanguage"]?.string(in: bytes) ?? "en"
        var languages: Set<String> = []
        var entries: [TextEntry] = []
        // A key written twice (a merge can do it): the last one is the one apps read.
        let last = Dictionary(strings.members.map { ($0.key, $0.value) }, uniquingKeysWith: { _, second in second })
        for member in strings.members where !member.key.isEmpty && last[member.key]?.range == member.value.range {
            let node = member.value
            if let flag = node["shouldTranslate"], bytes[flag.range.lowerBound] == UInt8(ascii: "f") { continue }
            let comment = node["comment"]?.string(in: bytes)
            let isStale = node["extractionState"]?.string(in: bytes) == "stale"
            var forms: [[String]: TextEntry] = [:]
            var order: [[String]] = []
            var formsOf: [String: Set<[String]>] = [:]
            for language in node["localizations"]?.members ?? [] {
                languages.insert(language.key)
                walk(language.value, path: []) { path, unit in
                    if forms[path] == nil {
                        order.append(path)
                        forms[path] = TextEntry(key: member.key, variation: path, values: [:], states: [:], comment: comment, isStale: isStale, otherForms: [])
                    }
                    formsOf[language.key, default: []].insert(path)
                    forms[path]?.values[language.key] = unit["value"]?.string(in: bytes)
                    forms[path]?.states[language.key] = unit["state"]?.string(in: bytes)
                }
            }
            if order.isEmpty {
                order = [[]]
                forms[[]] = TextEntry(key: member.key, variation: [], values: [:], states: [:], comment: comment, isStale: isStale, otherForms: [])
            }
            for path in order {
                guard var entry = forms[path] else { continue }
                entry.otherForms = Set(formsOf.filter { !$0.value.contains(path) }.keys)
                entries.append(entry)
            }
        }
        languages.remove(source)
        var layout = CatalogLayout(root: root, strings: last)
        layout.readStyle(bytes)
        return .init(sourceLanguage: source, languages: [source] + languages.sorted(), entries: entries, layout: .catalog(layout))
    }

    private init(root: JSONNode, strings: [String: JSONNode]) {
        self.root = root
        self.strings = strings
    }

    /// Calls found for each stringUnit below a language, with the path that leads to it.
    private static func walk(_ node: JSONNode, path: [String], found: ([String], JSONNode) -> Void) {
        for member in node.members {
            if member.key == "stringUnit" {
                found(path, member.value)
            } else if case .object = member.value.kind {
                walk(member.value, path: path + [member.key], found: found)
            }
        }
    }

    private mutating func readStyle(_ bytes: [UInt8]) {
        guard let first = root.members.first else { return }
        colon = String(decoding: bytes[first.keyRange.upperBound..<first.value.range.lowerBound], as: UTF8.self)
        let lead = String(decoding: bytes[(root.range.lowerBound + 1)..<first.keyRange.lowerBound], as: UTF8.self)
        newline = lead.contains("\r\n") ? "\r\n" : lead.contains("\n") ? "\n" : ""
        indent = String(lead.drop { $0.isNewline })
        escapesSlashes = bytes.indices.dropLast().contains { bytes[$0] == UInt8(ascii: "\\") && bytes[$0 + 1] == UInt8(ascii: "/") }
    }

    func splices(for edit: TextEdit, in bytes: [UInt8]) throws -> [Splice] {
        guard var node = strings[edit.key] else { throw TextFileError.noSuchText(edit.key) }
        let path = ["localizations", edit.language] + edit.variation + ["stringUnit"]
        var depth = 2  // the root holds "strings", which holds this text
        for (step, name) in path.enumerated() {
            if let next = node[name] {
                node = next
                depth += 1
                continue
            }
            // A substitution needs more than its words (argNum, formatSpecifier): it can't be made here.
            if path[step...].contains("substitutions") || path[..<step].last == "substitutions" { throw TextFileError.unsupported(edit.key) }
            return [insert(name, value: unit(edit.value, state: edit.mark.state ?? "translated", below: path[(step + 1)...], depth: depth + 1), into: node, depth: depth)]
        }
        var splices: [Splice] = []
        if let value = node["value"] {
            // The same words may be written with other escapes: leave them.
            if value.string(in: bytes) != edit.value { splices.append(Splice(range: value.range, bytes: Array(text(edit.value).utf8))) }
        } else {
            splices.append(insert("value", value: text(edit.value), into: node, depth: depth))
        }
        if let state = node["state"], let name = edit.mark.state, state.string(in: bytes) != name {
            splices.append(Splice(range: state.range, bytes: Array("\"\(name)\"".utf8)))
        }
        return splices
    }

    private func text(_ value: String) -> String { JSONText.encode(value, escapesSlashes: escapesSlashes) }

    /// A stringUnit inside the objects of path, written as Xcode does.
    private func unit(_ value: String, state: String, below path: ArraySlice<String>, depth: Int) -> String {
        guard let name = path.first else {
            return object([("state", "\"\(state)\""), ("value", text(value))], depth: depth)
        }
        return object([(name, unit(value, state: state, below: path.dropFirst(), depth: depth + 1))], depth: depth)
    }

    private func object(_ members: [(String, String)], depth: Int) -> String {
        let inner = String(repeating: indent, count: depth + 1)
        let lines = members.map { inner + text($0.0) + colon + $0.1 }
        return "{" + newline + lines.joined(separator: "," + newline) + newline + String(repeating: indent, count: depth) + "}"
    }

    /// Adds a member in alphabetical order, as Xcode sorts them.
    private func insert(_ key: String, value: String, into node: JSONNode, depth: Int) -> Splice {
        let inner = String(repeating: indent, count: depth + 1)
        let member = text(key) + colon + value
        let members = node.members
        if members.isEmpty { return Splice(range: node.range, bytes: Array(object([(key, value)], depth: depth).utf8)) }
        if let next = members.first(where: { $0.key > key }) {
            let at = next.keyRange.lowerBound
            return Splice(range: at..<at, bytes: Array((member + "," + newline + inner).utf8))
        }
        let at = members[members.count - 1].value.range.upperBound
        return Splice(range: at..<at, bytes: Array(("," + newline + inner + member).utf8))
    }
}
