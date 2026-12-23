//
//  HomeView.swift
//  Bible Crossword Challenge
//
//  The "Today" tab. The screen opens like a page rather than a dashboard: the
//  day's verse set in serif on the bare paper, and only then the daily puzzle
//  — the one card that carries a tint and the one pill, so the hero is
//  unmistakable among the white cards below it: the day's other puzzles, the
//  streak, "Keep going" (plan, Journey, memory verses, next badge), the
//  Bible link, the Premium row, then the packs shelf when there's a shelf. Uppercase labels are section headers
//  only; cards name themselves.
//
//  Each card is its own `View` type with narrow VALUE inputs so SwiftUI can
//  skip re-evaluating cards whose inputs didn't change (e.g. the verse card
//  stays put when only the streak updates).
//

import SwiftUI
import SwiftData

struct HomeView: View {
    let profile: PlayerProfile
    /// Owned by RootView so a widget deep-link can push the daily puzzle here.
    @Binding var path: NavigationPath
    /// Switches to the Packs tab — the Packs shelf header's "See all".
    var onShowPacks: () -> Void = {}

    /// Ties each card to the puzzle it opens — see `PuzzleZoom`.
    @Namespace private var puzzleZoom

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(StoreService.self) private var store
    @Environment(\.analytics) private var analytics
    @Environment(\.memoryVerses) private var memoryVerses
    @Environment(\.readingPlans) private var readingPlans
    @Environment(\.adaptiveDifficulty) private var adaptive
    @Query private var records: [PuzzleRecord]
    @State private var didLogAdaptiveSteer = false
    /// The solved hero's locked Next button was on screen this visit — the
    /// impression logs once (CLAUDE.md: once-per-visit guard on Today, whose
    /// identity is stable; the card itself sits in an if/else).
    @State private var didLogHeroNext = false
    /// Today's Premium row has been on screen, not under a sheet.
    /// Held here, not by the row: the row sits in an `if` a purchase removes
    /// and moves between two places (`PremiumRowPlacement`), and either would
    /// reset a guard it owned.
    @State private var upgradeRowVisible = false
    @State private var didLogUpgradeRow = false
    /// The weekly set's row (`WeeklySetRow`) is on screen. Held here for the
    /// same reason as the Premium row's: the row sits in an `if` that a
    /// purchase or a new week changes.
    @State private var weeklyRowVisible = false
    /// The set whose impression has logged while Today is alive — an id, not
    /// a flag, so next Wednesday's set logs its own.
    @State private var loggedWeeklySetID: String?
    /// The row leads the column instead of closing the page — see
    /// `PremiumRowPlacement`. Decided on appear, never in `body`: a flag
    /// read is an exposure event, and `body` runs on every redraw.
    @State private var premiumRowUp = false

    /// Written by RootView when a launch breaks the streak; cleared here on
    /// dismiss, and on the solve that starts the next run.
    @AppStorage("pendingStreakBreak") private var pendingStreakBreak = 0
    /// The streak sheet's Premium line was tapped; the paywall follows the
    /// sheet down.
    @State private var streakPaywallPending = false
    /// Where the comeback solve came from, read once by the completion that
    /// logs it. Carried through UserDefaults because the puzzle is opened by
    /// navigation — there's no call chain between the tap and the solve.
    @AppStorage("comebackSource") private var comebackSource = ""

    /// The streak's detail — week row, best, freezes — opened from the flame
    /// in the bar. See `streakButton`.
    @State private var showStreak = false
    /// The streak sheet's height, measured from its card.
    @State private var streakSheetHeight: CGFloat = 320
    /// Every paywall Today opens: the trial re-offer (see `TrialReoffer`,
    /// opening on the plan the player backed out of) and the upgrade card.
    /// Presented here rather than by the card: a purchase removes the card,
    /// and a sheet it owned was torn away mid-flow instead of showing the
    /// paywall's own "you're Premium" state, as every other entry does.
    @State private var paywall: PaywallRequest?

    /// The day the card's impression was logged this launch — once per day,
    /// not once per pop back (CLAUDE.md).
    @State private var ritualShownDay: Date?
    private static let ritualCompletedDayKey = "dailyRitualCompletedDay"
    /// The row was tapped, for `daily_ritual_completed.last_beat`: closed
    /// from here, or by a verse practiced somewhere else.
    @State private var didTapRitual = false
    /// The day `daily_ritual_completed` last logged, so finishing it logs
    /// once per day however many times Today reappears.
    @AppStorage(Self.ritualCompletedDayKey) private var ritualCompletedDay = 0.0

    /// The day Today is showing — see `TodayClock`. Read here so the screen
    /// redraws at midnight instead of holding yesterday's puzzle as Solved.
    @Environment(\.today) private var currentDay
    @Environment(\.calendar) private var calendar

    private var dailyPuzzle: Puzzle? { puzzleProvider.dailyPuzzle() }
    private var dailyMini: Puzzle? { puzzleProvider.dailyMini() }
    private var sundaySpecial: Puzzle? { puzzleProvider.sundaySpecial() }

    /// A Special solved any day of its own week stays "solved", because the
    /// card lingers Sunday through Saturday — day-based presentation would
    /// demote Sunday's win to "played before" by Monday morning.
    private func sundayPresentation(_ record: PuzzleRecord?) -> DailyPresentation {
        let base = DailyPresentation.of(record: record, on: currentDay)
        if case .playedBefore(let seconds) = base,
           let completed = record?.completedDate,
           puzzleProvider.weekIndex(for: completed) == puzzleProvider.weekIndex() {
            return .solvedToday(seconds: seconds)
        }
        return base
    }

    /// Packs available today (seasonal ones only surface in-window), ordered so
    /// the timely ones lead the carousel: closing seasons first, then anything
    /// that has just arrived, then the standing shelf.
    ///
    /// A "New" badge on the fifth tile of a horizontal carousel is a badge
    /// nobody sees — it takes three swipes to reach, which is exactly the
    /// discovery problem the badge exists to solve. Same reasoning that already
    /// put seasonal packs at the front.
    private func collectionPacks(_ records: [String: PuzzleRecord]) -> [PuzzlePack] {
        // Same shadowing rule as the Packs tab: a collection that ships as a
        // Journey is not also a collection. Home carries a Journey card of its
        // own, so without this the carousel offered "The Life of David" a few
        // hundred points below the Journey promoting the same nine puzzles.
        // The weekly sets have a row of their own under the day's games
        // (`WeeklySetRow`); in the carousel too, the newest would lead it as
        // "New" and Today would offer the same set twice.
        let available = PuzzlePack.notShadowedByQuests(
            puzzleProvider.availablePacks().filter { !$0.isWeekly }, quests: puzzleProvider.quests
        )
        let seasonal = available.filter(\.isSeasonal)
        let rest = available.filter { !$0.isSeasonal }
        let timely = seasonal + rest.filter { $0.isNew() } + rest.filter { !$0.isNew() }

        // Then by what the player can do with each, keeping the timely order
        // within a group: one they're partway through, one they can start,
        // one behind Premium, and last one they've finished. The carousel
        // used to open on "First Steps — Complete" for anyone past the
        // tutorial, a dead end in the first slot with every tile after it
        // locked.
        func rank(_ pack: PuzzlePack) -> Int {
            let progress = PackProgress(pack: pack, recordsByID: records)
            // A locked pack with a free sample left to play is one they can
            // start (Advent 2026), so it ranks with the open packs.
            let locked = pack.isPremium && !store.isPremium
                && pack.unsolvedFreePuzzleID(isPremium: store.isPremium, recordsByID: records) == nil
            if locked { return 2 }
            if progress.isComplete { return 3 }
            return progress.solved > 0 ? 0 : 1
        }
        return timely.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// Where the solved hero points next: the first Journey with steps left
    /// (`activeQuest`), unless a step of it was already taken today — a
    /// Journey is a step a day, and its own card says "back tomorrow".
    ///
    /// Theme B, 2026-11: once the day's puzzle is solved the hero was a dead
    /// end with a Play again button, on the screen every daily player sees.
    /// In-app paywall sources that showed specific content sold (Today's
    /// Premium row 4 of 13, a locked Journey 2 of 14); a locked Journey here
    /// opens its page, which carries the paywall (`quest_locked`).
    private func heroNextJourney(_ presentation: DailyPresentation) -> QuestLine? {
        guard case .solvedToday = presentation,
              let quest = activeQuest(recordsByID) else { return nil }
        let progress = QuestProgress(quest: quest, recordsByID: recordsByID)
        return progress.steppedToday ? nil : quest
    }

    private func logHeroNextIfLocked() {
        guard !didLogHeroNext, let quest = activeQuest(recordsByID),
              quest.isPremium, !store.isPremium else { return }
        didLogHeroNext = true
        analytics.log(.upsellShown(source: "today_hero"))
    }
    /// The first Journey with steps left, in authored order (the free quest is
    /// authored first), begun or not: what the solved hero points on to. Nil
    /// once every quest is walked.
    private func activeQuest(_ recordsByID: [String: PuzzleRecord]) -> QuestLine? {
        BeginnerPath.firstUnfinishedJourney(provider: puzzleProvider, recordsByID: recordsByID)
    }

    /// Record lookup for pack and quest progress. Built once per body pass
    /// and handed down: as a property read in each consumer it was rebuilt
    /// five times a pass, once per quest inside `activeQuest` alone.
    private var recordsByID: [String: PuzzleRecord] {
        records.byPuzzleID
    }

    /// Whether the Premium row leads the column. Eligibility first, so only
    /// players the change can reach read the flag and join the experiment;
    /// an unknown flag keeps the shipped layout and enrols nobody.
    private func updatePremiumRowPlacement() {
        #if DEBUG
        if PremiumRowPlacement.isForced {
            premiumRowUp = true
            return
        }
        #endif
        let eligible = PremiumRowPlacement.isEligible(PremiumRowPlacement.State(
            isPremium: store.isPremium,
            totalCompleted: profile.totalPuzzlesCompleted,
            createdAt: profile.createdAt,
            today: currentDay,
            calendar: calendar
        ))
        guard eligible, let on = FeatureFlags.value(of: PremiumRowPlacement.flag) else {
            premiumRowUp = false
            return
        }
        FeatureFlags.registerVariant(PremiumRowPlacement.variantName, isTreatment: on)
        premiumRowUp = on
    }

    /// The row's impression: once while Today is alive (it outlives pops
    /// back and tab switches, as `didLogHeroNext` does), only while the row
    /// is actually on screen and nothing covers it, so its open rate is opens
    /// over players who saw it. Same source as the open (`home_card` or
    /// `streak_card`).
    private func logUpgradeRowIfSeen() {
        guard upgradeRowVisible, !didLogUpgradeRow, !store.isPremium,
              paywall == nil, !showStreak else { return }
        didLogUpgradeRow = true
        analytics.log(.upsellShown(source: UpgradeRow.source(currentStreak: profile.currentStreak).rawValue))
    }

    /// The weekly set's impression: once per set while Today is alive, only
    /// while its row is on screen with nothing over it, and only for a
    /// player it is locked for — Premium players aren't being offered
    /// anything. The denominator for `paywall_opened` source `weekly_drop`.
    private func logWeeklyRowIfSeen(_ pack: PuzzlePack) {
        guard weeklyRowVisible, loggedWeeklySetID != pack.id, pack.isPremium, !store.isPremium,
              paywall == nil, !showStreak else { return }
        loggedWeeklySetID = pack.id
        analytics.log(.upsellShown(source: PaywallSource.weeklyDrop.rawValue))
    }

    #if DEBUG
    private static var didDebugOpenPieces = false
    #endif

    /// The short games with a round to play today.
    private var shortGameNames: [String] {
        [ClueOfTheDay.round(on: currentDay) == nil ? nil : "Clue of the Day",
         PieceByPiece.puzzle(on: currentDay) == nil ? nil : "Piece by Piece"].compactMap { $0 }
    }

    /// UI tests start from a clean slate, where the beginner path leads Today
    /// and the row is held back.
    private static var forcesClueOfTheDay: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-uiShowClueOfDay")
            || ProcessInfo.processInfo.arguments.contains("-uiShowPieceByPiece")
        #else
        false
        #endif
    }

