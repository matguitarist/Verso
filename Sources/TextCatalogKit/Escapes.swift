import Foundation

/// Backslash escapes, as C#, Android and Godot write them.
enum Escapes {
    /// How a file writes the spaces that look like plain ones: some spell them out so they can be seen.
    enum Spaces: Sendable {
        case plain, escaped

        init(_ bytes: some Sequence<UInt8>) {
            let data = Data(bytes)
            let codes = ["\\u00A0", "\\u202F", "\\u00a0", "\\u202f"]
            self = codes.contains { data.range(of: Data($0.utf8)) != nil } ? .escaped : .plain
        }

        func write(_ scalar: Unicode.Scalar) -> String? {
            guard self == .escaped else { return nil }
            return scalar == "\u{A0}" ? "\\u00A0" : scalar == "\u{202F}" ? "\\u202F" : nil
        }
    }

    /// Reads one escape at a backslash: what it stands for, and where the text goes on.
    static func read(_ s: [Unicode.Scalar], _ at: Int, longDigits: Int = 8) -> (String, Int) {
        guard at + 1 < s.count else { return ("\\", at + 1) }
        func hex(_ from: Int, _ most: Int, exactly: Bool = true) -> (String, Int)? {
            var value: UInt32 = 0, i = from
            while i < s.count, i < from + most, let digit = Character(s[i]).hexDigitValue { value = value * 16 + UInt32(digit); i += 1 }
            guard i > from, !exactly || i == from + most else { return nil }
            // Two halves of a character past U+FFFF.
            if (0xD800..<0xDC00).contains(value), i + 5 < s.count, s[i] == "\\", s[i + 1] == "u",
               let low = UInt32(String(String.UnicodeScalarView(s[(i + 2)..<(i + 6)])), radix: 16), (0xDC00..<0xE000).contains(low),
               let whole = Unicode.Scalar(0x10000 + ((value - 0xD800) << 10) + (low - 0xDC00)) { return (String(whole), i + 6) }
            return Unicode.Scalar(value).map { (String($0), i) }
        }
        switch s[at + 1] {
        case "n": return ("\n", at + 2)
        case "t": return ("\t", at + 2)
        case "r": return ("\r", at + 2)
        case "u": if let found = hex(at + 2, 4) { return found }
        case "U": if let found = hex(at + 2, longDigits) { return found }
        case "x": if let found = hex(at + 2, 4, exactly: false) { return found }
        default: break
        }
        return (String(s[at + 1]), at + 2)
    }

    static func decode(_ text: some StringProtocol, longDigits: Int = 8) -> String {
        guard text.utf8.contains(UInt8(ascii: "\\")) else { return String(text) }
        let s = Array(text.unicodeScalars)
        var out = "", at = 0
        while at < s.count {
            if s[at] == "\\" {
                let (piece, next) = read(s, at, longDigits: longDigits)
                out += piece
                at = next
            } else {
                out.unicodeScalars.append(s[at])
                at += 1
            }
        }
        return out
    }
}

/// Bytes read one after the other, with the place kept for error messages.
struct ByteReader {
    let bytes: [UInt8]
    let start: Int
    let end: Int
    var at: Int

    init(_ bytes: [UInt8], _ range: Range<Int>? = nil) {
        self.bytes = bytes
        start = range?.lowerBound ?? 0
        end = range?.upperBound ?? bytes.count
        at = start
    }

    var isAtEnd: Bool { at >= end }
    var line: Int { bytes[start..<min(at, end)].count { $0 == 0x0A } + 1 }
    var damaged: TextFileError { .unreadable(line: line) }

    func isNext(_ text: StaticString) -> Bool {
        let count = text.utf8CodeUnitCount
        guard at + count <= end else { return false }
        return (0..<count).allSatisfy { bytes[at + $0] == text.utf8Start[$0] }
    }

    /// Moves past the next occurrence of text.
    mutating func skip(past text: StaticString) throws {
        let from = at
        while !isNext(text) {
            at += 1
            if at >= end { at = from; throw damaged }
        }
        at += text.utf8CodeUnitCount
    }

    mutating func skipSpace() { while at < end, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[at]) { at += 1 } }

    /// Moves past a string in double quotes with backslash escapes; returns what is between them.
    mutating func quoted() throws -> Range<Int> {
        guard at < end, bytes[at] == 0x22 else { throw damaged }
        let from = at + 1
        at = from
        while at < end, bytes[at] != 0x22 { at += bytes[at] == 0x5C ? 2 : 1 }
        guard at < end else { at = from; throw damaged }
        at += 1
        return from..<(at - 1)
    }

    func text(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }

    /// The spaces that begin the line of a place.
    func indent(at place: Int) -> String {
        var from = place
        while from > 0, bytes[from - 1] == 0x20 || bytes[from - 1] == 0x09 { from -= 1 }
        return text(from..<place)
    }
}
