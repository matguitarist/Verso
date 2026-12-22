import Foundation

public enum TextFileError: Error, Equatable, LocalizedError {
    case unreadable(line: Int)
    case notText
    case notATranslationTable
    case noSuchText(String)
    case unsupported(String)
    case badTags

    public var errorDescription: String? {
        switch self {
        case .unreadable(let line): String(localized: "The file is damaged near line \(line).")
        case .notText: String(localized: "The file isn’t UTF-8 text.")
        case .notATranslationTable: String(localized: "The file has no column for a language.")
        case .noSuchText(let key): String(localized: "“\(key)” is no longer in the file.")
        case .unsupported(let key): String(localized: "“\(key)” has a form Verso can’t add yet. Add it in the file first.")
        case .badTags: String(localized: "A tag in this text isn’t closed, or isn’t one.")
        }
    }
}

/// One text of a file in every language it has.
public struct TextEntry: Sendable, Equatable {
    public let key: String
    /// The path to a plural or device form inside a String Catalog: ["variations", "plural", "one"]. Empty for a plain text.
    public let variation: [String]
    public var values: [String: String]
    /// A String Catalog's own words: "translated", "needs_review", "new".
    public var states: [String: String]
    public var comment: String?
    public var isStale: Bool
    /// Languages that have this text in another form, so this form isn't missing there.
    public var otherForms: Set<String>

    /// "one", "other", "iphone.one".
    public var variationName: String {
        variation.enumerated().filter { !["variations", "plural", "device", "substitutions", "array"].contains($0.element) }
            .map(\.element).joined(separator: ".")
    }

    public var isPlural: Bool { variation.contains("plural") }
}

/// Replaces a range of bytes.
public struct Splice: Sendable, Equatable {
    public let range: Range<Int>
    public let bytes: [UInt8]
}

public struct TextEdit: Sendable, Equatable {
    /// What a String Catalog says of the text after the edit; a CSV has no such state.
    public enum Mark: Sendable {
        /// A person chose this text: "translated".
        case reviewed
        /// A person has yet to read it closely: "needs_review".
        case toReview
        /// The state it had.
        case unchanged

        var state: String? {
            switch self {
            case .reviewed: "translated"
            case .toReview: "needs_review"
            case .unchanged: nil
            }
        }
    }

    public let key: String
    public let variation: [String]
    public let language: String
    public let value: String
    public let mark: Mark

    public init(key: String, variation: [String] = [], language: String, value: String, mark: Mark = .reviewed) {
        self.key = key
        self.variation = variation
        self.language = language
        self.value = value
        self.mark = mark
    }
}

/// Finds the bytes to change for an edit, in one kind of file.
protocol FileLayout: Sendable {
    func splices(for edit: TextEdit, in bytes: [UInt8]) throws -> [Splice]
}

/// A file of texts: a String Catalog, a Godot CSV or .tres, C# tables, or Android's strings.xml with one file per language. An edit changes the bytes of that text and no others.
public struct TextFile: Sendable {
    public enum Format: Sendable { case stringCatalog, godotCSV, android, cSharp, godotResource }

    /// One of the files that are read as one (Android): its language, its folder and how many of the bytes are its own.
    public struct Part: Sendable, Equatable {
        public let language: String
        public let folder: String
        public internal(set) var count: Int
    }

    struct ID: Hashable, Sendable {
        let key: String
        let variation: [String]
    }

    public let format: Format
    /// The bytes of the file, or of its parts one after the other.
    public private(set) var bytes: [UInt8]
    /// Empty when the texts are in one file.
    public private(set) var parts: [Part]
    public private(set) var sourceLanguage: String
    /// Every language in the file, the source first.
    public private(set) var languages: [String]
    public private(set) var entries: [TextEntry]
    private var index: [ID: Int]
    private var layout: any FileLayout

    struct Parsed {
        var sourceLanguage: String
        var languages: [String]
        var entries: [TextEntry]
        var layout: any FileLayout
    }

    public init(format: Format, bytes: [UInt8], parts: [Part] = []) throws {
        guard String(validating: bytes, as: UTF8.self) != nil else { throw TextFileError.notText }
        let parsed = switch format {
        case .stringCatalog: try CatalogLayout.parse(bytes)
        case .godotCSV: try CSVLayout.parse(bytes)
        case .android: try AndroidLayout.parse(bytes, parts: parts)
        case .cSharp: try CSharpLayout.parse(bytes)
        case .godotResource: try GodotResourceLayout.parse(bytes)
        }
        self.format = format
        self.parts = parts
        self.bytes = bytes
        sourceLanguage = parsed.sourceLanguage
        languages = parsed.languages
        entries = parsed.entries
        layout = parsed.layout
        index = Dictionary(parsed.entries.enumerated().map { (ID(key: $1.key, variation: $1.variation), $0) }, uniquingKeysWith: { first, _ in first })
    }

