import Testing
@testable import TextCatalogKit

@Suite struct CompletionTests {
    @Test(arguments: [(0, 0, 0), (0, 3, 0), (14, 16, 87), (1999, 2000, 99), (2000, 2000, 100)])
    func percentReaches100OnlyWhenNothingIsLeft(_ done: Int, _ total: Int, _ percent: Int) {
        let completion = Completion(done: done, total: total)
        #expect(completion.percent == percent)
        #expect(completion.isComplete == (percent == 100))
    }

    @Test func addsUp() {
        var one = Completion()
        #expect(one.isEmpty && one.fraction == 0)
        one.add(isDone: true)
        one.add(isDone: false)
        #expect(one == Completion(done: 1, total: 2) && one.fraction == 0.5)
        #expect(one + Completion(done: 3, total: 3) == Completion(done: 4, total: 5))
    }
}
