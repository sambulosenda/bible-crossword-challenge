//
//  PacksView.swift
//  Bible Crossword Challenge
//
//  The "Puzzles" tab (was "Packs"; the Library joined it 2026-11-03, the
//  first row): curated collections of related puzzles. Free to browse; a
//  premium pack shows its contents but gates play behind the paywall (the free
//  starter pack is always playable). Seasonal packs surface only in-window.
//
//  A bookshelf since 2026-10-24: shelves of tall typographic covers — the Journeys, anything in
//  season, and the packs by Testament, the way the Bible itself is shelved.
//  No lead card since 2026-11-04: it was the same "Continue" card Today
//  leads with, so the two tabs opened alike. Today owns the next puzzle.
//  It was an inset-grouped list of symbol rows (2026-10-13): native, but every
//  collection looked the same at a glance, and the covers carried nothing of
//  the book a pack draws from. Locked collections keep their colour now, with
//  a lock on the cover, rather than greying out — a shelf of grey was a shelf
//  of nothing to want.
//

import SwiftUI
import SwiftData

struct PacksView: View {
    let profile: PlayerProfile
    /// Held by `RootView` so a season-opening notification can push its pack
    /// onto this tab, the way the Today tab's path takes widget deep links.
    @Binding var path: NavigationPath

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(StoreService.self) private var store
    @Query private var records: [PuzzleRecord]
    @State private var showPaywall = false

    private var quests: [QuestLine] { puzzleProvider.quests }

