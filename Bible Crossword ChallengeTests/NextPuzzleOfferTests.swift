//
//  NextPuzzleOfferTests.swift
//  Bible Crossword ChallengeTests
//
//  When the completion screen offers a Premium puzzle by name, and which one:
//  only with nothing free left, once a day, and never a puzzle the player
//  could already open.
//

import Testing
import Foundation
@testable import Bible_Crossword_Challenge

@MainActor
struct NextPuzzleOfferTests {

    private let provider = PuzzleProvider()
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    // MARK: - When

    private func due() -> NextPuzzleOffer.State {
        NextPuzzleOffer.State(
            isPremium: false, finishedToday: true, screenIsTaken: false,
            lastShown: nil, now: now, calendar: utc
        )
    }

    @Test func dueOnceTheDaysPuzzlesAreDone() {
        #expect(NextPuzzleOffer.isDue(due()))
    }

    @Test func waitsWhileThereIsSomethingFreeOrAnotherAsk() {
        var s = due()
        s.finishedToday = false
        #expect(!NextPuzzleOffer.isDue(s))
        s = due()
        s.screenIsTaken = true
        #expect(!NextPuzzleOffer.isDue(s))
    }

    @Test func neverForPremium() {
        var s = due()
        s.isPremium = true
        #expect(!NextPuzzleOffer.isDue(s))
    }

    @Test func onceADayAndBackTheNext() {
        var s = due()
        s.lastShown = now.addingTimeInterval(-60)
        #expect(!NextPuzzleOffer.isDue(s))
        s.lastShown = utc.date(byAdding: .day, value: -1, to: now)
        #expect(NextPuzzleOffer.isDue(s))
    }

    // MARK: - Which

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    /// The pick over the bundled packs, as the completion screen asks for it.
    private func pick(
        on day: Date, solved: Set<String> = [], isOpen: (Puzzle) -> Bool = { _ in false }
    ) -> NextPuzzleOffer.Pick? {
        let packs = provider.availablePacks(on: day)
        let thisWeeks = PuzzlePack.thisWeeksSet(in: packs, on: day)?.id
        let records = solved.map { PuzzleRecord(puzzleID: $0, isCompleted: true) }
        return NextPuzzleOffer.pick(
            from: packs, dayIndex: provider.dayIndex(for: day), recordsByID: records.byPuzzleID,
            puzzlesIn: { provider.puzzles(in: $0) }, isOpen: isOpen,
            isThisWeeks: { $0.id == thisWeeks }
        )
    }

    @Test func theSeasonsPackComesFirstOnceItsFreePuzzleIsPlayed() {
        let day = date(2026, 12, 22)
        #expect(pick(on: day, solved: ["pack-advent-001"])?.pack.id == "advent")
        // Unplayed, the free one is the better next step: Advent isn't sold.
        #expect(pick(on: day)?.pack.isSeasonal == false)
    }

    @Test func thisWeeksSetComesFirstAndAnOldSetDoesNot() {
        let free: Set = ["pack-week-epiphany-002"]
        #expect(pick(on: date(2027, 1, 8), solved: free)?.pack.id == "week-epiphany")
        // Eight weeks after the last bundled set: evergreen, never "weekly".
        #expect(pick(on: date(2027, 6, 1))?.pack.isWeekly == false)
    }

    @Test func offersOnlyLockedUnsolvedPuzzles() throws {
        for offset in 0..<120 {
            let day = try #require(Calendar.current.date(byAdding: .day, value: offset, to: date(2026, 12, 22)))
            let access = PuzzleAccess(provider: provider, date: day)
            let isOpen = { (p: Puzzle) in access.canPlay(p, isPremium: false, hasProgress: false) }
            let offer = try #require(pick(on: day, isOpen: isOpen), "Nothing to offer on \(day)")
            #expect(offer.pack.isPremium)
            #expect(!offer.pack.canPlay(offer.puzzle.id, isPremium: false))
            #expect(!isOpen(offer.puzzle))
            #expect(offer.pack.puzzleIDs.contains(offer.puzzle.id))
        }
    }

    @Test func aSolvedPuzzleIsNeverOffered() throws {
        let day = date(2027, 6, 1)
        let first = try #require(pick(on: day))
        let second = try #require(pick(on: day, solved: [first.puzzle.id]))
        #expect(second != first)
    }

    @Test func theNextDayNamesAnotherPuzzle() {
        #expect(pick(on: date(2027, 6, 1)) != pick(on: date(2027, 6, 2)))
    }

    @Test func nothingLeftToSellIsNoOffer() {
        let everything = Set(provider.packs.flatMap(\.puzzleIDs))
        #expect(pick(on: date(2027, 6, 1), solved: everything) == nil)
    }
}
