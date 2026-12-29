//
//  JourneyView.swift
//  Bible Crossword Challenge
//
//  Where a player's solving has taken them through Scripture. Achievements are
//  discrete; this is the continuous view — "I've been through twelve books".
//
//  Two thirds of the canon has no puzzle written for it yet, which is the fact
//  that shapes the whole screen. A grid of sixty-six cells mostly greyed out
//  reads as a scolding for work the player was never offered, so books with no
//  puzzles are drawn as absent rather than unfinished, and progress counts
//  against what actually exists.
//

import SwiftUI
import SwiftData

struct JourneyView: View {
    /// Which surface pushed it — `read_tab`, or `profile`.
    var source: String = "read_tab"

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.analytics) private var analytics
    @Environment(\.challengeService) private var challengeService
    @Environment(StoreService.self) private var store
    @Query private var records: [PuzzleRecord]

    /// Recomputed when the records change — solving a puzzle elsewhere and
    /// coming back should move the map.
    @State private var rows: [BibleJourney.BookProgress] = []
    /// The book to open next, the one Profile's button names.
    @State private var nextBook: BibleCanon.Book?
    @State private var didLogOpen = false

    var body: some View {
        // The summary and legend on the left of a wide window, the map on
        // the right.
        CardColumns {
            summaryCard
            legendNote
        } more: {
            testamentSection(.old)
            testamentSection(.new)
        }
        .background(Theme.background)
        // "Books explored", not "Your journey": the Packs tab calls its paced
        // runs Journeys, and one word for two features made both harder to find.
        .navigationTitle("Books explored")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            reload()
            // Once a visit: `onAppear` runs again on the pop back from a
            // puzzle opened here, and the open would count twice.
            guard !didLogOpen else { return }
            didLogOpen = true
            analytics.log(.journeyOpened(source: source))
        }
        .onChange(of: records.count, reload)
    }

    private func reload() {
        let solved = Set(records.filter(\.isCompleted).map(\.puzzleID))
        rows = BibleJourney.progress(
            completedPuzzleIDs: solved,
            puzzles: puzzleProvider.allPuzzles
        )
        nextBook = BibleJourney.next(in: rows, toPlay: BibleJourney.booksToPlay(
            provider: puzzleProvider, recordsByID: records.byPuzzleID,
            access: PuzzleAccess(
                provider: puzzleProvider, challengedIDs: challengeService.pendingPuzzleIDs,
                dailyLimit: .current(provider: puzzleProvider, recordsByID: records.byPuzzleID)
            ),
            isPremium: store.isPremium
        ))
    }

    // MARK: - Summary

    private var reachable: [BibleJourney.BookProgress] { rows.filter { $0.available > 0 } }
    private var touched: [BibleJourney.BookProgress] { rows.filter { $0.solved > 0 } }

    /// Leads with what to do, not a score. On a first visit the old headline
    /// was a 56pt blue "0" — the loudest thing on the screen, and the least
    /// encouraging. The count still leads once there is one to show, and is
    /// counted against books *with puzzles*: against 66 it would be capped at
    /// two thirds by the content backlog, not the journey.
    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(touched.isEmpty
                     ? "Every puzzle you solve marks its book here"
                     : "\(touched.count) of \(reachable.count) books explored")
                    .font(.scripture(.title2, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if !touched.isEmpty {
                    ProgressView(value: Double(touched.count), total: Double(max(reachable.count, 1)))
                        .tint(Theme.progressBar)
                        .padding(.vertical, Theme.Spacing.xs)
                    HStack(spacing: Theme.Spacing.l) {
                        testamentStat(.old)
                        testamentStat(.new)
                    }
                }
            }
            if let nextBook {
                NavigationLink("Explore \(nextBook.displayName)") {
                    JourneyBookView(book: nextBook)
                }
                .buttonStyle(.pillAccent)
            }
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .elevatedCard()
    }

    private func testamentStat(_ testament: Testament) -> some View {
        let all = reachable.filter { $0.testament == testament }
        let done = all.filter { $0.solved > 0 }
        return Text("\(testament.label) \(done.count)/\(all.count)")
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .accessibilityLabel("\(testament.label): \(done.count) of \(all.count) explored")
    }

    /// One line instead of a four-swatch key. A solved book is blue and carries
    /// its count (a check once finished), so only the faded state needs saying,
    /// and it's the one a player would otherwise read as their own omission.
    private var legendNote: some View {
        Text("Faded books don't have puzzles yet.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.xs)
    }

    // MARK: - The map

    private func testamentSection(_ testament: Testament) -> some View {
        let books = rows.filter { $0.testament == testament }
        return VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(testament.label).sectionHeader()
                .padding(.horizontal, Theme.Spacing.xs)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 104), spacing: Theme.Spacing.s)],
                spacing: Theme.Spacing.s
            ) {
                ForEach(books) { row in
                    if row.state == .empty {
                        // Nothing to open, so it isn't a button — a control that
                        // does nothing is worse than a label.
                        JourneyChip(row: row)
                    } else {
                        // Destination-based rather than value-based on purpose.
                        // Profile pushes this screen with a destination link, and
                        // mixing the two mechanisms in one stack made a tapped
                        // book push and unwind again in the same breath.
                        NavigationLink {
                            JourneyBookView(book: row.book)
                        } label: {
                            JourneyChip(row: row)
                        }
                        .buttonStyle(PressableCardStyle())
                    }
                }
            }
        }
    }
}

