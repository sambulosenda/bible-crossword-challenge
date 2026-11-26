//
//  AdaptiveDifficultyTests.swift
//  Bible Crossword ChallengeTests
//
//  Verifies adaptive first-week difficulty rules: learning-window floor,
//  first-week gentle steering, fast-track graduation on confident full-grid
//  solves, back-to-back full-grid abandon recovery, and store deduplication.
//

import Foundation
import Testing
@testable import Bible_Crossword_Challenge

struct AdaptiveDifficultyTests {

    private func completed(_ id: String, isMini: Bool = false, hints: Int = 0) -> AdaptiveDifficulty.Outcome {
        AdaptiveDifficulty.Outcome(puzzleID: id, kind: .completed, isMini: isMini, hintsUsed: hints, fillPercent: 100)
    }

    private func abandoned(_ id: String, isMini: Bool = false, fill: Int = 10) -> AdaptiveDifficulty.Outcome {
        AdaptiveDifficulty.Outcome(puzzleID: id, kind: .abandoned, isMini: isMini, hintsUsed: 0, fillPercent: fill)
    }

    @Test("learning window always steers gently regardless of history")
    func learningWindowAlwaysGentle() {
        #expect(AdaptiveDifficulty.evaluate(totalCompleted: 0, history: []) == .gentle(reason: .learningWindow))
        #expect(AdaptiveDifficulty.evaluate(totalCompleted: 2, history: [
            completed("daily-1", hints: 0),
            completed("daily-2", hints: 0),
        ]) == .gentle(reason: .learningWindow))
    }

    @Test("first-week player with heavy hints stays on gentle path")
    func firstWeekHeavyHintsStaysGentle() {
        let history = [
            completed("mini-1", isMini: true, hints: 3),
            completed("mini-2", isMini: true, hints: 2),
            completed("daily-1", isMini: false, hints: 5),
        ]
        #expect(
            AdaptiveDifficulty.evaluate(totalCompleted: 3, history: history)
                == .gentle(reason: .needsConfidentSolves)
        )
    }

    @Test("two consecutive clean full-size solves graduate immediately inside first week")
    func twoCleanFullSolvesGraduateFast() {
        let history = [
            completed("mini-1", isMini: true, hints: 4),
            completed("daily-1", isMini: false, hints: 0),
            completed("daily-2", isMini: false, hints: 1),
        ]
        #expect(AdaptiveDifficulty.evaluate(totalCompleted: 4, history: history) == .standard)
    }

    @Test("two back-to-back low-fill full-grid abandons offer gentle recovery and clear on next solve")
    func consecutiveFullAbandonsRecoverAndClear() {
        let struggling = [
            completed("daily-1", isMini: false, hints: 0),
            abandoned("daily-2", isMini: false, fill: 15),
            abandoned("daily-3", isMini: false, fill: 0),
        ]
        #expect(
            AdaptiveDifficulty.evaluate(totalCompleted: 12, history: struggling)
                == .gentle(reason: .recentFullGridAbandons)
        )

        // One solve (even a Mini warm-up) clears the trailing abandon streak.
        let recovered = struggling + [completed("mini-10", isMini: true, hints: 0)]
        #expect(AdaptiveDifficulty.evaluate(totalCompleted: 13, history: recovered) == .standard)
    }

    @Test("store deduplicates repeated abandons of the same puzzle and persists rolling cap")
    func storeDeduplicatesAndCapsHistory() {
        let suiteName = "AdaptiveDifficultyTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AdaptiveDifficultyStore(defaults: defaults)
        store.recordAbandon(puzzleID: "daily-001", isMini: false, fillPercent: 5)
        store.recordAbandon(puzzleID: "daily-001", isMini: false, fillPercent: 20)
        #expect(store.history.count == 1)
        #expect(store.history[0].fillPercent == 20)
        // One puzzle abandoned twice does not look like two distinct struggles.
        #expect(store.recommendation(totalCompleted: 10) == .standard)

        // Second distinct full-grid abandon triggers gentle recovery.
        store.recordAbandon(puzzleID: "daily-002", isMini: false, fillPercent: 10)
        #expect(store.recommendation(totalCompleted: 10) == .gentle(reason: .recentFullGridAbandons))

        // Survives reload and enforces maxHistory.
        for i in 1...12 {
            store.recordCompletion(puzzleID: "daily-\(i)", isMini: false, hintsUsed: 0)
        }
        let reloaded = AdaptiveDifficultyStore(defaults: defaults)
        #expect(reloaded.history.count == AdaptiveDifficulty.maxHistory)
        #expect(reloaded.recommendation(totalCompleted: 20) == .standard)
    }
}
