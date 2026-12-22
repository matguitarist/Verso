import FileKit
import Foundation
import LogKitUI
import TextCatalogKit
import Translation

/// What Apple and Claude propose for the text being edited. Nothing here is saved until the person uses it.
@Observable
final class Assistant {
    enum Apple: Equatable {
        case off, working, needsDownload
        case answer(String)
    }

    enum Answers: Equatable {
        case none, working
        case versions([Claude.Version])
        case failed(Claude.Failure)
    }

    private(set) var apple = Apple.off
    private(set) var claude = Answers.none
    /// Set to ask macOS for the language; the editor panel holds the task that shows its window.
    var download: TranslationSession.Configuration?

    var usesApple: Bool {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(usesApple, forKey: "appleTranslation") } }
    }
    private(set) var hasKey = false

    // Replaced in the self-test, which never uses the network or a language the Mac may not have.
    var appleStatus: (String) async -> AppleTranslation.Status = { await AppleTranslation.status($0) }
    var appleTranslate: (String, String) async throws -> String = { try await AppleTranslation.translate($0, to: $1) }
    var send: (URLRequest) async throws -> (Data, Int) = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private let log: LogStore
    private var row: TextRow?
    private var language = ""
    private var appleTask: Task<Void, Never>?
    private var claudeTask: Task<Void, Never>?

    init(log: LogStore) {
        self.log = log
        usesApple = UserDefaults.standard.object(forKey: "appleTranslation") as? Bool ?? true
        if Store.isOverridden { appleStatus = { _ in .unsupported } }
        hasKey = Self.key != nil
    }

    // MARK: The text being edited

    /// Another text: what was proposed for the last one goes away.
    func show(_ row: TextRow?, language: String) {
        guard row?.id != self.row?.id || language != self.language else { return }
        self.row = row
        self.language = language
        claudeTask?.cancel()
        claude = .none
        translateWithApple()
    }

    func translateWithApple() {
        appleTask?.cancel()
        apple = .off
        guard usesApple, let row, !row.isReadOnly, row.english.contains(where: \.isLetter) else { return }
        let language = language
        appleTask = Task {
            // Going down the list with the arrow keys asks for nothing.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let status = await appleStatus(language)
            guard !Task.isCancelled else { return }
            guard status == .installed else {
                apple = status == .needsDownload ? .needsDownload : .off
                return
            }
            apple = .working
            do {
                let answer = try await appleTranslate(row.english, language)
                guard !Task.isCancelled else { return }
                apple = Claude.usable(answer, for: row.english, isPlural: row.isPlural, language: language).map(Apple.answer) ?? .off
            } catch {
                guard !Task.isCancelled else { return }
                apple = .off
                log.post(.warning, "Apple Translation had no answer: \(error.localizedDescription)", source: "Translation")
            }
        }
    }

    /// Runs in the task macOS gives to ask for a language.
    func finishDownload(_ session: TranslationSession) async {
        // The session is only used here, one call at a time.
        nonisolated(unsafe) let session = session
        do { try await session.prepareTranslation() } catch {
            log.post(.warning, "The language was not downloaded: \(error.localizedDescription)", source: "Translation")
        }
        download = nil
        translateWithApple()
    }

    func askForDownload() {
        download = .init(source: AppleTranslation.english, target: Locale.Language(identifier: language), preferredStrategy: .highFidelity)
    }

    func ask(_ wish: Claude.Wish, present: String, similar: [TranslationMemory.Suggestion], context: Claude.Context) {
        guard let row, !row.isReadOnly else { return }
        claudeTask?.cancel()
        claude = .working
        let text = row.asked(present: present, similar: similar)
        claudeTask = Task {
            do {
                let versions = try await answer(to: Claude.body(for: text, wish: wish, context: context), read: Claude.versions)
                guard !Task.isCancelled else { return }
                var shown: [Claude.Version] = []
                for version in versions {
                    guard let good = Claude.usable(version.text, for: row.english, isPlural: row.isPlural, language: language),
                          !shown.contains(where: { $0.text == good }) else { continue }
                    shown.append(.init(text: good, reason: version.reason))
                }
                claude = shown.isEmpty ? .failed(.unusable) : .versions(Array(shown.prefix(3)))
            } catch {
                guard !Task.isCancelled else { return }
                claude = .failed(failure(error))
            }
        }
    }

    // MARK: Claude

    /// Sends a request; an answer that didn't keep to its form is asked for once more.
    func answer<T>(to body: Data, read: (Data, Int) throws -> T) async throws -> T {
        guard let key = Self.key else { throw Claude.Failure.noKey }
        for attempt in 1... {
            let data: Data, status: Int
            do { (data, status) = try await send(Claude.request(body, key: key)) } catch {
                try Task.checkCancellation()
                throw Claude.Failure.network(error.localizedDescription)
            }
            do { return try read(data, status) } catch Claude.Failure.unusable where attempt == 1 {
                try Task.checkCancellation()
            }
        }
        throw Claude.Failure.unusable
    }

    /// The reason to show, also written to the log.
    func failure(_ error: Error) -> Claude.Failure {
        let failure = error as? Claude.Failure ?? .network(error.localizedDescription)
        if failure != .noKey { log.post(.error, failure.localizedDescription, source: "Claude") }
        return failure
    }

    // MARK: The key, in the Keychain (in memory in test runs)

    private static let keychain = Store.isOverridden
        ? Keychain.inMemory(service: "com.mathieuares.verso.claude")
        : Keychain(service: "com.mathieuares.verso.claude", accessible: .whenUnlocked)

    private static var key: String? { keychain.string(for: "api-key").flatMap { $0.isEmpty ? nil : $0 } }

    /// Nil or blank removes it. Says why when the Keychain refuses.
    func saveKey(_ key: String?) -> String? {
        do {
            try Self.keychain.set(key?.trimmingCharacters(in: .whitespacesAndNewlines), for: "api-key")
            hasKey = Self.key != nil
            if case .failed = claude { claude = .none }
            return nil
        } catch {
            log.post(.error, "Could not save the API key in the Keychain: \(error.localizedDescription)", source: "Claude")
            return error.localizedDescription
        }
    }
}

