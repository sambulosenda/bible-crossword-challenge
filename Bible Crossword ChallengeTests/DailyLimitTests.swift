//
//  DailyLimitTests.swift
//  Bible Crossword ChallengeTests
//
//  Seven free Dailies for new installs, then Premium. The mistakes that would
//  hurt: taking the Daily from someone who had the app before, locking the
//  Mini or anything free with it, and counting a puzzle that isn't a Daily.
//

import Foundation
import StoreKit
import Testing
@testable import Bible_Crossword_Challenge

@MainActor
struct DailyLimitTests {
    private let provider = PuzzleProvider.shared

    private func records(solved: [String], started: [String] = []) -> [String: PuzzleRecord] {
        (solved.map { PuzzleRecord(puzzleID: $0, isCompleted: true) }
            + started.map { PuzzleRecord(puzzleID: $0, isCompleted: false) }).byPuzzleID
    }

    private func limit(solved: [String], started: [String] = [], applies: Bool = true) -> DailyLimit {
        .current(provider: provider, recordsByID: records(solved: solved, started: started), applies: applies)
    }

    /// Dailies that count: in no free pack or Journey.
    private var counted: [Puzzle] {
        let none = limit(solved: [])
        return provider.puzzles.filter { none.counts($0.id) }
    }
    private var sevenSolved: [String] { counted.prefix(7).map(\.id) }

    // MARK: - Who has it

