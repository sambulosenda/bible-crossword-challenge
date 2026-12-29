import SwiftUI

/// Today's lead for a new player: the next of their first seven Minis, as the
/// daily's poster (`HeroPoster`). It says where the puzzle sits in the seven,
/// how hard and how long, once each, and has no bar: one under the puzzle read
/// as progress through this grid.
struct BeginnerPathCard: View {
    let puzzle: Puzzle
    let progress: QuestProgress
    let hasEntries: Bool
    /// The player's letters so far, keyed "row,column".
    var letters: [String: String] = [:]

    var body: some View {
        let route = BeginnerPuzzleRoute(puzzle: puzzle)
        HeroPoster(
            puzzle: puzzle, route: route, letters: letters, kicker: kicker,
            spokenLabel: "\(kicker). \(puzzle.title). \(effort)"
        ) {
            Text(effort)
        } action: {
            NavigationLink(value: route) {
                // "Continue" only for a grid with letters in it: after a solve
                // the next step is new. "Start Puzzle" is what the UI tests
                // find the hero by.
                Label(hasEntries ? "Continue" : "Start Puzzle", systemImage: "play.fill")
            }
            .buttonStyle(.pillOnColor)
            .accessibilityIdentifier("beginnerPathPlay")
            .accessibilityHint("Opens \(puzzle.title), an easy mini crossword")
        }
    }

    private var effort: String { "\(puzzle.difficulty.label) · About 2 min" }

    /// "Your first seven · step 1 of 7" before the first solve — the puzzle's
    /// place, not a count of what's left — then "3 of 7 done".
    private var kicker: String {
        progress.solved == 0
            ? "Your first seven · step 1 of \(progress.total)"
            : "Your first seven · \(QuestProgress.countLine(progress))"
    }
}
