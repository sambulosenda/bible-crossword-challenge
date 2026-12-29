//
//  PackDetailView.swift
//  Bible Crossword Challenge
//
//  One collection: a header with progress, then its puzzles in authored order.
//  Premium packs show their contents but route play through the paywall (the
//  free starter pack plays straight through). Celebrates a fully-solved pack.
//
//  One page for every pack, locked or open, laid out as a Journey's: a poster
//  in the pack's own colour with the next puzzle's board and the page's one
//  button, the puzzles it holds, their tiles turning solid as they are solved,
//  and the verse it opens on at the foot (2026-12-29). Locked, the poster
//  wears the Premium chip and one offer is pinned to the bottom. Until 2026-10
//  a locked pack hid its list behind a centred crown block — the page sold a
//  pack without showing what was in it, from the entry point that converts
//  best (3 purchases from 14 openers in 60 days).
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
            PaywallView(source: source, contextPackID: pack.id)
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

    /// The poster, then what's in the pack and the verse it opens on. Side by
    /// side in a wide window: Today's columns.
    private func packPage(
        puzzles: [Puzzle], recordsByID: [String: PuzzleRecord], progress: PackProgress
    ) -> some View {
        CardColumns(alignment: .leading) {
            poster(puzzles, recordsByID: recordsByID, progress: progress)
                .onScrolledUnderBar { headerScrolledAway = $0 }
        } more: {
            if isLocked {
                lockedPuzzleList(puzzles, recordsByID: recordsByID)
            } else {
                puzzleList(puzzles, recordsByID: recordsByID)
                booksLine(puzzles)
            }
            CollectionAbout(
                heading: "About this pack", first: puzzles.first,
                blurb: isLocked && freeSample(puzzles, recordsByID: recordsByID) == nil ? nil : pack.blurb
            )
        }
    }

    /// The pack as its poster: the puzzle to play next with any letters
    /// already in it, the pack's name, how far it has come, and the page's one
    /// action. Locked, what it is, with the offer pinned below — or its free
    /// puzzle to play first, until that is solved: the pinned offer is then
    /// the page's one action, and a card pointing at a locked puzzle would be
    /// a second offer. Finished, it says so and offers the first puzzle again.
    @ViewBuilder
    private func poster(
        _ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord], progress: PackProgress
    ) -> some View {
        let fill = pack.accent.coverFill
        let caption = coverCaption(label: PackCoverLabel(puzzles: puzzles), total: progress.total)
        if let sample = freeSample(puzzles, recordsByID: recordsByID) {
            let begun = PuzzleStatus(record: recordsByID[sample.id]) == .inProgress
            let detail = "First one free: \(sample.title)"
            HeroPoster(
                puzzle: sample, route: sample,
                letters: recordsByID[sample.id]?.boardLetters ?? [:],
                fill: fill, title: pack.title, isLocked: true,
                kicker: "Premium", spokenLabel: "\(pack.title). Premium. \(caption). \(detail)"
            ) {
                Text(caption).fontWeight(.semibold)
                Text(detail)
            } action: {
                NavigationLink(value: sample) {
                    Label(begun ? "Continue" : "Start", systemImage: "play.fill")
                }
                .buttonStyle(.pillOnColor)
            }
        } else if isLocked, let first = puzzles.first {
            HeroPoster<Puzzle, _, _>(
                puzzle: first, route: nil, onTap: { paywallSource = lockedSource },
                fill: fill, title: pack.title, isLocked: true,
                kicker: "Premium", spokenLabel: "\(pack.title). Premium. \(caption). \(pack.blurb)"
            ) {
                Text(caption).fontWeight(.semibold)
                Text(pack.blurb)
            } action: { EmptyView() }
        } else if progress.isComplete, let first = puzzles.first {
            HeroPoster<Puzzle, _, _>(
                puzzle: first, route: nil, isSolved: true,
                fill: fill, title: pack.title,
                kicker: "Pack complete", spokenLabel: "\(pack.title). Pack complete. \(caption)"
            ) {
                CollectionWords(detail: caption, done: progress.total, total: progress.total)
            } action: {
                NavigationLink(value: first) {
                    Label("Play again from the start", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.pillOnColorTonal)
            }
        } else if let next = nextPuzzle(puzzles, recordsByID: recordsByID) {
            let begun = progress.solved > 0 || PuzzleStatus(record: recordsByID[next.id]) == .inProgress
            let kicker = progress.solved > 0 ? "\(progress.solved) of \(progress.total) solved" : caption
            let detail = "\(next.title) · \(next.effortLine)"
            HeroPoster(
                puzzle: next, route: next,
                letters: recordsByID[next.id]?.boardLetters ?? [:],
                fill: fill, title: pack.title,
                kicker: kicker, spokenLabel: "\(pack.title). \(kicker). Next, \(detail)"
            ) {
                CollectionWords(detail: detail, done: progress.solved, total: progress.total)
            } action: {
                NavigationLink(value: next) {
                    Label(begun ? "Continue" : "Start", systemImage: "play.fill")
                }
                .buttonStyle(.pillOnColor)
            }
        }
    }

    /// A locked pack's free puzzle (`PuzzlePack.freePuzzleIDs`), until solved.
    private func freeSample(_ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord]) -> Puzzle? {
        guard isLocked, let id = pack.unsolvedFreePuzzleID(isPremium: store.isPremium, recordsByID: recordsByID)
        else { return nil }
        return puzzles.first { $0.id == id }
    }

    /// "Psalms 120–134 · 5 puzzles", and for a seasonal pack when it goes —
    /// the honest reason to decide now, and a fact the app already knows.
    private func coverCaption(label: PackCoverLabel, total: Int) -> String {
        let count = Self.puzzleCount(total)
        // In season, the date matters more than the books, and all three wrap.
        if let end = pack.seasonEnd() { return "\(count) · here until \(end.formatted(Self.seasonEndFormat))" }
        return label.caption.isEmpty ? count : "\(label.caption) · \(count)"
    }

    /// "5 crosswords": the word for what they are, in a crossword app.
    private static func puzzleCount(_ total: Int) -> String {
        "\(total) crossword\(total == 1 ? "" : "s")"
    }

    // MARK: - Play

    /// The puzzle the button opens: one already begun, else the first not
    /// yet solved. Nil once every puzzle is solved. The page's one action, as
    /// an album page has Play: before it, the screen asked a question ("which
    /// one?") it already knew the answer to.
    private func nextPuzzle(_ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord]) -> Puzzle? {
        puzzles.first { PuzzleStatus(record: recordsByID[$0.id]) == .inProgress }
            ?? puzzles.first { recordsByID[$0.id]?.isCompleted != true }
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

    /// A track list: each puzzle's board on a tile that turns solid once it's
    /// solved, its passage and difficulty, and the player's status on the
    /// right. No chevron: the whole row is the tap target.
    private func puzzleList(_ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Text("In this pack").sectionHeader()
            CardGroup {
                ForEach(puzzles) { puzzle in
                    let record = recordsByID[puzzle.id]
                    NavigationLink(value: puzzle) {
                        TrackRow(
                            title: puzzle.title,
                            detail: puzzle.detailLine(among: puzzles),
                            grid: puzzle.grid,
                            accent: pack.accent,
                            isSolved: record?.isCompleted == true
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

    /// The pack's puzzles, shown rather than withheld: the titles are what a
    /// player is deciding to pay for, and each row's grid shows they're
    /// crosswords. Each row opens the paywall and wears a small lock
    /// (2026-10-25), so the tap is expected: a row that looked playable and
    /// opened an offer read as a trick. A free sample's row plays instead,
    /// and says "Free" where the lock would be.
    private func lockedPuzzleList(_ puzzles: [Puzzle], recordsByID: [String: PuzzleRecord]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Text("In this pack").sectionHeader()
            CardGroup {
                ForEach(puzzles) { puzzle in
                    if pack.canPlay(puzzle.id, isPremium: store.isPremium) {
                        let record = recordsByID[puzzle.id]
                        let status = PuzzleStatus(record: record)
                        NavigationLink(value: puzzle) {
                            TrackRow(
                                title: puzzle.title,
                                detail: puzzle.detailLine(among: puzzles),
                                grid: puzzle.grid,
                                accent: pack.accent,
                                isSolved: status == .completed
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
                        lockedRow(puzzle, among: puzzles)
                    }
                }
            }
        }
    }

    private func lockedRow(_ puzzle: Puzzle, among puzzles: [Puzzle]) -> some View {
        Button {
            paywallSource = lockedSource
        } label: {
            TrackRow(
                title: puzzle.title,
                detail: puzzle.detailLine(among: puzzles),
                grid: puzzle.grid,
                accent: pack.accent
            ) {
                Image(systemName: "lock.fill")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityLabel("\(puzzle.title). \(puzzle.detailLine). Premium")
        .accessibilityHint("Opens Premium plans")
    }

}

// MARK: - Track row

/// One row of a collection's puzzle list: its board on a tile in the
/// collection's colour, pale until it's solved. Shared by packs and Journeys,
/// locked and open.
struct TrackRow<Accessory: View>: View {
    let title: String
    let detail: String
    let grid: [String]
    let accent: Color
    var isSolved = false
    /// A row whose turn hasn't come: its title steps back so the one to play
    /// stands out. Softer ink, not a fade of the whole row, which read as
    /// broken; still over 4.5:1.
    var isWaiting = false
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            BoardTile(board: grid, accent: accent, look: isSolved ? .solid : .pale, side: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color.primary.opacity(isWaiting ? 0.6 : 1))
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            accessory
        }
        .cardRowPadding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
