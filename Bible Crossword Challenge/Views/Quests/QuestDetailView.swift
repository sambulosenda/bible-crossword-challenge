//
//  QuestDetailView.swift
//  Bible Crossword Challenge
//
//  One Journey: its title, then today's step as a card with its grid and the
//  page's one button, the steps in walking order with their grids, and the
//  verse it opens on at the foot (2026-11-03; it was the pack page's layout,
//  which read as a document rather than a game). Steps unlock front to back —
//  the sequence is the feature — but pacing stays soft: finishing today's step
//  swaps the copy to "ready tomorrow" without ever locking the next one.
//  Premium Journeys show their steps but gate play behind the paywall, like
//  premium packs.
//
//  It kept an older layout of its own — grey icon, a lock on every row, the
//  blue offer button — after the pack page moved on, so the two screens one
//  tap apart on the Packs tab looked like two apps.
//

import SwiftUI
import SwiftData

/// The surfaces that can open a quest — same closed-set contract as
/// `PackOpenSource`, so `quest_opened` can always say where from.
enum QuestOpenSource: String, Hashable {
    case home
    case packs
    case profile
    /// The solved hero's Next button on Today (theme B, 2026-11).
    case todayHero = "today_hero"
}

/// A quest push, tagged with the surface that made it.
struct QuestRoute: Hashable {
    let quest: QuestLine
    let source: QuestOpenSource
}

/// A Journey step opened from a Journey — its page or the Puzzles tab's lead.
/// Its own type, not a bare `Puzzle`, so the game logs `entrySource:
/// "journey"`: until 2026-11-03 these logged as whichever stack pushed them
/// ("pack" on the Puzzles tab, "home", "profile"), and Journey starts were
/// unreadable. Every stack that can show a Journey page registers it.
struct JourneyPuzzleRoute: Hashable {
    let puzzle: Puzzle
}

