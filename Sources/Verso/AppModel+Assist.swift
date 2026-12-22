import Foundation
import TextCatalogKit

/// Terms, words while typing, and what is asked of Claude.
extension AppModel {
    // MARK: Terms

    var terms: [Term] { library.terms.filter { $0.language == language }.sorted { $0.english.localizedStandardCompare($1.english) == .orderedAscending } }

    func newTerm() {
        // A short text is likely the word itself.
        let english = current.map(\.english).flatMap { $0.split(separator: " ").count <= 2 && !$0.contains("%") ? $0 : nil } ?? ""
        termToEdit = Term(english: english, translation: english.isEmpty ? "" : draft, language: language)
    }

    func keep(_ term: Term) {
        setTerms(library.terms.filter { $0.id != term.id } + [term])
    }

    func removeTerms(_ ids: Set<Term.ID>) {
        setTerms(library.terms.filter { !ids.contains($0.id) })
    }

    private func setTerms(_ terms: [Term]) {
        changeTerms(terms)
        // The filter goes away with the last term.
        if filter == .terms, self.terms.isEmpty { filter = .all } else { refilter() }
    }

    func projectName(_ path: String?) -> String {
        guard let path else { return String(localized: "All Projects") }
        return projects.first { $0.path == path }?.name ?? URL(filePath: path).lastPathComponent
    }

    // MARK: Words while typing

    /// The letters just before the insertion point, as they are typed.
    func complete(_ typed: String) {
        let words = typed.count < WordList.shortest ? [] : library.words.completions(for: typed, terms: terms.filter { !$0.staysEnglish }.flatMap(\.forms))
        setCompletions(words)
    }

    // MARK: Claude

    /// French reasons for a person who reads the app in French.
    private var reader: String { Locale.app.language.languageCode?.identifier == "fr" ? "French" : "English" }

    func context(for rows: [TextRow]) -> Claude.Context {
        var used: [Term] = []
        for row in rows { for term in library.book.used(in: row.english, project: row.project.path) where !used.contains(term) { used.append(term) } }
        let tones = Set(rows.map { tone(of: $0.project) })
        let name = Locale(identifier: "en").localizedString(forIdentifier: language) ?? language
        return Claude.Context(language: name, reader: reader, tone: tones.count == 1 ? tones.first ?? "" : "", terms: used)
    }

    var canAskClaude: Bool { current?.isReadOnly == false && assistant.claude != .working }

    func askClaude(_ wish: Claude.Wish = .translate) {
        guard canAskClaude, let row = current, wish == .translate || !draft.isEmpty else { return }
        assistant.ask(wish, present: draft, similar: Array(suggestions.prefix(5)), context: context(for: [row]))
    }

    /// The selected texts Claude can be asked about, in the order of the list.
    var askable: [TextRow] { visible.map { library.rows[$0] }.filter { selection.contains($0.id) && !$0.isReadOnly && $0.english.contains(where: \.isLetter) } }

    func prepareBatch() {
        guard saveDraft() else { return }
        let rows = askable
        if !rows.isEmpty { batch = ClaudeBatch(rows: rows) }
    }

    func start(_ batch: ClaudeBatch) {
        batch.start(assistant, language: language, context: { self.context(for: $0) },
                    similar: { Array(self.library.memory.suggestions(for: $0.english, excluding: $0.id.memoryID).prefix(2)) })
    }

    /// Saves the answers the person kept, marked to review where the file can say so.
    func accept(_ batch: ClaudeBatch) {
        let changes = batch.chosen.compactMap { row in batch.answers[row.id].map { TextChange(id: row.id, value: $0, expected: row.value) } }
        if !changes.isEmpty { save(changes, mark: .toReview) }
    }
}
