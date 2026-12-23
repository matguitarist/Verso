/// How many of a group's texts are translated, and how many of those a person verified.
public struct Completion: Hashable, Sendable {
    public var done: Int
    public var verified: Int
    public var total: Int

    public init(done: Int = 0, verified: Int = 0, total: Int = 0) {
        self.done = done
        self.verified = verified
        self.total = total
    }

    public var isEmpty: Bool { total == 0 }
    public var isComplete: Bool { total > 0 && done >= total }
    public var isVerified: Bool { isComplete && verified >= total }
    public var fraction: Double { share(done) }
    public var verifiedFraction: Double { share(verified) }
    /// Rounded down, so 100 means that nothing is left.
    public var percent: Int { total == 0 ? 0 : min(100, max(0, done * 100 / total)) }

    private func share(_ count: Int) -> Double { total == 0 ? 0 : min(1, max(0, Double(count) / Double(total))) }

    public mutating func add(isDone: Bool, isVerified: Bool = false) {
        total += 1
        if isDone { done += 1 }
        if isVerified { verified += 1 }
    }

    public static func + (a: Self, b: Self) -> Self { Self(done: a.done + b.done, verified: a.verified + b.verified, total: a.total + b.total) }
}