    public init(contentsOf url: URL) throws {
        let format: Format = switch url.pathExtension.lowercased() {
        case "csv": .godotCSV
        case "xml": .android
        case "cs": .cSharp
        case "tres": .godotResource
        default: .stringCatalog
        }
        guard format == .android else {
            try self.init(format: format, bytes: [UInt8](Data(contentsOf: url)))
            return
        }
        var bytes: [UInt8] = [], parts: [Part] = []
        for file in AndroidLayout.files(for: url) {
            let data = try Data(contentsOf: Self.url(url, folder: file.folder))
            // Each on its own: two halves of a damaged pair could make a good whole.
            guard String(validating: data, as: UTF8.self) != nil else { throw TextFileError.notText }
            bytes += data
            parts.append(Part(language: file.language, folder: file.folder, count: data.count))
        }
        try self.init(format: format, bytes: bytes, parts: parts)
    }

    private static func url(_ url: URL, folder: String) -> URL {
        url.deletingLastPathComponent().deletingLastPathComponent().appending(path: folder).appending(path: url.lastPathComponent)
    }

    /// The files behind the texts, for a file read at url.
    public func urls(at url: URL) -> [URL] { parts.isEmpty ? [url] : parts.map { Self.url(url, folder: $0.folder) } }

    /// What the disk holds now, read as this file is.
    public func bytesOnDisk(at url: URL) throws -> [UInt8] { try urls(at: url).flatMap { try [UInt8](Data(contentsOf: $0)) } }

    /// The file that holds a language.
    public func url(at url: URL, language: String) -> URL {
        parts.first { $0.language == language }.map { Self.url(url, folder: $0.folder) } ?? url
    }

    /// Writes the file; of several, only those that differ from the disk. Through a link, the file it leads to is replaced, not the link.
    public func write(to url: URL) throws {
        var start = 0
        for (index, target) in urls(at: url).enumerated() {
            let end = parts.isEmpty ? bytes.count : start + parts[index].count
            let data = Data(bytes[start..<end])
            start = end
            if !parts.isEmpty, (try? Data(contentsOf: target)) == data { continue }
            try data.write(to: target.resolvingSymlinksInPath(), options: .atomic)
        }
    }

    /// Whether a translation into this language can be saved here: some files need their column, table or folder first.
    public func takes(_ language: String) -> Bool {
        languages.contains(language) || format == .stringCatalog || (format == .godotResource && GodotResourceLayout.languages.values.contains(language))
    }

    public func entry(key: String, variation: [String] = []) -> TextEntry? {
        index[ID(key: key, variation: variation)].map { entries[$0] }
    }

    /// The English (source) text: its own value, the plain form for a plural, or the key itself.
    public func source(of entry: TextEntry) -> String {
        if let value = entry.values[sourceLanguage] { return value }
        if format == .android, entry.isPlural { return self.entry(key: entry.key, variation: ["plural", "other"])?.values[sourceLanguage] ?? "" }
        guard format == .stringCatalog else { return "" }
        return self.entry(key: entry.key)?.values[sourceLanguage] ?? entry.key
    }

    /// Makes the edits and returns what undoes them. The file is unchanged when it throws.
    @discardableResult
    public mutating func apply(_ edits: [TextEdit]) throws -> [[Splice]] {
        // Two forms of one text may both need the same new object: the second waits until the first is in.
        var rounds: [[TextEdit]] = []
        var seen: [String: Int] = [:]
        for edit in edits {
            // Two new lines after the last one of a C# table would both add its missing comma: one at a time.
            let isNewLine = format == .cSharp && entry(key: edit.key)?.values[edit.language] == nil
            let group = isNewLine ? "" : edit.key
            let round = seen[group, default: 0]
            seen[group] = round + 1
            if round == rounds.count { rounds.append([]) }
            rounds[round].append(edit)
        }
        var copy = self
        var undo: [[Splice]] = []
        for round in rounds {
            let splices = try round.flatMap { try copy.layout.splices(for: $0, in: copy.bytes) }
            undo.append(try copy.splice(splices))
            // What is read back must be what was asked for.
            for edit in round where (copy.entry(key: edit.key, variation: edit.variation)?.values[edit.language] ?? "") != edit.value {
                throw TextFileError.unsupported(edit.key)
            }
        }
        self = copy
        return undo.reversed()
    }

    /// Puts back what apply returned, and returns what makes the edits again.
    @discardableResult
    public mutating func undo(_ steps: [[Splice]]) throws -> [[Splice]] {
        var copy = self
        var redo: [[Splice]] = []
        for step in steps { redo.append(try copy.splice(step)) }
        self = copy
        return redo.reversed()
    }

    /// Replaces ranges of bytes, all counted before any change, and returns what undoes it.
    private mutating func splice(_ splices: [Splice]) throws -> [Splice] {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count + splices.reduce(0) { $0 + $1.bytes.count })
        var inverse: [Splice] = []
        var parts = parts
        var at = 0
        for splice in splices.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            precondition(splice.range.lowerBound >= at, "overlapping edits")
            out += bytes[at..<splice.range.lowerBound]
            inverse.append(Splice(range: out.count..<(out.count + splice.bytes.count), bytes: Array(bytes[splice.range])))
            out += splice.bytes
            at = splice.range.upperBound
            var end = 0
            for index in parts.indices {
                end += self.parts[index].count
                if splice.range.lowerBound < end || index == parts.count - 1 {
                    parts[index].count += splice.bytes.count - splice.range.count
                    break
                }
            }
        }
        out += bytes[at...]
        // Read again before anything is kept: an edit that would damage the file never reaches it.
        self = try TextFile(format: format, bytes: out, parts: parts)
        return inverse
    }
}