struct QuestDetailView: View {
    let quest: QuestLine
    let profile: PlayerProfile
    let source: QuestOpenSource

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.analytics) private var analytics
    @State private var didLogOpen = false
    @Environment(StoreService.self) private var store
    @Query private var records: [PuzzleRecord]

    @State private var paywallSource: PaywallSource?
    @State private var printDocument: PrintablePDF.Document?
    @State private var headerScrolledAway = false
    /// "Solve X to open this step.", shown for a moment after a tap on a step
    /// whose turn hasn't come. The tap used to do nothing, and a row that
    /// ignores a finger reads as broken.
    @State private var orderNote: String?
    @State private var orderNoteTaps = 0

    private var steps: [Puzzle] { puzzleProvider.puzzles(in: quest) }
    private var isLocked: Bool { quest.isPremium && !store.isPremium }

    var body: some View {
        // Built once per body pass and handed down — it was a computed
        // property that every step row rebuilt, once per row.
        let recordsByID = records.byPuzzleID
        let progress = QuestProgress(quest: quest, recordsByID: recordsByID)
        let steps = self.steps

        // One view whether locked or open, so the paywall sheet below hangs
        // off something a purchase can't tear down. The cover and today's
        // step on the left of a wide window, the steps on the right, as the
        // pack page: Today's columns. One column at every width while the
        // cover was a band of colour a split would cut in two; it has been
        // type on the paper since 2026-11-02.
        return CardColumns(maxWidth: 600, alignment: .leading, spacing: 0, insetsContent: false) {
            cover(steps: steps, progress: progress)
                .onScrolledUnderBar { headerScrolledAway = $0 }
            // Today's step first, as a card with its grid: the one thing to
            // do here (2026-11-03). The verse and blurb went to the foot —
            // between the button and the list they pushed the steps off the
            // first screen.
            if !isLocked {
                upNextCard(steps: steps, recordsByID: recordsByID, progress: progress)
                    .modifier(CollectionPageInset(top: Theme.Spacing.s))
            }
        } more: {
            VStack(alignment: .leading, spacing: 28) {
                stepList(steps, recordsByID: recordsByID, progress: progress)
                CollectionAbout(heading: "About this Journey", first: steps.first, blurb: quest.blurb)
            }
            .modifier(CollectionPageInset(top: isLocked ? Theme.Spacing.s : 28))
            .padding(.bottom, Theme.Spacing.l)
        }
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            if isLocked { CollectionLockedOffer { paywallSource = .questLocked } }
        }
        .overlay(alignment: .bottom) {
            if let orderNote {
                Text(orderNote)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, Theme.Spacing.s + 4)
                    .background(.regularMaterial, in: .capsule)
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.bottom, Theme.Spacing.m)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.snappy(duration: 0.25), value: orderNote)
        .sensoryFeedback(.impact(weight: .light), trigger: orderNoteTaps)
        // Each tap restarts the clock, so the note stays while they keep
        // tapping and leaves 2.5s after the last one.
        .task(id: orderNoteTaps) {
            guard orderNote != nil else { return }
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            orderNote = nil
        }
        // White bar items over the cover; the system's own once it has
        // scrolled away and the bar sits on the paper.
        .navigationTitle(quest.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Not on Your First Seven: a printer, and for most the Premium page
            // behind it, on a new player's first page (2026-12-22).
            if quest.id != BeginnerPath.questID {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if store.isPremium {
                            printDocument = PrintablePDF.Document(quest: quest, puzzles: steps)
                        } else {
                            paywallSource = .print
                        }
                    } label: {
                        Label("Print Journey", systemImage: "printer")
                    }
                    .accessibilityHint(store.isPremium
                        ? "Creates a printable PDF booklet for this Journey"
                        : "Opens Premium plans to print this Journey")
                }
            }
        }
        // The header names the screen; the bar takes the name over only once
        // the header has scrolled under it.
        .revealedTitle(quest.title, when: headerScrolledAway)
        .sheet(item: $paywallSource) { source in
            PaywallView(source: source, contextQuestID: quest.id)
        }
        .sheet(item: $printDocument) { document in
            PrintPreviewSheet(document: document)
        }
        // questCompleted is logged in the game screen's completion hook, so it
        // fires exactly once even if this screen is never revisited.
        // Once per visit: `.task` runs again on every pop back from a pushed
        // puzzle, which counted one opener several times.
        .task {
            guard !didLogOpen else { return }
            didLogOpen = true
            analytics.log(.questOpened(id: quest.id, source: source.rawValue))
        }
    }

    // MARK: - Cover

    /// The title and where in Scripture it runs. No step path since
    /// 2026-11-03: the step list below already shows where the player stands,
    /// and the path said it a third time.
    private func cover(steps: [Puzzle], progress: QuestProgress) -> some View {
        CollectionPageCover(
            title: quest.title,
            caption: caption(steps: steps, total: progress.total),
            isLocked: isLocked
        ) {
            EmptyView()
        } footer: {
            EmptyView()
        }
    }

    /// "Genesis 2–37 · 5 steps". No "one a day": nothing holds the next step
    /// back, and most players take several in a sitting (2026-12-22). Your
    /// First Seven says what it is in a newcomer's words: "Mark – John" named
    /// two books of the three it draws on, and none of the point.
    private func caption(steps: [Puzzle], total: Int) -> String {
        if quest.id == BeginnerPath.questID { return "\(total) short Gospel puzzles" }
        let span = PackCoverLabel(puzzles: steps).caption
        let size = "\(total) step\(total == 1 ? "" : "s")"
        return span.isEmpty ? size : "\(span) · \(size)"
    }

    // MARK: - Up next

    /// The next step as a card: its grid, with any letters already in it,
    /// how far the run has come, what it is, and the page's one action.
    /// Finished, the card says so and offers the first step again.
    @ViewBuilder
    private func upNextCard(
        steps: [Puzzle], recordsByID: [String: PuzzleRecord], progress: QuestProgress
    ) -> some View {
        if progress.isComplete, let first = steps.first {
            UpNextCard(
                puzzle: first,
                kicker: "Complete · \(progress.total) of \(progress.total)",
                kickerSymbol: "checkmark.seal.fill",
                detail: first.effortLine,
                accent: quest.accent
            ) {
                NavigationLink(value: JourneyPuzzleRoute(puzzle: first)) {
                    Label("Play again from step 1", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.pillTonal)
            }
        } else if let index = progress.currentIndex, steps.indices.contains(index) {
            let puzzle = steps[index]
            UpNextCard(
                puzzle: puzzle,
                kicker: QuestProgress.countLine(progress),
                detail: puzzle.effortLine,
                filled: recordsByID[puzzle.id]?.filledCells ?? [],
                accent: quest.accent
            ) {
                NavigationLink(value: JourneyPuzzleRoute(puzzle: puzzle)) {
                    Label(QuestProgress.playTitle(progress, status: PuzzleStatus(record: recordsByID[puzzle.id])),
                          systemImage: "play.fill")
                }
                .buttonStyle(.pillAccent)
                .accessibilityIdentifier("journeyPlay")
            }
        }
    }

    // MARK: - Steps

    /// The path as one grouped list, as a pack's puzzles: each step's grid,
    /// passage and difficulty. Locked, every row opens the paywall and none
    /// wears a lock — the chip on the cover says Premium once. Open, done
    /// steps carry a check and the next one says so. What opens the rest is
    /// said once, under the heading: "After step 1, 2, 3…" down the side was
    /// one rule six times, too pale to read (2026-12-22).
    private func stepList(
        _ steps: [Puzzle], recordsByID: [String: PuzzleRecord], progress: QuestProgress
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            VStack(alignment: .leading, spacing: 2) {
                Text("The steps").sectionHeader()
                if !isLocked, !progress.isComplete {
                    Text("Solve one to open the next.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            CardGroup(dividerInset: TrackRow<EmptyView>.gridDividerInset) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, puzzle in
                    stepRow(index: index, puzzle: puzzle,
                            state: stepState(index: index, recordsByID: recordsByID, progress: progress),
                            isBegun: PuzzleStatus(record: recordsByID[puzzle.id]) == .inProgress)
                }
            }
        }
    }

    @ViewBuilder
    private func stepRow(index: Int, puzzle: Puzzle, state: StepState, isBegun: Bool) -> some View {
        if isLocked {
            Button {
                paywallSource = .questLocked
            } label: {
                row(index: index, puzzle: puzzle, state: .upcoming)
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityHint("Opens Premium plans")
        } else if state == .upcoming {
            // Not playable: the sequence is the point. It unlocks the moment
            // the step before it is solved — no date gate, just order. The
            // tap answers with which step comes first, rather than nothing.
            Button {
                let before = index > 0 ? steps[index - 1].title : nil
                orderNote = before.map { "Solve \($0) to open this step." }
                    ?? "Solve the step before to open this one."
                orderNoteTaps += 1
                if let orderNote { AccessibilityNotification.Announcement(orderNote).post() }
            } label: {
                row(index: index, puzzle: puzzle, state: state)
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityHint("Opens after the step before it is solved")
        } else {
            NavigationLink(value: JourneyPuzzleRoute(puzzle: puzzle)) {
                row(index: index, puzzle: puzzle, state: state, isBegun: isBegun)
            }
            .buttonStyle(PressableCardStyle())
        }
    }

    private enum StepState { case done, current, upcoming }

    private func stepState(
        index: Int, recordsByID: [String: PuzzleRecord], progress: QuestProgress
    ) -> StepState {
        if recordsByID[quest.puzzleIDs[index]]?.isCompleted == true { return .done }
        return index == progress.currentIndex ? .current : .upcoming
    }

    private func row(index: Int, puzzle: Puzzle, state: StepState, isBegun: Bool = false) -> some View {
        TrackRow(
            number: index + 1,
            title: puzzle.title,
            detail: puzzle.detailLine(among: steps),
            numeralTint: Color.secondary,
            grid: puzzle.grid,
            isWaiting: !isLocked && state == .upcoming
        ) {
            if !isLocked {
                switch state {
                case .done:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .current where isBegun:
                    // As a pack's list says it.
                    Text("In progress")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                case .current:
                    // Ink, not blue: blue means "tap this", and it's a label
                    // (2026-11-04). The whole row is the tap target.
                    Text("Up next")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                case .upcoming:
                    // Nothing, and no padlock: the padlock means Premium on
                    // every other screen, and this step is free, just not yet.
                    EmptyView()
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stepAccessibilityLabel(index: index, puzzle: puzzle, state: state, isBegun: isBegun))
    }

    private func stepAccessibilityLabel(index: Int, puzzle: Puzzle, state: StepState, isBegun: Bool) -> String {
        let position = "Step \(index + 1) of \(quest.puzzleIDs.count)"
        if isLocked { return "\(position), \(puzzle.title). Premium" }
        switch state {
        case .done: return "\(position), \(puzzle.title), complete"
        case .current: return "\(position), \(puzzle.title), \(isBegun ? "in progress" : "up next")"
        case .upcoming: return "\(position), \(puzzle.title), locked until the step before is solved"
        }
    }
}

extension QuestProgress {
    /// Where a run stands, in the same words on Today, the Puzzles tab,
    /// Profile, the results screen and the Journey's own page: "2 of 7 done",
    /// or "Step 1 of 7" before the first solve. A bare "1 of 7" meant the
    /// step you're on in one place and steps finished in another
    /// (2026-12-22). A place in the run always says "step"; a count, "done".
    static func countLine(_ progress: QuestProgress) -> String {
        progress.solved == 0 ? "Step 1 of \(progress.total)" : "\(progress.solved) of \(progress.total) done"
    }

    /// The page's button. Always an invitation: after a solve it was a grey
    /// "Play ahead" under "ready tomorrow", while Today and the results
    /// screen offered the same puzzle in blue (2026-12-22).
    static func playTitle(_ progress: QuestProgress, status: PuzzleStatus) -> String {
        if status == .inProgress { return "Continue" }
        guard progress.solved > 0, let index = progress.currentIndex else { return "Start" }
        return "Play step \(index + 1)"
    }
}

// MARK: - Home card

/// The Journey's slot on Home — same shape as `MemoryVerseCard`.
struct QuestHomeCard: View {
    let quest: QuestLine
    let progress: QuestProgress

    @Environment(StoreService.self) private var store

    var body: some View {
        NavigationLink(value: QuestRoute(quest: quest, source: .home)) {
            // The Journey feature's tint, not this Journey's own colour: on
            // Today each row is coloured by what kind of thing it is. The
            // Packs tab keeps the per-Journey colour on its covers. No bar
            // (2026-11-04): Today's rows say where things stand in words,
            // and the subtitle already counts the steps.
            CoverRow(
                symbol: quest.coverSymbol,
                tint: FeatureTint.journey,
                title: headline,
                subtitle: subtitle
            )
            .cardRowPadding()
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Journey. \(headline). \(subtitle)")
    }

    // Title is the pack's name and never wraps; the state goes in the
    // subtitle. The old headline ("Day 3 of 5 — the next step is ready",
    // "Begin the Beginnings journey") truncated at default type on every
    // phone, and the blurb under it truncated too.
    private var headline: String { quest.title }

    /// "Journey" leads the line only before the first step; after that the
    /// cover and the bar say what kind of thing this is.
    private var subtitle: String {
        // Said on the row (2026-11-04): a locked Journey looked like any
        // other until its page, so the tap felt like a bait-and-switch.
        if quest.isPremium && !store.isPremium {
            return "Premium Journey · \(progress.total) steps"
        }
        if progress.solved == 0 { return "Journey · \(progress.total) steps" }
        return QuestProgress.countLine(progress)
    }
}
