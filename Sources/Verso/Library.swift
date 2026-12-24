import CryptoKit
import Foundation
import TextCatalogKit

/// One text of one file, the same after a reload.
nonisolated struct TextID: Hashable, Sendable {
    let file: String
    let key: String
    let variation: [String]

    var memoryID: String { ([file, key] + variation).joined(separator: "\u{0}") }
}

nonisolated struct Project: Codable, Hashable, Identifiable, Sendable {
    let path: String
    var id: String { path }
    var name: String { URL(filePath: path).lastPathComponent }
    var url: URL { URL(filePath: path, directoryHint: .isDirectory) }
}

nonisolated struct Problems: OptionSet, Hashable, Sendable {
    let rawValue: Int
    static let missing = Problems(rawValue: 1)
    static let review = Problems(rawValue: 2)
    static let punctuation = Problems(rawValue: 4)
    static let placeholders = Problems(rawValue: 8)
    static let versions = Problems(rawValue: 16)
    static let terms = Problems(rawValue: 32)
}

/// A line of the list: one text, its translation, and what is wrong with it.
nonisolated struct TextRow: Identifiable, Sendable {
    let id: TextID
    let project: Project
    let english: String
    var value: String
    let comment: String?
    let isPlural: Bool
    let variationName: String
    /// The script that writes the file, when one does: the text can't be edited here.
    let generator: String?
    var problems: Problems = []
    var punctuation: Set<FrenchPunctuation.Issue> = []
    var fixed: String?
    var lost: [String] = []
    var extra: [String] = []
    var missedTerms: [Term] = []
    /// A person read this translation and ticked it.
    var isVerified = false
    private var searched: [UInt8] = []

    var isReadOnly: Bool { generator != nil }
    /// "%@" with no translation: there is nothing to translate, nor to verify.
    var needsNothing: Bool { value.isEmpty && !problems.contains(.missing) }

    init?(entry: TextEntry, in record: FileRecord, language: String) {
        // This language has the text in another form (a plural): that form has its own line.
        if entry.values[language] == nil, entry.otherForms.contains(language) { return nil }
        id = TextID(file: record.path, key: entry.key, variation: entry.variation)
        project = record.project
        english = record.file.source(of: entry)
        value = entry.values[language] ?? ""
        comment = entry.comment
        isPlural = entry.isPlural
        variationName = entry.variationName
        generator = record.generator
        let state = entry.states[language]
        if value.isEmpty {
            if Self.hasWords(english) { problems.insert(.missing) }
        } else {
            if state == "needs_review" || state == "new" { problems.insert(.review) }
            if FrenchPunctuation.applies(to: language) {
                let result = FrenchPunctuation.check(value)
                if !result.issues.isEmpty {
                    problems.insert(.punctuation)
                    punctuation = result.issues
                    fixed = result.fixed
                }
            }
            if let difference = Placeholders.difference(source: english, translation: value, isPlural: isPlural) {
                problems.insert(.placeholders)
                lost = difference.missing
                extra = difference.extra
            }
        }
        searched = Array(Self.folded(id.key + "\n" + english + "\n" + value).utf8)
    }

    /// "%@" or "—" alone needs no translation.
    private static func hasWords(_ text: String) -> Bool {
        guard text.utf8.contains(where: { $0 == UInt8(ascii: "%") || $0 == UInt8(ascii: "{") }) else { return text.contains(where: \.isLetter) }
        return Replacement.withoutPlaceholders(text).contains(where: \.isLetter)
    }

    /// Case, accents, no-break spaces and curly apostrophes don't matter in a search.
    static func folded(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return String(String.UnicodeScalarView(plain.unicodeScalars.map { $0 == "\u{A0}" || $0 == "\u{202F}" ? " " : $0 == "’" ? "'" : $0 }))
    }

    func matches(_ query: [UInt8]) -> Bool {
        searched.withUnsafeBytes { all in query.withUnsafeBytes { memmem(all.baseAddress!, all.count, $0.baseAddress!, $0.count) != nil } }
    }
}

nonisolated struct FileRecord: Sendable {
    let path: String
    let project: Project
    let generator: String?
    var file: TextFile
    var modified: Date?

    var url: URL { URL(filePath: path) }
    /// "Localization/Localizable.xcstrings"
    var shortPath: String { short(path) }
    /// The same for the file that holds a language: "app/src/main/res/values-fr/strings.xml"
    func shortPath(of language: String) -> String { short(file.url(at: url, language: language).path) }

    private func short(_ path: String) -> String { path.hasPrefix(project.path + "/") ? String(path.dropFirst(project.path.count + 1)) : path }

    /// The latest date of its files.
    var modifiedOnDisk: Date? {
        file.urls(at: url).compactMap { (try? FileManager.default.attributesOfItem(atPath: $0.resolvingSymlinksInPath().path))?[.modificationDate] as? Date }.max()
    }

    func rows(_ language: String) -> [TextRow] {
        // Every file needs French; another language only counts where the file has begun it.
        guard language != file.sourceLanguage, file.languages.contains(language) || (language == Library.mainLanguage && file.takes(language)) else { return [] }
        return file.entries.compactMap { TextRow(entry: $0, in: self, language: language) }
    }
}