    /// Today's Premium row in its own one-row card, apart from Keep going so
    /// the offer doesn't read as one more item of the player's progress.
    @ViewBuilder
    private var upgradeRow: some View {
        if !store.isPremium {
            CardGroup {
                UpgradeRow(
                    currentStreak: profile.currentStreak,
                    hasLiveWeekly: PuzzlePack.hasOpenedWeeklySet(
                        in: puzzleProvider.packs, on: currentDay, calendar: calendar
                    ),
                    onOpen: { paywall = PaywallRequest(source: $0) }
                )
            }
            .onScrollVisibilityChange(threshold: 0.6) { visible in
                upgradeRowVisible = visible
                logUpgradeRowIfSeen()
            }
        }
    }

    /// Offer the trial again to a player who backed out of Apple's sheet in
    /// an earlier sitting.
    private func maybeShowTrialReoffer() {
        #if DEBUG
        // Same family as -uiForceReminderAsk: the real path needs a cancelled
        // sheet and a relaunch.
        if ProcessInfo.processInfo.arguments.contains("-uiForceTrialReoffer"),
           !TrialReofferSession.forced {
            TrialReofferSession.forced = true
            paywall = PaywallRequest(source: TrialReoffer.source, planID: StoreService.yearlyID)
            return
        }
        #endif
        guard let planID = store.trialReofferPlanID else { return }
        store.markTrialReofferShown()
        paywall = PaywallRequest(source: TrialReoffer.source, planID: planID)
    }

    // MARK: - Comeback

    /// The mini restarts a streak as well as the daily does and asks far less of
    /// someone who just lost one, so it leads when there is one.
    private var comebackPuzzle: Puzzle? { dailyMini ?? dailyPuzzle }

    private var comebackPlayLabel: String {
        dailyMini != nil ? "Play today's Mini" : "Play today's puzzle"
    }

    /// The comeback card's play action, or nil when the hero card already
    /// plays the same puzzle.
    private func comebackAction(heroPuzzleID: String?) -> (() -> Void)? {
        guard let puzzle = comebackPuzzle, puzzle.id != heroPuzzleID else { return nil }
        return { startComeback() }
    }

    /// Opens the comeback puzzle and marks where the attempt came from. The card
    /// stays until something is actually solved — clearing it on the tap would
    /// lose the offer for anyone who opens the puzzle and backs out.
    private func startComeback() {
        guard let puzzle = comebackPuzzle else { return }
        comebackSource = "home_card"
        path.append(puzzle)
    }

    private var streakCard: some View {
        StreakCard(
            current: profile.currentStreak,
            best: profile.bestStreak,
            freezes: profile.streakFreezes,
            savedRecently: freezeSavedToday,
            completedWeekdays: completedWeekdaysThisWeek,
            frozenWeekdays: frozenWeekdaysThisWeek,
            endedRun: pendingStreakBreak > 0 ? pendingStreakBreak : nil,
            weeklyRefill: store.isPremium
        )
    }

    /// Premium's weekly freeze, offered under the streak in its sheet: where
    /// the freezes are counted, to a player with a run to protect. Never under
    /// a run that just ended — an offer there reads as blame, the same reason
    /// the reminder ask stays off comeback days.
    private var showsFreezeOffer: Bool {
        !store.isPremium && pendingStreakBreak == 0 && profile.currentStreak >= 2
    }

