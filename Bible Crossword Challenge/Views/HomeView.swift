//
//  HomeView.swift
//  Bible Crossword Challenge
//
//  The "Today" tab. The screen opens on the day's puzzle — the one card that carries a tint and the one pill, so the hero is
//  unmistakable among the white cards below it: the day's other puzzles,
//  "Keep going" (plan, Journey, memory verses, next badge), the
//  Bible link, the Premium row, then the packs shelf when there's a shelf. Uppercase labels are section headers
//  only; cards name themselves.
//
//  Each card is its own `View` type with narrow VALUE inputs so SwiftUI can
//  skip re-evaluating cards whose inputs didn't change (e.g. the lead
//  card stays put when only a row below it updates).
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
    @Environment(\.challengeService) private var challengeService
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
    /// The locked Daily is on screen, and its impression has been logged.
    @State private var dailyLockVisible = false
    @State private var leadCardVisible = false
    @State private var didLogDailyLock = false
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
    /// over players who saw it. Same source as the open (`home_card`).
    private func logUpgradeRowIfSeen() {
        guard upgradeRowVisible, !didLogUpgradeRow, !store.isPremium,
              paywall == nil else { return }
        didLogUpgradeRow = true
        analytics.log(.upsellShown(source: PaywallSource.homeCard.rawValue))
    }

    /// The weekly set's impression: once per set while Today is alive, only
    /// while its row is on screen with nothing over it, and only for a
    /// player it is locked for — Premium players aren't being offered
    /// anything. The denominator for `paywall_opened` source `weekly_drop`.
    private func logWeeklyRowIfSeen(_ pack: PuzzlePack) {
        guard weeklyRowVisible, loggedWeeklySetID != pack.id, pack.isPremium, !store.isPremium,
              paywall == nil else { return }
        loggedWeeklySetID = pack.id
        analytics.log(.upsellShown(source: PaywallSource.weeklyDrop.rawValue))
    }

    /// The locked Daily's impression, as the hero or as a row: once while
    /// Today is alive, for the reasons `logUpgradeRowIfSeen` gives.
    private func logDailyLockIfSeen() {
        guard dailyLockVisible, !didLogDailyLock, !store.isPremium, paywall == nil else { return }
        didLogDailyLock = true
        analytics.log(.upsellShown(source: PaywallSource.dailyLimit.rawValue))
    }

    private func openDailyLimit() { paywall = PaywallRequest(source: .dailyLimit) }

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
        // Any entry point's page, without walking to it:
        // `-uiShowPaywall quest_locked -uiPaywallQuest life-of-david`.
        let defaults = UserDefaults.standard
        if let source = defaults.string(forKey: "uiShowPaywall").flatMap(PaywallSource.init(rawValue:)),
           !TrialReofferSession.forced {
            TrialReofferSession.forced = true
            paywall = PaywallRequest(
                source: source, packID: defaults.string(forKey: "uiPaywallPack"),
                questID: defaults.string(forKey: "uiPaywallQuest")
            )
            return
        }
        #endif
        guard let planID = store.trialReofferPlanID else { return }
        store.markTrialReofferShown()
        paywall = PaywallRequest(source: TrialReoffer.source, planID: planID)
    }

    var body: some View {
        // Resolve the daily puzzle + its record once per body pass.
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
        // A new player's free Dailies are counted (`DailyLimit`). The last
        // known entitlement too, so a subscriber's Daily isn't drawn locked
        // while RevenueCat answers.
        let limit = DailyLimit.current(provider: puzzleProvider, recordsByID: byID)
        let dailyLocked = daily.map {
            limit.locks($0, hasProgress: record != nil,
                        isPremium: store.isPremium || StoreService.lastKnownPremium,
                        challengedIDs: challengeService.pendingPuzzleIDs)
        } ?? false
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
            // What they can play first, then the offer.
            if dailyLocked { return mini == nil || miniState.isSolvedToday ? .daily : .mini }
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
            sunday: sunday, sundayRecord: sundayRecord, sundayPresentation: sundayState,
            dailyLocked: dailyLocked,
            dailyNotice: store.isPremium || StoreService.lastKnownPremium ? nil : limit.notice
        )

        let ritual = dailyRitual()

        return NavigationStack(path: $path) {
            CardColumns {
                leadColumn(today, lead: lead, recordsByID: byID, ritual: ritual)
            } more: {
                moreColumn(byID, heroNextQuestID: heroNextQuestID(today, lead: lead, recordsByID: byID))
            }
            .environment(\.puzzleZoom, puzzleZoom)
            .background(Theme.background)
            // One ask per sitting, in order of how much the player has already
            // told us. The trial re-offer answers intent they actually showed
            // (they read the price and pressed the button). The proactive premium
            // ask that followed it was removed on 2026-10-03: 75 players saw it in 30 days and none tapped.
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
            // A row already in view under the re-offer
            // counts once the sheet goes.
            .onChange(of: paywall == nil) {
                logUpgradeRowIfSeen()
                logDailyLockIfSeen()
            }
            .sheet(item: $paywall) { request in
                PaywallView(
                    source: request.source, contextPackID: request.packID,
                    contextQuestID: request.questID, initialPlanID: request.planID
                )
            }
            // Named for the back button on pushed pages, with no bar of its
            // own (2026-12-29): the tab already says Today, and the title
            // stood over the puzzle. The date is on the lead card.
            .navigationTitle("Today")
            .toolbarVisibility(.hidden, for: .navigationBar)
            // The page's grey behind the clock, solid: with no bar the blue
            // card would scroll up under it.
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: 0).background(Theme.background)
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

    private func leadCard(_ hero: CompanionPuzzle, today: TodayPuzzles, letters: [String: String]) -> some View {
        let next = heroNextJourney(hero.presentation)
        let onLocked: (() -> Void)? = hero.isLocked ? { openDailyLimit() } : nil
        return LeadPuzzleCard(
            puzzle: hero.puzzle,
            billing: hero.billing,
            presentation: hero.presentation,
            letters: letters,
            // From the first one done: "0 of 2" told a player who had
            // just arrived nothing (2026-12-22).
            day: profile.isStillLearning ? nil : today.dayProgress.flatMap { $0.done > 0 ? $0 : nil },
            next: next,
            nextLocked: next.map { $0.isPremium && !store.isPremium } ?? false,
            onNextSeen: logHeroNextIfLocked,
            limitNotice: hero.limitNotice,
            onLocked: onLocked
        )
        .onScrollVisibilityChange(threshold: 0.6) {
            leadCardVisible = $0
            dailyLockSeen($0, isLocked: hero.isLocked)
        }
        // The Mini solved, the Daily takes its place in the same card, which
        // was on screen all along.
        .onChange(of: hero.isLocked) { dailyLockSeen(leadCardVisible, isLocked: hero.isLocked) }
    }

    private func dailyLockSeen(_ visible: Bool, isLocked: Bool) {
        guard isLocked else { return }
        dailyLockVisible = visible
        logDailyLockIfSeen()
    }

    /// Today's puzzles: the lead card and the ones under it.
    ///
    /// The page opened on a verse of the day until 2026-12-29. 37 of 461
    /// players tapped it in 30 days, and it held the puzzle down the page. The
    /// verse lives on after a solve, in the widget and in the reminders.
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
                             letters: recordsByID[beginner.id]?.boardLetters ?? [:])
        } else if let hero = today.puzzle(lead) {
            leadCard(hero, today: today, letters: today.record(lead)?.boardLetters ?? [:])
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
        CardStack {
            ForEach(everyday) { row in
                CompanionPuzzleRow(row: row, onLocked: openDailyLimit)
                    .onScrollVisibilityChange(threshold: 0.6) { dailyLockSeen($0, isLocked: row.isLocked) }
            }
            if extraNames.count > 1 {
                // The week's board, or one in pieces: something from the page.
                MoreGamesRow(names: extraNames, board: special.first?.puzzle.grid ?? BoardTile.pieceByPiece,
                             hasWeekly: !special.isEmpty)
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
            CardGroup {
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
    private func moreColumn(_ recordsByID: [String: PuzzleRecord],
                            heroNextQuestID: String? = nil) -> some View {
        // No streak on Today since 2026-12-29 (Sambulo): the flame, its
        // sheet, the freeze card and the comeback card all went. The run is
        // still counted, and shows on Profile and after a solve.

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
                CardGroup {
                    // A habit surface like the streak: only while a plan is
                    // running, one row, checked once today's chapter is read.
                    // `readingPlans` needs no Bible decode — the plan recorded
                    // its chapter count at start.
                    ReadingPlanCard(onRead: openPlanChapter)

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
// The hero of the screen: a blue card with white type and a white button — see
// `heroCard()`.
// When solved it becomes a quiet win moment (the time you earned) rather than
// a dead "done" tile.
//
// Which puzzle it carries is decided by the caller — see `TodayLead`.

private struct LeadPuzzleCard: View {
    let puzzle: Puzzle
    let billing: PuzzleBilling
    let presentation: DailyPresentation
    /// The player's letters so far, keyed "row,column".
    var letters: [String: String] = [:]
    /// How many of the day's two puzzles are done. Nil says nothing: inside
    /// the learning window the second one isn't being asked for yet.
    var day: DayProgress? = nil
    /// Once solved today, the Journey to carry on with — see
    /// `HomeView.heroNextJourney`. Nil keeps Play again.
    var next: QuestLine? = nil
    var nextLocked = false
    var onNextSeen: () -> Void = {}
    /// "3 free Dailies left", over the last few.
    var limitNotice: String? = nil
    /// Set when the Daily needs Premium: the card is the offer, and this
    /// opens it.
    var onLocked: (() -> Void)? = nil

    @Environment(StoreService.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.today) private var today
    @State private var celebrate = false

    /// "29 December", in the reader's own order. A daily page says its day.
    private var date: String { today.formatted(.dateTime.day().month(.wide)) }

    var body: some View {
        HeroPoster(
            puzzle: puzzle, route: isSolvedToday || onLocked != nil ? nil : puzzle, onTap: onLocked,
            letters: letters, isSolved: isSolvedToday,
            isLocked: onLocked != nil, kicker: "\(billing.name) · \(date)", spokenLabel: accessibilityLabel
        ) {
            if onLocked == nil { words } else { Text(Self.lockedLine) }
        } action: {
            if let onLocked { offerButton(onLocked) } else { actionButton }
        }
        .onAppear {
            // Only a puzzle finished *today* is worth celebrating. The rotation
            // repeat is also `isCompleted`, and bouncing a seal at it is exactly
            // the message that ends streaks.
            if case .solvedToday = presentation, !reduceMotion { celebrate.toggle() }
        }
    }

    private static let lockedLine =
        "You've played your \(DailyLimit.freeDailies) free Dailies. The Mini stays free."

    /// The trial, and under it what comes after the trial, as on
    /// `PremiumOfferCard`.
    private func offerButton(_ open: @escaping () -> Void) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            Button(action: open) { Text(PremiumCopy.cardCTA(store)) }
                .buttonStyle(.pillOnColor)
                .accessibilityHint("Opens Premium plans")
                .accessibilityIdentifier("dailyLimitOffer")
            if let terms = PremiumCopy.terms(store) {
                Text(terms).font(.footnote).multilineTextAlignment(.center)
            }
        }
    }

    private var isSolvedToday: Bool { presentation.isSolvedToday }

    @ViewBuilder private var words: some View {
        switch presentation {
        case .solvedToday(let seconds):
            solvedReward(seconds)
        case .playedBefore(let previous):
            // Presented as playable, because it is. With a time on record the
            // button ("Beat 4:24") already says both that it's a repeat and
            // what to aim for.
            Text(metaLine)
            if previous ?? 0 <= 0 {
                Text("You've played this one before").fontWeight(.semibold)
            }
        case .play:
            Text(metaLine)
            if let limitNotice { Text(limitNotice).fontWeight(.semibold) }
        }
        if let day { DayProgressLine(day: day).padding(.top, Theme.Spacing.xs) }
    }

    private var metaLine: String {
        "\(puzzle.difficulty.label) · \(puzzle.clueCount) clues · \(puzzle.size)×\(puzzle.size)"
    }

    // The win moment: leads with the time the user just earned, echoing the
    // CompletionView language (seal + monospaced clock), the seal in
    // white: green doesn't read on the card's blue.
    private func solvedReward(_ seconds: Int?) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "checkmark.seal.fill")
                .symbolEffect(.bounce, value: celebrate)
            Text("Solved")
            if let secs = seconds, secs > 0 {
                Text("in \(TimeFormat.clock(secs))")
                    .monospacedDigit()
            }
        }
        .fontWeight(.semibold)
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
                .buttonStyle(.pillOnColorTonal)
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
                .buttonStyle(.pillOnColorTonal)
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
            .buttonStyle(.pillOnColor)
        case .play(let status):
            NavigationLink(value: puzzle) {
                Label(status.actionTitle, systemImage: status.actionSymbol)
            }
            .buttonStyle(.pillOnColor)
        }
    }

    private var accessibilityLabel: String {
        if onLocked != nil { return "\(billing.spoken), \(date). \(puzzle.title). Premium. \(Self.lockedLine)" }
        return [spokenPuzzle, isSolvedToday ? nil : limitNotice.map { $0 + "." }, day?.spoken]
            .compactMap { $0 }.joined(separator: " ")
    }

    private var spokenPuzzle: String {
        switch presentation {
        case .solvedToday(let seconds):
            if let secs = seconds, secs > 0 {
                return "\(billing.spoken), \(date). \(puzzle.title). Solved in \(TimeFormat.clock(secs))."
            }
            return "\(billing.spoken), \(date). \(puzzle.title). Completed."
        case .playedBefore(let previous):
            let base = "\(billing.spoken), \(date). \(puzzle.title). \(puzzle.difficulty.label) difficulty. You've played this one before"
            if let previous, previous > 0 {
                return base + ", in \(TimeFormat.clock(previous)). Play again to beat it."
            }
            return base + ". Play again."
        case .play(.inProgress):
            return "\(billing.spoken), \(date). \(puzzle.title). \(puzzle.difficulty.label) difficulty. In progress. \(puzzle.clueCount) clues, \(puzzle.size) by \(puzzle.size) grid."
        case .play:
            return "\(billing.spoken), \(date). \(puzzle.title). \(puzzle.difficulty.label) difficulty. \(puzzle.clueCount) clues, \(puzzle.size) by \(puzzle.size) grid."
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
        // The bars go first where there's too little width: the text says the
        // same count.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.s) {
                mark
                label
            }
            label
        }
        .font(.footnote.weight(.semibold))
    }

    /// Names the two: "0 of 2 done today" sat above four more games, with
    /// nothing to say which of them counted (2026-12-22).
    private var label: some View {
        Text(day.isComplete ? "Daily and Mini done" : "Daily and Mini: \(day.done) of \(day.total)")
    }

    private var mark: some View {
        HStack(spacing: 3) {
            ForEach(0..<day.total, id: \.self) { index in
                Capsule()
                    .fill(Color.white.opacity(index < day.done ? 1 : 0.35))
                    .frame(width: 18, height: 5)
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
    /// A weekly Premium set has opened, so the row can name the one thing
    /// a free daily player doesn't already have: new puzzles every week.
    /// Until the first set opens (2027-01-06) it keeps the catalogue line.
    var hasLiveWeekly = false
    /// Opens the paywall under this row's source. HomeView presents it, so
    /// the sheet outlives the row a purchase removes.
    let onOpen: (PaywallSource) -> Void

    /// Read here rather than passed in: the row names the trial only when
    /// the product actually carries one.
    @Environment(StoreService.self) private var store

    // One wording for everyone since 2026-12-29. At a week's streak it read
    // "Keep your 12-day run safe" (`streak_card`), until the streak left Today.

    /// The trial in the title since 2026-12-29, where it was the second half
    /// of a grey line under the word "Premium": 5 of 146 people opened it.
    /// Never "Unlock": the row opens the paywall, it doesn't buy anything.
    private var title: String {
        guard let yearly = store.yearly, let offer = store.introOffer(for: yearly) else { return "Premium" }
        return "Premium, free for \(offer.duration)"
    }

    private var subtitle: String {
        hasLiveWeekly ? "3 new puzzles every week" : "Every pack and past puzzle"
    }

    var body: some View {
        Button {
            onOpen(.homeCard)
        } label: {
            CoverRow(symbol: "crown.fill", tint: Theme.badgeRim, title: title, subtitle: subtitle)
                .cardRowPadding()
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(title). \(subtitle)")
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
    var packID: String?
    var questID: String?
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
    /// The Daily needs Premium — see `DailyLimit`.
    let dailyLocked: Bool
    /// "3 free Dailies left".
    let dailyNotice: String?

    /// Nil when the day is short a puzzle and there is no pair to finish, or
    /// half of the pair isn't the player's to open.
    var dayProgress: DayProgress? {
        guard daily != nil, mini != nil, !dailyLocked else { return nil }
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
            daily.map {
                CompanionPuzzle(puzzle: $0, billing: .daily, presentation: dailyPresentation,
                                isLocked: dailyLocked, limitNotice: dailyNotice)
            }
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

    var spoken: String {
        isComplete ? "Daily and Mini done today." : "Daily and Mini: \(done) of \(total) done today."
    }
}

/// One of the day's puzzles, as the hero or a row under it shows it.
private struct CompanionPuzzle: Identifiable {
    let puzzle: Puzzle
    let billing: PuzzleBilling
    let presentation: DailyPresentation
    var isLocked = false
    var limitNotice: String? = nil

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
    let board: [String]
    let hasWeekly: Bool

    /// What they are rather than their three names, which ran to two lines:
    /// one long sitting and two short ones.
    private var detail: String {
        hasWeekly && names.count == 3 ? "The weekly and two short ones" : names.joined(separator: ", ")
    }

    var body: some View {
        NavigationLink(value: MoreGamesRoute()) {
            GameRow(title: "\(names.count) more games", detail: detail, board: board, trailing: .page)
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
            CardStack {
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
    /// Opens the offer, for a Daily that needs Premium.
    var onLocked: () -> Void = {}

    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar

    private var puzzle: Puzzle { row.puzzle }
    private var billing: PuzzleBilling { row.billing }
    private var presentation: DailyPresentation { row.presentation }

    var body: some View {
        Group {
            if row.isLocked {
                Button(action: onLocked) {
                    GameRow(title: billing.shortName, note: "Premium", detail: puzzle.title, board: puzzle.grid,
                            trailing: .locked)
                }
                .accessibilityHint("Opens Premium plans")
                .accessibilityIdentifier("dailyLimitRow")
            } else {
                NavigationLink(value: puzzle) {
                    GameRow(title: billing.shortName, note: note, detail: puzzle.title, board: puzzle.grid, trailing: trailing)
                        .puzzleZoomSource(puzzle.id, cornerRadius: Theme.cornerRadius)
                }
            }
        }
        .buttonStyle(PressableCardStyle())
        // Ignoring the children drops the link's button trait with them.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
    }

    /// Beside the name: what the button and the check don't say.
    private var note: String? {
        switch presentation {
        case .solvedToday, .play(.inProgress): nil
        case .playedBefore: state
        case .play: row.limitNotice ?? state
        }
    }

    private var trailing: GameRow.Trailing {
        switch presentation {
        case .solvedToday: .done(state)
        case .play(.inProgress): .play("Continue")
        case .playedBefore, .play: .play("Play")
        }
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
        if row.isLocked { return "\(billing.spoken). \(puzzle.title). Premium." }
        switch presentation {
        case .solvedToday, .playedBefore, .play(.inProgress):
            return "\(billing.spoken). \(puzzle.title). \(state)."
        case .play:
            return "\(billing.spoken). \(puzzle.title). \(billing.blurb(puzzle, weekday: calendar.component(.weekday, from: today)))."
        }
    }
}

