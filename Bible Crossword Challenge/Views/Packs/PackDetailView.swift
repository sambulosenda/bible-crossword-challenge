//
//  PackDetailView.swift
//  Bible Crossword Challenge
//
//  One collection: a header with progress, then its puzzles in authored order.
//  Premium packs show their contents but route play through the paywall (the
//  free starter pack plays straight through). Celebrates a fully-solved pack.
//
//  One page for every pack, locked or open, laid out as a Journey's
//  (2026-11-03): the title, the puzzle to play next as a card with its grid
//  and the Start pill, the puzzles it holds, and the verse it opens on at the
//  foot. Locked, the cover wears the Premium chip and one offer is pinned to
//  the bottom. Until 2026-10 a locked pack hid its list
//  behind a centred crown block — the page sold a pack without showing what
//  was in it, from the entry point that converts best (3 purchases from 14
//  openers in 60 days).
//

import SwiftUI
import SwiftData

/// The surfaces that can open a pack. A closed set rather than a bare string,
/// so a new entry point has to name itself here and can't quietly ship as an
/// untracked one.
enum PackOpenSource: String, Hashable {
    case home
    case packs
    case notification
    /// A `biblecrossword://puzzle` link to one of the pack's locked puzzles.
    case link
    /// Today's "New This Week" row (`WeeklySetRow`).
    case weekly
}

/// A pack push, tagged with the surface that made it.
///
/// Pushing a bare `PuzzlePack` was enough while every route looked the same;
/// it isn't now that `pack_opened` has to say *where* from, and a navigation
/// value is the only thing that travels from the tap to the screen that logs.
struct PackRoute: Hashable {
    let pack: PuzzlePack
    let source: PackOpenSource
}

