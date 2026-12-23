import Foundation

/// The beginner journey uses ordinary puzzle records, including solves from
/// the daily rotation. No second progress store or calendar lock is needed.
enum BeginnerPath {
    static let questID = "first-week"
    /// The free starter pack, held back while this path leads Today — see
    /// `holdsBack`.
    static let starterPackID = "first-steps"

    static func contains(_ puzzle: Puzzle, provider: PuzzleProvider) -> Bool {
        provider.quest(id: questID)?.puzzleIDs.contains(puzzle.id) == true
    }

    static func next(provider: PuzzleProvider, recordsByID: [String: PuzzleRecord]) -> Puzzle? {
        guard let quest = provider.quest(id: questID) else { return nil }
        return provider.puzzles(in: quest).first { recordsByID[$0.id]?.isCompleted != true }
    }

    static func shouldFeature(totalCompleted: Int, progress: QuestProgress) -> Bool {
        !progress.isComplete && (totalCompleted < 7 || progress.solved > 0)
    }

    /// Whether this path is Today's lead card.
    static func leadsToday(
        provider: PuzzleProvider, recordsByID: [String: PuzzleRecord], totalCompleted: Int
    ) -> Bool {
        guard let quest = provider.quest(id: questID) else { return false }
        return shouldFeature(totalCompleted: totalCompleted,
                             progress: QuestProgress(quest: quest, recordsByID: recordsByID))
    }

    /// Today shows one way to begin at a time. A new player saw three that
    /// sounded alike: Your First Seven, the First Steps pack and the
    /// Beginnings Journey (2026-12-22). The other two wait for this path,
    /// unless the player has already solved something in them: that is their
    /// progress, not a second offer. Both stay in the Puzzles tab throughout.
    static func holdsBack(solved: Int, whilePathLeads leads: Bool) -> Bool {
        leads && solved == 0
    }

    /// The Journey the player is partway through: Today's Keep going row,
    /// which lists only what's begun (2026-12-22). Begun is step one solved:
    /// a Journey's later steps are dailies too, and a player who had met one
    /// there read "Step 1 of 5 is ready" for a Journey they never opened.
    /// A Premium one never counts for a free player: they can't have begun it,
    /// only met its first step as a daily, and the row was an advert.
    static func startedJourney(
        provider: PuzzleProvider, recordsByID: [String: PuzzleRecord], isPremium: Bool
    ) -> QuestLine? {
        provider.quests.first {
            guard isPremium || !$0.isPremium else { return false }
            let progress = QuestProgress(quest: $0, recordsByID: recordsByID)
            let begun = $0.puzzleIDs.first.flatMap { recordsByID[$0] }?.isCompleted == true
            return $0.id != questID && begun && !progress.isComplete
        }
    }

    /// The first unfinished Journey after this one, begun or not.
    static func firstUnfinishedJourney(
        provider: PuzzleProvider, recordsByID: [String: PuzzleRecord]
    ) -> QuestLine? {
        provider.quests.first {
            $0.id != questID && !QuestProgress(quest: $0, recordsByID: recordsByID).isComplete
        }
    }

    /// The Journey the player is on, as Today shows it: this path while it
    /// leads Today, otherwise Keep going's. Profile took the first unfinished
    /// Journey of all, this one, so a regular who never began it was told to
    /// "Start a Journey" three steps into Beginnings.
    static func currentJourney(
        provider: PuzzleProvider, recordsByID: [String: PuzzleRecord], totalCompleted: Int
    ) -> QuestLine? {
        if leadsToday(provider: provider, recordsByID: recordsByID, totalCompleted: totalCompleted) {
            return provider.quest(id: questID)
        }
        return firstUnfinishedJourney(provider: provider, recordsByID: recordsByID)
    }
}