    private var freezeOffer: some View {
        Button {
            // The paywall goes up once this sheet is down: two sheets can't
            // swap in one beat.
            streakPaywallPending = true
            showStreak = false
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: "crown.fill")
                    .foregroundStyle(Theme.badgeRim)
                Text("Premium adds a freeze every week")
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.s)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Premium options")
        .accessibilityIdentifier("streakFreezeOffer")
    }

    /// Flame and day count beside the title — where streak apps keep it.
    /// Outline and grey while a broken streak waits for its comeback, the
    /// same treatment as `ComebackCard`'s icon.
    private var streakButton: some View {
        let paused = pendingStreakBreak > 0
        // Orange means there is a streak. A paused one at 0 takes the grey
        // outline, as Fitness draws an empty ring, rather than celebrating
        // nothing.
        let idle = paused || profile.currentStreak == 0
        return Button {
            showStreak = true
        } label: {
            // An HStack, not a Label: the bar draws a toolbar Label icon-only,
            // which dropped the count — the one thing this is for. Tried
            // again 2026-10-23 with `.labelStyle(.titleAndIcon)`: the bar
            // still drew the flame alone, and in ink rather than orange. The
            // cost is iPhone Duo's vertical bar, which only takes Labels.
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: idle ? "flame" : "flame.fill")
                Text("\(profile.currentStreak)")
            }
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(idle ? Color.secondary : FeatureTint.streak)
        }
        .accessibilityLabel(paused ? "Streak paused" : "\(profile.currentStreak) day streak")
        .accessibilityHint("Shows this week and your best streak")
    }

    /// True when a streak freeze was spent today, so the streak card can show a
    /// one-time reassurance instead of the idle freeze count.
    private var freezeSavedToday: Bool {
        guard let used = profile.lastFreezeUsedDate else { return false }
        return calendar.isDate(used, inSameDayAs: currentDay)
    }

    /// The day the last freeze covered, if it falls in this week: the day
    /// before it was spent (`Streaks.normalize` spends it the morning after
    /// the miss). Only the latest is stored, which covers this week's row
    /// unless two were spent in it.
    private var frozenWeekdaysThisWeek: Set<Int> {
        guard let used = profile.lastFreezeUsedDate,
              let missed = calendar.date(byAdding: .day, value: -1, to: used),
              let week = calendar.dateInterval(of: .weekOfYear, for: currentDay),
              week.contains(missed) else { return [] }
        return [calendar.component(.weekday, from: missed)]
    }

    /// Weekdays with a completed puzzle in the current week, for the streak
    /// card's week row. Off `currentDay`, not `Date()`, so the row turns over
    /// with the rest of Today at midnight.
    private var completedWeekdaysThisWeek: Set<Int> {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: currentDay) else { return [] }
        return Set(records.compactMap { record in
            guard record.isCompleted, let date = record.completedDate, week.contains(date) else { return nil }
            return calendar.component(.weekday, from: date)
        })
    }

    var body: some View {
        // Resolve the daily puzzle + its record once per body pass; the verse
        // card derives from the puzzle so it never spoils today's answer.
        // One index for every lookup in the pass (`byPuzzleID`, the project's
        // duplicate-safe lookup), instead of a linear scan per puzzle.
        let byID = recordsByID
        let daily = dailyPuzzle
        let record = daily.flatMap { byID[$0.id] }
        let mini = dailyMini
        let miniRecord = mini.flatMap { byID[$0.id] }
        // The Mini also leads on a repeat day — the daily rotation has come
        // round to a puzzle this player already finished, and today's Mini is
        // one they haven't. A repeat in the hero is the weakest first thing
        // Today can say to someone who has been here three months; any finish
        // keeps the streak (`Streaks.registerCompletion`), so leading with the
        // new puzzle costs the habit nothing. The repeat stays one row down.
        //
        // Each presentation is worked out once and reused by the hero and
        // the rows: it decodes the record's entries to tell played from
        // fresh, and was being decoded six times a pass.
        let dailyState = DailyPresentation.of(record: record, on: currentDay)
        let miniState = DailyPresentation.of(record: miniRecord, on: currentDay)
        let dailyIsRepeat: Bool = {
            if case .playedBefore = dailyState { return true }
            return false
        }()
        let dailySolvedToday: Bool = {
            if case .solvedToday = dailyState { return true }
            return false
        }()
        let miniIsNew: Bool = {
            if case .play = miniState { return true }
            return false
        }()
        // Adaptive first-week steering: keep the 7×7 Mini leading (and hold
        // back the 21×21 Sunday Special) while the player is still building
        // confidence or recovering from consecutive full-grid abandons.
        let adaptiveRec = adaptive.recommendation(totalCompleted: profile.totalPuzzlesCompleted)
        let gentleLead = adaptiveRec.isGentle
        // Withheld inside the learning/gentle window — see `companionPuzzles`.
        let sunday = gentleLead ? nil : sundaySpecial
        let sundayRecord = sunday.flatMap { byID[$0.id] }
        let sundayState = sundayPresentation(sundayRecord)
        let sundayIsNew: Bool = {
            if sunday != nil, case .play = sundayState { return true }
            return false
        }()
        let lead: TodayLead = {
            if mini != nil && (profile.isStillLearning || (gentleLead && miniIsNew) || (dailyIsRepeat && miniIsNew)) {
                return .mini
            }
            // Once today's daily is solved, the hero hands the day on to the
            // Mini if it's still waiting. A solved daily in the hero made the
            // loudest card on the screen a "Play again" — a dead end at the
            // top of the page — while the one new puzzle sat in a half-width
            // card under it. The solved daily drops into that card instead,
            // with its time.
            if dailySolvedToday && miniIsNew { return .mini }
            // Past the Mini, the week's Special is the other puzzle that can be
            // new on a repeat day. Both rotations wrapped on 2026-10-04 and the
            // Special — unplayed — sat third on the screen under two "best
            // time" rows. It's a bigger sitting than the habit asks for, but
            // it is the only new thing Today has, and any finish keeps the
            // streak. The Mini still goes first when it's new: it's the gentler
            // way to keep the day.
            if dailyIsRepeat && sundayIsNew { return .sunday }
            return .daily
        }()
        let today = TodayPuzzles(
            daily: daily, dailyRecord: record, dailyPresentation: dailyState,
            mini: mini, miniRecord: miniRecord, miniPresentation: miniState,
            sunday: sunday, sundayRecord: sundayRecord, sundayPresentation: sundayState
        )

        let ritual = dailyRitual()

        return NavigationStack(path: $path) {
            CardColumns {
                Group { leadColumn(today, lead: lead, recordsByID: byID, ritual: ritual) }
                    .environment(\.coverRowsCompact, true)
            } more: {
                Group {
                    moreColumn(byID, heroPuzzleID: today.puzzle(lead)?.puzzle.id,
                               heroNextQuestID: heroNextQuestID(today, lead: lead, recordsByID: byID))
                }
                .environment(\.coverRowsCompact, true)
            }
            .environment(\.puzzleZoom, puzzleZoom)
            .background(Theme.background)
            // One ask per sitting, in order of how much the player has already
            // told us. The trial re-offer answers intent they actually showed
            // (they read the price and pressed the button), and the streak card
            // asks for something free — and it retries on the next appear anyway.
            // The proactive premium ask that sat between them was removed on
            // 2026-10-03: 75 players saw it in 30 days and none tapped.
            .onAppear {
                #if DEBUG
                // `-uiOpenPieceByPiece`: straight to the game, to look at
                // its layout on a device without finding the row first.
                if ProcessInfo.processInfo.arguments.contains("-uiOpenPieceByPiece"), !Self.didDebugOpenPieces {
                    Self.didDebugOpenPieces = true
                    path.append(PieceByPieceRoute())
                }
                #endif
                updatePremiumRowPlacement()
                if !profile.isStillLearning, let reason = adaptiveRec.reason, lead == .mini, !didLogAdaptiveSteer {
                    didLogAdaptiveSteer = true
                    analytics.log(.adaptivePathSteered(
                        reason: reason.rawValue,
                        totalCompleted: profile.totalPuzzlesCompleted
                    ))
                }
                maybeShowTrialReoffer()
                // A verse practiced on a pushed screen is done here, on the
                // way back.
                logRitualCompletedIfNeeded(ritual)
            }
            .onChange(of: ritual?.isComplete) { logRitualCompletedIfNeeded(ritual) }
            // A row already in view under the re-offer or the streak sheet
            // counts once the sheet goes.
            .onChange(of: paywall == nil) { logUpgradeRowIfSeen() }
            .onChange(of: showStreak) { logUpgradeRowIfSeen() }
            .sheet(item: $paywall) { request in
                PaywallView(source: request.source, initialPlanID: request.planID)
            }
            // Large, but in the bar's own row beside the streak (2026-12-22).
            // On a row of its own it left the streak alone above it and put
            // Start Puzzle 60% of the way down the screen.
            .navigationTitle("Today")
            .modifier(TodayDateSubtitle(day: currentDay))
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                // From day two, when there is a run to lose; a 1 said
                // nothing and took the bar's one slot (2026-10-25). A
                // broken run keeps it, greyed, while its comeback waits.
                if profile.currentStreak >= 2 || pendingStreakBreak > 0 {
                    ToolbarItem(placement: .topBarTrailing) { streakButton }
                }
            }
            .sheet(isPresented: $showStreak, onDismiss: {
                guard streakPaywallPending else { return }
                streakPaywallPending = false
                paywall = PaywallRequest(source: .streakFreeze)
            }) {
                // Sized to the card: at `.medium` half the sheet was empty
                // paper under it.
                VStack(spacing: Theme.Spacing.s) {
                    streakCard
                    if showsFreezeOffer { freezeOffer }
                }
                    .padding(Theme.Spacing.m)
                    .padding(.top, Theme.Spacing.m)
                    // Plus the bottom safe area: a height detent counts the
                    // home-indicator strip, and without it the card's last
                    // line sat under the edge of the sheet.
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height + $0.safeAreaInsets.bottom
                    } action: {
                        streakSheetHeight = $0
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(Theme.background)
                    .presentationDetents([.height(streakSheetHeight)])
                    .presentationDragIndicator(.visible)
            }
            .navigationDestination(for: BeginnerPuzzleRoute.self) { route in
                // Onboarding's hand-off didn't come from a card.
                CrosswordGameView(puzzle: route.puzzle, profile: profile, entrySource: route.entrySource)
                    .zoomsFromPuzzleCard(route.puzzle.id, in: puzzleZoom, isOn: !route.fromOnboarding)
            }
            .navigationDestination(for: Puzzle.self) { puzzle in
                CrosswordGameView(puzzle: puzzle, profile: profile, entrySource: "home")
                    .zoomsFromPuzzleCard(puzzle.id, in: puzzleZoom)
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
            // Routes on `path`, not `isPresented` flags: a deep link that
            // replaces the path clears these too, and the plan route carries
            // the day it was opened on. Built from the live `nextDay`, the
            // reader re-rendered as day + 1 while it closed after marking a
            // chapter read — and blank on a plan's last day, where it is nil.
            .navigationDestination(for: MoreGamesRoute.self) { _ in
                MoreGamesView(special: companionPuzzles(today, lead: lead).filter(\.isWaitingSpecial))
                    .environment(\.puzzleZoom, puzzleZoom)
            }
            .navigationDestination(for: ClueOfTheDayRoute.self) { _ in
                ClueOfTheDayView()
            }
            .navigationDestination(for: CluePuzzleRoute.self) { route in
                CrosswordGameView(puzzle: route.puzzle, profile: profile, entrySource: "clue_of_day")
            }
            .navigationDestination(for: PieceByPieceRoute.self) { _ in
                PieceByPieceView()
            }
            .navigationDestination(for: PiecesPuzzleRoute.self) { route in
                CrosswordGameView(puzzle: route.puzzle, profile: profile, entrySource: "piece_by_piece")
            }
            .navigationDestination(for: PlanChapterRoute.self) { route in
                ChapterReaderView(
                    startBook: route.book,
                    startChapter: route.day,
                    source: "read_plan",
                    planChapter: PlanChapter(book: route.book, chapter: route.day),
                    onPlanChapterRead: { markPlanRead(planID: route.planID, day: route.day) }
                )
            }
            .navigationDestination(for: MemoryRoute.self) { route in
                MemoryVerseListView(source: route.source)
            }
            .navigationDestination(for: MemoryPracticeRoute.self) { route in
                MemoryPracticeView(referenceKey: route.referenceKey, source: route.source)
            }
        }
    }

    // MARK: - Empty state (only reachable if the bundled puzzle set is missing)

    /// Today's puzzles: the verse, the lead card and the ones under it.
    @ViewBuilder
    private func leadColumn(_ today: TodayPuzzles, lead: TodayLead, recordsByID: [String: PuzzleRecord],
                            ritual: DailyRitual?) -> some View {
        let beginnerQuest = puzzleProvider.quest(id: BeginnerPath.questID)
        let beginnerProgress = beginnerQuest.map {
            QuestProgress(quest: $0, recordsByID: recordsByID, now: currentDay, calendar: calendar)
        }
        let beginner = beginnerProgress.flatMap { progress in
            BeginnerPath.shouldFeature(totalCompleted: profile.totalPuzzlesCompleted, progress: progress)
                ? BeginnerPath.next(provider: puzzleProvider, recordsByID: recordsByID) : nil
        }
        TodayHeader(verse: verseOfTheDay(excluding: beginner ?? today.daily))

        // A player still inside their first three finishes leads
        // with the Mini; everyone else leads with the daily — or, on a
        // repeat day, with whichever of the day's puzzles is new.
        //
        // Finishing one puzzle on the first day is what separates a
        // player who comes back from one who doesn't — measured at
        // 61% next-day return against 21%. The Mini is finished by
        // two thirds of the people who start it and the 15×15 by
        // fewer than half, but 92% of first-ever puzzle starts were
        // the 15×15, because it owns the hero card and the Mini sat
        // in a row underneath it. New players came out of a
        // two-letter tutorial and were handed a 19-clue grid.
        //
        // Originally only the literal first solve; extended to the
        // first three because one Mini finish was handing players
        // straight back to the 19-clue cliff on day two, before the
        // habit existed. After three finishes the screen is the one
        // everybody else has, permanently — the daily is the habit,
        // the Mini is just a gentler way in.
        if let beginner, let beginnerProgress {
            BeginnerPathCard(puzzle: beginner, progress: beginnerProgress,
                             hasEntries: recordsByID[beginner.id]?.hasPlayerEntries == true,
                             filled: recordsByID[beginner.id]?.filledCells ?? [])
        } else if let hero = today.puzzle(lead) {
            let next = heroNextJourney(hero.presentation)
            LeadPuzzleCard(
                puzzle: hero.puzzle,
                billing: hero.billing,
                presentation: hero.presentation,
                filled: today.record(lead)?.filledCells ?? [],
                // From the first one done: "0 of 2" told a player who had
                // just arrived nothing (2026-12-22).
                day: profile.isStillLearning ? nil : today.dayProgress.flatMap { $0.done > 0 ? $0 : nil },
                next: next,
                nextLocked: next.map { $0.isPremium && !store.isPremium } ?? false,
                onNextSeen: logHeroNextIfLocked
            )
        } else {
            emptyDailyCard
        }

        // The day's other games as rows of one card (2026-12-22), not a card
        // each: they are one idea, "also today", and separate white cards
        // under the hero read as more headlines.
        //
        // A solved Daily or Mini leaves the list: the hero's "1 of 2" already
        // says so, and the row had nothing left to ask. It stays where that
        // line doesn't show, for a player still learning.
        //
        // The Daily and the Mini are the day's habit. The week's Special and
        // the two short games stay behind one row, on a page of their own
        // (`MoreGamesView`): on 92% of the days someone played one of the
        // three they also played the Daily or the Mini. The row unfolded here
        // for a day, and four games under the hero was the busy page it was
        // meant to end. A Special under way is the player's own game, so it
        // stays out in view.
        //
        // The short pair not while the beginner path leads the page: a player who
        // hasn't finished a puzzle yet gets one thing to do, and what 2.21
        // changed for them is still being read.
        let showsDay = beginner == nil && !profile.isStillLearning && today.dayProgress != nil
        let companions = companionRows(today, lead: lead, beginner: beginner)
        let everyday = companions.filter {
            $0.billing == .sunday ? $0.isInProgress : !(showsDay && $0.isSolvedToday)
        }
        let special = companions.filter(\.isWaitingSpecial)
        let showsShortGames = beginner == nil || Self.forcesClueOfTheDay
        let extraNames = special.map { $0.billing.shortName } + (showsShortGames ? shortGameNames : [])
        CardGroup(dividerInset: Theme.Spacing.m) {
            ForEach(everyday) { CompanionPuzzleRow(row: $0) }
            if extraNames.count > 1 {
                MoreGamesRow(names: extraNames)
            } else {
                // One on its own needs no page.
                ForEach(special) { CompanionPuzzleRow(row: $0) }
                if showsShortGames {
                    ClueOfTheDayRow()
                    PieceByPieceRow()
                }
            }
        }
        // The week's new set (2026-11-29), Premium's reason for a daily
        // player, keeps its own row: it's a pack, not a game of today's.
        if showsShortGames, let weekly = PuzzlePack.thisWeeksSet(in: puzzleProvider.packs, on: currentDay) {
            CardGroup(dividerInset: CardGroup<EmptyView>.iconRowInset) {
                WeeklySetRow(pack: weekly, recordsByID: recordsByID) { visible in
                    weeklyRowVisible = visible
                    logWeeklyRowIfSeen(weekly)
                }
            }
        }

        // The memory verse, once a puzzle is solved (2026-12-22): the verse
        // comes from that solve, and before it the page's one job is to
        // start playing.
        if let ritual, ritual.done.contains(.puzzle) {
            DailyRitualCard(
                ritual: ritual,
                onOpen: { openRitual(ritual) },
                onSeen: { logRitualShown(ritual) }
            )
        }
    }

    /// What sits under the hero: the day's puzzles it isn't carrying, the
    /// dailies first and then the Sunday Special.
    ///
    /// The Special is the week's peak, Sunday through Saturday — below the two
    /// dailies because it's a sitting you choose, not the habit the streak
    /// depends on (it leads only on a repeat day, when it's the new one).
    ///
    /// Absent inside the learning window, on the same threshold that hands
    /// those players the Mini above (`today.sunday` is nil there). It was the
    /// one puzzle surface on this screen with no such gate, and it is the
    /// worst thing a first-day player can open: of 17 who started one on
    /// their install day (2.5+, 45 days to 2026-09-08) 5 finished, and 22% of
    /// those starts were abandoned under 10% fill within 15 seconds — against
    /// 3% on the Mini. A 21×21 handed to someone who has just solved a
    /// two-letter tutorial is a wall with a card around it. It comes back at
    /// three finishes, with everything else the window withholds.
    private func companionPuzzles(_ today: TodayPuzzles, lead: TodayLead) -> [CompanionPuzzle] {
        [TodayLead.daily, .mini, .sunday]
            .filter { $0 != lead }
            .compactMap { today.puzzle($0) }
    }

    /// The same, or all three around the beginner path's puzzle.
    private func companionRows(_ today: TodayPuzzles, lead: TodayLead, beginner: Puzzle?) -> [CompanionPuzzle] {
        guard let beginner else { return companionPuzzles(today, lead: lead) }
        return [TodayLead.mini, .daily, .sunday].compactMap { today.puzzle($0) }
            .filter { $0.puzzle.id != beginner.id }
    }

    /// The habit and the shelf: streak, plan, upgrade, packs, quest,
    /// achievements, memory verses.
    /// The Journey the solved hero is pointing at, when the hero is the lead
    /// card (not Your First Seven's) — so Keep going can leave it out rather
    /// than list it a second time right under the button.
    private func heroNextQuestID(_ today: TodayPuzzles, lead: TodayLead,
                                 recordsByID: [String: PuzzleRecord]) -> String? {
        let beginnerFeatured = BeginnerPath.leadsToday(
            provider: puzzleProvider, recordsByID: recordsByID, totalCompleted: profile.totalPuzzlesCompleted
        )
        guard !beginnerFeatured, let hero = today.puzzle(lead) else { return nil }
        return heroNextJourney(hero.presentation)?.id
    }

    @ViewBuilder
    private func moreColumn(_ recordsByID: [String: PuzzleRecord], heroPuzzleID: String?,
                            heroNextQuestID: String? = nil) -> some View {
        // Instead of, not above: a comeback card stacked on a flame
        // card reading 0 would state the loss twice and answer it
        // once. The two are mutually exclusive by construction
        // anyway — a freeze save means the streak survived, so it
        // can't also have broken.
        if pendingStreakBreak > 0 {
            // Only when it offers a quicker puzzle than the hero's. Otherwise
            // the grey flame in the bar already says the streak is paused,
            // and its sheet says the rest (`StreakCard.endedRun`).
            if let play = comebackAction(heroPuzzleID: heroPuzzleID) {
                ComebackCard(
                    previousStreak: pendingStreakBreak,
                    playLabel: comebackPlayLabel,
                    // Its button started 12 of ~100 comebacks in the 30 days
                    // to 2026-10-13 — worth a card when it's a quicker puzzle.
                    onPlay: play,
                    onDismiss: { pendingStreakBreak = 0 }
                )
            }
        } else {
            // The streak is status, so it lives in the bar (`streakButton`)
            // rather than as a card mid-page, where it pushed Keep going
            // below the fold on every visit. Inline only on the day a
            // freeze saved it: that reassurance is one-time, and a sheet
            // nobody opens would swallow it.
            if freezeSavedToday {
                streakCard
            }
        }

        // Promoted for players past their first days when the
        // `premium-row-up` flag says so — see `PremiumRowPlacement`. The
        // same row and source as at the foot; only the place differs.
        if premiumRowUp {
            upgradeRow
        }

        // Locked packs show again (2026-11-04), after the ones the player can
        // open — `collectionPacks` ranks them there. Hidden since 2026-10-24
        // as "a second pitch", but the 30-day readout says wanting a locked
        // collection is what sells: locked pack/journey/archive pages tap
        // through at ~21% against 1% for the hint wall, and they were opened
        // only 38 times because Today never showed one. The tile's lock says
        // Premium; its page carries the trial button. A shelf of nothing but
        // finished packs is still a dead end, and a shelf of one still goes.
        //
        // Above Keep going since 2026-12-05: it is the most-opened thing in
        // this column (76 players in 30 days, ahead of the Journey's 66) and
        // sat last, under the Premium row, where few scrolled.
        let pathLeads = BeginnerPath.leadsToday(
            provider: puzzleProvider, recordsByID: recordsByID, totalCompleted: profile.totalPuzzlesCompleted
        )
        let packs = collectionPacks(recordsByID).filter {
            $0.id != BeginnerPath.starterPackID || !BeginnerPath.holdsBack(
                solved: PackProgress(pack: $0, recordsByID: recordsByID).solved, whilePathLeads: pathLeads
            )
        }
        if packs.count > 1,
           packs.contains(where: { !PackProgress(pack: $0, recordsByID: recordsByID).isComplete }) {
            CollectionsCarousel(
                packs: packs,
                recordsByID: recordsByID,
                isPremium: store.isPremium,
                onShowAll: onShowPacks
            )
        }

        // Ordered by what players actually open, not by what the app
        // wants opened. 30 days to 2026-10-03: packs carousel 76
        // players, Journey 66, next achievement 63, memory verses 35
        // (348 opens), the Premium card 22. The Premium card sat
        // directly under the streak, above all of it; it now closes
        // the column. `source: "home_card"` is unchanged on purpose,
        // so the move reads as a change on the same event.
        //
        // One header for the things that carry on from day to day, instead
        // of an uppercase kicker on each card — Today had seven of those,
        // and a label per card is a label nobody reads.
        //
        // Only what the player has begun (2026-12-22), and no section at all
        // until then. A regular saw "Step 1 of 5 is ready" for a Journey they
        // never opened and "Pick one" for a shelf with no verse on it: two
        // more invitations on a page that had twelve. Journeys start in the
        // Puzzles tab and from the solved hero, verses from a puzzle's end.
        // Three rows at most: the plan, the Journey, the verses.
        let journey = BeginnerPath.startedJourney(provider: puzzleProvider, recordsByID: recordsByID,
                                                  isPremium: store.isPremium)
            .flatMap { $0.id == heroNextQuestID ? nil : $0 }
        let hasVerses = !memoryVerses.entries.isEmpty
        if readingPlans.activePlan != nil || journey != nil || hasVerses {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                // On the cards' edge, under the page's title: where every other
                // tab's headings sit (2026-12-22; it was 16pt further in).
                Text("Keep going").sectionHeader()

                // One white grouped card since 2026-11-03, as Profile's rows are:
                // with the covers grey (one-colour pass) the bare rows read as
                // grey squares floating on the system grey.
                CardGroup(dividerInset: CardGroup<EmptyView>.iconRowInset) {
                    // A habit surface like the streak: only while a plan is
                    // running, one row, checked once today's chapter is read.
                    // `readingPlans` needs no Bible decode — the plan recorded
                    // its chapter count at start.
                    ReadingPlanCard(compact: true, onRead: openPlanChapter)

                    if let journey {
                        QuestHomeCard(quest: journey,
                                      progress: QuestProgress(quest: journey, recordsByID: recordsByID))
                    }

                    if hasVerses {
                        MemoryVerseCard(
                            dueCount: memoryVerses.dueCount,
                            activeCount: memoryVerses.entries.count,
                            masteredCount: memoryVerses.entries.count(where: \.isMastered),
                            nextReview: memoryVerses.entries
                                .compactMap { memoryVerses.dueDate($0) }
                                .filter { $0 > Date() }
                                .min(),
                            hasUnpracticed: memoryVerses.entries.contains { $0.lastPracticedAt == nil },
                            showsKicker: false
                        )
                    }
                }
            }
        }

        // The offer as one row, last on the page (2026-10-24). It was a
        // card of its own under the shelf — chip, headline, three benefits
        // and a blue button, the biggest thing on Today after the daily,
        // opened by 22 players in the 30 days to 2026-10-03. Not in Keep
        // going: that list is the player's own progress, and an offer
        // inside it read as one more badge. Set apart by space, and by the
        // solid gold the Premium mark wears everywhere.
        // A one-row card of its own (2026-11-03) — see `upgradeRow`. It stays:
        // cut from the plan on 2026-12-22 as "6 opens in 30 days", then found
        // to be the best seller inside the app over 90 (5 purchases).
        if !premiumRowUp {
            upgradeRow
        }

    }

    private var emptyDailyCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Label("DAILY PUZZLE", systemImage: "calendar").kicker()
            Text("Today's puzzle is on its way")
                .font(.scripture(.title3, weight: .bold))
            Text("In the meantime, you can replay any puzzle from the Archive.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.l)
        .elevatedCard()
        .accessibilityElement(children: .combine)
    }

    // MARK: - The day's memory verse

    /// Nil before the first finished puzzle: the first sitting belongs to the
    /// onboarding hand-off and the first real grid (plan, Bet 1), and a
    /// checklist there is one more thing to read before typing. From the
    /// first finish on it's for everyone, free or Premium.
    private func dailyRitual() -> DailyRitual? {
        guard profile.totalPuzzlesCompleted >= 1 else { return nil }
        let solves: [DailyRitual.Solve] = records.compactMap { record in
            guard record.isCompleted, let at = record.completedDate,
                  calendar.isDate(at, inSameDayAs: currentDay),
                  let puzzle = puzzleProvider.puzzle(id: record.puzzleID),
                  !puzzle.verse.isEmpty, !puzzle.reference.isEmpty else { return nil }
            return DailyRitual.Solve(reference: puzzle.reference, verse: puzzle.verse, completedAt: at,
                                     title: puzzle.title)
        }
        return DailyRitual.make(
            day: currentDay,
            calendar: calendar,
            solvesToday: solves,
            memory: memoryVerses
        )
    }

    private func logRitualShown(_ ritual: DailyRitual) {
        guard ritualShownDay.map({ !calendar.isDate($0, inSameDayAs: currentDay) }) ?? true else { return }
        ritualShownDay = currentDay
        analytics.log(.dailyRitualShown(beatsDone: ritual.doneCount))
    }

    /// Read from the defaults, not the `@AppStorage` property: on a busy phone
    /// the property still held the old value half a second after the write,
    /// and an event logged twice (7 of 12 slow runs, 2026-12-22).
    private func wasStampedToday(_ key: String) -> Bool {
        let stamp = UserDefaults.standard.double(forKey: key)
        return stamp > 0 && calendar.isDate(Date(timeIntervalSince1970: stamp), inSameDayAs: currentDay)
    }

    private func logRitualCompletedIfNeeded(_ ritual: DailyRitual?) {
        guard let ritual, ritual.isComplete else { return }
        guard !wasStampedToday(Self.ritualCompletedDayKey) else { return }
        ritualCompletedDay = currentDay.timeIntervalSince1970
        analytics.log(.dailyRitualCompleted(lastBeat: didTapRitual ? DailyRitual.Beat.review.rawValue : "elsewhere"))
    }

    private func openRitual(_ ritual: DailyRitual) {
        didTapRitual = true
        analytics.log(.dailyRitualBeatTapped(beat: DailyRitual.Beat.review.rawValue))
        switch ritual.review {
        case .practice(let key, _, _):
            path.append(MemoryPracticeRoute(referenceKey: key, source: "daily_ritual"))
        case .learn(let verse):
            startRitualVerse(verse)
        case .choose:
            path.append(MemoryRoute(source: "daily_ritual"))
        case .waitingForVerse, nil:
            break
        }
    }

    /// With nothing on the shelf, today's verse goes on and opens
    /// as its first grid.
    private func startRitualVerse(_ verse: DailyRitual.Verse) {
        if memoryVerses.entry(for: verse.id) == nil {
            memoryVerses.start(reference: verse.reference, verseText: verse.text)
            analytics.log(.memoryVerseAdded(reference: verse.reference, source: "daily_ritual"))
        }
        path.append(MemoryPracticeRoute(referenceKey: verse.id, source: "daily_ritual"))
    }

    // MARK: - Reading plan

    private func openPlanChapter() {
        guard let plan = readingPlans.activePlan, let day = readingPlans.nextDay else { return }
        analytics.log(.scriptureOpened(reference: "\(plan.book) \(day)", source: "read_plan"))
        path.append(PlanChapterRoute(planID: plan.id, book: plan.book, day: day))
    }

    private func markPlanRead(planID: String, day: Int) {
        // The plan the chapter was opened under — not one started since.
        guard let plan = readingPlans.activePlan, plan.id == planID,
              readingPlans.markRead(day: day) else { return }
        analytics.log(.planChapterRead(plan: plan.id, day: day))
        if readingPlans.isComplete {
            analytics.log(.planCompleted(plan: plan.id, days: day))
        }
    }

    // MARK: - Derived state

    /// A daily inspirational verse, rotated deterministically and chosen from a
    /// puzzle other than today's so it never spoils the daily answer.
    private func verseOfTheDay(excluding daily: Puzzle?) -> Puzzle? {
        #if DEBUG
        // Screenshot helper: `-uiVerseID daily-091` pins the verse to that
        // puzzle's — same family as -uiRotationDate.
        let args = ProcessInfo.processInfo.arguments
        if let flag = args.firstIndex(of: "-uiVerseID"), flag + 1 < args.count,
           let pinned = puzzleProvider.puzzles.first(where: { $0.id == args[flag + 1] }) {
            return pinned
        }
        #endif
        return puzzleProvider.verseOfTheDay(on: currentDay, excluding: daily?.id, calendar: calendar)
    }
}

