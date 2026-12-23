import Testing
@testable import Bible_Crossword_Challenge

struct DayChainTests {
    private let provider = PuzzleProvider.shared

    @Test func eachOfTheDaysPuzzlesHandsOnToTheOther() throws {
        let daily = try #require(provider.dailyPuzzle())
        let mini = try #require(provider.dailyMini())
        func next(after puzzle: Puzzle, solved: Set<String>) -> String? {
            DayChain.next(after: puzzle, daily: daily, mini: mini) { solved.contains($0.id) }?.id
        }
        #expect(next(after: daily, solved: [daily.id]) == mini.id)
        #expect(next(after: mini, solved: [mini.id]) == daily.id)
        #expect(next(after: daily, solved: [daily.id, mini.id]) == nil)
        #expect(next(after: mini, solved: [daily.id, mini.id]) == nil)
    }

    /// A past Daily or a pack puzzle isn't part of today's pair.
    @Test func otherFullPuzzlesLeadNowhere() throws {
        let daily = try #require(provider.dailyPuzzle())
        let other = try #require(provider.puzzle(id: daily.id == "daily-020" ? "daily-060" : "daily-020"))
        #expect(DayChain.next(after: other, daily: daily, mini: provider.dailyMini()) { _ in false } == nil)
    }

    @Test func aMissingPoolOffersNothing() throws {
        let daily = try #require(provider.dailyPuzzle())
        #expect(DayChain.next(after: daily, daily: daily, mini: nil) { _ in false } == nil)
    }
}
