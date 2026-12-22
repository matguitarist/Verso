import Foundation

/// The parts of a text the app fills in: %@, %1$lld, %d, {0}, {port}.
public enum Placeholders {
    /// What a text asks for, order and position applied: "%@ of %lld" and "%2$lld sur %1$@" ask for the same.
    public static func needs(of text: String) -> Set<String> {
        var needs: Set<String> = []
        var next = 1
        for token in tokens(in: Array(text.unicodeScalars)) {
            if token.position == 0 {
                needs.insert(token.kind)
            } else if let position = token.position {
                needs.insert("\(position):\(token.kind)")
            } else {
                needs.insert("\(next):\(token.kind)")
                next += 1
            }
        }
        return needs
    }

    /// Nil when the translation asks for the same things as the source.
    /// A plural form may leave the number out ("un fichier"), but not ask for more.
    public static func difference(source: String, translation: String, isPlural: Bool = false) -> (missing: [String], extra: [String])? {
        guard hasAny(source) || hasAny(translation) else { return nil }
        let wanted = needs(of: source), found = needs(of: translation)
        let missing = isPlural ? [] : wanted.subtracting(found).sorted()
        let extra = found.subtracting(wanted).sorted()
        return missing.isEmpty && extra.isEmpty ? nil : (missing, extra)
    }

    /// "%1$@, %2$@" as "%@, %@": positions that only repeat the order say nothing.
    static func withoutPlainPositions(_ text: String) -> String {
        guard text.utf8.contains(UInt8(ascii: "$")) else { return text }
        var scalars = Array(text.unicodeScalars)
        let tokens = tokens(in: scalars).filter { $0.position != 0 }
        guard tokens.enumerated().allSatisfy({ $1.position == $0 + 1 }) else { return text }
        for token in tokens.reversed() {
            guard let dollar = scalars[token.range].firstIndex(of: "$") else { continue }
            scalars.removeSubrange((token.range.lowerBound + 1)...dollar)
        }
        return String(String.UnicodeScalarView(scalars))
    }

    /// The text cut into words and placeholders, for a translator that must leave the latter alone.
    public static func pieces(of text: String) -> [(text: String, isPlaceholder: Bool)] {
        let scalars = Array(text.unicodeScalars)
        var pieces: [(String, Bool)] = []
        var at = 0
        func add(_ range: Range<Int>, _ isPlaceholder: Bool) {
            if !range.isEmpty { pieces.append((String(String.UnicodeScalarView(scalars[range])), isPlaceholder)) }
        }
        for range in ranges(in: scalars) {
            add(at..<range.lowerBound, false)
            add(range, true)
            at = range.upperBound
        }
        add(at..<scalars.count, false)
        return pieces
    }

    /// The ranges of the placeholders, so a replacement can leave them alone.
    static func ranges(in scalars: [Unicode.Scalar]) -> [Range<Int>] { tokens(in: scalars).map(\.range) }

    private static func hasAny(_ text: String) -> Bool { text.utf8.contains { $0 == UInt8(ascii: "%") || $0 == UInt8(ascii: "{") } }

    private struct Token {
        let range: Range<Int>
        /// 0 for a named one, nil when the text gives no position.
        let position: Int?
        let kind: String
    }

    private static func tokens(in s: [Unicode.Scalar]) -> [Token] {
        var tokens: [Token] = []
        var i = 0
        while i < s.count {
            if s[i] == "{", let end = s[(i + 1)...].firstIndex(of: "}"), end > i + 1,
               s[(i + 1)..<end].allSatisfy({ $0.properties.isAlphabetic || $0.properties.numericType != nil || [".", "_", ":", ",", "#"].contains($0) }) {
                let name = String(String.UnicodeScalarView(s[(i + 1)..<end].prefix { $0 != ":" && $0 != "," }))
                tokens.append(Token(range: i..<(end + 1), position: 0, kind: "{\(name)}"))
                i = end + 1
            } else if s[i] == "%", let token = printf(s, i) {
                if token.kind != "%" { tokens.append(token) }
                i = token.range.upperBound
            } else {
                i += 1
            }
        }
        return tokens
    }

    private static func printf(_ s: [Unicode.Scalar], _ start: Int) -> Token? {
        var i = start + 1
        func digits() -> Int? {
            var value: Int?
            while i < s.count, let digit = s[i].value >= 48 && s[i].value <= 57 ? Int(s[i].value) - 48 : nil, (value ?? 0) < 1_000_000 {
                value = (value ?? 0) * 10 + digit
                i += 1
            }
            return value
        }
        guard i < s.count else { return nil }
        if s[i] == "%" { return Token(range: start..<(i + 1), position: nil, kind: "%") }
        if s[i] == "#", i + 1 < s.count, s[i + 1] == "@", let end = s[(i + 2)...].firstIndex(of: "@") {
            return Token(range: start..<(end + 1), position: 0, kind: String(String.UnicodeScalarView(s[start...end])))
        }
        var position: Int?
        let mark = i
        if let number = digits(), number > 0, i < s.count, s[i] == "$" { position = number; i += 1 } else { i = mark }
        while i < s.count, ["-", "+", "0", "#"].contains(s[i]) { i += 1 }
        _ = digits()
        if i < s.count, s[i] == "." { i += 1; _ = digits() }
        while i < s.count, ["h", "l", "L", "q", "z", "t", "j"].contains(s[i]) { i += 1 }
        guard i < s.count else { return nil }
        let kind: String
        switch s[i] {
        case "@": kind = "@"
        case "d", "D", "i", "u", "U", "x", "X", "o": kind = "d"
        case "f", "F", "e", "E", "g", "G", "a", "A": kind = "f"
        case "s", "S", "c", "C": kind = "s"
        default: return nil
        }
        return Token(range: start..<(i + 1), position: position, kind: kind)
    }
}

/// Find and replace inside a translation, never inside a placeholder.
public struct Replacement: Sendable, Equatable {
    public var find: String
    public var with: String
    public var matchesCase: Bool
    public var wholeWords: Bool

    public init(find: String, with: String, matchesCase: Bool = true, wholeWords: Bool = false) {
        self.find = find
        self.with = with
        self.matchesCase = matchesCase
        self.wholeWords = wholeWords
    }

    public static func withoutPlaceholders(_ text: String) -> String {
        var scalars = Array(text.unicodeScalars)
        for range in Placeholders.ranges(in: scalars).reversed() { scalars.removeSubrange(range) }
        return String(String.UnicodeScalarView(scalars))
    }

    /// The text after, or nil when nothing in it changes.
    public func applied(to text: String) -> String? {
        guard !find.isEmpty else { return nil }
        let kept = Placeholders.ranges(in: Array(text.unicodeScalars)).map { range in
            let scalars = text.unicodeScalars
            return scalars.index(scalars.startIndex, offsetBy: range.lowerBound)..<scalars.index(scalars.startIndex, offsetBy: range.upperBound)
        }
        var out = ""
        var at = text.startIndex
        var from = at
        while let match = text.range(of: find, options: matchesCase ? [] : .caseInsensitive, range: from..<text.endIndex) {
            let isWord = !wholeWords || (match.lowerBound == text.startIndex || !text[text.index(before: match.lowerBound)].isLetter)
                && (match.upperBound == text.endIndex || !text[match.upperBound].isLetter)
            if isWord, !kept.contains(where: { $0.overlaps(match) }) {
                out += text[at..<match.lowerBound] + with
                at = match.upperBound
            }
            from = match.upperBound > match.lowerBound ? match.upperBound : text.index(after: match.lowerBound)
        }
        out += text[at...]
        return out == text ? nil : out
    }
}