// MARK: - Chip

/// One book on the map.
private struct JourneyChip: View {
    let row: BibleJourney.BookProgress

    var body: some View {
        HStack(spacing: 4) {
            Text(row.name)
                .font(.caption.weight(row.solved > 0 ? .semibold : .regular))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if row.isComplete {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
            } else if row.solved > 0 {
                Text("\(row.solved)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(JourneyStyle.text(row.state))
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(JourneyStyle.fill(row.state), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var label: String {
        switch row.state {
        case .empty: return "\(row.name), no puzzles yet"
        case .untouched: return "\(row.name), not yet explored, \(row.available) available"
        case .touched, .deep:
            let done = row.isComplete ? ", all solved" : ""
            return "\(row.name), \(row.solved) of \(row.available) solved\(done)"
        }
    }
}

/// How a book's state looks: the solid blue of a solved day on Past Puzzles
/// and a solved book on Profile, or the white of a card not yet touched. Two
/// washes of blue and a ring until 2026-12-29, for a difference the count on
/// the chip already states.
private enum JourneyStyle {
    static func fill(_ state: BibleJourney.BookProgress.State) -> Color {
        switch state {
        // No tile at all: the book is absent from the game, not unfinished.
        case .empty: .clear
        case .untouched: Theme.surface
        case .touched, .deep: Theme.heroDaily
        }
    }

    static func text(_ state: BibleJourney.BookProgress.State) -> Color {
        switch state {
        case .empty: Color.secondary.opacity(0.45)
        case .untouched: .primary
        case .touched, .deep: .white
        }
    }
}

// MARK: - One book

/// The puzzles anchored to a book, and where the player stands in them.
struct JourneyBookView: View {
    let book: BibleCanon.Book

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.scripture) private var scripture
    @Environment(\.challengeService) private var challengeService
    @Environment(StoreService.self) private var store
    @Query private var records: [PuzzleRecord]
    @State private var bibleBook: BibleBook?

    private var puzzles: [Puzzle] {
        puzzleProvider.allPuzzles.filter { BibleJourney.book(for: $0)?.name == book.name }
    }

    private var recordsByID: [String: PuzzleRecord] {
        records.byPuzzleID
    }

    /// What can be played now, then what's been solved, then what Premium
    /// opens: the one free puzzle in a book sat under five locked ones.
    private func playOrder(_ byID: [String: PuzzleRecord]) -> [Puzzle] {
        let access = PuzzleAccess(
            provider: puzzleProvider, challengedIDs: challengeService.pendingPuzzleIDs,
            dailyLimit: .current(provider: puzzleProvider, recordsByID: byID)
        )
        func rank(_ puzzle: Puzzle) -> Int {
            let record = byID[puzzle.id]
            guard access.canPlay(puzzle, isPremium: store.isPremium, hasProgress: record != nil) else { return 2 }
            return record?.isCompleted == true ? 1 : 0
        }
        return puzzles.map { ($0, rank($0)) }
            .enumerated()
            .sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }
            .map(\.element.0)
    }

    var body: some View {
        let byID = recordsByID
        let solved = puzzles.filter { byID[$0.id]?.isCompleted == true }.count
        let limit = DailyLimit.current(provider: puzzleProvider, recordsByID: byID)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                header(solved: solved)
                    .padding(.bottom, Theme.Spacing.s)
                ForEach(playOrder(byID)) { puzzle in
                    PuzzleLinkRow(puzzle: puzzle, record: byID[puzzle.id], paywallSource: .journey, dailyLimit: limit)
                }
            }
            .padding(Theme.Spacing.m)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await scripture.preload()
            bibleBook = scripture.book(named: book.name)
        }
    }

    /// Where the player stands in the book, and the way back to its text. A
    /// book with one puzzle was a single row on an empty page, with nothing
    /// tying the puzzles to the scripture they come from.
    private func header(solved: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(book.testament.label).kicker()
                Text(progressLine(solved: solved))
                    .font(.scripture(.title3, weight: .semibold))
            }
            if let bibleBook {
                NavigationLink {
                    ChapterPickerView(book: bibleBook)
                } label: {
                    Label("Read \(book.name)", systemImage: "book")
                }
                .buttonStyle(.pillTonal)
            }
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .elevatedCard()
    }

