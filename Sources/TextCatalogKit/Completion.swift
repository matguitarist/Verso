/// How many of a group's texts are translated.
public struct Completion: Hashable, Sendable {
    public var done: Int
    public var total: Int

    public init(done: Int = 0, total: Int = 0) {
        self.done = done
        self.total = total
    }

    public var isEmpty: Bool { total == 0 }
    public var isComplete: Bool { total > 0 && done >= total }
    public var fraction: Double { total == 0 ? 0 : min(1, max(0, Double(done) / Double(total))) }
    /// Rounded down, so 100 means that nothing is left.
    public var percent: Int { total == 0 ? 0 : min(100, max(0, done * 100 / total)) }

    public mutating func add(isDone: Bool) {
        total += 1
        if isDone { done += 1 }
    }

    public static func + (a: Self, b: Self) -> Self { Self(done: a.done + b.done, total: a.total + b.total) }
}
