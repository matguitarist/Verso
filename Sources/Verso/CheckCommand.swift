import AgentKit
import FileKit
import Foundation
import TextCatalogKit

/// verso check [folder or project]: reads the files itself, so it works in a script or before a commit, with the app closed.
enum CheckCommand {
    static let help = """
    Check a project's texts: missing translations, lost placeholders, French punctuation.

      verso check [<project>] [--only <problems>] [--json]

      project       a folder, or the name of a project in Verso (default: this folder)
      --only        only these, separated by commas: missing, placeholders, punctuation, review

    Exits 0 when every text is fine, 1 when one breaks a rule, 2 or 3 when there is nothing to check.
    Example: verso check ~/Developer/MyApp --only missing
    """

    static func run(_ words: [String], json: Bool, out: (String) -> Void = { print($0) }) -> Int32 {
        do {
            if words.contains("--help") || words.contains("-h") { out(help); return 0 }
            var only: Problems = [.missing, .placeholders, .punctuation]
            var target: String?
            var words = words[...]
            while let word = words.popFirst() {
                if word == "--only" {
                    guard let list = words.popFirst() else { throw AgentError.usage("--only needs a value") }
                    only = try list.split(separator: ",").reduce(into: []) { $0.insert(try TextJSON.problem(String($1))) }
                } else if word.hasPrefix("-") || target != nil {
                    throw AgentError.usage("unexpected \"\(word)\". Run `verso check --help`")
                } else {
                    target = word
                }
            }
            let projects = try projects(target)
            var failures: [Library.Failure] = [], rows: [TextRow] = [], count = 0
            for project in projects {
                let read = Library.read(project)
                failures += read.1
                // A file a script writes follows the one it reads, which is checked too.
                let all = read.0.filter { $0.generator == nil }.sorted { $0.path < $1.path }.flatMap { $0.rows(Library.mainLanguage) }
                count += all.count
                rows += all.filter { !$0.problems.isDisjoint(with: only) }
            }
            guard count > 0 || !failures.isEmpty else { throw AgentError.notFound("no translated texts in \(projects.map(\.path).joined(separator: ", "))") }
            if json {
                out(JSON.string(["ok": rows.isEmpty && failures.isEmpty, "texts": count, "items": rows.map { TextJSON.row($0, only: only) },
                                 "unreadable": failures.map { ["file": $0.path, "reason": $0.reason] }]))
            } else {
                for failure in failures { out("\(failure.path): \(failure.reason)") }
                for row in rows { out("\(row.id.file): \(TextJSON.name(row)): \(TextJSON.explain(row, only: only).joined(separator: "; "))") }
                out("\(count) texts, \(rows.isEmpty ? "all fine" : "\(rows.count) to fix")" + (failures.isEmpty ? "" : ", \(failures.count) files not read"))
            }
            return rows.isEmpty && failures.isEmpty ? 0 : 1
        } catch let error as AgentError {
            if json { out(JSON.string(error.json)) } else { FileHandle.standardError.write(Data("verso: \(error.message)\n".utf8)) }
            return error.exit
        } catch {
            FileHandle.standardError.write(Data("verso: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }

    private static func projects(_ target: String?) throws -> [Project] {
        let path = target.map { NSString(string: $0).expandingTildeInPath } ?? "."
        let folder = URL(filePath: path).standardizedFileURL
        if (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            return ProjectScanner.projects(in: folder).map { Project(path: $0.path) }
        }
        let saved = (try? JSONFile<SavedState>(Store.url).load(or: SavedState())) ?? SavedState()
        guard let project = saved.projects.first(where: { $0.name.caseInsensitiveCompare(path) == .orderedSame }) else {
            throw AgentError.notFound("no folder or project named \"\(path)\"")
        }
        return [project]
    }
}

/// Texts as a command shows them, in English.
enum TextJSON {
    static let problems: [(name: String, problem: Problems)] = [
        ("missing", .missing), ("placeholders", .placeholders), ("punctuation", .punctuation), ("review", .review), ("versions", .versions), ("terms", .terms),
    ]

    static func problem(_ name: String) throws -> Problems {
        guard let found = problems.first(where: { $0.name == name.trimmingCharacters(in: .whitespaces) }) else {
            throw AgentError.usage("no problem named \"\(name)\". They are \(problems.map(\.name).joined(separator: ", "))")
        }
        return found.problem
    }

    static func name(_ row: TextRow) -> String { row.variationName.isEmpty ? row.id.key : "\(row.id.key) (\(row.variationName))" }

    static func explain(_ row: TextRow, only: Problems) -> [String] {
        problems.filter { row.problems.contains($0.problem) && only.contains($0.problem) }.map { name, _ in
            switch name {
            case "missing": "not translated"
            case "placeholders": "placeholders don't match: lost \(row.lost), added \(row.extra)"
            case "punctuation": "punctuation: write \"\(row.fixed ?? "")\""
            case "review": "to review"
            case "versions": "translated in other ways elsewhere"
            default: "terms: " + row.missedTerms.map { "\($0.english) is \($0.staysEnglish ? $0.english : $0.translation)" }.joined(separator: ", ")
            }
        }
    }

    static func row(_ row: TextRow, only: Problems = Problems(rawValue: .max)) -> JSONObject {
        var object: JSONObject = ["key": row.id.key, "project": row.project.name, "file": row.id.file, "english": row.english, "translation": row.value]
        if !row.variationName.isEmpty { object["form"] = row.variationName }
        if let comment = row.comment { object["comment"] = comment }
        if let generator = row.generator { object["lockedBy"] = generator }
        if row.isVerified { object["verified"] = true }
        let problems = explain(row, only: only)
        if !problems.isEmpty { object["problems"] = problems }
        return object
    }
}