    private func progressLine(solved: Int) -> String {
        let count = puzzles.count
        let noun = count == 1 ? "puzzle" : "puzzles"
        if solved == 0 { return "\(count) \(noun) drawn from \(book.name)" }
        if solved >= count { return "All \(count) \(noun) solved" }
        return "\(solved) of \(count) \(noun) solved"
    }
}

// MARK: - Puzzle row

/// One puzzle as a tappable row, gated the way every way into the catalogue
/// is. Shared by a book's page and the Verses tab's search.
struct PuzzleLinkRow: View {
    let puzzle: Puzzle
    let record: PuzzleRecord?
    let paywallSource: PaywallSource
    /// The page's, worked out once for all its rows.
    let dailyLimit: DailyLimit

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.openURL) private var openURL
    @Environment(StoreService.self) private var store
    @Environment(\.challengeService) private var challengeService
    @State private var showPaywall = false

    var body: some View {
        let access = PuzzleAccess(
            provider: puzzleProvider, challengedIDs: challengeService.pendingPuzzleIDs, dailyLimit: dailyLimit
        )
        // A browsable list of every puzzle would otherwise be a way around
        // the paywall.
        let unlocked = access.canPlay(puzzle, isPremium: store.isPremium, hasProgress: record != nil)

        Button {
            if unlocked {
                if let url = URL(string: "biblecrossword://puzzle?id=\(puzzle.id)") {
                    openURL(url)
                }
            } else {
                showPaywall = true
            }
        } label: {
            HStack(spacing: Theme.Spacing.m) {
                // Solid once it's solved, as on every other list of puzzles.
                BoardTile(board: puzzle.grid, look: isSolved ? .solid : unlocked ? .pale : .grey)
                VStack(alignment: .leading, spacing: 2) {
                    Text(puzzle.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    // The format, not the reference: a book's puzzles often
                    // share one verse ("Ruth 1:16" four times), and two of
                    // them share a title.
                    Text("\(puzzle.difficulty.label) · \(detail)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                trailing(unlocked: unlocked)
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .elevatedCard()
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(unlocked: unlocked))
        .accessibilityHint(unlocked ? "Opens this puzzle" : "Opens Premium upgrade options")
        .sheet(isPresented: $showPaywall) {
            PaywallView(source: paywallSource)
        }
    }

    private var isSolved: Bool { record?.isCompleted == true }

    private var detail: String {
        let format: String
        switch puzzle.kind {
        case .mini: format = "Mini"
        case .sunday: format = "Weekly"
        default: format = "Daily"
        }
        return "\(format) · \(puzzle.clueCount) clues"
    }

    @ViewBuilder
    private func trailing(unlocked: Bool) -> some View {
        if isSolved {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(FeatureTint.solved)
        } else if !unlocked {
            Image(systemName: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        } else {
            PlayCapsule("Play")
        }
    }

    private func accessibilityLabel(unlocked: Bool) -> String {
        var parts = [puzzle.title, puzzle.difficulty.label, detail]
        if record?.isCompleted == true {
            parts.append("solved")
        } else if !unlocked {
            parts.append("Premium")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Journey
