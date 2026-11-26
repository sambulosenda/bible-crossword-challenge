//
//  AdaptiveDifficulty.swift
//  Bible Crossword Challenge
//
//  Steers first-week and struggling players toward gentler 7×7 Minis and
//  shorter verse-first nudge timing based on their recent solve/abandon history,
//  then graduates them automatically once they log confident full-size solves.
//
//  Stored locally in UserDefaults (zero CloudKit schema changes) and pure at
//  the decision boundary (`evaluate`) so every transition is unit-tested.
//

import Foundation
import Observation

enum AdaptiveDifficulty {

    enum AttemptKind: String, Codable, Equatable, Sendable {
        case completed
        case abandoned
    }

    struct Outcome: Codable, Equatable, Sendable {
        let puzzleID: String
        let kind: AttemptKind
        let isMini: Bool
        let hintsUsed: Int
        let fillPercent: Int
    }

    enum Reason: String, Equatable, Sendable {
        /// Standard initial learning window (`totalCompleted < 3`).
        case learningWindow = "learning_window"
        /// Still inside the first week (`totalCompleted < 7`) without two
        /// clean solves yet, or heavy hint reliance on the latest full grid.
        case needsConfidentSolves = "needs_confident_solves"
        /// Last two full-size attempts ended as low-fill abandons.
        case recentFullGridAbandons = "recent_full_grid_abandons"
    }

    enum Recommendation: Equatable, Sendable {
        case standard
        case gentle(reason: Reason)

        var isGentle: Bool {
            if case .gentle = self { return true }
            return false
        }

        var reason: Reason? {
            if case .gentle(let reason) = self { return reason }
            return nil
        }
    }

    /// Matches `PlayerProfile.isStillLearning` (`totalPuzzlesCompleted < 3`).
    static let learningWindowCount = 3

    /// Rolling window kept on device — large enough to judge first-week
    /// momentum without ever holding unbounded history.
    static let maxHistory = 8

    /// Solves with at most this many hints count as confident/clean.
    static let cleanHintThreshold = 1

    /// Full-grid solves needing this many hints or more signal the player is
    /// still finding their footing.
    static let heavyHintThreshold = 4

    /// Pure decision rule. Never traps a confident player: two consecutive
    /// clean full-size solves always graduate to `.standard`.
    static func evaluate(totalCompleted: Int, history: [Outcome]) -> Recommendation {
        if totalCompleted < learningWindowCount {
            return .gentle(reason: .learningWindow)
        }

        // Fast-track graduation: two consecutive clean full-size solves mean
        // this player is comfortable on 15×15 grids right away.
        let recentFull = history.filter { !$0.isMini }
        if recentFull.count >= 2 {
            let lastTwoFull = recentFull.suffix(2)
            let confidentPair = lastTwoFull.allSatisfy {
                $0.kind == .completed && $0.hintsUsed <= cleanHintThreshold
            }
            if confidentPair {
                return .standard
            }
        }

        // Two back-to-back low-fill abandons on full grids (with no solve
        // since) gently offer a 7×7 warm-up until the player gets a win back.
        let sinceLastSolve = history.reversed().prefix { $0.kind != .completed }
        let trailingFullAbandons = sinceLastSolve.filter { !$0.isMini && $0.fillPercent < 50 }
        if trailingFullAbandons.count >= 2 {
            return .gentle(reason: .recentFullGridAbandons)
        }

        // First-week extension (solves 3–6): keep the gentler path until they
        // have at least 2 clean solves, or if their latest full-size solve
        // relied heavily on hints.
        if totalCompleted < 7 {
            let cleanSolves = history.filter {
                $0.kind == .completed && $0.hintsUsed <= cleanHintThreshold
            }.count
            let latestFullHeavyHints = recentFull.last.map {
                $0.kind == .completed && $0.hintsUsed >= heavyHintThreshold
            } ?? false
            if !history.isEmpty && (cleanSolves < 2 || latestFullHeavyHints) {
                return .gentle(reason: .needsConfidentSolves)
            }
        }

        return .standard
    }
}

/// Observable UserDefaults-backed store of recent solve/abandon outcomes.
@Observable
final class AdaptiveDifficultyStore {
    static let shared = AdaptiveDifficultyStore()

    private static let storageKey = "adaptiveDifficulty.history"
    private let defaults: UserDefaults

    private(set) var history: [AdaptiveDifficulty.Outcome]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([AdaptiveDifficulty.Outcome].self, from: data) {
            self.history = Array(decoded.suffix(AdaptiveDifficulty.maxHistory))
        } else {
            self.history = []
        }
    }

    func recommendation(totalCompleted: Int) -> AdaptiveDifficulty.Recommendation {
        AdaptiveDifficulty.evaluate(totalCompleted: totalCompleted, history: history)
    }

    func recordCompletion(puzzleID: String, isMini: Bool, hintsUsed: Int) {
        append(AdaptiveDifficulty.Outcome(
            puzzleID: puzzleID,
            kind: .completed,
            isMini: isMini,
            hintsUsed: max(0, hintsUsed),
            fillPercent: 100
        ))
    }

    func recordAbandon(puzzleID: String, isMini: Bool, fillPercent: Int) {
        // Deduplicate back-to-back abandons of the exact same puzzle so opening
        // and closing one puzzle twice doesn't look like two separate struggles.
        if let last = history.last, last.kind == .abandoned, last.puzzleID == puzzleID {
            var updated = history
            updated[updated.count - 1] = AdaptiveDifficulty.Outcome(
                puzzleID: puzzleID,
                kind: .abandoned,
                isMini: isMini,
                hintsUsed: 0,
                fillPercent: min(99, max(0, fillPercent))
            )
            save(updated)
            return
        }
        append(AdaptiveDifficulty.Outcome(
            puzzleID: puzzleID,
            kind: .abandoned,
            isMini: isMini,
            hintsUsed: 0,
            fillPercent: min(99, max(0, fillPercent))
        ))
    }

    private func append(_ outcome: AdaptiveDifficulty.Outcome) {
        var next = history
        next.append(outcome)
        if next.count > AdaptiveDifficulty.maxHistory {
            next = Array(next.suffix(AdaptiveDifficulty.maxHistory))
        }
        save(next)
    }

    private func save(_ outcomes: [AdaptiveDifficulty.Outcome]) {
        history = outcomes
        if let data = try? JSONEncoder().encode(outcomes) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
