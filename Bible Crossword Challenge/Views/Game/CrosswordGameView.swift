//
//  CrosswordGameView.swift
//  Bible Crossword Challenge
//
//  Hosts the grid, clue bar and keyboard, and wires the engine to persistence,
//  hints, streaks, achievements, analytics and the completion screen.
//

import SwiftUI
import SwiftData
import os

/// The game's entry point. Builds the puzzle's model once, when the screen
/// first appears, and hands it to `CrosswordGameScreen`.
///
/// Not in `init`: a navigation destination is re-initialised every time its
/// parent redraws, and Today redraws on every saved keystroke (its `@Query`
/// sees the record change). `State(initialValue:)` evaluated its argument on
/// each of those inits — a full grid, slot and index build thrown away, and a
/// stall-nudge flag read each time — although only the first was ever kept.
struct CrosswordGameView: View {
    let puzzle: Puzzle
    let profile: PlayerProfile
    let entrySource: String

    var body: some View {
        CrosswordGameLoader(puzzle: puzzle, profile: profile, entrySource: entrySource)
            // One model per puzzle. A puzzle link (notification, challenge,
            // "next in pack") replaces the stack [A] with [B] at the same
            // depth, and SwiftUI kept this view, handing it B while the model
            // built for A stayed: B's title over A's grid, and A's letters
            // saved into B's record (2026-10-25). A new id is a new view, so
            // A's screen disappears and B's appears with its own model.
            .id(puzzle.id)
    }
}

/// Builds the model once for the puzzle it was created with.
private struct CrosswordGameLoader: View {
    let puzzle: Puzzle
    let profile: PlayerProfile
    let entrySource: String

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.adaptiveDifficulty) private var adaptive
    @State private var vm: GameViewModel?

    var body: some View {
        if let vm {
            CrosswordGameScreen(puzzle: puzzle, profile: profile, entrySource: entrySource, vm: vm)
        } else {
            Theme.boardGround
                .ignoresSafeArea()
                .onAppear {
                    // Learning-window and adaptive-gentle players get shorter
                    // stall thresholds and verse-first help — see
                    // `GameViewModel.isLearning` and `AdaptiveDifficulty`.
                    let inBeginnerPath = BeginnerPath.contains(puzzle, provider: puzzleProvider)
                    let gentle = adaptive.recommendation(totalCompleted: profile.totalPuzzlesCompleted).isGentle
                    vm = GameViewModel(
                        puzzle: puzzle,
                        learning: gentle ||
                            (inBeginnerPath && !profile.completedQuestIDs.contains(BeginnerPath.questID)),
                        prefersVerseHelp: gentle || inBeginnerPath
                    )
                }
        }
    }
}

