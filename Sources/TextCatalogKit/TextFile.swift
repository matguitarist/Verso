import Foundation

public enum TextFileError: Error, Equatable, LocalizedError {
    case unreadable(line: Int)
    case notText
    case notATranslationTable
    case noSuchText(String)
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let line): String(localized: "The file is damaged near line \(line).")
        case .notText: String(localized: "The file isn’t UTF-8 text.")
        case .notATranslationTable: String(localized: "The file has no column for a language.")
        case .noSuchText(let key): String(localized: "“\(key)” is no longer in the file.")
        case .unsupported(let key): String(localized: "“\(key)” has a form Verso can’t add yet. Add it in Xcode first.")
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
        variation.enumerated().filter { !["variations", "plural", "device", "substitutions"].contains($0.element) }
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

/// A file of texts: an Apple String Catalog or a Godot translation CSV. An edit changes the bytes of that text and no others.
public struct TextFile: Sendable {
    public enum Format: Sendable { case stringCatalog, godotCSV }

    struct ID: Hashable, Sendable {
        let key: String
        let variation: [String]
    }

    public let format: Format
    public private(set) var bytes: [UInt8]
    public private(set) var sourceLanguage: String
    /// Every language in the file, the source first.
    public private(set) var languages: [String]
    public private(set) var entries: [TextEntry]
    private var index: [ID: Int]
    private var layout: Layout

    enum Layout: Sendable {
        case catalog(CatalogLayout)
        case csv(CSVLayout)
    }

    struct Parsed {
        var sourceLanguage: String
        var languages: [String]
        var entries: [TextEntry]
        var layout: Layout
    }

    public init(format: Format, bytes: [UInt8]) throws {
        guard String(validating: bytes, as: UTF8.self) != nil else { throw TextFileError.notText }
        let parsed = switch format {
        case .stringCatalog: try CatalogLayout.parse(bytes)
        case .godotCSV: try CSVLayout.parse(bytes)
        }
        self.format = format
        self.bytes = bytes
        sourceLanguage = parsed.sourceLanguage
        languages = parsed.languages
        entries = parsed.entries
        layout = parsed.layout
        index = Dictionary(parsed.entries.enumerated().map { (ID(key: $1.key, variation: $1.variation), $0) }, uniquingKeysWith: { first, _ in first })
    }

    public init(contentsOf url: URL) throws {
        let format: Format = url.pathExtension.lowercased() == "csv" ? .godotCSV : .stringCatalog
        try self.init(format: format, bytes: [UInt8](Data(contentsOf: url)))
    }

    public func entry(key: String, variation: [String] = []) -> TextEntry? {
        index[ID(key: key, variation: variation)].map { entries[$0] }
    }

    /// The English (source) text: its own value, the plain form for a plural, or the key itself.
    public func source(of entry: TextEntry) -> String {
        if let value = entry.values[sourceLanguage] { return value }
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
            let round = seen[edit.key, default: 0]
            seen[edit.key] = round + 1
            if round == rounds.count { rounds.append([]) }
            rounds[round].append(edit)
        }
        var copy = self
        var undo: [[Splice]] = []
        for round in rounds {
            let splices = try round.flatMap { edit in
                switch copy.layout {
                case .catalog(let layout): try layout.splices(for: edit, in: copy.bytes)
                case .csv(let layout): try layout.splices(for: edit, in: copy.bytes)
                }
            }
            undo.append(try copy.splice(splices))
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
        var at = 0
        for splice in splices.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            precondition(splice.range.lowerBound >= at, "overlapping edits")
            out += bytes[at..<splice.range.lowerBound]
            inverse.append(Splice(range: out.count..<(out.count + splice.bytes.count), bytes: Array(bytes[splice.range])))
            out += splice.bytes
            at = splice.range.upperBound
        }
        out += bytes[at...]
        // Read again before anything is kept: an edit that would damage the file never reaches it.
        self = try TextFile(format: format, bytes: out)
        return inverse
    }
}
