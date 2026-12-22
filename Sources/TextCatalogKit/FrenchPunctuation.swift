import Foundation

/// French spacing and signs: a no-break space before : ; ! ? and inside « », ’ and … as single characters.
public enum FrenchPunctuation {
    public enum Issue: Sendable, Hashable, CaseIterable {
        /// A plain space where the line could break before the sign.
        case plainSpace
        /// No space at all before the sign.
        case missingSpace
        case straightApostrophe
        case threeDots
        case englishQuotes
    }

    public struct Result: Sendable, Equatable {
        public let fixed: String
        public let issues: Set<Issue>
    }

    static let wide: Unicode.Scalar = "\u{A0}"      // before : and inside « »
    static let narrow: Unicode.Scalar = "\u{202F}"  // before ; ! ?

    public static func applies(to language: String) -> Bool { language == "fr" || language.hasPrefix("fr-") || language.hasPrefix("fr_") }

    /// The text with every rule applied, and which ones it broke. Web addresses, times, code, tags and placeholders are left alone.
    public static func check(_ text: String) -> Result {
        guard text.utf8.contains(where: { [0x3A, 0x3B, 0x21, 0x3F, 0x27, 0x2E, 0x22, 0xC2, 0xE2].contains($0) }) else { return Result(fixed: text, issues: []) }
        let s = Array(text.unicodeScalars)
        let safe = Protected.mask(s)
        var issues: Set<Issue> = []
        // What to write in place of each scalar; nil keeps it.
        var change: [Int: [Unicode.Scalar]] = [:]
        var before: [Int: Unicode.Scalar] = [:]
        var after: [Int: Unicode.Scalar] = [:]

        func spaceBefore(_ i: Int, _ space: Unicode.Scalar) {
            guard i > 0 else { return }
            let previous = s[i - 1]
            if previous == " " {
                var first = i - 1
                while first > 0, s[first - 1] == " " { first -= 1 }
                guard first > 0, !s[first - 1].properties.isWhitespace else { return }
                issues.insert(.plainSpace)
                for j in first..<(i - 1) { change[j] = [] }
                change[i - 1] = [space]
            } else if !previous.properties.isWhitespace, endsWord(previous) {
                issues.insert(.missingSpace)
                before[i] = space
            }
        }

        for i in s.indices where !safe[i] {
            switch s[i] {
            case ":", ";", "!", "?":
                guard isBoundary(s, i + 1) else { continue }
                if i > 0, s[i - 1] == "!" || s[i - 1] == "?" { continue }
                spaceBefore(i, s[i] == ":" ? wide : narrow)
            case "»":
                spaceBefore(i, wide)
            case "«":
                guard i + 1 < s.count else { continue }
                if s[i + 1] == " " {
                    issues.insert(.plainSpace)
                    change[i + 1] = [wide]
                } else if !s[i + 1].properties.isWhitespace {
                    issues.insert(.missingSpace)
                    after[i] = wide
                }
            case "'":
                guard i > 0, i + 1 < s.count, s[i - 1].properties.isAlphabetic,
                      s[i + 1].properties.isAlphabetic || ["%", "{", "«", "*"].contains(s[i + 1]) else { continue }
                issues.insert(.straightApostrophe)
                change[i] = ["’"]
            case ".":
                guard i + 2 < s.count, s[i + 1] == ".", s[i + 2] == ".", i == 0 || (s[i - 1] != "." && s[i - 1] != "/"),
                      i + 3 == s.count || (s[i + 3] != "." && s[i + 3] != "/") else { continue }
                issues.insert(.threeDots)
                change[i] = ["…"]
                change[i + 1] = []
                change[i + 2] = []
            default: continue
            }
        }
        for pair in quotePairs(s, safe) {
            issues.insert(.englishQuotes)
            change[pair.lowerBound] = ["«", wide]
            change[pair.upperBound] = [wide, "»"]
        }
        guard !issues.isEmpty else { return Result(fixed: text, issues: []) }
        var out = String.UnicodeScalarView()
        for i in s.indices {
            if let space = before[i] { out.append(space) }
            out.append(contentsOf: change[i] ?? [s[i]])
            if let space = after[i] { out.append(space) }
        }
        return Result(fixed: String(out), issues: issues)
    }