struct PackDetailView: View {
    let pack: PuzzlePack
    let profile: PlayerProfile
    /// Which surface pushed this pack — carried on `pack_opened` so the Home
    /// carousel, the Packs tab and a season-opening notification can be told
    /// apart when judging whether a discovery surface is doing any work.
    let source: PackOpenSource

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.analytics) private var analytics
    @State private var didLogOpen = false
    @Environment(StoreService.self) private var store
    @Query private var records: [PuzzleRecord]

    @State private var paywallSource: PaywallSource?
    @State private var printDocument: PrintablePDF.Document?

    private var puzzles: [Puzzle] { puzzleProvider.puzzles(in: pack) }
    private var isLocked: Bool { pack.isPremium && !store.isPremium }
    /// What a locked puzzle or the offer on this page opens with: a weekly
    /// set sells the cadence under its own label.
    private var lockedSource: PaywallSource { pack.isWeekly ? .weeklyDrop : .packLocked }

    /// Day and month only ("12 April") — the year is never in question for a
    /// window that is, by definition, running right now.
    private static let seasonEndFormat = Date.FormatStyle().day().month(.wide)

    var body: some View {
        // The record lookup is built once per body pass and handed down. It
        // was a computed property, and every row read it twice — rebuilding a
        // dictionary of all the player's records for each read.
        let recordsByID = records.byPuzzleID
        let progress = PackProgress(pack: pack, recordsByID: recordsByID)
        let puzzles = self.puzzles

        // One view whether locked or open, so the paywall sheet below hangs
        // off something a purchase can't tear down: the page changes what it
        // shows, not what it is.
        return packPage(puzzles: puzzles, recordsByID: recordsByID, progress: progress)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            if isLocked { CollectionLockedOffer { paywallSource = lockedSource } }
        }
        .navigationTitle(pack.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if store.isPremium {
                        printDocument = PrintablePDF.Document(pack: pack, puzzles: puzzles)
                    } else {
                        paywallSource = .print
                    }
                } label: {
                    Label("Print Pack", systemImage: "printer")
                }
                .accessibilityHint(store.isPremium
                    ? "Creates a printable PDF booklet for this pack"
                    : "Opens Premium plans to print this pack")
            }
        }
        // The header names the screen; the bar takes the name over only once
        // the header has scrolled under it.
        .revealedTitle(pack.title, when: headerScrolledAway)
        .sheet(item: $paywallSource) { source in
            // A seasonal pack gets its name into the promise: "the collections
            // are waiting" is true all year, and this one isn't.
            PaywallView(
                source: source,
                subject: source == .packLocked && pack.isSeasonal ? pack.title : nil,
                contextPackID: pack.id
            )
        }
        .sheet(item: $printDocument) { document in
            PrintPreviewSheet(document: document)
        }
        // packCompleted is logged where it happens — the game screen's
        // completion hook — so it fires exactly once, even if this view is
        // never revisited.
        // Once per visit: `.task` runs again on every pop back from a pushed
        // puzzle, which counted one opener several times.
        .task {
            guard !didLogOpen else { return }
            didLogOpen = true
            analytics.log(.packOpened(id: pack.id, source: source.rawValue))
        }
    }

    // MARK: - Page

    @State private var headerScrolledAway = false

    /// The cover under the bar and the puzzle to play next; then what's in
    /// the pack and the verse it opens on. Side by side in a wide window, as
    /// a Journey's page: Today's columns. One column at every width while the
    /// cover was a band of colour a split would cut in two; it has been type
    /// on the paper since 2026-11-02.
    ///
    /// The open page was its own layout until 2026-10-24 — an icon header, a
    /// black pill, a card of book chips and a list with chevrons — so buying
    /// Premium turned the page into a plainer version of the one that sold it.
    private func packPage(
        puzzles: [Puzzle], recordsByID: [String: PuzzleRecord], progress: PackProgress
    ) -> some View {
        // Open, the up-next card; locked, the free sample when there is one.
        let hasLeadCard = !isLocked
            || pack.unsolvedFreePuzzleID(isPremium: store.isPremium, recordsByID: recordsByID) != nil
        return         CardColumns(maxWidth: 600, alignment: .leading, spacing: 0, insetsContent: false) {
            cover(label: PackCoverLabel(puzzles: puzzles), progress: progress)
                .onScrolledUnderBar { headerScrolledAway = $0 }
            // As a Journey's page (2026-11-03): the puzzle to play as a
            // card with its grid, the list, then the verse at the foot.
            if hasLeadCard {
                Group {
                    if isLocked {
                        freeSampleCard(puzzles, recordsByID: recordsByID, total: progress.total)
                    } else {
                        upNextCard(puzzles, recordsByID: recordsByID, progress: progress)
                    }
                }
                .modifier(CollectionPageInset(top: Theme.Spacing.s))
            } else {
                // A locked pack with no free puzzle has no card to lead with:
                // what it's about stands under the title instead, and the
                // left column wasn't a title over a blank (iPhone Duo open).
                CollectionAbout(heading: "About this pack", first: puzzles.first, blurb: pack.blurb)
                    .modifier(CollectionPageInset(top: Theme.Spacing.s))
            }
        } more: {
            VStack(alignment: .leading, spacing: 28) {
                if isLocked {
                    lockedPuzzleList(puzzles, recordsByID: recordsByID)
                } else {
                    puzzleList(puzzles, recordsByID: recordsByID)
                    booksLine(puzzles)
                }
                if hasLeadCard {
                    CollectionAbout(heading: "About this pack", first: puzzles.first, blurb: pack.blurb)
                }
            }
            .modifier(CollectionPageInset(top: 28))
            .padding(.bottom, Theme.Spacing.l)
        }
    }

    /// The cover — see `CollectionPageCover`: the title and caption. Progress
    /// and the play pill moved into the up-next card (2026-11-03). Locked,
    /// the gold chip says what it costs.
    private func cover(label: PackCoverLabel, progress: PackProgress) -> some View {
        CollectionPageCover(
            title: pack.title,
            caption: coverCaption(label: label, total: progress.total),
            isLocked: isLocked
        ) {
            EmptyView()
        } footer: {
            EmptyView()
        }
    }

    /// The puzzle to play next, as a card: one begun, else the first not yet
    /// solved, with how far the pack has come. Finished, the seal and the
    /// first puzzle again.
    @ViewBuilder
    private func upNextCard(
        _ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord], progress: PackProgress
    ) -> some View {
        if progress.isComplete, let first = puzzles.first {
            UpNextCard(
                puzzle: first,
                kicker: "Complete · \(progress.total) of \(progress.total) solved",
                kickerSymbol: "checkmark.seal.fill"
            ) {
                NavigationLink(value: first) {
                    Label("Play again from the start", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.pillTonal)
            }
        } else if let next = nextPuzzle(puzzles, recordsByID: recordsByID),
                  let index = puzzles.firstIndex(of: next) {
            UpNextCard(
                puzzle: next,
                kicker: progress.solved > 0
                    ? "Puzzle \(index + 1) of \(progress.total) · \(progress.solved) solved"
                    : "Puzzle \(index + 1) of \(progress.total)"
            ) {
                playButton(next, recordsByID: recordsByID, progress: progress)
            }
        }
    }

    /// "Psalms 120–134 · 5 puzzles", and for a seasonal pack when it goes —
    /// the honest reason to decide now, and a fact the app already knows.
    private func coverCaption(label: PackCoverLabel, total: Int) -> String {
        var parts = [Self.puzzleCount(total)]
        if !label.caption.isEmpty { parts.insert(label.caption, at: 0) }
        if let end = pack.seasonEnd() { parts.append("here until \(end.formatted(Self.seasonEndFormat))") }
        return parts.joined(separator: " · ")
    }

    /// "5 crosswords": the word for what they are, in a crossword app.
    private static func puzzleCount(_ total: Int) -> String {
        "\(total) crossword\(total == 1 ? "" : "s")"
    }

    // MARK: - Play

    /// The puzzle the button opens: one already begun, else the first not
    /// yet solved. Nil once every puzzle is solved.
    private func nextPuzzle(_ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord]) -> Puzzle? {
        puzzles.first { PuzzleStatus(record: recordsByID[$0.id]) == .inProgress }
            ?? puzzles.first { recordsByID[$0.id]?.isCompleted != true }
    }

    /// The page's one action, as an album page has Play — the blue pill. Before it, the only way into a pack was to choose
    /// a row: the screen asked a question ("which one?") it already knew the
    /// answer to.
    private func playButton(
        _ puzzle: Puzzle, recordsByID: [String: PuzzleRecord], progress: PackProgress
    ) -> some View {
        let begun = progress.solved > 0 || PuzzleStatus(record: recordsByID[puzzle.id]) == .inProgress
        return NavigationLink(value: puzzle) {
            Label(begun ? "Continue" : "Start", systemImage: "play.fill")
        }
        .buttonStyle(.pillAccent)
    }

    // MARK: - Books

    /// The books this collection's puzzles are drawn from, in reading order.
    ///
    /// Nothing maps packs to books: every puzzle already anchors to one through
    /// its verse reference, so a pack covers whatever its puzzles cover and the
    /// two can't fall out of step.
    private func packBooks(_ puzzles: [Puzzle]) -> [BibleCanon.Book] {
        var seen: Set<String> = []
        let books = puzzles.compactMap { BibleJourney.book(for: $0) }
            .filter { seen.insert($0.name).inserted }
        return books.sorted { BibleCanon.position(of: $0.name) < BibleCanon.position(of: $1.name) }
    }

    /// Books the player has already reached anywhere in their solving, not just
    /// in this pack — the question the line answers is what finishing it would
    /// *add*.
    private var exploredBooks: Set<String> {
        let solved = Set(records.filter(\.isCompleted).map(\.puzzleID))
        return BibleJourney.booksTouched(
            completedPuzzleIDs: solved, puzzles: puzzleProvider.allPuzzles
        )
    }

    /// What finishing the pack would add to the books explored, as one line
    /// under the list — only when it adds any. It was a card of book chips
    /// (2026-10-24 and before): a fourth box on the page, and the chips
    /// looked like buttons and weren't. The caption already names the books.
    @ViewBuilder
    private func booksLine(_ puzzles: [Puzzle]) -> some View {
        let books = packBooks(puzzles)
        let explored = books.isEmpty ? [] : exploredBooks
        let fresh = books.filter { !explored.contains($0.name) }
        if !fresh.isEmpty {
            Label(journeyLine(fresh: fresh), systemImage: "book")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func journeyLine(fresh: [BibleCanon.Book]) -> String {
        // Not "your journey": the Packs tab calls its paced runs Journeys, and
        // the same word for the book map made one screen mean two things.
        "Finishing this adds \(fresh.map(\.displayName).formatted(.list(type: .and))) to the books you've explored."
    }

    // MARK: - Puzzle list

    /// A track list, as a book's contents page sets it: serif numerals in the
    /// pack's colour, each row naming its passage and difficulty, and the
    /// player's status on the right. No chevron, like every other row in the
    /// app — the whole row is the tap target.
    private func puzzleList(_ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Text("In this pack").sectionHeader()
            CardGroup(dividerInset: TrackRow<EmptyView>.gridDividerInset) {
                ForEach(Array(puzzles.enumerated()), id: \.element.id) { index, puzzle in
                    let record = recordsByID[puzzle.id]
                    NavigationLink(value: puzzle) {
                        TrackRow(
                            number: index + 1,
                            title: puzzle.title,
                            detail: puzzle.detailLine(among: puzzles),
                            numeralTint: Color.secondary,
                            grid: puzzle.grid
                        ) {
                            accessory(for: PuzzleStatus(record: record), record: record)
                        }
                    }
                    .buttonStyle(PressableCardStyle())
                }
            }
        }
    }

    @ViewBuilder
    private func accessory(for status: PuzzleStatus, record: PuzzleRecord?) -> some View {
        switch status {
        case .completed:
            HStack(spacing: Theme.Spacing.xs) {
                if let secs = record?.elapsedSeconds, secs > 0 {
                    Text(TimeFormat.clock(secs))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        case .inProgress:
            Text("In progress")
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
        case .start:
            EmptyView()
        }
    }

    // MARK: - Locked state

    /// A locked pack's free sample (`PuzzlePack.freePuzzleIDs`) as the open
    /// page's up-next card, so the page leads with what the player can do
    /// now. Gone once the sample is solved: the pinned offer is then the
    /// page's one action, and a card pointing at a locked puzzle would be a
    /// second offer.
    @ViewBuilder
    private func freeSampleCard(
        _ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord], total: Int
    ) -> some View {
        if let id = pack.unsolvedFreePuzzleID(isPremium: store.isPremium, recordsByID: recordsByID),
           let index = puzzles.firstIndex(where: { $0.id == id }) {
            let puzzle = puzzles[index]
            let begun = PuzzleStatus(record: recordsByID[id]) == .inProgress
            UpNextCard(puzzle: puzzle, kicker: "Free to try · Puzzle \(index + 1) of \(total)") {
                NavigationLink(value: puzzle) {
                    Label(begun ? "Continue" : "Start", systemImage: "play.fill")
                }
                .buttonStyle(.pillAccent)
            }
        }
    }

    /// The pack's puzzles, shown rather than withheld: the titles are what a
    /// player is deciding to pay for, and each row's grid shows they're
    /// crosswords. Each row opens the paywall and wears a small lock
    /// (2026-10-25), so the tap is expected: a row that looked playable and
    /// opened an offer read as a trick. A free sample's row plays instead,
    /// and says "Free" where the lock would be.
    private func lockedPuzzleList(_ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Text("In this pack").sectionHeader()
            CardGroup(dividerInset: TrackRow<EmptyView>.gridDividerInset) {
                ForEach(Array(puzzles.enumerated()), id: \.element.id) { index, puzzle in
                    if pack.canPlay(puzzle.id, isPremium: store.isPremium) {
                        let record = recordsByID[puzzle.id]
                        let status = PuzzleStatus(record: record)
                        NavigationLink(value: puzzle) {
                            TrackRow(
                                number: index + 1,
                                title: puzzle.title,
                                detail: puzzle.detailLine(among: puzzles),
                                numeralTint: Color.secondary,
                                grid: puzzle.grid
                            ) {
                                if status == .start {
                                    Text("Free")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                } else {
                                    accessory(for: status, record: record)
                                }
                            }
                        }
                        .buttonStyle(PressableCardStyle())
                    } else {
                        lockedRow(puzzle, index: index, among: puzzles)
                    }
                }
            }
        }
    }

    private func lockedRow(_ puzzle: Puzzle, index: Int, among puzzles: [Puzzle]) -> some View {
        Button {
            paywallSource = lockedSource
        } label: {
            TrackRow(
                number: index + 1,
                title: puzzle.title,
                detail: puzzle.detailLine(among: puzzles),
                numeralTint: Color.secondary,
                grid: puzzle.grid
            ) {
                Image(systemName: "lock.fill")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityLabel("\(puzzle.title). \(puzzle.size) by \(puzzle.size). \(puzzle.difficulty.label). \(puzzle.clueCount) clues. Premium")
        .accessibilityHint("Opens Premium plans")
    }

}

// MARK: - Track row

/// One row of a collection's puzzle list, numbered the way an album's track
/// list is. Shared by packs and Journeys, locked and open.
struct TrackRow<Accessory: View>: View {
    let number: Int
    let title: String
    let detail: String
    /// Sets the number in serif, in this colour — a locked pack's contents
    /// page. Nil keeps the plain grey track number.
    var numeralTint: Color? = nil
    /// The puzzle's grid, drawn small in place of the number — a pack's rows,
    /// so the list reads as crosswords (2026-10-25). Journeys keep numbers:
    /// their order is the point.
    var grid: [String]? = nil
    /// Lets a wide accessory drop under the detail when the row is too
    /// narrow for it beside one-line text. A journey's "After step 2" took
    /// 84pt of a folded Duo's row and broke "The Tower of Babel" over two
    /// lines, with "· Medium" on a third.
    var accessoryDropsBelow = false
    @ViewBuilder let accessory: Accessory

    /// Where a list of these starts its dividers: under the title, past the
    /// number column.
    static var dividerInset: CGFloat { Theme.Spacing.m + 28 + Theme.Spacing.m }
    /// The same, past the grid column.
    static var gridDividerInset: CGFloat { Theme.Spacing.m + gridSide + Theme.Spacing.m }
    static var gridSide: CGFloat { 44 }

    var body: some View {
        if accessoryDropsBelow {
            // Beside the text while the title and detail each stay on one
            // line; under the detail once they wouldn't.
            ViewThatFits(in: .horizontal) {
                row(accessoryBelow: false)
                row(accessoryBelow: true)
            }
        } else {
            row(accessoryBelow: false)
        }
    }

    private func row(accessoryBelow: Bool) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            if let grid {
                // Grey on a pale wash, as every icon square in the app is set since
                // 2026-11-02; the grid's own cells in it, blocks left out.
                let tint = numeralTint ?? Theme.accent
                // No gap past a Mini: at 32pt a 15×15's cells are 2pt, and a
                // 1pt gap left a faint scatter of dots instead of a grid.
                GridThumbnail(grid: grid, tint: tint, gap: grid.count > 9 ? 0 : 1, cropsToContent: true)
                    .padding(6)
                    .frame(width: Self.gridSide, height: Self.gridSide)
                    .background(tint.opacity(0.14), in: .rect(cornerRadius: 10, style: .continuous))
            } else {
                numeral
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if accessoryBelow {
                    accessory
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            if !accessoryBelow {
                accessory
            }
        }
        .cardRowPadding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private var numeral: some View {
        Group {
            if let numeralTint {
                Text("\(number)")
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(numeralTint)
            } else {
                Text("\(number)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .frame(width: 28)
    }
}
