import Foundation

/// A line of code that uses a text.
public struct CodeUse: Sendable, Equatable, Identifiable {
    public let file: URL
    public let line: Int
    public let text: String
    public var id: String { "\(file.path):\(line)" }
}

/// Finds where a text's key is written in a project's code.
public enum CodeSearch {
    /// What to look for: bytes that must be in the file, and the pattern that a line must match.
    struct Pattern {
        let anchor: String
        let regex: String
        let extensions: Set<String>
    }

    /// nil when the key says nothing to look for ("%@"), or its file is itself the place it is used (a Godot resource).
    static func patterns(for key: String, format: TextFile.Format) -> [Pattern] {
        let plain = NSRegularExpression.escapedPattern(for: key)
        let quoted = "\"" + NSRegularExpression.escapedPattern(for: escaped(key)) + "\""
        switch format {
        case .stringCatalog:
            return swiftPattern(key).map { [$0] } ?? []
        case .android:
            // A dot in a resource's name is an underscore in Kotlin.
            let name = NSRegularExpression.escapedPattern(for: key.replacingOccurrences(of: ".", with: "_"))
            return [Pattern(anchor: key.replacingOccurrences(of: ".", with: "_"), regex: #"\bR\.(?:string|plurals|array)\."# + name + #"\b"#, extensions: ["kt", "java"]),
                    Pattern(anchor: key, regex: "@(?:string|plurals|array)/" + plain + #"(?![\w.])"#, extensions: ["xml"])]
        case .cSharp:
            return [Pattern(anchor: key, regex: quoted, extensions: ["cs"]),
                    Pattern(anchor: key, regex: #"(?<![\w.])"# + plain + #"(?![\w.])"#, extensions: ["axaml", "xaml", "razor"])]
        case .godotCSV:
            return [Pattern(anchor: key, regex: quoted, extensions: ["gd", "tscn", "tres", "cs"])]
        case .godotResource:
            return []
        }
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n")
    }

    private static var placeholder: Regex<Substring> { /%(?:\d+\$)?(?:@|arg|#@\w+@|l{0,2}[diuxX]|(?:\.\d+)?l?f)/ }

    /// "Saved %lld in %@" is written "Saved \(count) in \(name)", or as it is in a format string.
    private static func swiftPattern(_ key: String) -> Pattern? {
        let interpolation = #"\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)"#
        let pieces = key.split(separator: placeholder, omittingEmptySubsequences: false).map { escaped(String($0)) }
        let literals = pieces.flatMap { $0.components(separatedBy: "%%") }
        guard let anchor = literals.max(by: { $0.utf8.count < $1.utf8.count }), anchor.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        let regex = pieces.map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: "%%", with: "%%?") }.joined(separator: "(?:" + interpolation + #"|%(?:\d+\$)?(?:@|[a-zA-Z.\d#@]+?))"#)
        return Pattern(anchor: anchor, regex: "\"" + regex + "\"", extensions: ["swift", "m", "mm"])
    }

    /// The lines of a project's code that use a text, in the order of the files. Reads the files: call it off the main thread.
    public static func uses(of key: String, format: TextFile.Format, in folder: URL, except: [URL] = [], limit: Int = 50) -> [CodeUse] {
        let patterns = patterns(for: key, format: format).compactMap { pattern in
            (try? NSRegularExpression(pattern: pattern.regex)).map { (pattern: pattern, regex: $0, anchor: Data(pattern.anchor.utf8)) }
        }
        guard !patterns.isEmpty else { return [] }
        let wanted = patterns.reduce(into: Set<String>()) { $0.formUnion($1.pattern.extensions) }
        let excluded = Set(except.map(\.path))
        var files: [URL] = []
        ProjectScanner.walk(folder) { if wanted.contains($0.pathExtension.lowercased()), !excluded.contains($0.path) { files.append($0) } }
        var uses: [CodeUse] = []
        for file in files.sorted(by: { $0.path < $1.path }) {
            if Task.isCancelled || uses.count >= limit { break }
            guard let found = patterns.first(where: { $0.pattern.extensions.contains(file.pathExtension.lowercased()) }),
                  let data = try? Data(contentsOf: file, options: .mappedIfSafe), data.range(of: found.anchor) != nil else { continue }
            let text = String(decoding: data, as: UTF8.self)
            for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where line.contains(found.pattern.anchor) {
                let line = String(line)
                guard found.regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil else { continue }
                uses.append(CodeUse(file: file, line: index + 1, text: line.trimmingCharacters(in: .whitespaces)))
                if uses.count >= limit { break }
            }
        }
        return uses
    }
}