    /// Pairs of “ ” or " " around words, when the text has no « of its own (inside « », “ ” is right).
    private static func quotePairs(_ s: [Unicode.Scalar], _ safe: [Bool]) -> [Range<Int>] {
        guard !s.contains("«") else { return [] }
        var pairs: [Range<Int>] = []
        var open: Int?
        for i in s.indices where !safe[i] {
            switch s[i] {
            case "“": open = i
            case "”":
                if let start = open, i > start + 1 { pairs.append(start..<i) }
                open = nil
            case "\"":
                if let start = open, s[start] == "\"" {
                    if i > start + 1, !s[i - 1].properties.isWhitespace { pairs.append(start..<i) }
                    open = nil
                } else if open == nil, i == 0 || s[i - 1].properties.isWhitespace || s[i - 1] == "(", i + 1 < s.count, !s[i + 1].properties.isWhitespace {
                    open = i
                }
            default: continue
            }
        }
        return pairs
    }

    /// A sign takes its space after a word, a number, a closing sign or a placeholder; not after "(" or a key cap.
    private static func endsWord(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || scalar.properties.numericType != nil || [")", "]", "}", "»", "”", "\"", "’", "%", "@", "*", "_", "…", ".", "\u{60}"].contains(scalar)
    }

    /// The end of the text, a space, or a sign that closes: so ":" in 12:30 or "?" in ?page=2 don't count.
    private static func isBoundary(_ s: [Unicode.Scalar], _ i: Int) -> Bool {
        guard i < s.count else { return true }
        return s[i].properties.isWhitespace || [")", "]", "»", "”", "\"", "*", "_", "!", "?", ",", "…", "\\"].contains(s[i])
    }
}

/// Parts of a text that are not words: code, web addresses, tags, placeholders.
enum Protected {
    static func mask(_ s: [Unicode.Scalar]) -> [Bool] {
        var mask = [Bool](repeating: false, count: s.count)
        func protect(_ range: ClosedRange<Int>) { for i in range { mask[i] = true } }
        var wordStart = 0
        var i = 0
        while i < s.count {
            if s[i].properties.isWhitespace { wordStart = i + 1 }
            switch s[i] {
            case "\u{60}":
                if let end = s[(i + 1)...].firstIndex(of: "\u{60}") { protect(i...end); i = end }
            case ":" where i + 2 < s.count && s[i + 1] == "/" && s[i + 2] == "/":
                var end = i
                while end + 1 < s.count, !s[end + 1].properties.isWhitespace { end += 1 }
                // A sign right after the address belongs to the sentence.
                while end > i + 2, [")", ".", ",", "!", "?", ":", ";", "»"].contains(s[end]) { end -= 1 }
                protect(wordStart...end)
                i = end
            case "{", "<", "[":
                let close: Unicode.Scalar = s[i] == "{" ? "}" : s[i] == "<" ? ">" : "]"
                guard let end = s[(i + 1)...].firstIndex(of: close), end > i + 1 else { break }
                let inner = s[(i + 1)..<end]
                let isTag = switch s[i] {
                case "{": !inner.contains(" ")
                case "<": inner.first == "/" || inner.first?.properties.isAlphabetic == true
                default: inner.first == "/" || inner.contains("=")  // Godot's [color=red]
                }
                if isTag { protect(i...end); i = end }
            case "&":
                var end = i + 1
                while end < s.count, s[end].properties.isAlphabetic || s[end] == "#" || s[end].properties.numericType != nil { end += 1 }
                if end < s.count, end > i + 1, s[end] == ";" { protect(i...end); i = end }
            case "]" where i + 1 < s.count && s[i + 1] == "(":
                // A Markdown link's address.
                if let end = s[(i + 1)...].firstIndex(of: ")"), !s[(i + 1)...end].contains(" ") { protect((i + 1)...end); i = end }
            default: break
            }
            i += 1
        }
        return mask
    }
}