// MARK: - Date

/// The date under "Today" where the system can set it (iOS 26's navigation
/// subtitle): a daily app with no date on its day's page (2026-12-05). The
/// header's own date line went in 2026-07 for the 70pt it cost; this costs
/// none.
private struct TodayDateSubtitle: ViewModifier {
    let day: Date

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.navigationSubtitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        } else {
            content
        }
    }
}

// MARK: - Today header
//
// The page's opening: the day's verse, set on the bare paper rather than in a
// card. Scripture is the one thing here that isn't a module, and taking the
// white box away is what says so — a card would file it alongside "Next
// Achievement".
//
// The date and the "Good afternoon" salutation that used to sit above it are
// gone. Between them they cost about 70pt — a kicker, a title2 line and the
// spacing under it — to say nothing a returning player needs: the navigation
// title already reads "Today", and a fresh puzzle below says the rest. The
// verse keeps its place at the top, which is a positioning decision rather
// than a layout one, so the space came out of the chrome around it instead.

private struct TodayHeader: View {
    /// Nil only if the bundled puzzle set is missing.
    let verse: Puzzle?

    @Environment(\.readerRouter) private var readerRouter
    @Environment(\.analytics) private var analytics
    @Environment(\.inCardColumnSplit) private var inSplit
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Unlimited at ordinary sizes (see the verse below). At accessibility
    /// sizes the whole verse filled the screen and left Start Puzzle under
    /// the tab bar (2026-12-22), so it opens the page and the card opens the
    /// rest. VoiceOver still reads all of it.
    private var verseLineLimit: Int? {
        guard typeSize.isAccessibilitySize else { return nil }
        return typeSize >= .accessibility3 ? 2 : 3
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            if let verse {
                scripture(verse)
            }
        }
        // Flush in a split, so "Verse of the day" starts level with the
        // first card at the top of the other column.
        .padding(.top, inSplit ? 0 : Theme.Spacing.s)
    }

    /// Scripture in a plain card, labelled. No rule or quote glyph: the
    /// serif is the only serif on the page, and that is the signal.
    private func scripture(_ verse: Puzzle) -> some View {
        Button {
            analytics.log(.scriptureOpened(reference: verse.reference, source: "verse_of_the_day"))
            readerRouter.open(reference: verse.reference, source: "verse_of_the_day")
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    // A small label, not a section header: the verse and the
                    // puzzle title under it were two big serif headlines
                    // back to back, and the page had no one place to land.
                    // Sentence case, as every other label on Today: the
                        // uppercase eyebrow was the last one on the page.
                    Text("Verse of the day")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    // No line limit at ordinary sizes: the verse is the top of the app by
                    // decision, and a three-line clamp cut it mid-word
                    // ("…heard his praye…"). The longest in rotation is five.
                    // A step smaller in a split column: at title3 in half an
                    // opened iPhone Duo the verse ran five lines and pushed
                    // the day's puzzle halfway down. It keeps the top; it
                    // just stops taking the whole column to say it.
                    Text(verse.verse)
                        // Body, not title3: it keeps the top of the page but
                        // no longer outranks the day's puzzle beneath it.
                        .font(.scripture(.body))
                        .lineSpacing(6)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(verseLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Ink, not blue: the whole card is the tap target, and
                // Start Puzzle below should be the only blue on the screen.
                HStack(spacing: 4) {
                    Text(verse.reference)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // A card like every other section: bare on the grouped canvas
            // the verse read as stray text, not part of the page.
            // One inset for every card on Today (2026-12-22). The verse, the
            // hero and the tiles had 24, 20 and 14, so three stacked cards
            // started their text on three different edges.
            .padding(Theme.Spacing.m)
            .elevatedCard()
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Verse of the day. \(verse.verse). \(verse.reference)")
        .accessibilityHint("Opens this passage in the reader")
    }
}

// MARK: - Billing

/// How a puzzle is introduced on Today: which one it is, not which slot it
/// happens to be filling.
///
/// The two cards below are *treatments* — a tinted hero and a compact row — and
/// either of the day's two puzzles can occupy either one, so neither card can
/// name its own occupant any more.
private enum PuzzleBilling {
    case daily, mini, sunday

    /// The kind of puzzle, as the hero's label names it.
    var name: String {
        switch self {
        case .daily: "Daily Puzzle"
        case .mini: "Daily Mini"
        case .sunday: "Weekly Puzzle"
        }
    }

    /// The kind as a row's title, where "Daily" on both would say nothing.
    var shortName: String {
        switch self {
        case .daily: "Daily"
        case .mini: "Mini"
        // Not "Sunday": the tile is up all week, and on a Tuesday the day's
        // name read as a mistake (2026-12-22).
        case .sunday: "Weekly"
        }
    }

    /// The solid fill when this puzzle leads Today, and its icon square in the
    /// row under the hero — see `Theme.heroDaily`.
    var heroFill: Color {
        switch self {
        case .daily: Theme.heroDaily
        case .mini: Theme.heroMini
        case .sunday: Theme.heroSunday
        }
    }

    /// The noun VoiceOver leads with.
    var spoken: String {
        switch self {
        case .daily: "Daily puzzle"
        case .mini: "Daily mini"
        case .sunday: "Weekly puzzle"
        }
    }

    /// The one-line description the compact row shows when the puzzle is
    /// unplayed. "A quick two-minute puzzle" is a promise only the Mini keeps.
    func blurb(_ puzzle: Puzzle, weekday: Int) -> String {
        switch self {
        // Clues only: "15×15 · 20 clues" broke after the dot on a third-
        // width tile, and the kind above it already says it's the big grid.
        case .daily: "\(puzzle.clueCount) clues"
        case .mini: "About 2 min"
        // How long this one stays: "Every Sunday" was a schedule, and on a
        // Thursday told the player nothing. One phrase — "21×21 · this week"
        // broke after the dot on a third-width tile. The Special's week runs
        // Sunday to Saturday (`PuzzleProvider.sundaySpecial`), so its end is
        // a day: "This week" on a Saturday hid that it went at midnight
        // (2026-12-05).
        case .sunday: weekday == 7 ? "Last day" : "Ends Saturday"
        }
    }
}

// MARK: - Lead puzzle card
//
// The hero of the screen: a white card with ink type and the page's one blue
// pill. It was a solid fill in its puzzle's colour (blue daily, teal Mini,
// rust Special) with a crossword motif until 2026-11-02 — too much colour for
// an Apple-plain screen; the button alone carries the blue now.
// When solved it becomes a quiet win moment (the time you earned) rather than
// a dead "done" tile.
//
// Which puzzle it carries is decided by the caller — see `TodayLead`.

private struct LeadPuzzleCard: View {
    let puzzle: Puzzle
    let billing: PuzzleBilling
    let presentation: DailyPresentation
    /// Cells with a letter in, "row,column".
    var filled: Set<String> = []
    /// How many of the day's two puzzles are done. Nil says nothing: inside
    /// the learning window the second one isn't being asked for yet.
    var day: DayProgress? = nil
    /// Once solved today, the Journey to carry on with — see
    /// `HomeView.heroNextJourney`. Nil keeps Play again.
    var next: QuestLine? = nil
    var nextLocked = false
    var onNextSeen: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var celebrate = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    info
                    Spacer(minLength: 0)
                    // Beside the grid's foot, where the space is free: under
                    // the button it cost the page a line.
                    if let day { DayProgressLine(day: day) }
                }
                if showsGrid { HeroGrid(puzzle: puzzle, filled: filled, isSolved: isSolvedToday) }
            }
            .fixedSize(horizontal: false, vertical: true)
            actionButton
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        // White with ink type since 2026-11-02, not a solid fill in the
        // puzzle's colour: Today keeps one colour, and it's the button's.
        .elevatedCard(cornerRadius: Theme.featureCornerRadius)
        .onAppear {
            // Only a puzzle finished *today* is worth celebrating. The rotation
            // repeat is also `isCompleted`, and bouncing a seal at it is exactly
            // the message that ends streaks.
            if case .solvedToday = presentation, !reduceMotion { celebrate.toggle() }
        }
    }

    /// Gone at accessibility sizes, where the title needs the width.
    private var showsGrid: Bool { !typeSize.isAccessibilitySize }

    private var isSolvedToday: Bool {
        if case .solvedToday = presentation { return true }
        return false
    }

    // Non-interactive content, grouped as one VoiceOver element; the action
    // button stays a separate focusable control below.
    private var info: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            // The kind, in sentence case — not an uppercase kicker, which
            // Today keeps for nothing. Now the hero changes colour by
            // occupant, it says which colour means what. The difficulty rides
            // in the meta row.
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(billing.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(puzzle.title)
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            switch presentation {
            case .solvedToday(let seconds):
                solvedReward(seconds)
            case .playedBefore(let previous):
                // Presented as playable, because it is: the meta row is
                // what an unsolved puzzle shows. With a time on record
                // the button ("Beat 4:24") already says both that it's
                // a repeat and what to aim for — a line above it saying
                // "Played before · your best 4:24" said it twice.
                metaRow
                if previous ?? 0 <= 0 {
                    replayPrompt
                }
            case .play:
                metaRow
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isHeader)
    }

    /// One line of plain text. It was a difficulty capsule and two icon
    /// labels, and with the status pill and the button under it the card
    /// stacked four capsule shapes — the button is the only one that should
    /// look like something to press.
    private var metaRow: some View {
        Text(metaLine)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var metaLine: String {
        "\(puzzle.difficulty.label) · \(puzzle.clueCount) clues · \(puzzle.size)×\(puzzle.size)"
    }

    // The win moment: leads with the time the user just earned, echoing the
    // CompletionView language (seal + monospaced clock), the seal in the
    // app's solved green.
    private func solvedReward(_ seconds: Int?) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(FeatureTint.solved)
                .symbolEffect(.bounce, value: celebrate)
            Text("Solved")
            if let secs = seconds, secs > 0 {
                Text("in \(TimeFormat.clock(secs))")
                    .monospacedDigit()
            }
        }
        .font(.subheadline.weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The rotation has come back around to a puzzle this player finished on an
    /// earlier day, with no time on record — the button can only say "Play
    /// again", so this line says why.
    /// Plain text under the meta row, not an accent capsule: the card keeps a
    /// single pill — the button.
    private var replayPrompt: some View {
        Text("You've played this one before")
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var actionButton: some View {
        switch presentation {
        case .solvedToday:
            if let next {
                // Instead of Play again, not beside it: one action per card,
                // and replaying a puzzle solved minutes ago is the weaker one
                // (it stays a tap away in Puzzles). Tonal like the replay it
                // replaces; the crown says Premium, the page says the rest.
                NavigationLink(value: QuestRoute(quest: next, source: .todayHero)) {
                    Label("Next: \(next.title)",
                          systemImage: nextLocked ? "crown.fill" : next.coverSymbol)
                }
                .buttonStyle(.pillTonal)
                .accessibilityIdentifier("heroNextJourney")
                .onScrollVisibilityChange(threshold: 0.6) { visible in
                    if visible { onNextSeen() }
                }
            } else {
                // Full-width but secondary (tonal) — replay stays available without
                // out-shouting the ink pill used for unsolved puzzles.
                NavigationLink(value: puzzle) {
                    Label("Play again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.pillTonal)
            }
        case .playedBefore(let previous):
            // Prominent, unlike the solved-today replay: this *is* the day's
            // action, and the streak depends on it being taken. It names the
            // time to beat — a repeat offered as a target, not a rerun.
            NavigationLink(value: puzzle) {
                if let previous, previous > 0 {
                    Label("Beat \(TimeFormat.clock(previous))", systemImage: "stopwatch")
                } else {
                    Label("Play again", systemImage: "arrow.clockwise")
                }
            }
            .buttonStyle(.pillAccent)
        case .play(let status):
            NavigationLink(value: puzzle) {
                Label(status.actionTitle, systemImage: status.actionSymbol)
            }
            .buttonStyle(.pillAccent)
        }
    }

    private var accessibilityLabel: String {
        switch presentation {
        case .solvedToday(let seconds):
            if let secs = seconds, secs > 0 {
                return "\(billing.spoken). \(puzzle.title). Solved in \(TimeFormat.clock(secs))."
            }
            return "\(billing.spoken). \(puzzle.title). Completed."
        case .playedBefore(let previous):
            let base = "\(billing.spoken). \(puzzle.title). \(puzzle.difficulty.label) difficulty. You've played this one before"
            if let previous, previous > 0 {
                return base + ", in \(TimeFormat.clock(previous)). Play again to beat it."
            }
            return base + ". Play again."
        case .play(.inProgress):
            return "\(billing.spoken). \(puzzle.title). \(puzzle.difficulty.label) difficulty. In progress. \(puzzle.clueCount) clues, \(puzzle.size) by \(puzzle.size) grid."
        case .play:
            return "\(billing.spoken). \(puzzle.title). \(puzzle.difficulty.label) difficulty. \(puzzle.clueCount) clues, \(puzzle.size) by \(puzzle.size) grid."
        }
    }
}

/// The day's Daily and Mini as one goal: two bars and a count.
///
/// Those two only. The Sunday Special stays up all week, so counting it would
/// hold the day open until it was solved.
private struct DayProgressLine: View {
    let day: DayProgress

    var body: some View {
        // The bars go first where the grid leaves too little width: the text
        // says the same count.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.s) {
                mark
                label
            }
            label
        }
        .font(.footnote.weight(.semibold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.isComplete ? "Daily and Mini done today"
                                           : "Daily and Mini: \(day.done) of \(day.total) done today")
        .accessibilityIdentifier("dayProgress")
    }

    /// Names the two: "0 of 2 done today" sat above four more games, with
    /// nothing to say which of them counted (2026-12-22).
    private var label: some View {
        Text(day.isComplete ? "Daily and Mini done" : "Daily and Mini: \(day.done) of \(day.total)")
            .foregroundStyle(.secondary)
    }

    @ViewBuilder private var mark: some View {
        if day.isComplete {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(FeatureTint.solved)
        } else {
            HStack(spacing: 3) {
                ForEach(0..<day.total, id: \.self) { index in
                    Capsule()
                        .fill(index < day.done ? Theme.progressBar : Color.primary.opacity(0.14))
                        .frame(width: 18, height: 5)
                }
            }
        }
    }
}

// MARK: - Collections carousel
//
// A horizontal strip of themed packs, so collections are discoverable from the
// daily feed rather than only via the Packs tab. Each tile pushes the pack's
// detail onto the Today stack.

private struct CollectionsCarousel: View {
    let packs: [PuzzlePack]
    let recordsByID: [String: PuzzleRecord]
    let isPremium: Bool
    /// Opens the Packs tab, where the whole shelf lives.
    let onShowAll: () -> Void

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.dynamicTypeSize) private var typeSize

    /// 160 holds a two-line title at standard sizes; at accessibility sizes
    /// the tile widens instead of clipping. Still a carousel, so a wider tile
    /// costs a swipe, not the layout.
    private var tileWidth: CGFloat { typeSize.isAccessibilitySize ? 280 : 160 }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            // "Packs", as the paywall and Settings call them (the shelf is on the
            // Puzzles tab since 2026-11-03). The
            // header is the way to the rest of the shelf, App Store–style:
            // the section title with a grey chevron after it.
            Button(action: onShowAll) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text("Packs").sectionHeader()
                    Image(systemName: "chevron.forward")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Taller to the finger than to the eye.
                .contentShape(.rect.inset(by: -10))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("See all packs")
            .accessibilityAddTraits([.isHeader, .isButton])

            // Edge to edge: the scroll view reaches out through the column's
            // padding to the screen's sides, and the content margin puts the
            // first tile back in line with the cards above. Clipped at the
            // column inset instead, the third tile was cut off by an invisible
            // edge a few points short of the screen's. The negative padding
            // keeps the column's measured width unchanged.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Theme.Spacing.m) {
                    ForEach(packs) { pack in
                        NavigationLink(value: PackRoute(pack: pack, source: .home)) {
                            tile(pack, progress: PackProgress(pack: pack, recordsByID: recordsByID))
                        }
                        .buttonStyle(PressableCardStyle())
                    }
                }
                .scrollTargetLayout()
                // Give the row breathing room so the press scale isn't
                // clipped by the ScrollView edge.
                .padding(.vertical, 2)
            }
            // The column's own 16pt, so the first tile's edge sits on the cards'
            // edge above it. It was 20, four points in from every card.
            .contentMargins(.horizontal, Theme.Spacing.m, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .padding(.horizontal, -Theme.Spacing.m)
            // A scroll view draws its content on into the safe area, so with
            // the bars on a side rail (iPhone Duo closed) the third tile ran on
            // under the rail and its title showed through the glass. Clipped
            // at the frame, the row stops at the rail; with no rail the frame
            // already reaches the screen's edge, so nothing changes there.
            .clipped()
        }
    }

    /// The same cover the Puzzles tab shelves a pack with (2026-11-04): ink
    /// mark and the pack's first grid on a white card. The tinted symbol band
    /// this replaced was the last colour block left on Today.
    private func tile(_ pack: PuzzlePack, progress: PackProgress) -> some View {
        let locked = pack.isPremium && !isPremium
        let size = "\(progress.total) puzzle\(progress.total == 1 ? "" : "s")"
        let hasFreeSample = pack.unsolvedFreePuzzleID(isPremium: isPremium, recordsByID: recordsByID) != nil
        // A locked or unstarted pack states its size, never progress; a
        // locked one with a free sample left says so instead.
        let meta = locked ? (hasFreeSample ? PuzzlePack.freeSampleMeta : size)
            : progress.isComplete ? "Complete"
            : progress.solved > 0 ? "\(progress.solved) of \(progress.total) solved"
            : size
        let puzzles = puzzleProvider.puzzles(in: pack)
        return ShelfTile(
            title: pack.title,
            meta: meta,
            label: PackCoverLabel(puzzles: puzzles, title: pack.title, leadsWithTitle: true),
            grid: puzzles.first?.grid,
            accent: pack.accent,
            fallbackSymbol: pack.coverSymbol,
            // As on the Puzzles tab: no padlock over "First one free".
            isLocked: locked && !hasFreeSample,
            badge: PackBadge.forPack(pack)
        )
        .frame(width: tileWidth)
    }
}


