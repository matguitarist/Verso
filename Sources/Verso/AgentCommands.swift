import AgentKit
import Foundation
import TextCatalogKit

/// Everything a command or an agent can do. Add one here: the command line, its help and the MCP tools all get it.
enum AgentCommands {
    private static let project = AgentCommand.Param(name: "project", help: "the project's name or folder")
    private static let key = AgentCommand.Param(name: "key", required: true, positional: true, help: "the text's key, as text list gives it")
    private static let form = AgentCommand.Param(name: "form", help: "the plural or other form, when the text has several: one, other")

    static let all: [AgentCommand] = [
        AgentCommand(name: "project list", summary: "List the projects, with how many texts each has, how many are translated, verified by the user, and to fix.",
                     example: "verso project list --json", readOnly: true) { _, model in
            return ["language": model.language, "items": model.projects.map { project -> JSONObject in
                let completion = model.translated[project.path] ?? Completion()
                return ["name": project.name, "path": project.path, "texts": completion.total, "translated": completion.done, "verified": completion.verified, "toFix": model.toFix[project.path] ?? 0]
            }]
        },
        AgentCommand(name: "text list", summary: "List texts with their translation and what is wrong with them.",
                     params: [project,
                              .init(name: "problem", help: "only texts with one of these, separated by commas: " + TextJSON.problems.map(\.name).joined(separator: ", ")),
                              .init(name: "search", help: "only texts whose key, English or translation contains this"),
                              .init(name: "limit", kind: .integer, help: "at most this many (default 50)"),
                              .init(name: "offset", kind: .integer, help: "skip this many, for the next page")],
                     example: "verso text list --project MyApp --problem missing --json", readOnly: true) { args, model in
            var rows = try rows(args, model)
            if let names = args.string("problem") {
                let wanted: Problems = try names.split(separator: ",").reduce(into: []) { $0.insert(try TextJSON.problem(String($1))) }
                rows = rows.filter { !$0.problems.isDisjoint(with: wanted) }
            }
            if let search = args.string("search"), !search.isEmpty {
                let query = Array(TextRow.folded(search).utf8)
                rows = rows.filter { $0.matches(query) }
            }
            let offset = max(0, try args.int("offset", default: 0)), limit = max(1, try args.int("limit", default: 50))
            return ["total": rows.count, "items": rows.dropFirst(offset).prefix(limit).map { TextJSON.row($0) }]
        },
        AgentCommand(name: "text show", summary: "Show one text: its translation, similar ones already translated, the terms to use, and where the code uses it.",
                     params: [key, project, form], example: "verso text show \"Add a boat\" --project Harbor --json", readOnly: true) { args, model in
            let row = try find(args, model)
            var result = TextJSON.row(row)
            result["similar"] = model.library.memory.suggestions(for: row.english, excluding: row.id.memoryID).map(json)
            result["terms"] = model.library.book.used(in: row.english, project: row.project.path).map(json)
            if let record = model.library.records[row.id.file] {
                result["uses"] = CodeUses.find(row, in: record).map { ["file": $0.file.path, "line": $0.line, "text": $0.text] as JSONObject }
            }
            return result
        },
        AgentCommand(name: "text set", summary: "Save a translation. French punctuation is corrected; one that loses a placeholder is refused. Undo works in the window.",
                     params: [key, .init(name: "translation", required: true, positional: true, help: "the new translation"), project, form,
                              .init(name: "reviewed", kind: .boolean, help: "a person chose this text: a String Catalog marks it translated, not to review")],
                     example: "verso text set \"Add a boat\" \"Ajouter un bateau\" --project Harbor --json") { args, model in
            let row = try find(args, model)
            var text = try args.required("translation")
            if FrenchPunctuation.applies(to: model.language) { text = FrenchPunctuation.check(text).fixed }
            if let wrong = Placeholders.difference(source: row.english, translation: text, isPlural: row.isPlural) {
                throw AgentError.invalid("the placeholders don't match the English \"\(row.english)\": lost \(wrong.missing), added \(wrong.extra)")
            }
            try model.saveForAgent([TextChange(id: row.id, value: text, expected: row.value)], mark: try args.bool("reviewed") == true ? .reviewed : .toReview)
            guard let saved = model.library.row(row.id) else { throw AgentError.notFound("the text is no longer in its file") }
            return TextJSON.row(saved)
        },
        AgentCommand(name: "text fix", summary: "Correct the French punctuation of a project's texts: spaces, quotes, apostrophes, ellipses.",
                     params: [.init(name: "project", required: true, help: "the project's name or folder")],
                     example: "verso text fix --project MyApp --yes --json", destructive: true, timeout: 120) { args, model in
            let rows = try rows(args, model).filter { $0.fixed != nil && !$0.isReadOnly }
            let items = rows.map { ["key": $0.id.key, "translation": $0.value, "fixed": $0.fixed ?? ""] as JSONObject }
            if args.confirmed, !rows.isEmpty {
                try model.saveForAgent(rows.compactMap { row in row.fixed.map { TextChange(id: row.id, value: $0, expected: row.value) } }, mark: .unchanged)
            }
            return ["changed": args.confirmed, "count": rows.count, "items": items]
        },
        AgentCommand(name: "text open", summary: "Select a text in Verso's window.", params: [key, project, form],
                     example: "verso text open HUD_GOLD --project MyGame") { args, model in
            let row = try find(args, model)
            model.reveal(row.id)
            return TextJSON.row(row)
        },
        AgentCommand(name: "suggest", summary: "Find how an English text, or one close to it, is already translated, and the terms to use.",
                     params: [.init(name: "english", required: true, positional: true, help: "the English text")],
                     example: "verso suggest \"Save changes?\" --json", readOnly: true) { args, model in
            let english = try args.required("english")
            return ["items": model.library.memory.suggestions(for: english).map(json), "terms": model.library.book.used(in: english, project: "").map(json)]
        },
        AgentCommand(name: "term list", summary: "List the terms: words always translated the same way.", example: "verso term list --json", readOnly: true) { _, model in
            ["items": model.library.terms.filter { $0.language == model.language }.map(json)]
        },
    ]