    var body: some View {
        // Built once per body pass and handed down, rather than recomputed
        // inside each tile's closure.
        let recordsByID = records.byPuzzleID
        // A pack a Journey already covers is dropped here, so nothing
        // downstream — the shelves and the empty state — can count
        // the same collection twice.
        let packs = PuzzlePack.notShadowedByQuests(puzzleProvider.availablePacks(), quests: quests)

        return NavigationStack(path: $path) {
            Group {
                if packs.isEmpty && quests.isEmpty {
                    ContentUnavailableView(
                        "No Packs Yet",
                        systemImage: "square.stack.3d.up",
                        description: Text("Themed puzzle packs will appear here.")
                    )
                } else {
                    shelves(packs: packs, recordsByID: recordsByID)
                }
            }
            .background(Theme.background)
            .navigationTitle("Puzzles")
            // Large, as Today's is: a tab root names itself at the top and
            // hands the name to the bar on scroll.
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showPaywall) {
                // `pack_locked` rather than a new label: the offer stands over
                // the locked packs themselves, and a new source would move the
                // cross-platform constants for a surface this quiet.
                PaywallView(source: .packLocked)
            }
            .navigationDestination(for: PackRoute.self) { route in
                PackDetailView(pack: route.pack, profile: profile, source: route.source)
            }
            .navigationDestination(for: QuestRoute.self) { route in
                QuestDetailView(quest: route.quest, profile: profile, source: route.source)
            }
            .navigationDestination(for: JourneyPuzzleRoute.self) { route in
                CrosswordGameView(puzzle: route.puzzle, profile: profile, entrySource: "journey")
            }
            .navigationDestination(for: Puzzle.self) { puzzle in
                CrosswordGameView(puzzle: puzzle, profile: profile, entrySource: "pack")
            }
            .navigationDestination(for: LibraryRoute.self) { _ in
                LibraryView(profile: profile, path: $path)
            }
            .navigationDestination(for: LibraryPuzzleRoute.self) { route in
                CrosswordGameView(puzzle: route.puzzle, profile: profile, entrySource: "library")
            }
            .navigationDestination(for: PastPuzzlesRoute.self) { _ in
                PastPuzzlesView(profile: profile, path: $path)
            }
            .navigationDestination(for: PastPuzzleRoute.self) { route in
                CrosswordGameView(puzzle: route.puzzle, profile: profile, entrySource: "past_puzzles")
            }
        }
    }

    /// Every collection's progress, worked out once per body pass. The sort
    /// and each tile read it.
    private struct ProgressBook {
        let packs: [String: PackProgress]
        let quests: [String: QuestProgress]

        // Built from the same lists the tiles come from, so a miss shouldn't
        // happen — but a miss is a fresh progress, not a crash.
        let recordsByID: [String: PuzzleRecord]

        func of(_ pack: PuzzlePack) -> PackProgress {
            packs[pack.id] ?? PackProgress(pack: pack, recordsByID: recordsByID)
        }
        func of(_ quest: QuestLine) -> QuestProgress {
            quests[quest.id] ?? QuestProgress(quest: quest, recordsByID: recordsByID)
        }
    }

    private func shelves(packs: [PuzzlePack], recordsByID: [String: PuzzleRecord]) -> some View {
        let book = ProgressBook(
            packs: Dictionary(packs.map { ($0.id, PackProgress(pack: $0, recordsByID: recordsByID)) },
                              uniquingKeysWith: { a, _ in a }),
            quests: Dictionary(quests.map { ($0.id, QuestProgress(quest: $0, recordsByID: recordsByID)) },
                               uniquingKeysWith: { a, _ in a }),
            recordsByID: recordsByID
        )
        let packLabels = Dictionary(
            packs.map { ($0.id, PackCoverLabel(puzzles: puzzleProvider.puzzles(in: $0), title: $0.title)) },
            uniquingKeysWith: { a, _ in a }
        )
        // On each shelf: something to do first, locked after what's open,
        // finished last.
        let shownQuests = openFirst(Self.playOrder(
            quests,
            solved: { book.of($0).solved }, isComplete: { book.of($0).isComplete }
        ), isPremium: \.isPremium)
        let seasonal = packs.filter(\.isSeasonal)
        // The weekly sets on a shelf of their own, newest first: the shelf
        // is the back catalogue a member is paying to grow, so its order is
        // the calendar, not what's open.
        let weekly = packs.filter(\.isWeekly).sorted {
            ($0.releaseDay() ?? .distantPast) > ($1.releaseDay() ?? .distantPast)
        }
        let evergreen = openFirst(Self.playOrder(
            packs.filter { !$0.isSeasonal && !$0.isWeekly },
            solved: { book.of($0).solved }, isComplete: { book.of($0).isComplete }
        ), isPremium: \.isPremium)
        // A pack drawing on both Testaments gets a shelf of its own: shelved
        // by majority, "Genesis through Acts" and "Judges through Luke" sat
        // under Old Testament (2026-12-05).
        let acrossBible = evergreen.filter { packLabels[$0.id]?.spansBothTestaments == true }
        let oneTestament = evergreen.filter { packLabels[$0.id]?.spansBothTestaments != true }
        let oldTestament = oneTestament.filter { packLabels[$0.id]?.testament != .new }
        let newTestament = oneTestament.filter { packLabels[$0.id]?.testament == .new }

        let lockedCount = quests.filter { isLocked($0.isPremium) }.count
            + packs.filter {
                // Counts the covers that show a lock: one with its free
                // sample still unplayed doesn't.
                isLocked($0.isPremium)
                    && $0.unsolvedFreePuzzleID(isPremium: store.isPremium, recordsByID: recordsByID) == nil
            }.count

        // Where to start on the left of a wide window, the shelves on the
        // right: Today's columns. Across the whole width the two rows above
        // the shelves ran 850pt from title to chevron (iPhone Duo open).
        return CardColumns(alignment: .leading, spacing: Theme.Spacing.xl) {
            allPuzzlesRow(recordsByID: recordsByID)

            if !shownQuests.isEmpty {
                PackShelf(title: "Journeys") {
                    ForEach(shownQuests) { quest in
                        NavigationLink(value: QuestRoute(quest: quest, source: .packs)) {
                            questTile(quest, progress: book.of(quest))
                        }
                        .buttonStyle(PressableCardStyle())
                    }
                }
            }
        } more: {
            packShelf("New Every Week", packs: weekly, book: book, labels: packLabels)
            packShelf("In season", packs: seasonal, book: book, labels: packLabels)
            packShelf("Old Testament", packs: oldTestament, book: book, labels: packLabels)
            packShelf("New Testament", packs: newTestament, book: book, labels: packLabels)
            packShelf("Across the Bible", packs: acrossBible, book: book, labels: packLabels)

            // A free player's one offer for everything locked above,
            // at the foot of the tab rather than a lock on its own.
            if lockedCount > 0 {
                premiumOffer(count: lockedCount)
            }
        }
    }

    /// Something to do first: one under way, then one not begun, and a
    /// finished one last — the order Today's packs shelf already uses.
    /// Stable within each group.
    private static func playOrder<T>(
        _ items: [T], solved: (T) -> Int, isComplete: (T) -> Bool
    ) -> [T] {
        func rank(_ item: T) -> Int {
            if isComplete(item) { return 2 }
            return solved(item) > 0 ? 0 : 1
        }
        return items.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// What this player can open, ahead of what Premium would open; stable
    /// within each group.
    private func openFirst<T>(_ items: [T], isPremium: KeyPath<T, Bool>) -> [T] {
        items.filter { !isLocked($0[keyPath: isPremium]) }
            + items.filter { isLocked($0[keyPath: isPremium]) }
    }

    private func isLocked(_ isPremiumContent: Bool) -> Bool {
        isPremiumContent && !store.isPremium
    }

    // MARK: - Shelves

    @ViewBuilder
    private func packShelf(
        _ title: String, packs: [PuzzlePack], book: ProgressBook, labels: [String: PackCoverLabel]
    ) -> some View {
        if !packs.isEmpty {
            PackShelf(title: title) {
                ForEach(packs) { pack in
                    NavigationLink(value: PackRoute(pack: pack, source: .packs)) {
                        packTile(pack, progress: book.of(pack), label: labels[pack.id], recordsByID: book.recordsByID)
                    }
                    .buttonStyle(PressableCardStyle())
                }
            }
        }
    }

    private func packTile(
        _ pack: PuzzlePack, progress: PackProgress, label: PackCoverLabel?,
        recordsByID: [String: PuzzleRecord]
    ) -> some View {
        let locked = isLocked(pack.isPremium)
        let size = "\(progress.total) puzzle\(progress.total == 1 ? "" : "s")"
        let hasFreeSample = pack.unsolvedFreePuzzleID(isPremium: store.isPremium, recordsByID: recordsByID) != nil
        // A locked pack states its size, never progress — or, while its free
        // sample is unplayed, that the first one is free. Not "· Premium":
        // the cover's lock already says it (2026-10-25).
        let meta = locked ? (hasFreeSample ? PuzzlePack.freeSampleMeta : size)
            : progress.isComplete ? "Complete"
            : progress.solved > 0 ? "\(progress.solved) of \(progress.total) solved"
            : size
        return ShelfTile(
            title: pack.title,
            meta: meta,
            label: label ?? PackCoverLabel(puzzles: []),
            grid: puzzleProvider.puzzles(in: pack).first?.grid,
            fallbackSymbol: pack.coverSymbol,
            // No padlock while the free sample is unplayed: a lock over
            // "First one free" said two things at once (2026-12-05).
            isLocked: locked && !hasFreeSample,
            badge: PackBadge.forPack(pack)
        )
    }

    private func questTile(_ quest: QuestLine, progress: QuestProgress) -> some View {
        let locked = isLocked(quest.isPremium)
        // "5 steps", as a pack says "5 puzzles": it was "9 days" locked and
        // "5 steps, one a day" open, two words for one thing side by side.
        let size = "\(progress.total) step\(progress.total == 1 ? "" : "s")"
        let meta = locked ? size
            : progress.isComplete ? "Complete"
            // Solved, as a pack's tile counts: a step number here named a
            // different step than the page did when steps were solved out
            // of order, and the page owns which step is next.
            : progress.solved > 0 ? "\(progress.solved) of \(progress.total) solved"
            : size
        return ShelfTile(
            title: quest.title,
            meta: meta,
            label: PackCoverLabel(puzzles: puzzleProvider.puzzles(in: quest), title: quest.title),
            grid: puzzleProvider.puzzles(in: quest).first?.grid,
            fallbackSymbol: quest.coverSymbol,
            isLocked: locked
        )
    }

    // MARK: - All puzzles

    /// The way into every puzzle, at the top of the tab: what was the Library tab
    /// (merged 2026-11-03). A row, not a shelf — it's a list to search and
    /// filter, and the shelves above are the curated way in.
    private func allPuzzlesRow(recordsByID: [String: PuzzleRecord]) -> some View {
        let solved = (puzzleProvider.puzzles + puzzleProvider.sundays + puzzleProvider.minis)
            .count { recordsByID[$0.id]?.isCompleted == true }
        // Under the text, past the cover: see `CardGroup.iconRowInset`.
        return CardGroup(dividerInset: Theme.Spacing.m + CoverRow.coverSide + Theme.Spacing.m) {
            // The calendar leads: a day is how a daily player remembers a
            // puzzle. The list below it is for searching.
            NavigationLink(value: PastPuzzlesRoute()) {
                CoverRow(
                    symbol: "calendar",
                    tint: .secondary,
                    title: "Past Puzzles",
                    subtitle: "Pick a day and play its puzzle"
                )
                .cardRowPadding()
            }
            .buttonStyle(PressableCardStyle())
            NavigationLink(value: LibraryRoute()) {
                CoverRow(
                    symbol: "square.grid.3x3",
                    tint: .secondary,
                    title: "All Puzzles",
                    // No total: this list holds the daily, Mini and Sunday
                    // puzzles, the paywall counts the packs too, and the two
                    // numbers side by side ("312" here, "350+" there) read as
                    // a contradiction (2026-12-05).
                    subtitle: solved > 0
                        ? "Daily, Mini and Sunday · \(solved) solved"
                        : "Every daily, Mini and Sunday puzzle"
                )
                .cardRowPadding()
            }
            .buttonStyle(PressableCardStyle())
        }
    }

    // MARK: - Offer

    /// The one offer on the tab, dressed as Today's Premium card: the chip,
    /// what you get, then the accent button and the price
    /// (`PremiumOfferCTA`). The whole card opens the paywall.
    private func premiumOffer(count: Int) -> some View {
        Button {
            showPaywall = true
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    PremiumChip()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Every pack and Journey")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color.primary)
                        // Named, not "6 more to play above": the count was
                        // of nothing in particular (2026-12-05).
                        Text("The \(count) with a lock above, plus hints whenever you need them.")
                            .font(.subheadline)
                            .foregroundStyle(Color(uiColor: .secondaryLabel))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                PremiumOfferCTA()
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .elevatedCard()
            .contentShape(.rect)
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens Premium plans")
    }
}