// MARK: - Upgrade row

/// Premium, as one row at the foot of Today: the solid gold crown, what it
/// is, and the trial. It was a card of its own — see `moreColumn`.
private struct UpgradeRow: View {
    /// The player's current run. At a week or more the row speaks to the
    /// habit rather than the catalogue, and opens the paywall under its own
    /// label (`streak_card`), so the two series carry on from the card.
    let currentStreak: Int
    /// A weekly Premium set has opened, so the row can name the one thing
    /// a free daily player doesn't already have: new puzzles every week.
    /// Until the first set opens (2027-01-06) it keeps the catalogue line.
    var hasLiveWeekly = false
    /// Opens the paywall under this row's source. HomeView presents it, so
    /// the sheet outlives the row a purchase removes.
    let onOpen: (PaywallSource) -> Void

    /// A week, the run length where the habit is a fact rather than a start.
    static let streakThreshold = 7
    private var isStreakVariant: Bool { currentStreak >= Self.streakThreshold }

    /// The label the row opens the paywall under, and logs its impression
    /// under, so `upsell_shown` and `paywall_opened` pair per variant.
    static func source(currentStreak: Int) -> PaywallSource {
        currentStreak >= streakThreshold ? .streakCard : .homeCard
    }

    /// Read here rather than passed in: the row names the trial only when
    /// the product actually carries one — see `PremiumCopy.cardCTA`.
    @Environment(StoreService.self) private var store

