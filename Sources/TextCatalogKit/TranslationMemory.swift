import Foundation

/// Every translation of every project, found again by its English. One target language.
public struct TranslationMemory: Sendable {
    public struct Suggestion: Sendable, Equatable, Identifiable {
        public let english: String
        public let translation: String
        /// 1 when the English is the same.
        public let score: Double
        /// Where it is used, most uses first.
        public let projects: [String]
        public let count: Int
        public var id: String { english + "\u{0}" + translation }
    }

    private struct Use: Sendable {
        let translation: String
        let project: String
    }

    private struct Source: Sendable {
        let english: String
        let folded: [Unicode.Scalar]
        var uses: [String: Use] = [:]
    }

    private var sources: [Source] = []
    private var byEnglish: [String: Int] = [:]
    private var byWord: [String: [Int]] = [:]

    public init() {}

    /// Records the translation of one text, replacing what that text had; nil forgets it.
    public mutating func set(id: String, english: String, translation: String?, project: String) {
        let index: Int
        if let known = byEnglish[english] {
            index = known
        } else {
            guard translation != nil else { return }
            index = sources.count
            let folded = Self.fold(english)
            sources.append(Source(english: english, folded: Array(folded.unicodeScalars)))
            byEnglish[english] = index
            for word in Self.words(folded) { byWord[word, default: []].append(index) }
        }
        sources[index].uses[id] = translation.map { Use(translation: $0, project: project) }
    }

    /// Different translations of the same English. Spacing or numbered placeholders alone don't make a difference.
    public func versions(of english: String) -> Int {
        guard let index = byEnglish[english] else { return 0 }
        var found: Set<String> = []
        for use in sources[index].uses.values { found.insert(Placeholders.withoutPlainPositions(Self.plainSpaces(use.translation))) }
        return found.count
    }

    /// The same English first, most used translation first, then similar English by how close it is.
    /// The text asking (id) isn't its own suggestion.
    public func suggestions(for english: String, excluding id: String? = nil, limit: Int = 6) -> [Suggestion] {
        let folded = Self.fold(english)
        let wanted = Array(folded.unicodeScalars)
        guard !wanted.isEmpty, wanted.count <= 600 else { return [] }
        var candidates: Set<Int> = []
        // The rarest words find the closest texts; common ones ("the") would bring thousands.
        let lists = Self.words(folded).compactMap { byWord[$0] }.sorted { $0.count < $1.count }
        for list in lists where candidates.count < 400 || list.count < 100 { candidates.formUnion(list.prefix(1500)) }
        if let same = byEnglish[english] { candidates.insert(same) }

        var scored: [(index: Int, score: Double)] = []
        for index in candidates {
            if sources[index].english == english { scored.append((index, 1)); continue }
            let other = sources[index].folded
            let longest = max(wanted.count, other.count), shortest = min(wanted.count, other.count)
            guard Double(shortest) >= Double(longest) * 0.6 else { continue }
            let distance = Self.distance(wanted, other, atMost: Int(Double(longest) * 0.4))
            let score = min(0.99, 1 - Double(distance) / Double(longest))
            if score >= 0.6 { scored.append((index, score)) }
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : sources[$0.index].english < sources[$1.index].english }

        var found: [Suggestion] = []
        for (index, score) in scored where found.count < limit {
            var groups: [String: [String: Int]] = [:]
            for (user, use) in sources[index].uses where user != id { groups[use.translation, default: [:]][use.project, default: 0] += 1 }
            let ordered = groups.map { translation, projects in
                Suggestion(english: sources[index].english, translation: translation, score: score,
                           projects: projects.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key),
                           count: projects.values.reduce(0, +))
            }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.translation < $1.translation }
            for suggestion in ordered where found.count < limit && !found.contains(where: { $0.translation == suggestion.translation }) { found.append(suggestion) }
        }
        return found
    }

    static func plainSpaces(_ text: String) -> String {
        guard text.utf8.contains(where: { $0 == 0xC2 || $0 == 0xE2 }) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.map { $0 == "\u{A0}" || $0 == "\u{202F}" ? " " : $0 }))
    }

    static func fold(_ text: String) -> String { text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func words(_ folded: String) -> Set<String> {
        Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    /// Letters to add, drop or change to go from one to the other; anything past atMost is as far as atMost + 1.
    static func distance(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar], atMost limit: Int) -> Int {
        if abs(a.count - b.count) > limit { return limit + 1 }
        var row = Array(0...b.count)
        for i in 0..<a.count {
            var corner = row[0]
            row[0] = i + 1
            var best = row[0]
            for j in 0..<b.count {
                let next = min(row[j] + 1, row[j + 1] + 1, corner + (a[i] == b[j] ? 0 : 1))
                corner = row[j + 1]
                row[j + 1] = next
                best = min(best, next)
            }
            if best > limit { return limit + 1 }
        }
        return row[b.count]
    }
}
