//
//  FirstRunAsksTests.swift
//  Bible Crossword ChallengeTests
//
//  The new player's reminder and Premium pages, and the practice clue that
//  comes before them.
//

import Testing
import Foundation
@testable import Bible_Crossword_Challenge

struct FirstRunAsksTests {
    private func reminderState(completed: Int) -> ReminderAsk.State {
        ReminderAsk.State(
            remindersEnabled: false, permissionUndetermined: true, totalCompleted: completed,
            completionAsksShown: 0, lastAskDay: nil, askedThisSession: false
        )
    }

    @Test("the reminder leads the offer, and each is dropped when it has nothing to ask")
    func pages() {
        #expect(FirstRunAsks.plan(isPremium: false, reminderDue: true)?.pages == [.reminder, .offer])
        #expect(FirstRunAsks.plan(isPremium: false, reminderDue: false)?.pages == [.offer])
        #expect(FirstRunAsks.plan(isPremium: true, reminderDue: true)?.pages == [.reminder])
        #expect(FirstRunAsks.plan(isPremium: true, reminderDue: false) == nil)
    }

    @Test("no reminder ask before a puzzle is solved")
    func reminderWaitsForASolve() {
        #expect(!ReminderAsk.decide(.onboarding, reminderState(completed: 0)))
        #expect(ReminderAsk.decide(.onboarding, reminderState(completed: 1)))
    }

    /// Plays `typed` the way the page does and returns what the blanks hold,
    /// starting from `given`.
    @MainActor
    private func play(_ typed: String, startingFrom given: [MiniPoint: Character]? = nil) -> String {
        var entries = given ?? [:]
        for letter in typed {
            guard let target = MiniCrossword.firstSolveBlanks.first(where: { entries[$0] == nil }) else { break }
            guard !MiniCrossword.repeatsShownLetter(letter, at: target, entries: entries) else { continue }
            entries[target] = letter
        }
        return String(MiniCrossword.firstSolveBlanks.compactMap { entries[$0] })
    }

    @Test("a letter the word already shows isn't a guess; a wrong one still is")
    @MainActor
    func repeatedLetters() {
        let given: [MiniPoint: Character] = [MiniCrossword.firstSolveBlanks[0]: "R"]
        #expect(play("RK") == "RK")
        #expect(play("ARK") == "RK")
        #expect(play("RK", startingFrom: given) == "RK")
        #expect(play("ARK", startingFrom: given) == "RK")
        #expect(play("QK") == "QK")
        #expect(play("KR") == "KR")
        #expect(play("QQ") == "QQ")
    }
}