    private var hasTrial: Bool {
        store.yearly.map { store.introOffer(for: $0) != nil } ?? false
    }

    /// At a week or more, the row gives the run a reason to want Premium —
    /// the weekly freeze — rather than praising the run and then selling:
    /// "12 days in a row / Go further with Premium" read as a compliment
    /// that turned into an ad (2026-12-05).
    private var title: String {
        isStreakVariant ? "Keep your \(currentStreak)-day run safe" : "Premium"
    }

    /// The trial when there is one, never "Unlock": the row opens the
    /// paywall, it doesn't buy anything.
    private var subtitle: String {
        let offer = hasTrial ? PremiumCopy.cardCTA(store) : "See plans"
        if isStreakVariant {
            // The trial on a line of its own: joined with a dot, it broke
            // after the dot.
            let freeze = "Premium adds a freeze every week"
            return hasTrial ? "\(freeze)\n\(offer)" : freeze
        }
        return hasLiveWeekly
            ? "\(offer) · 3 new puzzles every week"
            : "\(offer) · every pack and Journey"
    }

    var body: some View {
        Button {
            onOpen(Self.source(currentStreak: currentStreak))
        } label: {
            CoverRow(symbol: "crown.fill", tint: Theme.badgeRim, title: title, subtitle: subtitle)
                .cardRowPadding()
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(title). \(subtitle.replacing("\n", with: ". "))")
        .accessibilityHint("Opens Premium plans")
        .accessibilityIdentifier("upgradeRow")
    }
}

// MARK: - Companion puzzles
//
// The day's other puzzles under the hero — the quick 7×7 for days (or
// moments) the full puzzle is too big, and the week's Sunday Special. Rows of
// one card rather than a card each: kept visually lighter than the hero so
// they read as the second course, not competing headlines.

/// A paywall Today presents, and the plan it should open on.
private struct PaywallRequest: Identifiable {
    let id = UUID()
    let source: PaywallSource
    var planID: String?
}

/// The trophy list, pushed from the next-achievement row.


/// A reading-plan chapter, with the day it was opened on.
private struct PlanChapterRoute: Hashable {
    let planID: String
    let book: String
    let day: Int
}

/// Which of the day's puzzles takes the hero card.
private enum TodayLead {
    case daily, mini, sunday
}

/// The day's puzzles and their records, resolved once per body pass, so the
/// hero and the rows under it read the same state.
private struct TodayPuzzles {
    let daily: Puzzle?
    let dailyRecord: PuzzleRecord?
    let dailyPresentation: DailyPresentation
    let mini: Puzzle?
    let miniRecord: PuzzleRecord?
    let miniPresentation: DailyPresentation
    /// Nil inside the learning window.
    let sunday: Puzzle?
    let sundayRecord: PuzzleRecord?
    /// Week-based rather than day-based — see `HomeView.sundayPresentation`.
    let sundayPresentation: DailyPresentation

