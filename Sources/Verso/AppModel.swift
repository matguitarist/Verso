import AppKit
import CryptoKit
import FileKit
import LogKitUI
import SwiftUI
import TextCatalogKit

enum SidebarItem: Hashable {
    case all
    case project(String)
    case terms
    case log
}

/// Which texts the list shows.
enum TextFilter: String, CaseIterable, Identifiable {
    case all, missing, review, punctuation, placeholders, versions, terms, unverified

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "filter.all", defaultValue: "All")
        case .missing: String(localized: "Not Translated")
        case .review: String(localized: "To Review")
        case .punctuation: String(localized: "Punctuation")
        case .placeholders: String(localized: "Placeholders")
        case .versions: String(localized: "Several Versions")
        case .terms: String(localized: "Terms")
        case .unverified: String(localized: "Not Verified")
        }
    }

    var help: String {
        switch self {
        case .all: String(localized: "Every text")
        case .missing: String(localized: "Texts with no translation yet")
        case .review: String(localized: "Texts marked to review in their String Catalog")
        case .punctuation: String(localized: "French spacing, quotes, apostrophes and ellipses to correct")
        case .placeholders: String(localized: "Translations that lost, added or swapped a part like %@ or {name}")
        case .versions: String(localized: "The same English translated in different ways")
        case .terms: String(localized: "Translations that don’t use the word chosen in Terms")
        case .unverified: String(localized: "Translations you haven’t verified yet")
        }
    }

    var problem: Problems? {
        switch self {
        case .all, .unverified: nil
        case .missing: .missing
        case .review: .review
        case .punctuation: .punctuation
        case .placeholders: .placeholders
        case .versions: .versions
        case .terms: .terms
        }
    }

    static var verifiedTitle: String { String(localized: "Verified") }

    func shows(_ row: TextRow) -> Bool {
        if self == .unverified { return !row.value.isEmpty && !row.isVerified }
        return problem.map(row.problems.contains) ?? true
    }
}

/// What the app remembers: the projects, and the English whose different versions are all right.
nonisolated struct SavedState: Codable, Sendable {
    var projects: [Project] = []
    var accepted: Set<String> = []
    var language: String = Library.mainLanguage
    // Added in 0.2: a list saved before has none of them.
    var terms: [Term]?
    /// The English whose translation is right without its terms.
    var acceptedTerms: Set<String>?
    /// How each project speaks, for Claude, by its folder.
    var tones: [String: String]?
    // Added in 0.6: the lines a person verified, as Library.fingerprint gives them.
    var verified: Set<String>?
}

/// A text to save, with the translation it had when the person began: a file changed meanwhile is noticed.
struct TextChange {
    let id: TextID
    let value: String
    let expected: String
}

/// The file has another translation than the one the person began from.
struct Conflict: Identifiable {
    let id: TextID
    let mine: String
    let theirs: String
}

@Observable
final class AppModel {
    private(set) var library = Library()
    private(set) var projects: [Project] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false

    var sidebar: SidebarItem? = .all { didSet { if sidebar != oldValue, sidebar != .log, sidebar != .terms { saveDraft(); refilter(keepSelection: false) } } }
    var filter: TextFilter = .all { didSet { if filter != oldValue { saveDraft(); refilter() } } }
    var search = "" { didSet { if search != oldValue { saveDraft(); refilter() } } }
    var settingsTab = SettingsTab.general

    /// The lines shown, as positions in library.rows. An edited text stays until the filter changes.
    private(set) var visible: [Int] = []
    private(set) var counts: [TextFilter: Int] = [:]
    /// Texts to look at, per project path.
    private(set) var toFix: [String: Int] = [:]
    /// How much of each project is translated, per project path.
    private(set) var translated: [String: Completion] = [:]
    /// How many texts Verify All would tick, per project path.
    private(set) var verifiable: [String: Int] = [:]
    /// How many projects the load under way has read.
    private(set) var projectsRead = 0
    /// Goes up when the list must draw again.
    private(set) var revision = 0