/// Every project's texts, read off the main thread.
nonisolated struct Library: Sendable {
    static let mainLanguage = "fr"

    struct Failure: Sendable {
        let path: String
        let reason: String
    }

    var records: [String: FileRecord] = [:]
    var failures: [Failure] = []
    private(set) var rows: [TextRow] = []
    private(set) var index: [TextID: Int] = [:]
    private var byEnglish: [String: [Int]] = [:]
    private(set) var memory = TranslationMemory()
    private(set) var language = mainLanguage
    var accepted: Set<String> = []
    private(set) var terms: [Term] = []
    var acceptedTerms: Set<String> = []
    /// The fingerprints of the lines a person verified.
    private(set) var verified: Set<String> = []
    /// The terms of the language shown.
    private(set) var book = TermBook([], language: mainLanguage)
    private(set) var words = WordList()

    /// Languages to translate into, French first.
    var languages: [String] {
        let all = records.values.reduce(into: Set<String>()) { $0.formUnion($1.file.languages.filter { $0 != "en" }) }
        return [Self.mainLanguage] + all.subtracting([Self.mainLanguage]).sorted()
    }

    /// progress is told how many projects are read, after each one.
    @concurrent static func load(_ projects: [Project], saved: SavedState, progress: @MainActor @Sendable (Int) -> Void = { _ in }) async -> Library {
        var library = Library()
        library.language = saved.language
        library.accepted = saved.accepted
        library.terms = saved.terms ?? []
        library.acceptedTerms = saved.acceptedTerms ?? []
        library.verified = saved.verified ?? []
        await withTaskGroup(of: ([FileRecord], [Failure]).self) { group in
            for project in projects { group.addTask { read(project) } }
            var finished = 0
            for await (records, failures) in group {
                for record in records { library.records[record.path] = record }
                library.failures += failures
                finished += 1
                await progress(finished)
            }
        }
        library.rebuild()
        return library
    }

    static func read(_ project: Project) -> ([FileRecord], [Failure]) {
        guard FileManager.default.fileExists(atPath: project.path) else {
            return ([], [Failure(path: project.path, reason: String(localized: "The folder isn’t there any more."))])
        }
        var records: [FileRecord] = [], failures: [Failure] = []
        for found in ProjectScanner.files(in: project.url) {
            do {
                var record = FileRecord(path: found.url.path, project: project, generator: found.generator, file: try TextFile(contentsOf: found.url), modified: nil)
                record.modified = record.modifiedOnDisk
                records.append(record)
            } catch {
                failures.append(Failure(path: found.url.path, reason: error.localizedDescription))
            }
        }
        return (records, failures)
    }

    /// Makes every line again: after a load, a change of language, or a file that changed on disk.
    mutating func rebuild(language: String? = nil) {
        if let language { self.language = language }
        let sorted = records.values.sorted { ($0.project.name.lowercased(), $0.path) < ($1.project.name.lowercased(), $1.path) }
        rows = sorted.flatMap { $0.rows(self.language) }
        index = Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        byEnglish = Dictionary(grouping: rows.indices, by: { rows[$0].english })
        memory = TranslationMemory()
        for row in rows { remember(row) }
        for english in byEnglish.keys { markVersions(of: english) }
        words = WordList(rows.lazy.map(\.value))
        book = TermBook(terms, language: self.language)
        markTerms()
        for at in rows.indices { markVerified(at) }
    }

    /// Says which line, with which English and translation: when one of them changes, the line is no longer verified.
    /// It holds the project's name, not its folder, so a project can move.
    func fingerprint(_ row: TextRow) -> String {
        let file = records[row.id.file]?.shortPath ?? row.id.file
        let parts = [row.project.name, file, row.id.key] + row.id.variation + [language, row.english, row.value]
        return Data(SHA256.hash(data: Data(parts.joined(separator: "\u{0}").utf8)).prefix(12)).base64EncodedString()
    }

    mutating func setVerified(_ prints: Set<String>, _ isOn: Bool, of ids: [TextID]) {
        if isOn { verified.formUnion(prints) } else { verified.subtract(prints) }
        for id in ids { if let at = index[id] { markVerified(at) } }
    }

    /// A text its catalog marks to review waits for that first.
    private mutating func markVerified(_ at: Int) {
        let row = rows[at]
        rows[at].isVerified = !verified.isEmpty && !row.value.isEmpty && !row.problems.contains(.review) && verified.contains(fingerprint(row))
    }

    mutating func setTerms(_ terms: [Term]) {
        self.terms = terms
        book = TermBook(terms, language: language)
        markTerms()
    }

    /// Looks for the terms again in every text.
    mutating func markTerms() { for at in rows.indices { markTerms(at) } }

    private mutating func markTerms(_ at: Int) {
        let row = rows[at]
        let missed = book.isEmpty || row.value.isEmpty || acceptedTerms.contains(row.english) ? []
            : book.missed(english: row.english, translation: row.value, project: row.project.path)
        if missed.isEmpty, row.missedTerms.isEmpty { return }
        rows[at].missedTerms = missed
        if missed.isEmpty { rows[at].problems.remove(.terms) } else { rows[at].problems.insert(.terms) }
    }

    /// Reads the texts again after an edit; the list keeps its order.
    mutating func refresh(_ ids: [TextID]) {
        for id in ids {
            guard let at = index[id], let record = records[id.file], let entry = record.file.entry(key: id.key, variation: id.variation),
                  let row = TextRow(entry: entry, in: record, language: language) else { continue }
            rows[at] = row
            markTerms(at)
            markVerified(at)
            words.learn(row.value)
            remember(row)
            markVersions(of: row.english)
        }
    }

    private mutating func remember(_ row: TextRow) {
        memory.set(id: row.id.memoryID, english: row.english, translation: row.value.isEmpty ? nil : row.value, project: row.project.name)
    }

    mutating func markVersions(of english: String) {
        let differ = !accepted.contains(english) && memory.versions(of: english) > 1
        for at in byEnglish[english] ?? [] {
            if differ, !rows[at].value.isEmpty { rows[at].problems.insert(.versions) } else { rows[at].problems.remove(.versions) }
        }
    }

    func row(_ id: TextID) -> TextRow? { index[id].map { rows[$0] } }
}