    /// Nil when the day is short a puzzle and there is no pair to finish.
    var dayProgress: DayProgress? {
        guard daily != nil, mini != nil else { return nil }
        let done = [dailyPresentation, miniPresentation].count {
            if case .solvedToday = $0 { return true }
            return false
        }
        return DayProgress(done: done, total: 2)
    }

    func record(_ slot: TodayLead) -> PuzzleRecord? {
        switch slot {
        case .daily: dailyRecord
        case .mini: miniRecord
        case .sunday: sundayRecord
        }
    }

    func puzzle(_ slot: TodayLead) -> CompanionPuzzle? {
        switch slot {
        case .daily:
            daily.map { CompanionPuzzle(puzzle: $0, billing: .daily, presentation: dailyPresentation) }
        case .mini:
            mini.map { CompanionPuzzle(puzzle: $0, billing: .mini, presentation: miniPresentation) }
        case .sunday:
            sunday.map { CompanionPuzzle(puzzle: $0, billing: .sunday, presentation: sundayPresentation) }
        }
    }
}

private struct DayProgress {
    let done: Int
    let total: Int
    var isComplete: Bool { done >= total }
}

/// One of the day's puzzles, as the hero or a row under it shows it.
private struct CompanionPuzzle: Identifiable {
    let puzzle: Puzzle
    let billing: PuzzleBilling
    let presentation: DailyPresentation