extension TextRow {
    func asked(present: String, similar: [TranslationMemory.Suggestion]) -> Claude.Text {
        Claude.Text(english: english, present: present, comment: comment, form: id.variation.isEmpty ? nil : id.variation.joined(separator: " "), similar: similar)
    }
}

/// Many texts sent to Claude, some at a time. The answers wait here until the person saves them.
@Observable
final class ClaudeBatch: Identifiable {
    static let size = 20

    let rows: [TextRow]
    private(set) var answers: [TextID: String] = [:]
    /// Texts Claude has been asked about, answered or not.
    private(set) var asked = 0
    private(set) var isRunning = false
    private(set) var failure: Claude.Failure?
    var refused: Set<TextID> = []
    private var task: Task<Void, Never>?

    /// Projects one after the other: each request has one project's tone.
    init(rows: [TextRow]) {
        let order = Dictionary(rows.enumerated().map { ($1.project.path, $0) }, uniquingKeysWith: min)
        self.rows = rows.enumerated().sorted { (order[$0.element.project.path] ?? 0, $0.offset) < (order[$1.element.project.path] ?? 0, $1.offset) }.map(\.element)
    }

    /// Texts with an answer that says something new.
    var answered: [TextRow] { rows.filter { row in answers[row.id].map { $0 != row.value } ?? false } }
    var chosen: [TextRow] { answered.filter { !refused.contains($0.id) } }
    var isStarted: Bool { asked > 0 || isRunning || failure != nil }
    var isFinished: Bool { asked == rows.count }

    func start(_ assistant: Assistant, language: String, context: @escaping ([TextRow]) -> Claude.Context, similar: @escaping (TextRow) -> [TranslationMemory.Suggestion]) {
        guard !isRunning, !isFinished else { return }
        isRunning = true
        failure = nil
        task = Task {
            while asked < rows.count, !Task.isCancelled {
                let project = rows[asked].project
                let part = Array(rows[asked...].prefix(Self.size).prefix { $0.project == project })
                do {
                    let body = Claude.body(for: part.map { $0.asked(present: $0.value, similar: similar($0)) }, context: context(part))
                    let found = try await assistant.answer(to: body, read: Claude.translations)
                    if Task.isCancelled { break }
                    for (index, row) in part.enumerated() {
                        answers[row.id] = found[index].flatMap { Claude.usable($0, for: row.english, isPlural: row.isPlural, language: language) }
                    }
                    asked += part.count
                } catch {
                    if !Task.isCancelled { failure = assistant.failure(error) }
                    break
                }
            }
            isRunning = false
        }
    }

    func stop() { task?.cancel() }

    /// Waits for the run to end (self-test).
    func finish() async { await task?.value }
}
