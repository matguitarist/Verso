import Foundation

/// A JSON document as a tree of byte ranges, so one value can be replaced and every other byte left as it was.
struct JSONNode: Sendable {
    enum Kind: Sendable {
        case object([Member])
        case string
        case other
    }

    struct Member: Sendable {
        let key: String
        let keyRange: Range<Int>
        let value: JSONNode
    }

    let kind: Kind
    let range: Range<Int>

    var members: [Member] {
        if case .object(let members) = kind { members } else { [] }
    }

    subscript(key: String) -> JSONNode? { members.first { $0.key == key }?.value }

    func string(in bytes: [UInt8]) -> String? {
        guard case .string = kind else { return nil }
        return JSONText.decode(bytes, range)
    }
}

/// Reads bytes into a JSONNode.
struct JSONScanner {
    private let bytes: [UInt8]
    private var at = 0

    static func parse(_ bytes: [UInt8]) throws -> JSONNode {
        var scanner = JSONScanner(bytes: bytes)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { scanner.at = 3 }
        let node = try scanner.value(depth: 0)
        scanner.skipSpace()
        guard scanner.at == bytes.count else { throw scanner.broken() }
        return node
    }

    private init(bytes: [UInt8]) { self.bytes = bytes }

    private func broken() -> TextFileError {
        .unreadable(line: bytes.prefix(at).reduce(1) { $0 + ($1 == 0x0A ? 1 : 0) })
    }

    private mutating func skipSpace() {
        while at < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[at]) { at += 1 }
    }

    private mutating func value(depth: Int) throws -> JSONNode {
        guard depth < 200 else { throw broken() }
        skipSpace()
        guard at < bytes.count else { throw broken() }
        let start = at
        switch bytes[at] {
        case UInt8(ascii: "{"):
            at += 1
            var members: [JSONNode.Member] = []
            skipSpace()
            if at < bytes.count, bytes[at] == UInt8(ascii: "}") { at += 1; return JSONNode(kind: .object([]), range: start..<at) }
            while true {
                skipSpace()
                let keyRange = try string()
                skipSpace()
                try expect(UInt8(ascii: ":"))
                let child = try value(depth: depth + 1)
                members.append(.init(key: JSONText.decode(bytes, keyRange), keyRange: keyRange, value: child))
                skipSpace()
                guard at < bytes.count else { throw broken() }
                if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                try expect(UInt8(ascii: "}"))
                return JSONNode(kind: .object(members), range: start..<at)
            }
        case UInt8(ascii: "["):
            at += 1
            skipSpace()
            if at < bytes.count, bytes[at] == UInt8(ascii: "]") { at += 1; return JSONNode(kind: .other, range: start..<at) }
            while true {
                _ = try value(depth: depth + 1)
                skipSpace()
                guard at < bytes.count else { throw broken() }
                if bytes[at] == UInt8(ascii: ",") { at += 1; continue }
                try expect(UInt8(ascii: "]"))
                return JSONNode(kind: .other, range: start..<at)
            }
        case UInt8(ascii: "\""):
            return JSONNode(kind: .string, range: try string())
        default:
            // true, false, null or a number.
            while at < bytes.count, bytes[at] > 0x20, ![0x2C, 0x5D, 0x7D].contains(bytes[at]) { at += 1 }
            guard at > start, "tfn-0123456789".utf8.contains(bytes[start]) else { throw broken() }
            return JSONNode(kind: .other, range: start..<at)
        }
    }

    private mutating func expect(_ byte: UInt8) throws {
        guard at < bytes.count, bytes[at] == byte else { throw broken() }
        at += 1
    }

    /// The range of a string, quotes included.
    private mutating func string() throws -> Range<Int> {
        let start = at
        try expect(UInt8(ascii: "\""))
        while at < bytes.count {
            switch bytes[at] {
            case UInt8(ascii: "\\"): at += 2
            case UInt8(ascii: "\""): at += 1; return start..<at
            default: at += 1
            }
        }
        at = min(at, bytes.count)
        throw broken()
    }
}

/// JSON string escapes, both ways.
enum JSONText {
    static func decode(_ bytes: [UInt8], _ range: Range<Int>) -> String {
        let inner = bytes[(range.lowerBound + 1)..<(range.upperBound - 1)]
        guard inner.contains(UInt8(ascii: "\\")) else { return String(decoding: inner, as: UTF8.self) }
        return (try? JSONDecoder().decode(String.self, from: Data(bytes[range]))) ?? String(decoding: inner, as: UTF8.self)
    }

    static func encode(_ text: String, escapesSlashes: Bool = false) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "/" where escapesSlashes: out += "\\/"
            default:
                if scalar.value < 0x20 {
                    out += "\\u" + String(format: "%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}