    var id: String { puzzle.id }

    var isInProgress: Bool {
        if case .play(.inProgress) = presentation { return true }
        return false
    }

    /// Only a puzzle finished today wears the green check. Each pool wraps on
    /// its own schedule — the mini's eight days after the daily's — and a repeat
    /// there tells the same streak-ending lie.
    var isSolvedToday: Bool {
        if case .solvedToday = presentation { return true }
        return false
    }

    /// The week's Special while it isn't under way: one of `MoreGamesView`'s.
    var isWaitingSpecial: Bool { billing == .sunday && !isInProgress }
}

private struct MoreGamesRoute: Hashable {}

/// The day's other games as one quiet row, which opens `MoreGamesView`.
private struct MoreGamesRow: View {
    let names: [String]

    var body: some View {
        NavigationLink(value: MoreGamesRoute()) {
            GameRow(title: "\(names.count) more games", detail: names.joined(separator: " · "))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(names.count) more games. \(names.joined(separator: ", "))")
        .accessibilityIdentifier("moreGamesRow")
    }
}

/// The week's Special and the two short games, off Today (2026-12-22).
private struct MoreGamesView: View {
    let special: [CompanionPuzzle]

    var body: some View {
        ScrollView {
            CardGroup(dividerInset: Theme.Spacing.m) {
                ForEach(special) { CompanionPuzzleRow(row: $0) }
                ClueOfTheDayRow()
                PieceByPieceRow()
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            // The Library's readable column on iPad.
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("More Games")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CompanionPuzzleRow: View {
    let row: CompanionPuzzle

    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar

    private var puzzle: Puzzle { row.puzzle }
    private var billing: PuzzleBilling { row.billing }
    private var presentation: DailyPresentation { row.presentation }

    var body: some View {
        NavigationLink(value: puzzle) {
            GameRow(title: billing.shortName, detail: puzzle.title, state: state, isDone: row.isSolvedToday)
                .puzzleZoomSource(puzzle.id, cornerRadius: Theme.cornerRadius)
        }
        .buttonStyle(PressableCardStyle())
        // Ignoring the children drops the link's button trait with them.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
    }

    private var state: String {
        switch presentation {
        case .solvedToday(let seconds):
            if let secs = seconds, secs > 0 {
                // The time alone: the green check already says solved, and
                // "Solved in 2:34" wrapped. VoiceOver
                // still hears "Solved in".
                return TimeFormat.clock(secs)
            }
            return "Solved"
        case .playedBefore(let previous):
            // "Your best" alone says it's a repeat; "Played before" in front
            // of it was the third time the first screen said so.
            if let previous, previous > 0 {
                return "Your best \(TimeFormat.clock(previous))"
            }
            return "Go again"
        case .play(.inProgress):
            // The size went (2026-10-25): "In progress · 7×7" wrapped on a
            // 17e, and the row's kind already says which grid it is.
            return "In progress"
        case .play:
            return billing.blurb(puzzle, weekday: calendar.component(.weekday, from: today))
        }
    }

    private var accessibilityLabel: String {
        switch presentation {
        case .solvedToday, .playedBefore, .play(.inProgress):
            return "\(billing.spoken). \(puzzle.title). \(state)."
        case .play:
            return "\(billing.spoken). \(puzzle.title). \(billing.blurb(puzzle, weekday: calendar.component(.weekday, from: today)))."
        }
    }
}

