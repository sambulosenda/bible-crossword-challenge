import SwiftUI

/// Today's lead for a new player: the next of their first seven Minis.
///
/// The collection pages' card since 2026-11-03 — the puzzle's grid, where it
/// sits in the seven, what it is, one line that answers "how hard, how long",
/// and the button. It led with "Your first seven puzzles · 0 of 7 completed"
/// and an empty bar: seven things not yet done, before the puzzle itself, on
/// the card whose one job is a first solve.
struct BeginnerPathCard: View {
    let puzzle: Puzzle
    let progress: QuestProgress
    let hasEntries: Bool
    /// Cells with a letter in, "row,column".
    var filled: Set<String> = []

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // 2026-11-04, three things said once each:
        // - No bar. It measured the seven but sat under the puzzle, so it
        //   read as progress through this grid; the kicker already says
        //   "2 of 7 done", and it was the heaviest mark after the button.
        // - Size, difficulty and time on one line. "7×7 · Easy" above and
        //   "About 2 minutes" below said how big twice.
        // - "Continue" only for a grid with letters in it. After a solve the
        //   next step is new, and "Continue" promised something begun.
        // 2026-12-22: the daily card's layout, grid and all, instead of the
        // collection pages' small chip. This is the first Today a new player
        // sees, and it said "crossword" the least.
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                info
                if !typeSize.isAccessibilitySize {
                    HeroGrid(puzzle: puzzle, filled: filled)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            NavigationLink(value: BeginnerPuzzleRoute(puzzle: puzzle)) {
                // "Start Puzzle" is what the UI tests find the hero by.
                Label(hasEntries ? "Continue" : "Start Puzzle", systemImage: "play.fill")
            }
            .buttonStyle(.pillAccent)
            .accessibilityIdentifier("beginnerPathPlay")
            .accessibilityHint("Opens \(puzzle.title), an easy mini crossword")
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .elevatedCard(cornerRadius: Theme.featureCornerRadius)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(kicker)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(puzzle.title)
                    .font(.title2.bold())
            }
            Text("\(puzzle.difficulty.label) · About 2 min")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(note)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var note: String {
        progress.steppedToday
            ? "The next one is ready when you are."
            : "Verse hints help you along."
    }

    /// "Your first seven · step 1 of 7" before the first solve — the puzzle's
    /// place, not a count of what's left — then "3 of 7 done".
    private var kicker: String {
        progress.solved == 0
            ? "Your first seven · step 1 of \(progress.total)"
            : "Your first seven · \(QuestProgress.countLine(progress))"
    }
}