    private(set) var selection: Set<TextID> = []
    var draft = ""
    /// The translation the draft started from.
    private var draftBase = ""
    private(set) var suggestions: [TranslationMemory.Suggestion] = []
    private(set) var editorFocus = 0
    private(set) var tableFocus = 0

    var notice: String?
    var conflict: Conflict?
    var showReplace = false
    var asksToVerifyAll = false
    var projectToRemove: Project?
    var projectForTone: Project?
    /// A folder a link named, to add to the list if the person agrees.
    var folderToAdd: URL?
    var batch: ClaudeBatch?
    var termToEdit: Term?
    /// Words that finish the one being typed.
    private(set) var completions: [String] = []
    /// A word clicked under the box, for the box to take.
    private(set) var clickedWord: (count: Int, word: String) = (0, "")

    private struct Step {
        struct Part {
            let file: String
            let hash: SHA256.Digest
            let splices: [[Splice]]
            let ids: [TextID]
        }
        /// Lines verified, or no longer.
        struct Marks {
            let prints: Set<String>
            let ids: [TextID]
            let isOn: Bool
        }
        let parts: [Part]
        var marks: Marks?
    }
    /// A file was read again: positions in the list may have moved.
    private var readAgain = false
    private var undoSteps: [Step] = []
    private var redoSteps: [Step] = []

    let log: LogStore
    let assistant: Assistant
    let codeUses = CodeUses()
    let logViewer: LogViewerModel
    private let store: JSONFile<SavedState>
    private var saved = SavedState()

    init(store url: URL, log: LogStore) {
        store = JSONFile(url)
        self.log = log
        assistant = Assistant(log: log)
        logViewer = LogViewerModel(store: log)
        do {
            saved = try store.load(or: SavedState(), setAsideDamaged: true)
        } catch {
            log.post(.error, "Could not read the list of projects: \(error.localizedDescription)", source: "Projects")
            notice = String(localized: "The list of projects was damaged, so Verso starts with an empty one. The old list was kept beside it.")
        }
        projects = saved.projects
    }

    private func saveState() {
        saved.projects = projects
        saved.accepted = library.accepted
        saved.terms = library.terms
        saved.acceptedTerms = library.acceptedTerms
        saved.verified = library.verified
        saved.language = library.language
        do { try store.save(saved) } catch {
            log.post(.error, "Could not save the list of projects: \(error.localizedDescription)", source: "Projects")
            notice = error.localizedDescription
        }
    }

    // MARK: Projects

    var hasProjects: Bool { !projects.isEmpty }

    func load() async {
        saveDraft()
        isLoading = true
        projectsRead = 0
        let loaded = await Library.load(projects, saved: saved) { self.projectsRead = $0 }
        library = loaded
        isLoading = false
        hasLoaded = true
        undoSteps = []
        redoSteps = []
        codeUses.forget()
        for failure in loaded.failures { log.post(.error, "\(failure.path): \(failure.reason)", source: "Files") }
        log.post(.info, "Read \(loaded.rows.count) texts in \(loaded.records.count) files of \(projects.count) projects", source: "Files")
        refilter()
    }

