import Foundation

/// A word that must always be translated the same way, or never.
public struct Term: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var english: String
    /// The translation to use. Several that are all right are separated by commas, the preferred one first.
    public var translation: String
    public var language: String
    public var note: String
    /// A name to leave in English.
    public var staysEnglish: Bool
    /// The folder of the one project it is for; nil for all.
    public var project: String?

    public init(id: UUID = UUID(), english: String, translation: String = "", language: String, note: String = "", staysEnglish: Bool = false, project: String? = nil) {
        self.id = id
        self.english = english
        self.translation = translation
        self.language = language
        self.note = note
        self.staysEnglish = staysEnglish
        self.project = project
    }

    public var forms: [String] {
        staysEnglish ? [english] : translation.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// The terms for one language, ready to look for in many texts.
public struct TermBook: Sendable {
    private struct Entry: Sendable {
        let term: Term
        let english: [String]
        let forms: [[String]]
    }

    private let entries: [Entry]
    public var isEmpty: Bool { entries.isEmpty }

    public init(_ terms: [Term], language: String) {
        entries = terms.compactMap { term in
            let english = Self.words(term.english, keepsCase: term.staysEnglish)
            let forms = term.forms.map { Self.words($0, keepsCase: term.staysEnglish) }.filter { !$0.isEmpty }
            guard term.language == language, !english.isEmpty, !forms.isEmpty else { return nil }
            return Entry(term: term, english: english, forms: forms)
        }
    }

    /// The terms an English text uses. A project's own term replaces the one for all projects.
    public func used(in english: String, project: String) -> [Term] { find(in: english, project: project).map(\.term) }

    /// The terms of the English that its translation doesn't use.
    public func missed(english: String, translation: String, project: String) -> [Term] {
        let found = find(in: english, project: project)
        guard !found.isEmpty else { return [] }
        let exact = Self.words(translation, keepsCase: true)
        let folded = Self.words(translation, keepsCase: false)
        return found.filter { entry in
            !entry.forms.contains { form in
                entry.term.staysEnglish ? Self.contains(exact, form, where: ==) : Self.contains(folded, form, where: Self.isForm)
            }
        }.map(\.term)
    }

    private func find(in english: String, project: String) -> [Entry] {
        guard !entries.isEmpty else { return [] }
        let exact = Self.words(english, keepsCase: true)
        let folded = exact.map(Self.fold)
        let found = entries.filter { entry in
            guard entry.term.project == nil || entry.term.project == project else { return false }
            if entry.term.staysEnglish { return Self.contains(exact, entry.english, where: ==) }
            return Self.contains(folded, entry.english) { $0 == $1 || $0 == $1 + "s" || $0 == $1 + "es" }
        }
        let own = Set(found.filter { $0.term.project != nil }.map(\.english))
        return found.filter { $0.term.project != nil || !own.contains($0.english) }
    }

    /// Whether word is a form of the wanted one: "cales" for "cale", "enregistrez" for "enregistrer", "chevaux" for "cheval".
    static func isForm(_ word: String, of wanted: String) -> Bool {
        let stem = wanted.count > 4 ? String(wanted.dropLast(2)) : wanted
        return word.hasPrefix(stem) && word.count <= wanted.count + 2
    }

    private static func contains(_ words: [String], _ wanted: [String], where matches: (String, String) -> Bool) -> Bool {
        guard words.count >= wanted.count else { return false }
        return (0...(words.count - wanted.count)).contains { start in wanted.indices.allSatisfy { matches(words[start + $0], wanted[$0]) } }
    }

    private static func words(_ text: String, keepsCase: Bool) -> [String] {
        let words = Replacement.withoutPlaceholders(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return keepsCase ? words : words.map(fold)
    }

    static func fold(_ word: String) -> String { word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
}

/// The words of every translation, to finish the one being typed.
public struct WordList: Sendable {
    public static let shortest = 3

    /// By their first letters, without case or accents: each word and how often it is used.
    private var words: [String: [String: Int]] = [:]

    public init(_ texts: some Sequence<String> = []) {
        var counts: [String: Int] = [:]
        for text in texts { for word in Self.split(text) { counts[word, default: 0] += 1 } }
        for (word, count) in counts { add(word, count) }
    }

    public mutating func learn(_ text: String) { for word in Self.split(text) { add(word, 1) } }

    private mutating func add(_ word: String, _ count: Int) {
        words[String(TermBook.fold(word).prefix(Self.shortest)), default: [:]][word, default: 0] += count
    }

    private static func split(_ text: String) -> [String] {
        Replacement.withoutPlaceholders(text).lowercased().split { !$0.isLetter }.filter { $0.count > shortest + 1 }.map(String.init)
    }

    /// Words that begin as typed: the terms' first, then the most used. A capital typed stays one.
    public func completions(for typed: String, terms: [String] = [], limit: Int = 4) -> [String] {
        let start = TermBook.fold(typed)
        guard start.count >= Self.shortest else { return [] }
        func fits(_ word: String) -> Bool { word.count > typed.count && TermBook.fold(word).hasPrefix(start) }
        let known = (words[String(start.prefix(Self.shortest))] ?? [:]).filter { fits($0.key) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        var found: [String] = []
        for word in terms.filter(fits) + known where found.count < limit && !found.contains(where: { $0.lowercased() == word.lowercased() }) { found.append(word) }
        guard typed.first?.isUppercase == true else { return found }
        return found.map { $0.prefix(1).uppercased() + $0.dropFirst() }
    }
}
