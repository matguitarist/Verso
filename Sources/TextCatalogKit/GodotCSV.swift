import Foundation

/// Where every cell of a Godot translation CSV is: keys in the first column, one language per column.
struct CSVLayout: Sendable {
    struct Cell: Sendable {
        let range: Range<Int>
        let isQuoted: Bool
        let text: String
    }

    private var rows: [String: [Cell]]
    private var columns: [String: Int]
    private var separator: UInt8

    /// True when the first line names a key column and at least one language.
    static func looksRight(_ bytes: [UInt8]) -> Bool {
        let end = bytes.firstIndex { $0 == 0x0A || $0 == 0x0D } ?? bytes.count
        guard end < 4096, let rows = try? read(Array(bytes[..<end]), separator: separator(of: bytes)), let header = rows.first else { return false }
        return ["key", "keys", "id"].contains(header[0].text.lowercased()) && !languages(in: header).isEmpty
    }

    static func parse(_ bytes: [UInt8]) throws -> TextFile.Parsed {
        let separator = separator(of: bytes)
        let table = try read(bytes, separator: separator)
        guard let header = table.first else { throw TextFileError.notATranslationTable }
        let columns = languages(in: header)
        guard let first = columns.first else { throw TextFileError.notATranslationTable }
        let source = columns.first { $0.name == "en" || $0.name.hasPrefix("en_") || $0.name.hasPrefix("en-") } ?? first
        let note = header.firstIndex { ["_comment", "_comments", "_note", "_notes"].contains($0.text.lowercased()) }
        var rows: [String: [Cell]] = [:]
        var entries: [TextEntry] = []
        for row in table.dropFirst() {
            let key = row[0].text
            guard !key.isEmpty, rows[key] == nil else { continue }
            rows[key] = row
            var values: [String: String] = [:]
            for column in columns where column.index < row.count && !row[column.index].text.isEmpty {
                values[column.name] = row[column.index].text
            }
            let comment = note.flatMap { $0 < row.count && !row[$0].text.isEmpty ? row[$0].text : nil }
            entries.append(TextEntry(key: key, variation: [], values: values, states: [:], comment: comment, isStale: false, otherForms: []))
        }
        let layout = CSVLayout(rows: rows, columns: Dictionary(columns.map { ($0.name, $0.index) }, uniquingKeysWith: { first, _ in first }), separator: separator)
        return .init(sourceLanguage: source.name, languages: [source.name] + columns.map(\.name).filter { $0 != source.name },
                     entries: entries, layout: .csv(layout))
    }

    func splices(for edit: TextEdit, in bytes: [UInt8]) throws -> [Splice] {
        guard let row = rows[edit.key] else { throw TextFileError.noSuchText(edit.key) }
        guard let column = columns[edit.language] else { throw TextFileError.unsupported(edit.key) }
        if column < row.count {
            return [Splice(range: row[column].range, bytes: cell(edit.value, quoted: row[column].isQuoted))]
        }
        // A short row: the separators it left out, then the text.
        let end = row[row.count - 1].range.upperBound
        return [Splice(range: end..<end, bytes: Array(repeating: separator, count: column - row.count + 1) + cell(edit.value, quoted: false))]
    }

    private func cell(_ text: String, quoted: Bool) -> [UInt8] {
        let needsQuotes = text.utf8.contains { $0 == separator || $0 == 0x22 || $0 == 0x0A || $0 == 0x0D }
        guard quoted || needsQuotes else { return Array(text.utf8) }
        return Array(("\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"").utf8)
    }

    private static func separator(of bytes: [UInt8]) -> UInt8 {
        let line = bytes.prefix { $0 != 0x0A }
        let choices: [UInt8] = [UInt8(ascii: ","), UInt8(ascii: ";"), UInt8(ascii: "\t")]
        return choices.max { a, b in line.count { $0 == a } < line.count { $0 == b } } ?? choices[0]
    }

    private static func languages(in header: [Cell]) -> [(name: String, index: Int)] {
        header.enumerated().dropFirst().compactMap { index, cell in
            let parts = cell.text.split(whereSeparator: { $0 == "_" || $0 == "-" })
            guard let code = parts.first, (2...3).contains(code.count), !cell.text.hasPrefix("_"),
                  code.allSatisfy({ $0.isASCII && $0.isLowercase }), parts.dropFirst().allSatisfy({ (2...8).contains($0.count) }) else { return nil }
            return (cell.text, index)
        }
    }

    private static func read(_ bytes: [UInt8], separator: UInt8) throws -> [[Cell]] {
        var rows: [[Cell]] = []
        var row: [Cell] = []
        var at = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        var line = 1
        while at < bytes.count {
            let start = at
            if bytes[at] == 0x22 {
                var text: [UInt8] = []
                let opened = line
                at += 1
                while true {
                    guard at < bytes.count else { throw TextFileError.unreadable(line: opened) }
                    if bytes[at] == 0x22 {
                        guard at + 1 < bytes.count, bytes[at + 1] == 0x22 else { at += 1; break }
                        at += 1
                    }
                    if bytes[at] == 0x0A { line += 1 }
                    text.append(bytes[at])
                    at += 1
                }
                guard at == bytes.count || bytes[at] == separator || bytes[at] == 0x0A || bytes[at] == 0x0D else { throw TextFileError.unreadable(line: line) }
                row.append(Cell(range: start..<at, isQuoted: true, text: String(decoding: text, as: UTF8.self)))
            } else {
                while at < bytes.count, bytes[at] != separator, bytes[at] != 0x0A, bytes[at] != 0x0D { at += 1 }
                row.append(Cell(range: start..<at, isQuoted: false, text: String(decoding: bytes[start..<at], as: UTF8.self)))
            }
            if at < bytes.count, bytes[at] == separator {
                at += 1
                // A separator at the very end leaves one more, empty cell.
                if at == bytes.count { row.append(Cell(range: at..<at, isQuoted: false, text: "")) }
                else if bytes[at] == 0x0A || bytes[at] == 0x0D { row.append(Cell(range: at..<at, isQuoted: false, text: "")) }
                else { continue }
            }
            if at < bytes.count, bytes[at] == 0x0D { at += 1 }
            if at < bytes.count, bytes[at] == 0x0A { at += 1; line += 1 }
            rows.append(row)
            row = []
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }
}
