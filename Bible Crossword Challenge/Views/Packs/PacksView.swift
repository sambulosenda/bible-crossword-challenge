//
//  PacksView.swift
//  Bible Crossword Challenge
//
//  The "Puzzles" tab: every puzzle that isn't today's. Two doors at the top to
//  the days gone by and the whole list, then the Journeys, then the packs.
//  Free to browse; a premium collection shows its contents but gates play
//  behind the paywall (the free starter pack is always playable). Seasonal
//  packs surface only in-window.
//
//  Laid out as Today is since 2026-12-29: the next Journey as a poster in its
//  own colour, the rest as rows under it, and the packs on one shelf. It was
//  a page of pale covers under six headings, most of them over one or two.
//  The doors come first so the two tabs don't open alike (2026-11-04).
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
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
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
            // In the bar's own row, as Today's and Profile's are.
            .toolbarTitleDisplayMode(.inlineLarge)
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
            packs.map { ($0.id, PackCoverLabel(puzzles: puzzleProvider.puzzles(in: $0), title: $0.title, leadsWithTitle: true)) },
            uniquingKeysWith: { a, _ in a }
        )
        // Something to do first, locked after what's open, finished last.
        let shownQuests = openFirst(Self.playOrder(
            quests,
            solved: { book.of($0).solved }, isComplete: { book.of($0).isComplete }
        ), isPremium: \.isPremium)
        // The next Journey to play leads. With every open one finished that's
        // a locked one, and a member who has finished them all gets rows.
        let lead = shownQuests.first { !book.of($0).isComplete }
        // The weekly sets on a shelf of their own, newest first: the shelf
        // is the back catalogue a member is paying to grow, so its order is
        // the calendar, not what's open.
        let weekly = packs.filter(\.isWeekly).sorted {
            ($0.releaseDay() ?? .distantPast) > ($1.releaseDay() ?? .distantPast)
        }
        // One shelf, in season first. Packs were shelved by Testament until
        // 2026-12-29: four headings over five covers.
        let shelf = packs.filter(\.isSeasonal) + openFirst(Self.playOrder(
            packs.filter { !$0.isSeasonal && !$0.isWeekly },
            solved: { book.of($0).solved }, isComplete: { book.of($0).isComplete }
        ), isPremium: \.isPremium)

        let lockedCount = quests.filter { isLocked($0.isPremium) }.count
            + packs.filter {
                // Counts the covers that show a lock: one with its free
                // sample still unplayed doesn't.
                isLocked($0.isPremium)
                    && $0.unsolvedFreePuzzleID(isPremium: store.isPremium, recordsByID: recordsByID) == nil
            }.count

        // Where to start on the left of a wide window, the shelves on the
        // right: Today's columns.
        return CardColumns(alignment: .leading, spacing: Theme.Spacing.xl) {
            doors(recordsByID: recordsByID)

            if !shownQuests.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Journeys").sectionHeader()
                    CardStack {
                        if let lead {
                            journeyPoster(lead, progress: book.of(lead), recordsByID: recordsByID)
                        }
                        ForEach(shownQuests.filter { $0.id != lead?.id }) { quest in
                            NavigationLink(value: QuestRoute(quest: quest, source: .packs)) {
                                journeyRow(quest, progress: book.of(quest))
                            }
                            .buttonStyle(PressableCardStyle())
                        }
                    }
                }
            }
        } more: {
            packShelf("New Every Week", packs: weekly, book: book, labels: packLabels)
            packShelf("Packs", packs: shelf, book: book, labels: packLabels)

            // A free player's one offer for everything locked above,
            // at the foot of the tab rather than a lock on its own.
            if lockedCount > 0 {
                PremiumOfferCard(
                    title: "Every pack and Journey",
                    detail: "The \(lockedCount) with a lock above, plus hints whenever you need them."
                ) { showPaywall = true }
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
            accent: pack.accent,
            fallbackSymbol: pack.coverSymbol,
            // No padlock while the free sample is unplayed: a lock over
            // "First one free" said two things at once (2026-12-05).
            isLocked: locked && !hasFreeSample,
            badge: PackBadge.forPack(pack)
        )
    }

    // MARK: - Journeys

    /// The next Journey, as the poster its own page leads with. The card opens
    /// that page and the button plays, as an App Store card and its Get.
    @ViewBuilder
    private func journeyPoster(
        _ quest: QuestLine, progress: QuestProgress, recordsByID: [String: PuzzleRecord]
    ) -> some View {
        let steps = puzzleProvider.puzzles(in: quest)
        let caption = QuestDetailView.caption(quest, steps: steps)
        let page = QuestRoute(quest: quest, source: .packs)
        if isLocked(quest.isPremium), let first = steps.first {
            HeroPoster(
                puzzle: first, route: page, opensPage: true,
                fill: quest.accent.coverFill, title: quest.title, isLocked: true,
                kicker: "Premium", spokenLabel: "\(quest.title). Premium. \(caption)"
            ) {
                Text(caption)
            } action: {
                NavigationLink("See the \(steps.count) steps", value: page)
                    .buttonStyle(.pillOnColor)
            }
        } else if let index = progress.currentIndex, steps.indices.contains(index) {
            let puzzle = steps[index]
            let kicker = progress.solved > 0 ? QuestProgress.countLine(progress) : caption
            let detail = "\(puzzle.title) · \(puzzle.effortLine)"
            HeroPoster(
                puzzle: puzzle, route: page, opensPage: true,
                letters: recordsByID[puzzle.id]?.boardLetters ?? [:],
                fill: quest.accent.coverFill, title: quest.title,
                kicker: kicker, spokenLabel: "\(quest.title). \(kicker). Next, \(detail)"
            ) {
                CollectionWords(detail: detail, done: progress.solved, total: progress.total)
            } action: {
                NavigationLink(value: JourneyPuzzleRoute(puzzle: puzzle)) {
                    Label(QuestProgress.playTitle(progress, status: PuzzleStatus(record: recordsByID[puzzle.id])),
                          systemImage: "play.fill")
                }
                .buttonStyle(.pillOnColor)
                .accessibilityIdentifier("puzzlesJourneyPlay")
            }
        }
    }

    private func journeyRow(_ quest: QuestLine, progress: QuestProgress) -> some View {
        let locked = isLocked(quest.isPremium)
        let steps = puzzleProvider.puzzles(in: quest)
        return GameRow(
            title: quest.title,
            // As Today, Profile and the Journey's own page count. A locked
            // one states its size, never progress.
            detail: !locked && progress.solved > 0
                ? QuestProgress.countLine(progress)
                : QuestDetailView.caption(quest, steps: steps),
            board: steps.first?.grid ?? [],
            accent: quest.accent,
            trailing: locked ? .locked : progress.isComplete ? .done(nil) : .page
        )
    }

    // MARK: - Doors

    /// The two ways into every puzzle. Under each other at accessibility
    /// sizes, where half a screen holds one word a line.
    private func doors(recordsByID: [String: PuzzleRecord]) -> some View {
        let solved = (puzzleProvider.puzzles + puzzleProvider.sundays + puzzleProvider.minis)
            .count { recordsByID[$0.id]?.isCompleted == true }
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            // The calendar leads: a day is how a daily player remembers a
            // puzzle. The list beside it is for searching.
            NavigationLink(value: PastPuzzlesRoute()) {
                PuzzleDoor(title: "Past Puzzles", detail: "Play any day") {
                    RecentWeeks(solved: RecentWeeks.days(
                        provider: puzzleProvider, recordsByID: recordsByID, today: today, calendar: calendar
                    ))
                }
            }
            NavigationLink(value: LibraryRoute()) {
                // No total: this list holds the daily, Mini and weekly
                // puzzles, the paywall counts the packs too, and the two
                // numbers side by side ("312" here, "350+" there) read as
                // a contradiction (2026-12-05).
                PuzzleDoor(title: "All Puzzles", detail: solved > 0 ? "\(solved) solved" : "Search the list") {
                    BoardStack(boards: [
                        puzzleProvider.puzzles.first, puzzleProvider.minis.first, puzzleProvider.sundays.first,
                    ].compactMap { $0?.grid })
                }
            }
        }
        .buttonStyle(PressableCardStyle())
        .fixedSize(horizontal: false, vertical: true)
    }
}