    private static func json(_ suggestion: TranslationMemory.Suggestion) -> JSONObject {
        ["english": suggestion.english, "translation": suggestion.translation, "closeness": Int(suggestion.score * 100), "projects": suggestion.projects]
    }

    private static func json(_ term: Term) -> JSONObject {
        var object: JSONObject = ["english": term.english, "translation": term.staysEnglish ? term.english : term.translation]
        if !term.note.isEmpty { object["note"] = term.note }
        if let project = term.project { object["project"] = URL(filePath: project).lastPathComponent }
        return object
    }

    /// The texts of the project named, or of all.
    private static func rows(_ args: AgentArgs, _ model: AppModel) throws -> [TextRow] {
        guard let name = args.string("project"), !name.isEmpty else { return model.library.rows }
        let path = URL(filePath: NSString(string: name).expandingTildeInPath).standardizedFileURL.path
        guard let project = model.projects.first(where: { $0.path == path || $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw AgentError.notFound("no project named \"\(name)\" in Verso. Run `verso project list`, or add its folder in the window")
        }
        return model.library.rows.filter { $0.project == project }
    }

    private static func find(_ args: AgentArgs, _ model: AppModel) throws -> TextRow {
        let key = try args.required("key")
        var found = try rows(args, model).filter { $0.id.key == key }
        if let form = args.string("form") { found = found.filter { $0.variationName == form } }
        guard let row = found.first else { throw AgentError.notFound("no text with the key \"\(key)\". Run `verso text list --search`") }
        guard found.count == 1 else {
            throw AgentError.usage("several texts have this key. Add --project or --form: " + found.prefix(8).map { "\($0.project.name) \($0.variationName)".trimmingCharacters(in: .whitespaces) }.joined(separator: ", "))
        }
        return row
    }
}

extension AppModel {
    /// Saves for a command: what the window would ask or show is thrown instead.
    func saveForAgent(_ changes: [TextChange], mark: TextEdit.Mark) throws {
        for change in changes {
            guard let row = library.row(change.id) else { throw AgentError.notFound("no text with the key \"\(change.id.key)\"") }
            if let generator = row.generator { throw AgentError.invalid("\(generator) writes this file. Edit the file it reads instead") }
            if isDraftChanged, current?.id == change.id { throw AgentError.invalid("this text is being edited in Verso's window") }
        }
        let shown = notice
        notice = nil
        defer { notice = shown }
        let isSaved = save(changes, mark: mark)
        if conflict != nil {
            conflict = nil
            throw AgentError.invalid("the text changed in its file meanwhile. Read it again")
        }
        if !isSaved { throw AgentError.invalid(notice ?? "not saved") }
    }

    /// Shows a text whatever the list was showing.
    func reveal(_ id: TextID) {
        sidebar = .all
        filter = .all
        search = ""
        select([id])
    }
}