/// The solving screen for one puzzle, around a model `CrosswordGameView` built.
struct CrosswordGameScreen: View {
    let puzzle: Puzzle
    let profile: PlayerProfile
    /// Which surface's navigation pushed this screen (`home` / `library` /
    /// `pack`) — carried on `daily_puzzle_started` so quick closes can be
    /// attributed to an entry point.
    let entrySource: String

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.analytics) private var analytics
    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.notifications) private var notifications
    @Environment(\.gameCenter) private var gameCenter
    @Environment(\.challengeService) private var challengeService
    @Environment(\.adaptiveDifficulty) private var adaptive
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(StoreService.self) private var store

    @AppStorage("remindersEnabled") private var remindersEnabled = false
    @AppStorage("reminderMinutes") private var reminderMinutes = ReminderTime.defaultMinutes
    @AppStorage("packNewsEnabled") private var packNewsEnabled = false
    /// Marks wrong letters as they're typed. Seeded per player on first entry
    /// (see `GameViewModel.seedAutoCheckIfNeeded`), toggleable from the hint
    /// menu and Profile → Gameplay.
    @AppStorage("autoCheckErrors") private var autoCheckErrors = false
    /// Zen mode, inverted (Profile → Gameplay): off hides the clock's digits
    /// while the timer keeps recording — see `timerView` for why the
    /// TimelineView must stay mounted either way.
    @AppStorage("showSolveTimer") private var showSolveTimer = true

    @State private var vm: GameViewModel
    @State private var showClues = false
    /// A passage opened from the standing clue panel. Held here, not in the
    /// panel, so folding iPhone Duo (which removes the panel) leaves it open.
    @State private var clueReaderTarget: ReaderRouter.Target?
    /// The window the game actually has, read off the view itself. Size classes
    /// alone misjudge the foldable: iPhone Duo unfolded in landscape reports
    /// regular/regular — an iPad's classes — in 678×466pt, about half an iPad's
    /// height, so the layout decisions below check the size too.
    @State private var containerSize: CGSize = .zero
    /// Whether the system has put this screen's bars on a side rail (iPhone
    /// Duo closed, or open in landscape). A custom toolbar view is never
    /// presented vertically — it would hold a second, horizontal bar open
    /// above the rail — so the clock and streak leave the toolbar for the
    /// solve surface when this is set, and the Hints button becomes a Label
    /// the rail can draw as an icon.
    @State private var barsVertical = false
    /// Height of the gap between the notes and the keys in the keypad's pane:
    /// nothing in a pane sized to its content, a hundred points and more when
    /// a fold sizes the pane instead. See `foldedLikeLaptop`.
    @State private var hingeSlack: CGFloat = 0
    @State private var showCompletion = false
    /// Non-nil presents the paywall with the exact entry point that opened it.
    @State private var paywallSource: PaywallSource?
    /// Non-nil presents the printable PDF sheet for this puzzle (Premium).
    @State private var printDocument: PrintablePDF.Document?
    @State private var showHintSheet = false
    /// Bumped to bounce the hints button: the `.hints` stall nudge.
    @State private var hintBounce = 0
    /// The row tapped in the hint sheet, acted on once it has dismissed —
    /// the same order as `hintUpgradeOutcome`, for the same reason.
    @State private var hintSheetChoice: HintSheet.Choice?
    /// The hint wall, inline. Tapping a paid hint with no quota left used to
    /// open the full paywall as a sheet over the grid: 317 opens by 82 free
    /// players in the 30 days to 2026-09-02, median 2 seconds on screen, four
    /// purchases — an interstitial people learned to swipe away, ~4 times
    /// each. Now the wall is a one-line notice that names what's still free
    /// (the verse and the checks) and carries the upgrade as a tap.
    @State private var showHintLimitNote = false
    /// The rung the player was refused, so the note can say why rather than
    /// assuming the pool is empty — see `hintLimitHeadline`.
    @State private var hintLimitType: HintType?
    /// Bumped on every wall hit so the auto-dismiss timer restarts from the
    /// latest tap — `.task(id:)` cancels and re-runs on change, where a plain
    /// `.task` would keep the first hit's clock while the note is already up.
    @State private var hintLimitHits = 0
    /// The offer card for a refused hint — raised once per puzzle, on the
    /// first refusal; later ones fall back to the chip. See `HintUpgradeSheet`.
    @State private var hintUpgrade: HintUpgrade?
    @State private var didOfferHintUpgrade = false
    /// What the card ended with, acted on once it has fully dismissed, so a
    /// reveal or the verse sheet never races the card's own dismissal.
    @State private var hintUpgradeOutcome: (HintType, HintUpgradeSheet.Outcome)?
    @State private var newlyUnlocked: [Achievement] = []
    /// This solve finished a pack or Journey — handed to the completion
    /// screen's review ask.
    @State private var finishedCollection = false
    /// What the completion screen's invite row needs to know about the solve
    /// (`InviteAsk`), set in `handleCompletion` with the rest of its facts.
    @State private var solveWasFirst = true
    @State private var solveSetBest = false

    /// The streak that last broke, cleared by the solve that starts the next.
    @AppStorage("pendingStreakBreak") private var pendingStreakBreak = 0
    /// Wall-clock mark of when this screen appeared, for `puzzle_abandoned`'s
    /// `wall_seconds` — the active clock ticks at ~1s cadence, so a fast
    /// bounce can round to 0 and read the same as a prewarm-and-detach.
    @State private var openedAt = Date()
    /// Grid is full but at least one letter is wrong — nudge instead of leaving
    /// the player stranded wondering why the completion screen didn't appear.
    @State private var showFullMissAlert = false
    /// Reveal Puzzle is the give-up button — never fired from a stray menu tap.
    @State private var showRevealPuzzleConfirm = false
    /// A friend's "beat my time" for this puzzle, captured on entry so the
    /// target chip and result comparison stay stable even after it's consumed.
    @State private var incomingChallenge: ChallengeService.Challenge?
    /// When entering a challenge for an already-solved puzzle, the time to show
    /// on the (immediate) completion screen — the prior solve, not a fresh 0.
    @State private var challengeReplaySeconds: Int?
    /// Abandonment fires once per visit to this screen, but every departure
    /// path (window detach, onDisappear) can fire more than once for one exit.
    @State private var didLogAbandon = false
    /// When the abandon was logged, and whether the screen has since come
    /// back to a window — see `puzzleReattached`.
    @State private var abandonedAt: Date?
    @State private var didLogReattach = false
    /// The abandon on record came from the app going to the background, so
    /// coming back to the foreground re-opens the visit — see `scenePhase`.
    @State private var abandonedToBackground = false
    /// The passage a verse hint opened, presented as a local sheet (see the
    /// `.sheet(item:)` note below for why not `ReaderRouter`).
    @State private var verseHintTarget: ReaderRouter.Target?
    /// The verse hint standing in the keypad's column instead of a sheet,
    /// where the clue list stands (see `VerseHintPanel`), with the clue it
    /// was asked from and when it opened, for `reader_closed`.
    @State private var inlineVerse: ReaderRouter.Target?
    @State private var inlineVerseClue: String?
    @State private var inlineVerseOpenedAt = Date()
    @State private var inlineVerseExpanded = false
    /// The standing verse showing its whole chapter. Here rather than on the
    /// panel, for the same reason as `inlineVerse`.
    @State private var inlineChapterShown = false
    /// The daily hint pool for a free player past the learning window.
    private let freeHintLimit = PlayerProfile.freeHintLimit
    /// Keeps the screen focused so a hardware keyboard can type into the grid.
    @FocusState private var gridFocused: Bool

    /// A first solve's starter word waits this long before its first letter,
    /// and then lands slower than the usual 170 ms a letter. It used to start
    /// with the screen's own `.task` — that is, while the screen was still
    /// sliding in — and at 170 ms a three-letter word was whole about as the
    /// push ended: the demonstration played to nobody (2026-11-11).
    private static let firstWordSettle: Duration = .milliseconds(900)
    private static let firstWordLetterInterval: Duration = .milliseconds(320)

    /// Set once a sitting opens before the player's first finish, and kept
    /// through that finish: `totalPuzzlesCompleted` turns 1 while this screen
    /// is still up, and the bar should not grow a clock at the solve moment.
    @State private var firstSolveSession = false

    /// No clock before the first finish (2026-11-11). A new player's first
    /// grid opened with 0:01 already counting over a puzzle they had not yet
    /// read, which says "test" before the game has said anything. The seconds
    /// are still counted — the results screen shows them — and a friend's
    /// challenge keeps its clock, as it does in zen.
    private var hidesClockForFirstSolve: Bool {
        (profile.totalPuzzlesCompleted == 0 || firstSolveSession) && incomingChallenge == nil
    }

    /// What stands under the title in the clock's place: where the puzzle
    /// sits in Your First Seven, in Today's words for it, or that it is the
    /// player's first.
    private var firstSolveCaption: String {
        if let path = puzzleProvider.quests.first(where: { $0.id == BeginnerPath.questID }),
           let index = path.puzzleIDs.firstIndex(of: puzzle.id) {
            return "Your first seven · step \(index + 1) of \(path.puzzleIDs.count)"
        }
        return "Your first puzzle"
    }

    /// Drives the solve clock while its digits are hidden for a first solve.
    /// `vm.tick(now:)` only ever runs from a rendered `TimelineView` (see
    /// `timerView`), so whatever replaces the clock has to be one, wrapped
    /// round real content — and, like the clock, in exactly one place.
    private func tickingWithoutClock<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> some View {
        TimelineView(.periodic(from: vm.startDate, by: 1)) { context in
            content()
                .onChange(of: context.date) { _, now in vm.tick(now: now) }
        }
    }

    init(puzzle: Puzzle, profile: PlayerProfile, entrySource: String, vm: GameViewModel) {
        self.puzzle = puzzle
        self.profile = profile
        self.entrySource = entrySource
        // Already built, once, by `CrosswordGameView`: cheap to pass on every
        // init, and `State` keeps the first.
        _vm = State(initialValue: vm)
    }

    var body: some View {
        session(layout)
    }

    /// The arrangement for the current window — and only that. Every case
    /// is its own view identity, so a rotation, an iPad resize or iPhone Duo
    /// folding swaps one for another. Anything that must outlive that swap
    /// (the lifecycle, the clock probe, every sheet) lives in `session`,
    /// above the switch: hung off the surface it tore down with it, logging
    /// an abandon and a second start and closing whatever sheet was up.
    private var layout: some View {
        Group {
            switch solveLayout {
            case .sideBySide:
                // A short, wide window: a phone in landscape, or the Duo
                // unfolded and turned. Height is the scarce dimension here —
                // about 400pt, most of it spent on the top bar, clue bar and
                // keypad — so `solveSurface` lays itself out side by side and
                // gives the grid the full height. Decided before the clue
                // panel on purpose: a large phone in landscape is regular
                // width, and grid + keypad + a standing clue list is three
                // columns in 950pt, which leaves the grid narrower than the
                // keyboard. The clue list stays a sheet from the "…" menu here.
                solveSurface()
            case .withCluePanel:
                // iPad: the clue list stops being a sheet and becomes a
                // standing side panel — grid and keyboard on the left, every
                // clue in view on the right, the way a paper crossword sits
                // next to its clues.
                if #available(iOS 27.1, *), !windowIsPortrait {
                    // The system's split owns the seam here too, so the
                    // panel is sized by the arrangement rather than beside
                    // it. The surface inside stays one column: left to its
                    // own arrangement it could split again and put three
                    // columns in the window.
                    ArrangementView {
                        solveSurface(stacked: true)
                    } secondary: {
                        ClueListView(vm: vm, embedded: true, standingReaderTarget: $clueReaderTarget)
                            .entryPanel(beside: true, toTop: railOnPanel)
                            .splitArrangementLayoutSize(
                                minWidth: Self.cluePanelWidth,
                                idealWidth: Self.cluePanelWidth
                            )
                    }
                    .arrangementViewStyle(.split.axes(.horizontal))
                } else {
                    // Hand-built on iPad in portrait too: there the system's
                    // split showed the grid pane alone and dropped the clue
                    // list, while the clue bar, told the list was standing,
                    // left the clue out — no clue anywhere on screen
                    // (iPad Pro 13", 1032×1376pt, 2026-11-24). One column
                    // inside: from 27.1 `solveSurface()` would bring its own
                    // split.
                    HStack(spacing: 0) {
                        solveSurface(stacked: windowIsPortrait)
                        ClueListView(vm: vm, embedded: true, standingReaderTarget: $clueReaderTarget)
                            .frame(width: Self.cluePanelWidth)
                            .entryPanel(beside: true, toTop: railOnPanel)
                    }
                }
            case .stacked, .cluesInColumn:
                solveSurface()
            }
        }
        .background(Theme.boardGround.ignoresSafeArea())
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            containerSize = size
        }
        .observeVerticalBars($barsVertical)
        // The clue list opened as a sheet on a phone-sized window is a second
        // copy of the panel once the window grows enough to stand it.
        .onChange(of: cluesStanding) { _, standing in
            if standing { showClues = false }
        }
    }

    private enum SolveLayout {
        /// Notes, grid, clue bar and keypad in one column. Phones in portrait.
        case stacked
        /// Grid beside a column of clue bar and keypad. Short, wide windows.
        case sideBySide
        /// `stacked` beside a standing clue list. Windows wide enough for both.
        case withCluePanel
        /// `sideBySide` with the clue list standing in the keypad's column,
        /// above the clue bar. A regular window that is wide but short —
        /// iPhone Duo open in landscape, 951×669pt — has no height to stack
        /// a column beside a panel, and plenty beside the grid.
        case cluesInColumn
    }

    /// Whether the clue list is on screen as a panel rather than a sheet.
    private var cluesStanding: Bool {
        solveLayout == .withCluePanel || cluesInDockColumn
    }

    /// A measured window taller than it is wide. Unmeasured counts as not,
    /// so the first pass keeps the layout it had before this existed.
    private var windowIsPortrait: Bool {
        containerSize != .zero && containerSize.height > containerSize.width
    }

    /// Whether the clue list stands in the keypad's column, above the keys:
    /// always in `cluesInColumn`, and in `stacked` when a fold has handed the
    /// pane more height than the keys need.
    private var cluesInDockColumn: Bool {
        solveLayout == .cluesInColumn || foldedLikeLaptop
    }

    /// iPhone Duo half open with the hinge across the screen: the split seats
    /// its seam on the hinge, so the pane under it is taller than the keypad
    /// (421pt against 285) and the board above it shorter than a flat window
    /// would give. Read from the slack itself, because nothing else says so:
    /// the size classes and the window are the same as flat. Regular width
    /// only: an iPhone in portrait has the same slack under a 15×15 board
    /// (the board is held by the width), and there the list replaced the
    /// one-clue strip — no letter count, no arrows (2026-11-17).
    private var foldedLikeLaptop: Bool {
        solveLayout == .stacked
            && horizontalSizeClass == .regular
            && hingeSlack >= Self.clueListSlack
    }

    /// The least slack worth a clue list: two rows and the start of a third.
    private static let clueListSlack: CGFloat = 110

    /// Width of the standing clue list in `withCluePanel`.
    private static let cluePanelWidth: CGFloat = 340

    /// Under this height a wide window goes side by side even when its size
    /// classes say otherwise: a column of grid, clue bar and keypad cannot
    /// fit, so the grid takes the height and the rest a column beside it.
    private static let shortHeight: CGFloat = 520

    /// Under this height a wide regular window keeps the clue list standing
    /// but moves it into the keypad's column. The Duo open in landscape is
    /// 669pt tall; the shortest iPad in landscape is 744pt and keeps its
    /// full-height panel.
    private static let shortRegularHeight: CGFloat = 720

    /// Which arrangement the window gets. Size classes first, then the
    /// measured size where the classes alone would pick wrong. iPhone Duo
    /// open reports regular/regular like an iPad, in 951×669pt landscape and
    /// 669×951pt portrait: landscape is too short to stack a column beside
    /// the clue panel, so the clues join the keypad's column; portrait is
    /// too narrow to seat a legible keypad beside a panel, so the clue list
    /// stays a sheet. Before the first measurement the classes decide.
    private var solveLayout: SolveLayout {
        let size = containerSize
        let measured = size != .zero
        let wide = measured && size.width > size.height
        if verticalSizeClass == .compact || (wide && size.height < Self.shortHeight) {
            return .sideBySide
        }
        if horizontalSizeClass == .regular {
            if wide && size.height < Self.shortRegularHeight {
                return .cluesInColumn
            }
            if !measured || size.width - Self.cluePanelWidth >= Self.landscapeKeypadWidth {
                return .withCluePanel
            }
        }
        return .stacked
    }

    /// How much width the clue bar and keypad take when they move beside the
    /// grid. Ten key columns plus their gutters: under this the keys are
    /// narrower than a fingertip, and much over it the grid starts paying for
    /// keys that were already big enough.
    private static let landscapeKeypadWidth: CGFloat = 400

    /// The least the system's split may give the keypad pane. iPhone Duo half
    /// open seats the seam on the hinge with a 40pt gap, which leaves the
    /// pane 371pt of the 867pt window. Asked for 400 it got nothing: the
    /// split dropped the pane and left the grid beside a blank half.
    private static let splitKeypadMinWidth: CGFloat = 360

    /// Whether the panes go in the system's split. Not in a compact-width
    /// window on its side (iPhone 18 Pro in landscape, 750×304pt for the
    /// game): there the split showed its primary alone, the board with no
    /// clue and no keys, whatever axis or pane width it was asked for. The
    /// hand-built columns below were the layout before 27.1 and still are.
    private var usesSystemSplit: Bool {
        !(solveLayout == .sideBySide && horizontalSizeClass == .compact)
    }

    /// The solving surface: notes, grid, clue bar and keyboard. Stacked in
    /// portrait and on iPad (where it is the left column beside the clue
    /// panel); side by side in landscape on a phone. `stacked` keeps it one
    /// column whatever the window, for when it is itself a pane.
    private func solveSurface(stacked: Bool = false) -> some View {
        Group {
            if stacked {
                VStack(spacing: 0) {
                    railStatusRow
                    solveNotes
                    gridArea
                    entryDock
                }
            } else if #available(iOS 27.1, *), usesSystemSplit {
                // The system's own two-pane container. It picks the axis
                // from the window's size and size classes — its rule, not
                // the branches below — and on iPhone Duo it moves the seam
                // off the fold, which a hand-rolled stack can't.
                ArrangementView {
                    gridArea
                } secondary: {
                    VStack(spacing: 0) {
                        railStatusRow
                        solveNotes
                        // The clue list stands in the column's slack when it
                        // has one; otherwise the clue bar and keypad sink to
                        // the foot of their pane, where the thumbs are. That
                        // matters beside the grid, and on iPhone Duo folded
                        // like a laptop, where the pane below the hinge is
                        // taller than the keypad. Under the grid on a phone
                        // the pane is sized to its content, so the spacer
                        // costs nothing there.
                        Group {
                            if cluesInDockColumn {
                                columnStanding
                                    // No height of its own: the list takes
                                    // the slack a pane is given, and never
                                    // asks a content-sized pane for more.
                                    .frame(idealHeight: 0, maxHeight: .infinity)
                            } else {
                                Spacer(minLength: 0)
                            }
                        }
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.height
                        } action: { slack in
                            hingeSlack = slack
                        }
                        // Measured, the spacer is no longer a spacer to the
                        // stack: it bid for height like any flexible view
                        // and took a line off the clue bar, which shrank the
                        // clue to fit. It gets what the dock leaves.
                        .layoutPriority(-1)
                        entryDock
                    }
                    .modifier(ColumnPanel(
                        isOn: columnIsPanel,
                        beside: solveLayout != .stacked,
                        toTop: railOnPanel
                    ))
                    // Under the grid the pane is exactly its content. Left
                    // flexible, the split halved the window: iPhone Duo open
                    // in portrait had 25pt cells over 133pt of nothing, and an
                    // iPhone 18 Pro's 15×15 was too short to fit, so it opened
                    // zoomed in, its right edge faded off, over a 100pt empty
                    // band. A fold still seats the seam on the hinge whatever
                    // this asks for.
                    .splitArrangementFixedLayoutSize(
                        horizontal: false,
                        vertical: solveLayout == .stacked
                    )
                    // Left to itself the split sizes this pane by ratio;
                    // hold it to the same keypad width the fallback
                    // column gets. The minimum sits under that: a pane
                    // that can't have its minimum is removed, not squeezed.
                    .splitArrangementLayoutSize(
                        minWidth: Self.splitKeypadMinWidth,
                        idealWidth: Self.landscapeKeypadWidth
                    )
                }
                .arrangementViewStyle(.split)
            } else if solveLayout == .sideBySide || solveLayout == .cluesInColumn {
                HStack(spacing: 0) {
                    gridArea
                    VStack(spacing: 0) {
                        railStatusRow
                        // The notes ride at the top of this column rather than
                        // over the grid: in landscape a banner above the board
                        // is height the board cannot spare, and a stall nudge
                        // that resizes every cell arrives exactly when the
                        // player is already stuck.
                        solveNotes
                        if solveLayout == .cluesInColumn {
                            columnStanding
                        } else {
                            Spacer(minLength: 0)
                        }
                        entryDock
                    }
                    .frame(width: Self.landscapeKeypadWidth)
                    .entryPanel(beside: true, toTop: railOnPanel)
                }
            } else {
                VStack(spacing: 0) {
                    railStatusRow
                    solveNotes
                    gridArea
                    entryDock
                }
            }
        }
        .background(Theme.boardGround)
    }

    /// Whether the clue and keys' whole column is the panel, top to bottom,
    /// rather than the dock at its foot: beside the board, and under a fold
    /// where the clue list stands above the keys.
    private var columnIsPanel: Bool {
        solveLayout == .sideBySide || cluesInDockColumn
    }

    /// Second-line text on the board's ground. The system's secondary grey is
    /// tuned for the lighter page and fell under 3:1 here.
    private var quietInk: Color { .primary.opacity(0.65) }

    /// Whether the side rail, and no bar, is over the panel: an open iPhone
    /// Duo. The panel then runs to the top of the screen.
    private var railOnPanel: Bool {
        barsVertical && solveLayout != .stacked
    }

    /// The puzzle session around whichever layout is showing: the clock's
    /// window probe, keyboard entry, the bars, every sheet and the
    /// lifecycle. Applied once, in `body`, so a layout change can't reset it.
    private func session(_ content: some View) -> some View {
        content
        .background(
            // Ground truth for the solve clock. SwiftUI's lifecycle events are
            // unreliable here: hidden tab content can stay alive (and keep
            // rendering TimelineView ticks) without onDisappear, and
            // navigation destinations can be prewarmed offscreen with a
            // spurious onAppear. A UIView's window attachment can't lie.
            WindowAttachmentProbe { attached in
                vm.isAttachedToWindow = attached
                if !attached {
                    vm.pauseTimer()
                    saveProgress()
                    logAbandonIfNeeded(exitPath: "window_detach")
                    PostHogAnalyticsService.stopReplay()
                } else if let abandonedAt, !didLogReattach {
                    // Back in a window after an abandon was logged: the same
                    // screen re-hosted, not a departure. Diagnostic only.
                    didLogReattach = true
                    analytics.log(.puzzleReattached(
                        puzzleID: puzzle.id,
                        secondsSinceAbandon: Int(Date().timeIntervalSince(abandonedAt).rounded())
                    ))
                }
            }
        )
        // Hardware keyboard entry (iPad / Bluetooth): the screen itself takes
        // focus and routes letters and backspace into the engine.
        .focusable()
        .focusEffectDisabled()
        .focused($gridFocused)
        .onKeyPress(characters: .letters, phases: .down) { press in
            guard let letter = press.characters.first else { return .ignored }
            vm.enter(letter)
            return .handled
        }
        .onKeyPress(.delete, phases: .down) { _ in
            vm.delete()
            return .handled
        }
        // Arrow keys walk the grid (skipping blocks) and the space bar flips
        // between across and down — the vocabulary every desktop crossword
        // shares, for anyone solving with an iPad keyboard.
        .onKeyPress(.upArrow, phases: .down) { _ in
            vm.moveSelection(rowDelta: -1, colDelta: 0)
            return .handled
        }
        .onKeyPress(.downArrow, phases: .down) { _ in
            vm.moveSelection(rowDelta: 1, colDelta: 0)
            return .handled
        }
        .onKeyPress(.leftArrow, phases: .down) { _ in
            vm.moveSelection(rowDelta: 0, colDelta: -1)
            return .handled
        }
        .onKeyPress(.rightArrow, phases: .down) { _ in
            vm.moveSelection(rowDelta: 0, colDelta: 1)
            return .handled
        }
        .onKeyPress(.space, phases: .down) { _ in
            vm.toggleDirection()
            return .handled
        }
        // No system title in either arrangement. With the bars on a side rail
        // it held a 44pt strip open across the whole width, so the title moved
        // to the status row. In the top bar the principal slot draws it over
        // the clock, and a system title there was a second, invisible copy
        // that VoiceOver read alongside the visible one.
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { toolbarContent }
        .sheet(isPresented: $showClues) {
            ClueListView(vm: vm)
        }
        // Reading must not detach the grid, so a sheet rather than a cover —
        // see `ClueListView.embedded`.
        .sheet(item: $clueReaderTarget) { target in
            ReaderModal(target: target)
        }
        .sheet(item: $paywallSource) { source in
            PaywallView(source: source)
        }
        .sheet(item: $printDocument, onDismiss: {
            if verseHintTarget == nil { vm.isTimerSuppressed = false }
        }) { document in
            PrintPreviewSheet(document: document)
        }
        .sheet(isPresented: $showHintSheet, onDismiss: resolveHintSheet) {
            HintSheet(
                clue: hintSheetClue,
                price: hintPrice,
                quota: hintQuotaText,
                premiumOffer: store.isPremium || profile.isStillLearning
                    ? nil : PremiumCopy.unlimitedHints(store)
            ) { choice in
                hintSheetChoice = choice
                showHintSheet = false
            }
        }
        .sheet(item: $hintUpgrade, onDismiss: resolveHintUpgrade) { upgrade in
            HintUpgradeSheet(
                upgrade: upgrade,
                // Never offered as the way out of a refused verse hint.
                canUseVerse: upgrade.type != .verse && vm.activeSlot?.reference != nil
            ) { outcome in
                hintUpgradeOutcome = (upgrade.type, outcome)
                hintUpgrade = nil
            }
        }
        // Presented locally like the clue list's reader — the ReaderRouter
        // cover hangs off the tab bar and would detach this view from its
        // window, firing the abandonment log for what is just a hint. A sheet
        // keeps the grid attached (and its TimelineView ticking), so the clock
        // is gated by `isTimerSuppressed` instead: reading must cost no time.
        .sheet(item: $verseHintTarget, onDismiss: {
            vm.isTimerSuppressed = false
        }) { target in
            // Verse-first, not the chapter: the player is mid-grid looking
            // for an answer (1,490 of 1,630 reader opens in the 30 days to
            // 2026-09-03 came from here). The chapter is one tap away.
            VerseHintSheet(target: target, clue: hintSheetClue)
        }
        .fullScreenCover(isPresented: $showCompletion) {
            CompletionView(
                puzzle: puzzle,
                profile: profile,
                seconds: challengeReplaySeconds ?? vm.completionSeconds,
                streak: profile.currentStreak,
                newAchievements: newlyUnlocked,
                resultGrid: ShareGrid.result(for: vm.grid),
                hintsUsed: vm.hintsUsed,
                totalCompleted: profile.totalPuzzlesCompleted,
                finishedCollection: finishedCollection,
                isFirstSolve: solveWasFirst,
                isNewBest: solveSetBest,
                onHome: {
                    showCompletion = false
                    dismiss()
                }
            )
            // Tie the results screen's identity to the puzzle it reports.
            //
            // A deep link can replace the Today stack while this cover is up —
            // tap a friend's board link from the screen that just told you to
            // send one and that is exactly what happens. SwiftUI then reuses
            // this view for the new puzzle: the `let` properties re-render, but
            // every `@State` the screen captured on appear (the challenge, the
            // family board, the pack context, the week row) stays behind,
            // leaving one puzzle's verse above another's board.
            .id(puzzle.id)
        }
        .sensoryFeedback(.success, trigger: vm.isComplete)
        .onChange(of: vm.isComplete) { _, complete in
            if complete { SoundEffects.shared.play(.puzzleComplete) }
        }
        .sensoryFeedback(.warning, trigger: vm.gridFullWithErrorsTick)
        .onChange(of: vm.gridFullWithErrorsTick) { _, _ in
            showFullMissAlert = true
        }
        .onChange(of: vm.stallNudgeTick) { _, _ in
            // Logged under Reduce Motion too: the nudge stands, and a bulb
            // tap still counts as taking it — only the bounce is skipped.
            if vm.stallNudgeKind == .hints, !reduceMotion { hintBounce += 1 }
            analytics.log(.stallNudgeShown(
                puzzleID: puzzle.id,
                fillPercent: fillPercent,
                idleSeconds: vm.secondsSinceLastInput,
                kind: vm.stallNudgeKind.rawValue
            ))
        }
        .onChange(of: vm.firstLetterHelpTick) { _, _ in
            // The first solve's free letter, under the nudge's event so it
            // reads beside the other rescues: `kind` is `first_letter`, and
            // the idle time is the wait that earned it.
            analytics.log(.stallNudgeShown(
                puzzleID: puzzle.id,
                fillPercent: fillPercent,
                idleSeconds: GameViewModel.firstLetterHelpSeconds,
                kind: "first_letter"
            ))
            if let pos = vm.firstLetterHelpPos, let letter = vm.cell(at: pos).entry {
                AccessibilityNotification.Announcement("We added the letter \(String(letter)).").post()
            }
        }
        .alert("Almost There", isPresented: $showFullMissAlert) {
            Button("Check Answers") { runCheck(.puzzle) }
            Button("Keep Trying", role: .cancel) {}
        } message: {
            Text("Every square is filled, but at least one letter isn't right.")
        }
        .confirmationDialog(
            "Reveal the whole puzzle?",
            isPresented: $showRevealPuzzleConfirm,
            titleVisibility: .visible
        ) {
            Button("Reveal Puzzle", role: .destructive) { useHint(.puzzle) }
            Button("Keep Solving", role: .cancel) {}
        } message: {
            Text("Every remaining square is filled in for you. This uses a hint and the solve won't count as unaided.")
        }
        .task {
            gridFocused = true
            // Before the first solve only — see `startFirstPuzzleReplay`. Not
            // with a friend's challenge open: replay shows on-screen text, and
            // the challenge chip carries the friend's name.
            if profile.totalPuzzlesCompleted == 0,
               challengeService.pending(for: puzzle.id) == nil {
                PostHogAnalyticsService.startFirstPuzzleReplay()
            }
            GameViewModel.seedAutoCheckIfNeeded(totalCompleted: profile.totalPuzzlesCompleted)
            // Straight from defaults, not the property wrapper: @AppStorage may
            // not observe a write made earlier in this same runloop turn.
            vm.autoCheck = UserDefaults.standard.bool(forKey: "autoCheckErrors")
            vm.onComplete = { seconds in handleCompletion(seconds: seconds) }
            let rec = loadOrCreateRecord()
            incomingChallenge = challengeService.pending(for: puzzle.id)
            let isResume = !rec.isCompleted
                && (!rec.entries.isEmpty || !rec.pencil.isEmpty || rec.elapsedSeconds > 0)
            if rec.isCompleted, incomingChallenge != nil {
                // Already solved this puzzle — jump straight to the comparison
                // rather than replaying (a replay knows the answers and would
                // post a bogus winning time).
                challengeReplaySeconds = rec.elapsedSeconds
                showCompletion = true
            } else if !rec.isCompleted {
                // Seed accumulated time before restoring, since restoring a
                // fully-filled grid can trigger completion.
                vm.seedElapsed(rec.elapsedSeconds)
                if !rec.entries.isEmpty || !rec.pencil.isEmpty {
                    vm.restore(rec.entries, pencil: rec.pencil)
                }
            }
            // A new player's puzzle opens with the starter word already solved
            // — new players were abandoning at the empty grid (287 of 675
            // abandons under 10% fill in the 30 days to 2026-08-27). Every
            // fresh open until the third completion, not once per install: the
            // one-shot version spent the whole on-ramp on a single puzzle.
            // Free: no hint spent, `usedHint` untouched, so an unaided solve
            // still counts. Never on a resume or replay.
            //
            // Paced, not instant: the letters land one at a time so the player
            // watches a letter arrive in a square. A word that is simply there
            // when the screen opens taught nothing — see
            // `GameViewModel.giftStarterWordPaced`. No caption since
            // 2026-10-24: the banner above the board pushed the grid down and
            // back up, and on a zoomed 15×15 named a word scrolled out of
            // view. The word pulses where it landed instead, and the zoomed
            // grid holds it in view for the pulse (`CrosswordGridView`).
            //
            // The start is logged before the word, not after it (2026-11-11).
            // After, a player who left while the letters were landing logged
            // nothing on the way out and a start once they were gone; with a
            // first solve's longer wait below, that window would have tripled.
            openedAt = Date()
            analytics.log(.dailyPuzzleStarted(
                puzzleID: puzzle.id,
                isResume: isResume,
                source: entrySource
            ))
            // A player who has never finished a puzzle is walked into this
            // one — see `GameViewModel.guidesFirstWord`. Not while racing a
            // friend's time: a letter that lands by itself is no part of a race.
            let firstSolve = profile.totalPuzzlesCompleted == 0 && !rec.isCompleted
            if firstSolve { firstSolveSession = true }
            let guided = firstSolve && incomingChallenge == nil
            if vm.isLearning, !rec.isCompleted, !isResume {
                if guided {
                    vm.guidesFirstWord = true
                    if !reduceMotion { try? await Task.sleep(for: Self.firstWordSettle) }
                }
                // Left during that wait: nothing has landed, so nothing is
                // owed. The next open is still a fresh one and gifts then.
                if !Task.isCancelled,
                   let gifted = await vm.giftStarterWordPaced(
                       letterInterval: reduceMotion
                           ? .zero
                           : (guided ? Self.firstWordLetterInterval : .milliseconds(170))
                   ) {
                    analytics.log(.starterWordGifted(
                        puzzleID: puzzle.id,
                        answerLength: gifted.answer.count
                    ))
                }
            } else if guided, vm.isUntouchedByPlayer {
                // Reopened with nothing of their own on the grid: the word
                // has already landed, but it is still their first turn.
                vm.guidesFirstWord = true
                vm.beginFirstTurn()
            }
            #if DEBUG
            // Screenshot helpers, triggered by launch arguments — no visible UI.
            let args = ProcessInfo.processInfo.arguments
            // Put a believable clock on the shot. A puzzle auto-solved at launch
            // finishes in about three seconds, which is the one detail that
            // gives a staged screenshot away — the completion screen leads with
            // the time. Seeded before the fill helpers, since solving reads it.
            if let flag = args.firstIndex(of: "-uiElapsed"), flag + 1 < args.count,
               let seconds = Int(args[flag + 1]) {
                vm.seedElapsed(seconds)
            }
            if args.contains("-uiFillSolved") {
                vm.fillSolvedNoComplete()
            } else if args.contains("-uiAutoSolve") {
                vm.autoSolve()
            } else if args.contains("-uiFillPartial") {
                // Optional fraction: `-uiFillPartial 0.55`. Defaults to half.
                let fraction = args.firstIndex(of: "-uiFillPartial")
                    .flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } ?? 0.5
                vm.fillPartial(fraction: fraction)
            } else if let flag = args.firstIndex(of: "-uiFillAllBut"), flag + 1 < args.count,
                      let count = Int(args[flag + 1]) {
                // `-uiFillAllBut 3`: everything in but three answers.
                vm.fillAllBut(count)
            }
            // The selected clue's verse, open as the screen settles — for a
            // device whose taps can't be driven (iPhone Duo).
            if args.contains("-uiOpenVerse") {
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    useVerseHint()
                }
            }
            // `-uiRefuseHint word`: the offer card for a hint the day's pool
            // can't cover, without spending the pool first.
            if let type = UserDefaults.standard.string(forKey: "uiRefuseHint").flatMap(HintType.init(rawValue:)) {
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    refuseHint(type)
                }
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // Back from a backgrounding that was logged as an abandon:
                // the player returned, so say so and re-open the visit — a
                // later real exit must still log.
                if abandonedToBackground, let abandonedAt {
                    abandonedToBackground = false
                    didLogAbandon = false
                    self.abandonedAt = nil
                    analytics.log(.puzzleReattached(
                        puzzleID: puzzle.id,
                        secondsSinceAbandon: Int(Date().timeIntervalSince(abandonedAt).rounded())
                    ))
                }
            case .inactive, .background:
                // Leaving the foreground is the last reliable moment before the
                // app may be suspended/killed — freeze the clock and persist.
                vm.pauseTimer()
                saveProgress()
                // Swiping home mid-puzzle and never returning closes no
                // screen, so nothing else logs it. `.background` only:
                // `.inactive` is also the app switcher and the notification
                // shade. Flushed at once — this player may not relaunch.
                if phase == .background, !didLogAbandon {
                    logAbandonIfNeeded(exitPath: "background")
                    if didLogAbandon {
                        abandonedToBackground = true
                        PostHogAnalyticsService.flush()
                    }
                }
            @unknown default:
                break
            }
        }
        .onChange(of: autoCheckErrors) { _, enabled in
            vm.autoCheck = enabled
        }
        .onDisappear {
            vm.pauseTimer()
            saveProgress()
            logAbandonIfNeeded(exitPath: "disappear")
            PostHogAnalyticsService.stopReplay()
            closeInlineVerse()
        }
        // The standing verse, kept here rather than on the panel: the panel
        // lives in a layout a fold swaps out, and its lifecycle with it.
        // Reading costs no time; typing does — the clock starts again on the
        // first key, verse still open.
        .onChange(of: vm.keyPresses) {
            if inlineVerse != nil { vm.isTimerSuppressed = false }
        }
        // The verse belongs to the clue it was asked from.
        .onChange(of: vm.activeSlot?.id) {
            if inlineVerse != nil { closeInlineVerse() }
        }
        // Folded to a window with no column for it: the sheet carries it on,
        // and reports the read when it goes.
        .onChange(of: cluesInDockColumn) { _, standing in
            if !standing, let target = inlineVerse {
                inlineVerse = nil
                verseHintTarget = target
            }
        }
    }

    // MARK: - The surface's pieces, arranged by `solveSurface`

    /// The title and the clock while the bars are a side rail. The clock is
    /// a custom toolbar view, which the rail cannot take, so it sits in a
    /// slim row above the board instead of holding a horizontal bar open.
    /// The clock view drives the solve timer's ticks, so it must render in
    /// exactly one place: here when the rail has it, the toolbar otherwise.
    @ViewBuilder
    private var railStatusRow: some View {
        if barsVertical {
            HStack {
                // The title, evicted from the top bar (see `.navigationTitle`).
                // Headline, not subheadline: it is the screen's title, and at
                // the timer's size it read as one more toolbar label.
                Text(puzzle.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                // The same status line the top bar carries: time, then words.
                HStack(spacing: Theme.Spacing.xs) {
                    if hidesClockForFirstSolve {
                        // No clock on a first solve; the words count keeps
                        // the solve timer ticking in its place.
                        tickingWithoutClock { progressText }
                    } else {
                        timerSlot
                        Text("·")
                            .accessibilityHidden(true)
                        progressText
                    }
                }
                .foregroundStyle(quietInk)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.top, Theme.Spacing.xs)
            // Under the board it stands on the panel's edge; give it air there.
            .padding(.bottom, columnIsPanel ? 0 : Theme.Spacing.s)
        }
    }

    /// Transient banners: the challenge target and the hint-limit note. Each
    /// retires itself on a timer.
    @ViewBuilder
    private var solveNotes: some View {
        if let challenge = incomingChallenge {
            ChallengeTargetChip(name: challenge.challengerName, seconds: challenge.seconds)
                .padding(.top, Theme.Spacing.xs)
        }

        if showHintLimitNote {
            hintLimitNote
                .padding(.top, Theme.Spacing.xs)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: hintLimitHits) {
                    try? await Task.sleep(for: .seconds(10))
                    withAnimation(.snappy) { showHintLimitNote = false }
                }
        }
    }

    /// The clue list standing in the keypad's column. Its last row scrolls
    /// to rest a breath above the clue bar rather than flush against it.
    /// What stands in the keypad's column above the keys: the clue list, or
    /// the verse a clue was asked for in its place.
    @ViewBuilder
    private var columnStanding: some View {
        if let inlineVerse {
            VerseHintPanel(
                target: inlineVerse,
                clueLine: inlineVerseClue,
                showsChapter: inlineChapterShown,
                onClose: closeInlineVerse,
                onReadChapter: {
                    inlineVerseExpanded = true
                    withAnimation(.snappy) { inlineChapterShown = true }
                },
                onOpenReader: {
                    inlineVerseExpanded = true
                    clueReaderTarget = inlineVerse
                }
            )
            .transition(.opacity)
        } else {
            columnClueList
        }
    }

    private var columnClueList: some View {
        ClueListView(
            vm: vm,
            embedded: true,
            standingReaderTarget: $clueReaderTarget,
            activeAccessory: AnyView(
                ClueBarView(
                    vm: vm,
                    onStallTap: runStallAction,
                    onVerseTap: { useVerseHint() },
                    inRow: true
                )
            )
        )
        .contentMargins(.bottom, Theme.Spacing.m, for: .scrollContent)
    }

    /// Takes every point the arrangement can spare in both directions; the grid
    /// decides for itself whether that is enough to show the whole board. A
    /// Mini capped by the screen's width keeps the rest as margin around it:
    /// handing it to the keys (until 2026-10-25) grew them to about 58pt
    /// against the system keyboard's 43, and the pad stopped reading as one.
    private var gridArea: some View {
        // Above the hinge the board has 373pt: 22pt cells at the usual
        // margin, under the grid's floor, so it gave up fitting and showed
        // eleven rows of fifteen. A tighter margin and a lower floor keep the
        // whole board standing on the upper panel.
        CrosswordGridView(vm: vm, minimumFittedSide: foldedLikeLaptop ? 22 : 24)
            .padding(foldedLikeLaptop ? Theme.Spacing.s : Theme.Spacing.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var clueBar: some View {
        ClueBarView(
            vm: vm,
            onStallTap: runStallAction,
            onVerseTap: { useVerseHint() },
            showsClue: !cluesStanding
        )
    }

    private var keypad: some View {
        LetterKeyboardView(
            isPencilMode: vm.isPencilMode,
            onLetter: { vm.enter($0) },
            onDelete: { vm.delete() },
            onTogglePencil: { vm.isPencilMode.toggle() }
        )
    }

    /// The clue strip and the keys. No keyboard bed since 2026-11-04: the
    /// white strip over keys set on the page, the same pad as memory
    /// practice, at Sambulo's call — the grey bed with white key caps made
    /// two keyboards in one app.
    private var entryDock: some View {
        VStack(spacing: 0) {
            // With the list in this column, its active row carries what the
            // strip did (see `columnClueList`); the strip only repeated it.
            if !cluesInDockColumn {
                clueBar
            }
            keypad
        }
        // Full width under the side rail. On the folded Duo the rail is a
        // short column at the top of the trailing edge, but its safe-area
        // inset runs the screen's height, and it cut ~20% off every key
        // over empty space (2026-11-05). In the other layouts the dock is a
        // column of its own beside the rail and keeps the inset.
        .ignoresSafeArea(.container, edges: dockRunsUnderRail ? .horizontal : [])
        .modifier(ColumnPanel(isOn: !columnIsPanel, beside: false))
    }

    /// Whether the dock sits below the side rail rather than beside it.
    private var dockRunsUnderRail: Bool {
        barsVertical && solveLayout == .stacked
    }

    // MARK: - Toolbar

    /// The hints, in their own sheet — see `HintSheet`. Checks and the
    /// give-up moved to `moreMenu`.
    private var hintsButton: some View {
        Button {
            // Opened while it was bouncing for a stalled player: that's the
            // nudge taken, and it stands down like any other.
            if vm.isStallNudgeActive, vm.stallNudgeKind == .hints {
                analytics.log(.stallNudgeTapped(
                    puzzleID: puzzle.id,
                    fillPercent: fillPercent,
                    idleSeconds: vm.secondsSinceLastInput,
                    kind: vm.stallNudgeKind.rawValue
                ))
                vm.acknowledgeStallNudge()
            }
            showHintSheet = true
        } label: {
            if barsVertical {
                // A side rail draws an item's icon and keeps its title for
                // the overflow menu, and only a Label can go vertical at all.
                Label("Hints", systemImage: "lightbulb")
                    .symbolEffect(.bounce, value: hintBounce)
            } else {
                // The bulb alone, as the design canvas has it (2026-10-24):
                // beside "…" in one glass group, a word on one item and none
                // on the other read as uneven. The badge carries the count.
                // An Image, not a Label: the toolbar would restyle a Label.
                Image(systemName: "lightbulb")
                    .symbolEffect(.bounce, value: hintBounce)
                    .overlay(alignment: .topTrailing) {
                        if let freeHintBadge {
                            HintCountBadge(count: freeHintBadge)
                                .offset(x: 8, y: -7)
                        }
                    }
            }
        }
        .accessibilityLabel("Hints")
        .accessibilityValue(freeHintBadge.map { $0 == 1 ? "1 hint left" : "\($0) hints left" } ?? "")
    }

    /// The clue list, checks, the solve's two switches and the give-up,
    /// behind "…".
    private var moreMenu: some View {
        Menu {
            // The whole list is an occasional look — the clue bar already
            // shows the current clue with ‹ › — so it lives here rather than
            // as a third item in the bar. Absent with the list standing as a
            // side panel, where it would be a second copy of what's on screen.
            if !cluesStanding {
                Button {
                    showClues = true
                } label: {
                    Label("All Clues", systemImage: "list.bullet")
                }
            }
            // Checks are free: they judge what's on the grid without giving
            // anything away, which is a different economy from hints.
            Section("Check") {
                Button {
                    runCheck(.letter)
                } label: {
                    Label("Check Letter", systemImage: "checkmark.square")
                }
                Button {
                    runCheck(.word)
                } label: {
                    Label("Check Word", systemImage: "checkmark.rectangle")
                }
                Button {
                    runCheck(.puzzle)
                } label: {
                    Label("Check Puzzle", systemImage: "checkmark.circle")
                }
            }
            Section {
                // Persistent as-you-type marking; the one-shot checks above
                // stay for players who keep it off.
                Toggle(isOn: $autoCheckErrors) {
                    Label("Auto-Check", systemImage: "checkmark.seal")
                }
                // Wanting the clock gone is a mid-solve feeling, so the
                // switch belongs beside the clock rather than three taps
                // away in Settings — the same `@AppStorage` as that row, so
                // the two never disagree. Left out during a challenge,
                // where `clockVisible` keeps the clock on regardless and
                // the switch would do nothing.
                // Nor on a first solve, which has no clock to show or hide.
                if incomingChallenge == nil, !hidesClockForFirstSolve {
                    Toggle(isOn: $showSolveTimer) {
                        Label("Show Timer", systemImage: "timer")
                    }
                }
            }
            Section {
                Button {
                    if store.isPremium {
                        vm.isTimerSuppressed = true
                        vm.pauseTimer()
                        printDocument = PrintablePDF.Document(puzzle: puzzle)
                    } else {
                        paywallSource = .print
                    }
                } label: {
                    if store.isPremium {
                        Label("Print Puzzle", systemImage: "printer")
                    } else {
                        Text("Print Puzzle")
                        Text("Premium")
                        Image(systemName: "printer")
                    }
                }
            }
            // The give-up, last and on its own: not on the hint sheet, where
            // it sat one row from the letter a stuck player wanted.
            Section {
                Button(role: .destructive) {
                    // Straight to the wall when it can't be paid for.
                    // Confirming a spend the next line refuses is the one
                    // order these two steps must never run in.
                    if canAfford(.puzzle) {
                        showRevealPuzzleConfirm = true
                    } else {
                        useHint(.puzzle)
                    }
                } label: {
                    // Two Texts in a Button label render as title + cost
                    // subtitle in a Menu.
                    Text(HintType.puzzle.title)
                    Text(costLabel(.puzzle))
                    Image(systemName: canAfford(.puzzle) ? "square.grid.3x3.fill" : "lock.fill")
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
    }

    /// The free hints left today, for the badge on the Hints button — only
    /// for a free player past the learning window who has some left. Premium
    /// and the learning window are unlimited, and a "0" badge would only be
    /// a reminder of the wall.
    private var freeHintBadge: Int? {
        guard !store.isPremium, !profile.isStillLearning else { return nil }
        let left = profile.hintsRemaining(isPremium: false, limit: freeHintLimit)
        return left > 0 ? left : nil
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // A custom view, so a side rail can't take it; `railStatusRow`
        // shows it on the board instead.
        //
        // No streak here. It sat at the same weight as Back and Hints, and
        // mid-solve it has nothing to act on — for a new player it is a grey
        // "0" beside a flame. The streak is shown on Today and at completion,
        // where it is the point.
        if !barsVertical {
            ToolbarItem(placement: .principal) {
                // The clock over the title, as the design has it (2026-10):
                // the time is the one thing on the bar that changes, so it
                // takes the bar's title weight, and the puzzle's name sits
                // under it as the subtitle. The words count left the bar with
                // this; the clue bar's endgame line still says when one or
                // two clues are left.
                //
                // A first solve has no clock (`hidesClockForFirstSolve`): the
                // name takes the title weight and where it sits in the path
                // goes under it.
                VStack(spacing: 0) {
                    if hidesClockForFirstSolve {
                        Text(puzzle.title)
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityAddTraits(.isHeader)
                        tickingWithoutClock {
                            Text(firstSolveCaption)
                                .font(.footnote)
                                .foregroundStyle(quietInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    } else {
                        timerSlot
                            .font(.headline)
                        Text(puzzle.title)
                            .font(.footnote)
                            .foregroundStyle(quietInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
        }
        // Kept in the bar longest when the rail runs out of room: it is
        // the one control a stuck player needs.
        if #available(iOS 27.0, *) {
            ToolbarItem(placement: .topBarTrailing) {
                hintsButton
            }
            .visibilityPriority(.high)
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                hintsButton
            }
        }
        // Last, where "…" sits on every iOS bar.
        ToolbarItem(placement: .topBarTrailing) {
            moreMenu
        }
    }

    /// "1 of 5 words". Solved words, not filled squares, like
    /// `remainingClueCount`: a grid of wrong guesses shouldn't look nearly done.
    private var progressText: some View {
        let total = vm.allSlots.count
        let solved = total - vm.remainingClueCount
        return Text("\(solved) of \(total) words")
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.numericText(value: Double(solved)))
            .animation(reduceMotion ? nil : .snappy, value: solved)
            .accessibilityLabel("\(solved) of \(total) words solved")
    }

    /// Whether the clock's digits are on screen. Zen hides them — except when
    /// racing a friend's time, where a hidden clock makes the race unplayable.
    private var clockVisible: Bool {
        showSolveTimer || incomingChallenge != nil
    }

    /// The clock, tappable to put it away — and the leaf tappable to bring it
    /// back. Wanting the timer gone is a mid-solve feeling, and a tap on the
    /// thing itself is the shortest route to acting on it. The More menu
    /// keeps its labelled "Show Timer" row all the same: a bare tap target
    /// announces itself to nobody, and the menu is where someone looks when
    /// they wonder whether the option exists at all.
    ///
    /// No button while racing a friend. `clockVisible` keeps the clock on for
    /// a challenge whatever this setting says, so a tap that appeared to do
    /// nothing would read as a broken control — better to have nothing to tap.
    ///
    /// The label is left to the content underneath, so VoiceOver still reads
    /// the elapsed time rather than a verb about hiding it; the hint carries
    /// what the tap does.
    @ViewBuilder
    private var timerSlot: some View {
        if incomingChallenge == nil {
            Button {
                showSolveTimer.toggle()
            } label: {
                timerView
                    // Animated here rather than at the tap, so the swap looks
                    // the same however the setting was changed — this button,
                    // the More menu, or Profile.
                    .animation(.snappy(duration: 0.22), value: clockVisible)
                    // Grows a 16pt leaf into something a thumb can actually
                    // hit, through the hit shape rather than the frame: the
                    // clock is a caption on a line it shares with the
                    // progress, and padding or a 44pt frame opened a gap
                    // between the two. Tall, but only 6pt wider each side —
                    // any wider and a tap on "1 of 5 words" hid the clock.
                    .padding(.vertical, 12)
                    .padding(.horizontal, 6)
                    .contentShape(.rect)
                    .padding(.vertical, -12)
                    .padding(.horizontal, -6)
            }
            .buttonStyle(.plain)
            .accessibilityHint(showSolveTimer ? "Hides the timer" : "Shows the timer")
        } else {
            timerView
        }
    }

    @ViewBuilder
    private var timerView: some View {
        // No leading icon and fixedSize: the principal slot gets squeezed
        // between the streak flame and the trailing buttons, and a Label
        // truncates the time there ("2:14…").
        if vm.isComplete {
            if clockVisible {
                Text(TimeFormat.clock(vm.completionSeconds))
                    .foregroundStyle(.green)
                    .monospacedDigit()
                    .fixedSize()
                    .transition(zenSwap)
            } else {
                zenMark
            }
        } else {
            // The TimelineView stays mounted in zen too: `vm.tick(now:)` is
            // driven only by its rendered ticks, so an empty slot here would
            // silently stop the clock — and challenges, best times and the
            // leaderboard all need honest seconds from zen players. The leaf
            // is real content, guaranteeing the render keeps happening.
            TimelineView(.periodic(from: vm.startDate, by: 1)) { context in
                Group {
                    if clockVisible {
                        Text(TimeFormat.clock(vm.elapsed()))
                            .monospacedDigit()
                            .fixedSize()
                            .transition(zenSwap)
                    } else {
                        zenMark
                    }
                }
                // Drives the clock: ticks stop whenever this timer isn't
                // actually rendering, so hidden time never accrues.
                .onChange(of: context.date) { _, now in vm.tick(now: now) }
            }
        }
    }

    /// What the timer slot shows in zen: a quiet leaf instead of an empty gap,
    /// so the missing clock reads as a mode, not a bug.
    private var zenMark: some View {
        // The line's font, not its own: on the top bar's caption line a
        // subheadline leaf stood taller than the text beside it and pushed
        // the title into its shrink.
        Image(systemName: "leaf.fill")
            .foregroundStyle(.secondary)
            .transition(zenSwap)
            .accessibilityLabel("Zen mode, timer hidden")
    }

    /// How the clock and the leaf trade places. Swapping with no transition
    /// reads as a glitch rather than a change of mode. This is the idea behind
    /// the SF Symbols Replace animation but not its API: `.symbolEffect(
    /// .replace)` goes symbol to symbol, and here text gives way to a symbol.
    /// Reduce Motion keeps the cross-fade and drops the scale.
    private var zenSwap: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .opacity)
    }

    /// "No hints left today" plus the two rungs that still cost nothing, and
    /// the upgrade as a link rather than a wall. A verse rung only exists when
    /// the active clue has a reference, so the line names it only then.
    private var hintLimitNote: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "lightbulb.slash")
                .font(.caption.weight(.semibold))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(hintLimitHeadline)
                    .font(.caption.weight(.semibold))
                Text(vm.activeSlot?.reference != nil
                     ? "The verse and checks are still free."
                     : "Checks are still free.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            // One VoiceOver stop for the two lines; the button stays its own.
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button {
                withAnimation(.snappy) { showHintLimitNote = false }
                paywallSource = .hintLimit
            } label: {
                // Explicit: the container's accent foreground otherwise
                // cascades into the label and paints it accent-on-accent.
                // The trial when there is one, as every other door says it.
                Text(PremiumCopy.cardCTA(store))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.mini)
            .tint(Theme.accent)
            .fixedSize()
            .accessibilityHint("Opens Premium upgrade options")
        }
        .foregroundStyle(Theme.accentText)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.xs)
        .background(Theme.surface, in: .capsule)
    }

    /// What the wall actually is for the rung that was tapped.
    ///
    /// It said "No hints left today" for every refusal, which is wrong in two
    /// of the three cases: a player holding one hint who taps Reveal Word has
    /// hints left, and under a reduced pool "today" is not the problem at all.
    private var hintLimitHeadline: String {
        let left = profile.hintsRemaining(isPremium: store.isPremium, limit: freeHintLimit)
        guard let type = hintLimitType else {
            return left == 0 ? "That's your hints for today" : "Not enough hints for that"
        }
        // Naming the rung beats "that one": the player tapped a specific thing
        // and the wall should answer about that thing.
        if isBeyondPool(type) { return "\(type.title) is a Premium hint" }
        if left == 0 { return "That's your hints for today" }
        return "\(type.title) costs \(type.cost) hints"
    }

    /// The hint sheet's footer line — the pool, said once. Nil for Premium,
    /// which has none.
    private var hintQuotaText: String? {
        if store.isPremium { return nil }
        if profile.isStillLearning { return "Hints are free while you learn" }
        switch profile.hintsRemaining(isPremium: false, limit: freeHintLimit) {
        case 0: return "No free hints left today"
        case 1: return "1 free hint today"
        case let left: return "\(left) free hints today"
        }
    }

    /// The clue the hint sheet acts on.
    private var hintSheetClue: HintSheet.Clue? {
        guard let slot = vm.activeSlot else { return nil }
        return HintSheet.Clue(
            label: "\(slot.number) \(slot.direction.label)",
            text: slot.clue,
            letters: vm.letters(in: slot),
            focus: slot.positions.firstIndex(of: vm.selected),
            reference: slot.reference
        )
    }

    /// A rung's price on the hint sheet — what `costLabel` says in the More
    /// menu, as a tag. Every row stays tappable whatever it says: a refused
    /// tap is what raises the upgrade card for the word they're stuck on.
    private func hintPrice(_ type: HintType) -> HintPrice {
        if store.isPremium { return .included }
        // The learning window meters nothing.
        if profile.isStillLearning || type.cost == 0 { return .free }
        if isBeyondPool(type) { return .premium }
        guard canAfford(type) else { return .backTomorrow }
        return type.cost == 1 ? .freeHint : .hints(type.cost)
    }

    /// Whether this player's pool covers the rung. Premium and the learning
    /// window hold `Int.max`, so both are always true for them.
    private func canAfford(_ type: HintType) -> Bool {
        profile.hintsRemaining(isPremium: store.isPremium, limit: freeHintLimit) >= type.cost
    }

    /// Whether the rung costs more than a full day's pool — unreachable by
    /// waiting, not merely unaffordable right now.
    ///
    /// At a pool of one it is true of Reveal Word (2) and Reveal Puzzle (3)
    /// permanently, which is the distinction the copy has to make.
    private func isBeyondPool(_ type: HintType) -> Bool {
        !store.isPremium && !profile.isStillLearning && type.cost > freeHintLimit
    }

    /// The rung's price — or, when it can't be paid, what's missing.
    ///
    /// A row reading "2 hints" to a player holding one is a row that lies: the
    /// tap can only wall them, and they did the arithmetic before tapping. The
    /// shipped three-a-day pool already produced that state near the end of a
    /// day; a pool of one makes it permanent, since it
    /// can never reach Reveal Word (2) or Reveal Puzzle (3).
    ///
    /// The row stays visible rather than being hidden — unlike the verse rung,
    /// which is absent on clues that have no reference. That rung is absent
    /// because it doesn't exist for the clue; this one exists and is simply out
    /// of reach, and saying so is what makes the wall — and the upgrade behind
    /// it — legible instead of surprising.
    private func costLabel(_ type: HintType) -> String {
        // The learning window meters nothing, so the rungs must not claim a
        // price the tap won't charge.
        if !store.isPremium, profile.isStillLearning { return "Free" }
        if type.cost > 0, !canAfford(type) {
            // Out of reach for good, not just today. A pool this size can never
            // cover the rung however long the player waits, so a countdown
            // would be true and its implied remedy false — it would read as
            // "not yet" when it means "not without Premium". Named as a thing
            // Premium *has* rather than a thing the player lacks: the row is
            // the only place most players ever learn the rung exists.
            if isBeyondPool(type) { return "Premium hint" }
            // The remedy, not the arithmetic. "0 left — needs 2" made the
            // reader do the subtraction and still didn't answer the question
            // they actually have, which is when it comes back — and the hint
            // sheet's footer already states the count once.
            return "Back tomorrow"
        }
        switch type.cost {
        case 0: return "Free"
        case 1: return "1 hint"
        default: return "\(type.cost) hints"
        }
    }

    // MARK: - Actions

    /// Free one-shot check. Marks wrong cells (until edited), flashes correct
    /// ones, and deliberately never touches `usedHint` — checking is play,
    /// not aid, and must not cost anyone the Unaided/Purist achievements.
    private func runCheck(_ scope: CheckScope) {
        guard let wrong = vm.check(scope) else { return }
        analytics.log(.checkUsed(scope: scope.rawValue, wrongCount: wrong))
    }

    /// A hint the pool can't cover: the offer card the first time in a
    /// puzzle, the inline chip after that.
    private func refuseHint(_ type: HintType) {
        analytics.log(.hintLimitReached(type: type.rawValue))
        hintLimitType = type
        if !didOfferHintUpgrade {
            didOfferHintUpgrade = true
            hintUpgrade = HintUpgrade(type: type, word: activeHintWord)
            return
        }
        hintLimitHits += 1
        withAnimation(.snappy) { showHintLimitNote = true }
    }

    private func useHint(_ type: HintType) {
        // `>= cost`, never subtraction: premium's remaining is Int.max.
        // A word (cost 2) with 1 left paywalls with no partial spend.
        guard profile.hintsRemaining(isPremium: store.isPremium, limit: freeHintLimit) >= type.cost else {
            refuseHint(type)
            return
        }
        // Mark the puzzle as hinted *before* revealing: a reveal can complete the
        // puzzle and fire handleCompletion synchronously, which reads usedHint.
        let rec = loadOrCreateRecord()
        let priorUsedHint = rec.usedHint
        rec.usedHint = true
        // Whether this hint is paid for, decided before the reveal for the
        // same reason: a reveal that finishes the third puzzle counts the
        // solve first, the learning window closes under it, and the hint the
        // player took for free was charged to the day's quota.
        let charged = (!store.isPremium && profile.isStillLearning) ? 0 : type.cost

        let didReveal: Bool
        switch type {
        case .letter: didReveal = vm.revealLetter()
        case .word: didReveal = vm.revealWord()
        case .puzzle: didReveal = vm.revealPuzzle()
        // Never routed here — the verse hint reveals nothing, so it has its
        // own path (`useVerseHint`).
        case .verse: didReveal = false
        }
        guard didReveal else {
            rec.usedHint = priorUsedHint
            return
        }
        if !store.isPremium, charged > 0 { profile.consumeHint(cost: charged) }
        // `cost` is what the quota was actually charged: 0 inside the
        // learning window, list price otherwise (premium included — that
        // series predates the window and stays comparable).
        analytics.log(.hintUsed(type: type.rawValue, cost: charged))
        saveProgress()
    }

    /// The word under the cursor as the hint card draws it.
    private var activeHintWord: HintUpgrade.Word? {
        guard let slot = vm.activeSlot else { return nil }
        return HintUpgrade.Word(
            label: "\(slot.number) \(slot.direction.label)",
            solution: Array(slot.answer),
            entries: vm.letters(in: slot),
            focus: slot.positions.firstIndex(of: vm.selected)
        )
    }

    /// Acts on how the hint card ended, after it has gone: a purchase applies
    /// the hint they asked for, the verse button opens the free rung, and a
    /// plain dismissal leaves the board as it was.
    /// Acts on the hint sheet's row once the sheet has gone. A swipe or the
    /// close button leaves no choice and does nothing.
    private func resolveHintSheet() {
        guard let choice = hintSheetChoice else { return }
        hintSheetChoice = nil
        switch choice {
        case .letter: useHint(.letter)
        case .word: useHint(.word)
        case .verse: useVerseHint()
        case .premium:
            paywallSource = .hintSheet
        }
    }

    private func resolveHintUpgrade() {
        guard let (type, outcome) = hintUpgradeOutcome else { return }
        hintUpgradeOutcome = nil
        switch outcome {
        case .purchased:
            guard store.isPremium else { break }
            if type == .verse { useVerseHint() } else { useHint(type) }
        case .verse:
            useVerseHint()
        case .dismissed:
            break
        }
    }

    /// The ladder's free rung: open the passage the answer comes from and let
    /// the player find the word themselves. Costs nothing from the daily
    /// quota, but still counts as a hint for no-hint achievements.
    private func useVerseHint() {
        guard let slot = vm.activeSlot,
              let reference = slot.reference,
              let target = ReaderRouter.Target(reference: reference, source: "hint") else { return }
        // Already standing beside the board: asked again, it's still open.
        guard inlineVerse?.id != target.id else { return }

        let rec = loadOrCreateRecord()
        if !rec.usedHint {
            rec.usedHint = true
            saveProgress()
        }
        vm.noteVerseHint()
        analytics.log(.hintUsed(type: HintType.verse.rawValue, cost: 0))
        analytics.log(.scriptureOpened(reference: reference, source: "hint"))
        vm.isTimerSuppressed = true
        vm.pauseTimer()
        if cluesInDockColumn {
            inlineVerseClue = "\(slot.number) \(slot.direction.label) · \(slot.clue)"
            inlineVerseOpenedAt = Date()
            inlineVerseExpanded = false
            inlineChapterShown = false
            withAnimation(.snappy) { inlineVerse = target }
        } else {
            verseHintTarget = target
        }
    }

    /// Puts the clue list back where the verse stood, and reports the read as
    /// the sheet does when it goes.
    private func closeInlineVerse() {
        guard let target = inlineVerse else { return }
        analytics.log(.readerClosed(
            source: target.source,
            seconds: Int(Date().timeIntervalSince(inlineVerseOpenedAt).rounded()),
            chaptersPaged: 0,
            scrolledPastVerse: false,
            expanded: inlineVerseExpanded
        ))
        withAnimation(.snappy) { inlineVerse = nil }
        inlineChapterShown = false
        vm.isTimerSuppressed = false
    }

    /// Once: only the solve that takes the count to seven gets here with it at
    /// exactly seven, and a replay isn't a first completion.
    private func logDailyLimitIfReached(firstCompletion: Bool) {
        guard firstCompletion, DailyLimitInstall.applies else { return }
        let records = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        let limit = DailyLimit.current(provider: puzzleProvider, recordsByID: records.byPuzzleID)
        guard limit.counts(puzzle.id), limit.solved == DailyLimit.freeDailies else { return }
        analytics.log(.dailyLimitReached)
    }

    private func handleCompletion(seconds: Int) {
        let rec = loadOrCreateRecord()
        let firstCompletion = !rec.isCompleted

        let advanced = Streaks.registerCompletion(profile, isReplay: !firstCompletion)
        solveWasFirst = firstCompletion
        analytics.log(.dailyPuzzleCompleted(puzzleID: puzzle.id, seconds: seconds))
        if advanced {
            analytics.log(.streakUpdated(streak: profile.currentStreak))
        }

        // The solve that answers a broken streak. `source` is always
        // `organic` since Today's comeback card went (2026-12-29).
        if pendingStreakBreak > 0, profile.currentStreak > 0 {
            analytics.log(.streakComebackStarted(source: "organic"))
            pendingStreakBreak = 0
        }

        // Update achievement stats before evaluating unlocks. Best time updates on
        // every solve; the once-per-puzzle stats only on the first completion.
        // Minis count toward totals and the streak, but a 7×7 can't earn the
        // fast-solve or no-hint achievements meant for full puzzles.
        // A zero is never a real solve — only a debug auto-solve or a grid
        // completed before the clock's first tick — and as a minimum it
        // would hold Profile's Best Time at 0:00 for good.
        solveSetBest = false
        if !puzzle.isMini, seconds > 0 {
            // A best needs one to beat: a first full solve is a first time,
            // not a record.
            if let best = profile.bestSolveSeconds { solveSetBest = seconds < best }
            profile.bestSolveSeconds = min(profile.bestSolveSeconds ?? .max, seconds)
        }
        finishedCollection = false
        if firstCompletion {
            if !rec.usedHint && !puzzle.isMini { profile.noHintSolves += 1 }
            if puzzle.difficulty == .hard { profile.hardCompleted += 1 }
            // This solve may have finished one or more packs — record them
            // before evaluating achievements so a pack unlock lands on this
            // completion screen, not the next one.
            let finishedPacks = recordPackCompletions()
            for pack in finishedPacks {
                analytics.log(.packCompleted(id: pack.id))
            }
            // Same contract for Journeys: step credit on every quest this
            // puzzle belongs to, and full-quest credit before achievements so
            // the badge lands on this completion screen.
            for quest in puzzleProvider.quests(containing: puzzle.id) {
                if let step = quest.puzzleIDs.firstIndex(of: puzzle.id) {
                    analytics.log(.questStepCompleted(
                        id: quest.id,
                        step: step + 1,
                        total: quest.puzzleIDs.count
                    ))
                }
            }
            let finishedQuests = recordQuestCompletions()
            for quest in finishedQuests {
                analytics.log(.questCompleted(id: quest.id))
            }
            finishedCollection = !finishedPacks.isEmpty || !finishedQuests.isEmpty
            if incomingChallenge == nil {
                adaptive.recordCompletion(
                    puzzleID: puzzle.id,
                    isMini: puzzle.isMini,
                    hintsUsed: vm.hintsUsed
                )
            }
        }

        let unlocked = Achievements.newlyUnlocked(for: profile)
        for achievement in unlocked {
            profile.unlockedAchievementIDs.append(achievement.id)
            analytics.log(.achievementUnlocked(id: achievement.id))
        }
        newlyUnlocked = unlocked

        rec.isCompleted = true
        rec.completedDate = Date()
        rec.elapsedSeconds = seconds
        rec.entries = vm.snapshot()
        rec.pencil = [:] // a completed grid has no provisional letters left
        rec.updatedAt = Date()
        context.saveLogged("puzzle completion")
        logDailyLimitIfReached(firstCompletion: firstCompletion)
        WidgetBridge.publish(profile, context: context)

        // Post the Mini time to the weekly Game Center board. First completion
        // only: a replay knows the answers and would post an unbeatable time.
        // Unaided only: any hint — and above all Reveal Puzzle, which is one
        // tap — buys a time nobody solved for, and a board of bought times
        // isn't worth topping. rec.usedHint survives resume and device merges,
        // so a hint spent in an earlier sitting still disqualifies the post.
        if firstCompletion && puzzle.isMini && !rec.usedHint {
            gameCenter.submitWeeklyMiniTime(seconds: seconds)
        }

        // Today's puzzle is now solved — drop today's reminder and refresh copy.
        Task {
            await notifications.reschedule(
                for: profile, enabled: remindersEnabled,
                minutes: reminderMinutes, packNews: packNewsEnabled
            )
        }

        // Hold the cover long enough for the grid's celebration wave (a diagonal
        // sweep, 40ms per diagonal, ~550ms tail) to finish playing.
        let waveMillis = reduceMotion ? 0 : 2 * (puzzle.size - 1) * 40 + 550
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(waveMillis))
            showCompletion = true
        }
    }

    /// Packs this puzzle just finished. Runs before `rec.isCompleted` is
    /// written, so the current puzzle counts as solved explicitly.
    private func recordPackCompletions() -> [PuzzlePack] {
        let candidates = puzzleProvider.packs(containing: puzzle.id)
        guard !candidates.isEmpty else { return [] }
        let solvedIDs: Set<String>
        do {
            let records = try context.fetch(FetchDescriptor<PuzzleRecord>())
            solvedIDs = Set(records.filter(\.isCompleted).map(\.puzzleID))
        } catch {
            // Fetch failure just defers credit — launch reconciliation will
            // record the completed pack next time the store is readable.
            Log.persistence.error("Pack completion fetch failed: \(error, privacy: .public)")
            return []
        }
        return PackCompletion.record(packs: candidates, profile: profile) { id in
            id == puzzle.id || solvedIDs.contains(id)
        }
    }

    /// Journeys this puzzle just finished — the quest mirror of
    /// `recordPackCompletions`, with the same defer-on-fetch-failure contract.
    private func recordQuestCompletions() -> [QuestLine] {
        let candidates = puzzleProvider.quests(containing: puzzle.id)
        guard !candidates.isEmpty else { return [] }
        let solvedIDs: Set<String>
        do {
            let records = try context.fetch(FetchDescriptor<PuzzleRecord>())
            solvedIDs = Set(records.filter(\.isCompleted).map(\.puzzleID))
        } catch {
            Log.persistence.error("Quest completion fetch failed: \(error, privacy: .public)")
            return []
        }
        return QuestCompletion.record(quests: candidates, profile: profile) { id in
            id == puzzle.id || solvedIDs.contains(id)
        }
    }

    // MARK: - Persistence

    private func loadOrCreateRecord() -> PuzzleRecord {
        let id = puzzle.id
        let descriptor = FetchDescriptor<PuzzleRecord>(predicate: #Predicate { $0.puzzleID == id })
        // CloudKit sync may have delivered a duplicate for this puzzle from
        // another device — merge instead of blindly taking the first match.
        do {
            if let existing = SyncMerge.mergeRecords(try context.fetch(descriptor), context: context) {
                return existing
            }
        } catch {
            // A failed fetch means a fresh record may shadow an existing one
            // (SyncMerge collapses them later) — worth a trace if it happens.
            Log.persistence.error("PuzzleRecord fetch failed for \(id, privacy: .public): \(error, privacy: .public)")
        }
        let rec = PuzzleRecord(puzzleID: id)
        context.insert(rec)
        return rec
    }

    /// Records the mid-solve departure. Guards, in order: the completion cover
    /// detaching the grid from the window is not an abandon; a challenge replay
    /// jumps straight to the results with an untouched grid; and both departure
    /// paths can fire for one exit, so this only ever logs once per visit.
    private func logAbandonIfNeeded(exitPath: String) {
        guard !vm.isComplete, challengeReplaySeconds == nil, !didLogAbandon else { return }
        didLogAbandon = true
        abandonedAt = Date()
        analytics.log(.puzzleAbandoned(
            puzzleID: puzzle.id,
            fillPercent: fillPercent,
            seconds: vm.elapsed(),
            wallSeconds: Int(Date().timeIntervalSince(openedAt).rounded()),
            hintsUsed: vm.hintsUsed,
            cellTaps: vm.cellTaps,
            keyPresses: vm.keyPresses,
            exitPath: exitPath
        ))
        // Record real departures (not brief backgrounding) so adaptive
        // difficulty can offer a gentler Mini warm-up after back-to-back stalls.
        if exitPath != "background", incomingChallenge == nil {
            adaptive.recordAbandon(
                puzzleID: puzzle.id,
                isMini: puzzle.isMini,
                fillPercent: fillPercent
            )
        }
    }

    /// Whole-grid fill as a 0–100 int — the one convention `puzzle_abandoned`
    /// and the stall-nudge events share, so their histograms line up.
    private var fillPercent: Int {
        let total = vm.totalPlayableCount
        guard total > 0 else { return 0 }
        return Int((Double(vm.filledPlayableCount) / Double(total) * 100).rounded())
    }

    /// The stall line's tap: log it, then run the tier's action. The check
    /// tier runs the same whole-puzzle check the More menu offers; the verse
    /// opens the free passage. The `.hints` nudge has no line — its tap is
    /// the hints button, logged there.
    private func runStallAction() {
        analytics.log(.stallNudgeTapped(
            puzzleID: puzzle.id,
            fillPercent: fillPercent,
            idleSeconds: vm.secondsSinceLastInput,
            kind: vm.stallNudgeKind.rawValue
        ))
        switch vm.stallNudgeKind {
        case .checkAnswers:
            runCheck(.puzzle)
        case .readVerse:
            // The reader doesn't touch the grid, so the vm wouldn't otherwise
            // learn the nudge was taken; acknowledge first so the line drops
            // and the idle clock restarts behind the sheet.
            vm.acknowledgeStallNudge()
            useVerseHint()
        case .hints:
            vm.acknowledgeStallNudge()
            showHintSheet = true
        }
    }

    private func saveProgress() {
        guard !vm.isComplete, vm.hasAnyEntries else { return }
        let rec = loadOrCreateRecord()
        guard !rec.isCompleted else { return }
        rec.entries = vm.snapshot()
        rec.pencil = vm.pencilSnapshot()
        rec.elapsedSeconds = vm.elapsed()
        rec.updatedAt = Date()
        context.saveLogged("puzzle progress")
    }
}

/// A friend's target time to beat, shown above the grid while playing a puzzle
/// opened from a challenge link.
private struct ChallengeTargetChip: View {
    let name: String
    let seconds: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "flag.checkered")
            Text("Beat \(name): \(TimeFormat.clock(seconds))")
                .monospacedDigit()
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .foregroundStyle(Theme.accentText)
        .background(Theme.surface, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Challenge from \(name): beat \(TimeFormat.clock(seconds))")
    }
}

/// `entryPanel` or nothing, on one view either way: the choice changes as
/// iPhone Duo folds, and an `if` around the column would rebuild it.
private struct ColumnPanel: ViewModifier {
    let isOn: Bool
    let beside: Bool
    var toTop = false

    func body(content: Content) -> some View {
        content.background {
            if isOn { Color.clear.entryPanel(beside: beside, toTop: toTop) }
        }
    }
}

/// A zero-size UIKit view that reports whether it's attached to a window.
/// Used as the reliable "is this screen actually visible" signal — see the
/// comment at the use site in `CrosswordGameView`.
private struct WindowAttachmentProbe: UIViewRepresentable {
    let onChange: (Bool) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onWindowChange = onChange
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onWindowChange = onChange
    }

    final class ProbeView: UIView {
        var onWindowChange: ((Bool) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let attached = window != nil
            // didMoveToWindow can fire mid-layout; hop to the next runloop turn
            // before touching observable state that drives SwiftUI updates.
            DispatchQueue.main.async { [weak self] in
                guard let self, (self.window != nil) == attached else { return }
                self.onWindowChange?(attached)
            }
        }
    }
}
