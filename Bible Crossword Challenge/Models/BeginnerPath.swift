import Foundation

/// The beginner journey uses ordinary puzzle records, including solves from
/// the daily rotation. No second progress store or calendar lock is needed.
enum BeginnerPath {
    static let questID = "first-week"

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

    /// The first unfinished Journey after this one: Today's Keep going row.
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
        if let path = provider.quest(id: questID),
           shouldFeature(totalCompleted: totalCompleted,
                         progress: QuestProgress(quest: path, recordsByID: recordsByID)) {
            return path
        }
        return firstUnfinishedJourney(provider: provider, recordsByID: recordsByID)
    }
}