    @Test("only a copy first downloaded from the limit's build on", arguments: [
        ("59", false), ("9", false), ("1", false), ("60", true), ("61", true), ("112", true),
        ("60.1", true), ("59.9", false), ("", false), ("abc", false),
    ])
    func productionGoesByFirstBuild(build: String, limited: Bool) {
        #expect(DailyLimitInstall.applies(
            environment: AppStore.Environment.production.rawValue, originalBuild: build) == limited)
    }

    /// Apple says "1.0" to everyone in the sandbox. App Review and TestFlight
    /// have to meet what a new player will.
    @Test func sandboxCountsAsNew() {
        #expect(DailyLimitInstall.applies(
            environment: AppStore.Environment.sandbox.rawValue, originalBuild: "1.0"))
        #expect(!DailyLimitInstall.applies(
            environment: AppStore.Environment.xcode.rawValue, originalBuild: "1"))
        #expect(!DailyLimitInstall.applies(environment: "Later", originalBuild: "99"))
    }

    @Test func anExistingPlayerIsNeverLocked() {
        let old = limit(solved: provider.puzzles.map(\.id), applies: false)
        #expect(old == .none)
        #expect(!old.isReached && old.notice == nil && old.noticeAfterSolve == nil)
        #expect(!old.locks(counted[8], hasProgress: false, isPremium: false))
    }

    // MARK: - The count

    @Test func countsSolvedDailiesOnly() {
        #expect(limit(solved: Array(sevenSolved.prefix(6))).left == 1)
        #expect(limit(solved: sevenSolved).isReached)
        // Started, Minis, the week's Special and pack puzzles use nothing up.
        #expect(limit(solved: [], started: sevenSolved).left == 7)
        let others = provider.minis.map(\.id) + provider.sundays.map(\.id)
            + provider.allPuzzles.map(\.id).filter { $0.hasPrefix("pack-") }
        #expect(limit(solved: others).left == 7)
        #expect(limit(solved: counted.prefix(12).map(\.id)).left == 0)
    }

    @Test func stepsOfAnythingFreeDoNotCount() throws {
        let beginnings = try #require(provider.quest(id: "beginnings"))
        let firstSteps = try #require(provider.pack(id: "first-steps"))
        let free = beginnings.puzzleIDs + firstSteps.puzzleIDs
        #expect(limit(solved: free).left == 7)
        let reached = limit(solved: sevenSolved)
        for id in free {
            let puzzle = try #require(provider.puzzle(id: id))
            #expect(!reached.locks(puzzle, hasProgress: false, isPremium: false), "\(id) is part of something free")
        }
    }

    // MARK: - What it locks

    @Test func locksOnlyANewDailyForAFreePlayer() throws {
        let reached = limit(solved: sevenSolved)
        let next = counted[7]
        #expect(reached.locks(next, hasProgress: false, isPremium: false))
        #expect(!reached.locks(next, hasProgress: true, isPremium: false), "begun is theirs")
        #expect(!reached.locks(next, hasProgress: false, isPremium: true))
        #expect(!reached.locks(next, hasProgress: false, isPremium: false, challengedIDs: [next.id]))
        for free in [provider.minis.first, provider.sundays.first] {
            #expect(!reached.locks(try #require(free), hasProgress: false, isPremium: false))
        }
        #expect(!limit(solved: Array(sevenSolved.prefix(6))).locks(next, hasProgress: false, isPremium: false))
    }

    @Test func theWeeksDailiesLeaveTheFreeWindowAndTheMinisStay() throws {
        let open = PuzzleAccess(provider: provider)
        let shut = PuzzleAccess(provider: provider, dailyLimit: limit(solved: sevenSolved))
        let day = Date()
        for back in 0..<PuzzleAccess.windowLength {
            let date = try #require(Calendar.current.date(byAdding: .day, value: -back, to: day))
            let daily = try #require(provider.dailyPuzzle(for: date))
            let mini = try #require(provider.dailyMini(for: date))
            #expect(open.canPlay(daily, isPremium: false, hasProgress: false))
            #expect(shut.canPlay(daily, isPremium: false, hasProgress: false) == !limit(solved: []).counts(daily.id))
            #expect(shut.canPlay(daily, isPremium: true, hasProgress: false))
            #expect(shut.canPlay(daily, isPremium: false, hasProgress: true))
            #expect(shut.canPlay(mini, isPremium: false, hasProgress: false))
        }
        let special = try #require(provider.sundaySpecial())
        #expect(shut.canPlay(special, isPremium: false, hasProgress: false))
    }

    // MARK: - What it says

    @Test func saysHowManyAreLeftBeforeTheyRunOut() {
        let after = (0...7).map { limit(solved: counted.prefix($0).map(\.id)) }
        #expect(after.map(\.notice) == [
            nil, nil, nil, nil, "3 free Dailies left", "2 free Dailies left", "Your last free Daily", nil,
        ])
        #expect(after[3].noticeAfterSolve == nil)
        #expect(after[4].noticeAfterSolve == "3 free Dailies left")
        #expect(after[6].noticeAfterSolve == "1 free Daily left")
        #expect(after[7].noticeAfterSolve == "That was your last free Daily")
    }

    @Test func offersTodaysThenTomorrows() {
        let reached = limit(solved: sevenSolved)
        let (today, tomorrow) = (counted[7], counted[8])
        func offer(_ limit: DailyLimit, isPremium: Bool = false, begun: Set<String> = []) -> DailyLimit.Offer? {
            limit.offer(today: today, tomorrow: tomorrow, isPremium: isPremium) { begun.contains($0.id) }
        }
        #expect(offer(reached) == .init(puzzle: today, isTomorrows: false))
        // Today's was the last free one.
        #expect(offer(reached, begun: [today.id]) == .init(puzzle: tomorrow, isTomorrows: true))
        #expect(offer(reached, begun: [today.id, tomorrow.id]) == nil)
        #expect(offer(reached, isPremium: true) == nil)
        #expect(offer(limit(solved: [])) == nil)
    }

    // MARK: - Where else a Daily is offered

    @Test func theShortGamesHandOnToTheMiniInstead() throws {
        let daily = try #require(provider.dailyPuzzle())
        let mini = try #require(provider.dailyMini())
        func next(finished: Set<String>) -> String? {
            ClueOfTheDay.nextPuzzle(on: Date(), provider: provider, isLocked: { $0.id == daily.id }) {
                finished.contains($0.id)
            }?.id
        }
        #expect(next(finished: []) == mini.id)
        #expect(next(finished: [mini.id]) == nil)
    }

    @Test func theWidgetIsToldWhichDailiesAreLocked() throws {
        func locked(_ isLocked: @escaping (Puzzle) -> Bool) -> [Bool] {
            WidgetBridge.boards(from: Date(), provider: provider, calendar: .current, isLocked: isLocked)
                .compactMap { $0["dailyLocked"] as? Bool }
        }
        #expect(locked { _ in true } == Array(repeating: true, count: WidgetBridge.verseDays))
        #expect(!locked { _ in false }.contains(true))
    }
}