    func addWithPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "Add")
        panel.message = String(localized: "Choose a project’s folder, or a folder that holds several projects.")
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { await add(urls) }
    }

    func add(_ urls: [URL]) async {
        let folders = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        guard !folders.isEmpty else { return }
        isLoading = true
        let found = await Self.findProjects(folders)
        isLoading = false
        let known = Set(projects.map(\.path))
        let new = found.filter { !known.contains($0.path) }
        guard !new.isEmpty else {
            notice = found.isEmpty ? String(localized: "No translation file in that folder.") : String(localized: "That project is already in the list.")
            return
        }
        projects = (projects + new).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for project in new { log.post(.info, "Added \(project.name)", source: "Projects", date: .now, detail: project.path) }
        saveState()
        await load()
        if new.count == 1 { sidebar = .project(new[0].path) }
    }

    @concurrent private static func findProjects(_ folders: [URL]) async -> [Project] {
        var seen: Set<String> = []
        return folders.flatMap { folder in
            ProjectScanner.projects(in: folder).filter { !ProjectScanner.files(in: $0).isEmpty }
        }.map { Project(path: realPath($0)) }.filter { seen.insert($0.path).inserted }
    }

    /// The path with its links followed, as the files inside give theirs.
    nonisolated static func realPath(_ url: URL) -> String {
        guard let path = realpath(url.path(percentEncoded: false), nil) else { return url.path }
        defer { free(path) }
        return String(cString: path)
    }

    /// Takes the project off the list. Its files stay as they are.
    func remove(_ project: Project) async {
        saveDraft()
        projects.removeAll { $0 == project }
        log.post(.info, "Removed \(project.name) from the list", source: "Projects")
        if sidebar == .project(project.path) { sidebar = .all }
        saveState()
        await load()
    }

    var language: String { library.language }

    func setLanguage(_ language: String) {
        saveDraft()
        library.rebuild(language: language)
        saveState()
        refilter()
    }

    static func name(of language: String) -> String {
        Locale.app.localizedString(forIdentifier: language)?.localizedCapitalized ?? language
    }

    // MARK: List

    private var scopePath: String? { if case .project(let path) = sidebar { path } else { nil } }
    var scopeName: String { projects.first { $0.path == scopePath }?.name ?? String(localized: "All Projects") }
    var showsProjects: Bool { scopePath == nil }

    func refilter(keepSelection: Bool = true) {
        let query = Array(TextRow.folded(search.trimmingCharacters(in: .whitespaces)).utf8)
        var shown: [Int] = []
        var counts: [TextFilter: Int] = [:]
        for at in library.rows.indices {
            let row = library.rows[at]
            guard scopePath == nil || row.project.path == scopePath, query.isEmpty || row.matches(query) else { continue }
            counts[.all, default: 0] += 1
            for filter in TextFilter.allCases where filter != .all && filter.shows(row) { counts[filter, default: 0] += 1 }
            if filter.shows(row) { shown.append(at) }
        }
        // The same English side by side, whatever the project.
        if filter == .versions { shown.sort { (library.rows[$0].english, $0) < (library.rows[$1].english, $1) } }
        visible = shown
        self.counts = counts
        countProblems()
        let ids = Set(shown.map { library.rows[$0].id })
        selection = keepSelection ? selection.intersection(ids) : []
        revision += 1
        readDraft()
    }

    private func countProblems() {
        var toFix: [String: Int] = [:]
        var translated: [String: Completion] = [:]
        var verifiable: [String: Int] = [:]
        for row in library.rows {
            translated[row.project.path, default: Completion()].add(isDone: !row.problems.contains(.missing), isVerified: row.isVerified || row.needsNothing)
            if row.isReadyToVerify { verifiable[row.project.path, default: 0] += 1 }
            if !row.problems.isDisjoint(with: [.missing, .punctuation, .placeholders]) { toFix[row.project.path, default: 0] += 1 }
        }
        self.toFix = toFix
        self.translated = translated
        self.verifiable = verifiable
    }

    /// Every project together.
    var completion: Completion { translated.values.reduce(Completion(), +) }
    /// The project shown, or all of them.
    var scopeCompletion: Completion { scopePath.map { translated[$0] ?? Completion() } ?? completion }
    var scopeVerifiable: Int { scopePath.map { verifiable[$0] ?? 0 } ?? verifiable.values.reduce(0, +) }
    /// Every text of the project shown, or of all of them, whatever the filter and the search.
    var scopeRows: [TextRow] { library.rows.filter { scopePath == nil || $0.project.path == scopePath } }

    /// The one text being edited, or nil with none or several selected.
    var current: TextRow? { selection.count == 1 ? selection.first.flatMap(library.row) : nil }
    var selectedRows: [TextRow] { selection.compactMap(library.row) }

    /// Selecting another text saves the one being edited.
    func select(_ ids: Set<TextID>) {
        guard ids != selection else { return }
        guard saveDraft() else {
            revision += 1  // the list goes back to the text that couldn't be saved
            return
        }
        selection = ids
        readDraft()
    }

    func move(by step: Int) {
        guard !visible.isEmpty else { return }
        let at = selection.first.flatMap { id in visible.firstIndex { library.rows[$0].id == id } }
        let next = min(max((at ?? -1) + step, 0), visible.count - 1)
        select([library.rows[visible[next]].id])
    }

    // MARK: Editing

    var isDraftChanged: Bool { current != nil && draft != draftBase }

    private func readDraft() {
        draft = current?.value ?? ""
        draftBase = draft
        completions = []
        findSuggestions()
        assistant.show(current, language: language)
        codeUses.show(current, in: current.flatMap { library.records[$0.id.file] })
    }

    private func findSuggestions() {
        suggestions = current.map { library.memory.suggestions(for: $0.english, excluding: $0.id.memoryID) } ?? []
    }

    func focusEditor() { editorFocus += 1 }
    func focusTable() { tableFocus += 1 }

    func revertDraft() {
        draft = draftBase
        focusTable()
    }

    @discardableResult
    func saveDraft() -> Bool {
        guard let row = current, draft != draftBase else { return true }
        return save([TextChange(id: row.id, value: draft, expected: draftBase)])
    }

    func saveAndNext() {
        guard saveDraft() else { return }
        move(by: 1)
        focusEditor()
    }

    func use(_ suggestion: Int) {
        guard suggestions.indices.contains(suggestion) else { return }
        use(suggestions[suggestion].translation)
    }

    /// Puts a proposed translation in the box. It is saved like one typed there.
    func use(_ text: String) {
        guard let row = current, !row.isReadOnly else { return }
        draft = FrenchPunctuation.applies(to: language) ? FrenchPunctuation.check(text).fixed : text
        focusEditor()
    }

    /// The selected texts whose punctuation Verso can correct.
    var fixable: [TextRow] { selectedRows.filter { $0.fixed != nil && !$0.isReadOnly } }

    func fixPunctuation() {
        if let row = current, isDraftChanged, !row.isReadOnly {
            draft = FrenchPunctuation.check(draft).fixed
            saveDraft()
            return
        }
        let changes = fixable.compactMap { row in row.fixed.map { TextChange(id: row.id, value: $0, expected: row.value) } }
        if !changes.isEmpty { save(changes, mark: .unchanged) }
    }

    func acceptVersions() {
        guard let row = current else { return }
        library.accepted.insert(row.english)
        library.markVersions(of: row.english)
        saveState()
        didEdit([])
    }

    func acceptTerms() {
        guard let row = current else { return }
        library.acceptedTerms.insert(row.english)
        library.markTerms()
        saveState()
        didEdit([])
    }

    var acceptedCount: Int { library.accepted.count }

    func forgetAccepted() {
        let all = library.accepted
        library.accepted = []
        for english in all { library.markVersions(of: english) }
        saveState()
        refilter()
    }

    /// Writes texts to their files. A file that changed on disk is read again first; a text that changed there is never replaced without asking.
    @discardableResult
    func save(_ changes: [TextChange], mark: TextEdit.Mark = .reviewed) -> Bool {
        var parts: [Step.Part] = []
        var skipped = 0
        var succeeded = true
        for (path, changes) in Dictionary(grouping: changes, by: \.id.file).sorted(by: { $0.key < $1.key }) {
            do {
                try reloadIfChanged(path)
                guard var record = library.records[path], record.generator == nil else { continue }
                var edits: [TextEdit] = [], ids: [TextID] = []
                for change in changes {
                    guard let entry = record.file.entry(key: change.id.key, variation: change.id.variation) else { throw TextFileError.noSuchText(change.id.key) }
                    let now = entry.values[language] ?? ""
                    if now != change.expected {
                        if changes.count == 1 { conflict = Conflict(id: change.id, mine: change.value, theirs: now) } else { skipped += 1 }
                        succeeded = false
                        continue
                    }
                    edits.append(TextEdit(key: change.id.key, variation: change.id.variation, language: language, value: change.value, mark: mark))
                    ids.append(change.id)
                }
                guard !edits.isEmpty else { continue }
                let undo = try record.file.apply(edits)
                try write(&record)
                parts.append(.init(file: path, hash: SHA256.hash(data: record.file.bytes), splices: undo, ids: ids))
                log.post(.info, "Saved \(edits.count) in \(record.project.name)/\(record.shortPath)", source: "Files", date: .now,
                         detail: edits.prefix(50).map { "\($0.key): \($0.value)" }.joined(separator: "\n"))
            } catch {
                succeeded = false
                notice = String(localized: "Not saved in \(URL(filePath: path).lastPathComponent). \(error.localizedDescription)")
                log.post(.error, "Not saved: \(error.localizedDescription)", source: "Files", date: .now,
                         detail: ([path] + changes.prefix(50).map { "\($0.id.key): \($0.value)" }).joined(separator: "\n"))
            }
        }
        if readAgain {
            readAgain = false
            refilter()
        }
        if skipped > 0 { notice = String(localized: "\(skipped) texts were left as they are: they changed in their file meanwhile.") }
        if !parts.isEmpty {
            undoSteps.append(Step(parts: parts))
            if undoSteps.count > 200 { undoSteps.removeFirst() }
            redoSteps = []
            didEdit(parts.flatMap(\.ids))
        }
        return succeeded
    }

    func resolve(_ conflict: Conflict, keepMine: Bool) {
        self.conflict = nil
        if keepMine {
            save([TextChange(id: conflict.id, value: conflict.mine, expected: conflict.theirs)])
        } else if current?.id == conflict.id {
            readDraft()
        }
    }

    private func write(_ record: inout FileRecord) throws {
        try record.file.write(to: record.url)
        record.modified = record.modifiedOnDisk
        library.records[record.path] = record
    }

    /// Counts and lines after an edit. The list keeps its lines, so the text just corrected doesn't jump away.
    private func didEdit(_ ids: [TextID]) {
        library.refresh(ids)
        var counts = self.counts
        for filter in TextFilter.allCases where filter != .all { counts[filter] = library.rows.count { filter.shows($0) && isInScope($0) } }
        self.counts = counts
        countProblems()
        revision += 1
        if let current, ids.contains(current.id) {
            draft = current.value
            draftBase = draft
        }
        findSuggestions()
    }

    private func isInScope(_ row: TextRow) -> Bool {
        let query = Array(TextRow.folded(search.trimmingCharacters(in: .whitespaces)).utf8)
        return (scopePath == nil || row.project.path == scopePath) && (query.isEmpty || row.matches(query))
    }

    // MARK: Kept with the projects

    func changeTerms(_ terms: [Term]) {
        library.setTerms(terms)
        saveState()
    }

    func tone(of project: Project) -> String { saved.tones?[project.path] ?? "" }

    func setTone(_ tone: String, of project: Project) {
        let tone = tone.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.tones = (saved.tones ?? [:]).merging([project.path: tone]) { $1 }.filter { !$0.value.isEmpty }
        saveState()
    }

    /// Ticks lines, or takes their tick away. joinsLast: undone together with the save just made.
    func changeVerified(_ rows: [TextRow], to isOn: Bool, joinsLast: Bool) {
        guard !rows.isEmpty else { return }
        let marks = Step.Marks(prints: Set(rows.map(library.fingerprint)), ids: rows.map(\.id), isOn: isOn)
        apply(marks)
        if joinsLast, !undoSteps.isEmpty {
            undoSteps[undoSteps.count - 1].marks = marks
        } else {
            undoSteps.append(Step(parts: [], marks: marks))
            if undoSteps.count > 200 { undoSteps.removeFirst() }
            redoSteps = []
        }
        didEdit([])
    }

    private func apply(_ marks: Step.Marks) {
        library.setVerified(marks.prints, marks.isOn, of: marks.ids)
        saveState()
    }

    func setCompletions(_ words: [String]) { if completions != words { completions = words } }

    func insert(_ word: String) { clickedWord = (clickedWord.count + 1, word) }

    // MARK: Files that change outside

    private func reloadIfChanged(_ path: String) throws {
        guard var record = library.records[path] else { return }
        guard try record.file.bytesOnDisk(at: record.url) != record.file.bytes else { return }
        record.file = try TextFile(contentsOf: record.url)
        record.modified = record.modifiedOnDisk
        library.records[path] = record
        library.rebuild()
        readAgain = true
        log.post(.info, "Read \(record.project.name)/\(record.shortPath) again: it changed on disk", source: "Files")
    }

    /// When Verso comes to the front: reads the files another app changed. A draft stays, and is compared when it is saved.
    func checkFiles() {
        guard hasLoaded, !isLoading else { return }
        let changed = library.records.values.filter { $0.modifiedOnDisk != $0.modified }.map(\.path)
        guard !changed.isEmpty else { return }
        let kept = (draft: draft, base: draftBase, isChanged: isDraftChanged, id: current?.id)
        for path in changed {
            do { try reloadIfChanged(path) } catch {
                log.post(.error, "Could not read it again: \(error.localizedDescription)", source: "Files", date: .now, detail: path)
            }
            // Read before writing: the library can't be read while it is being changed.
            let modified = library.records[path]?.modifiedOnDisk
            library.records[path]?.modified = modified
        }
        readAgain = false
        refilter()
        if kept.isChanged, current?.id == kept.id {
            draft = kept.draft
            draftBase = kept.base
        }
    }

    // MARK: Undo

    var canUndo: Bool { !undoSteps.isEmpty }
    var canRedo: Bool { !redoSteps.isEmpty }

    func undo() {
        guard let step = undoSteps.popLast() else { return }
        if let back = perform(step) { redoSteps.append(back) }
    }

    func redo() {
        guard let step = redoSteps.popLast() else { return }
        if let back = perform(step) { undoSteps.append(back) }
    }

    /// Puts bytes back, only in files that are exactly as Verso left them.
    private func perform(_ step: Step) -> Step? {
        for part in step.parts {
            guard let record = library.records[part.file], let disk = try? record.file.bytesOnDisk(at: record.url), SHA256.hash(data: disk) == part.hash,
                  SHA256.hash(data: record.file.bytes) == part.hash else {
                notice = String(localized: "\(URL(filePath: part.file).lastPathComponent) changed since, so this can’t be undone here.")
                return nil
            }
        }
        var parts: [Step.Part] = []
        for part in step.parts {
            guard var record = library.records[part.file] else { continue }
            do {
                let back = try record.file.undo(part.splices)
                try write(&record)
                parts.append(.init(file: part.file, hash: SHA256.hash(data: record.file.bytes), splices: back, ids: part.ids))
            } catch {
                notice = error.localizedDescription
                log.post(.error, "Not undone: \(error.localizedDescription)", source: "Files", date: .now, detail: part.file)
            }
        }
        var back = Step(parts: parts)
        if let marks = step.marks {
            let reverse = Step.Marks(prints: marks.prints, ids: marks.ids, isOn: !marks.isOn)
            apply(reverse)
            back.marks = reverse
        }
        let ids = parts.flatMap(\.ids)
        didEdit(ids)
        if ids.count == 1, visible.contains(where: { library.rows[$0].id == ids[0] }) {
            selection = [ids[0]]
            readDraft()
            revision += 1
        }
        return parts.isEmpty && back.marks == nil ? nil : back
    }

    // MARK: Replace

    struct ReplaceMatch: Identifiable {
        let row: TextRow
        let after: String
        var id: TextID { row.id }
    }

    /// The texts of the project shown (or of all) that a replacement would change.
    func matches(for replacement: Replacement) -> [ReplaceMatch] {
        library.rows.compactMap { row in
            guard scopePath == nil || row.project.path == scopePath, !row.isReadOnly else { return nil }
            return replacement.applied(to: row.value).map { ReplaceMatch(row: row, after: $0) }
        }
    }

    func replace(_ matches: [ReplaceMatch]) {
        saveDraft()
        save(matches.map { TextChange(id: $0.id, value: $0.after, expected: $0.row.value) }, mark: .unchanged)
        refilter()
    }
}
