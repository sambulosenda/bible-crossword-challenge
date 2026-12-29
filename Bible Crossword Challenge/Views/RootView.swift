//
//  RootView.swift
//  Bible Crossword Challenge
//
//  Ensures a single local profile exists, normalises the streak on launch, and
//  hosts the main tab navigation.
//

import SwiftUI
import SwiftData
import os

/// The main tab bar's selectable tabs. `read` took the slot Achievements
/// held until 2.8 — the trophy list now lives inside Profile (and behind
/// Today's next-achievement card), and the scripture surfaces got the tab.
enum RootTab: Hashable {
    case today, puzzles, profile
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.analytics) private var analytics
    @Environment(\.notifications) private var notifications
    @Environment(\.gameCenter) private var gameCenter
    @Environment(\.readerRouter) private var readerRouter
    @Environment(\.memoryVerses) private var memoryVerses
    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.challengeService) private var challengeService
    @Environment(\.familyBoard) private var familyBoard
    @Environment(\.scenePhase) private var scenePhase
    @Environment(StoreService.self) private var store
    /// The day Premium's weekly freeze was last added, as a reference-date
    /// interval; 0 for never. Per device rather than on the synced profile:
    /// a new profile field needs a CloudKit schema deploy, and the cap of
    /// three bounds what two devices can add between them.
    @AppStorage("premiumFreezeRefillDay") private var premiumFreezeRefillDay = 0.0
    @State private var selectedTab: RootTab = .today
    /// Re-taps of a tab already showing its root: each bump scrolls that
    /// tab's cards to the top (see `CardColumns`).
    @State private var todayRetaps = 0
    @State private var puzzlesRetaps = 0
    /// Settings, presented over whichever tab is showing: Profile's gear opens
    /// it, and so does ⌘, on a hardware keyboard.
    @State private var showSettings = false
    /// A puzzle a challenge or family board asked for before onboarding
    /// finished — opened once the player is set up (see the onboarding-finish
    /// closure). The payload is already stored by its own service; all that's
    /// deferred is the navigation.
    @State private var pendingNavPuzzleID: String?
    /// Whether the clipboard looked like it held a web URL when this
    /// not-yet-onboarded install launched. Decided prompt-free up front so the
    /// one read that shows a banner happens only at the end of onboarding, and
    /// only when there's something worth reading — see `DeferredChallenge`.
    @State private var pasteboardMayHoldChallenge = false
    /// A challenge link from a newer app version or for an unknown puzzle.
    @State private var showChallengeUpdateAlert = false
    /// Navigation stack for the Today tab. Held here so a widget deep-link can
    /// push the daily puzzle onto it. Type-erased so the Today feed can push both
    /// puzzles and pack details.
    @State private var todayPath = NavigationPath()
    /// How long the onboarding hand-off waits for the tabs to settle before
    /// pushing the first puzzle — past the swap's default animation. See
    /// `openFirstPuzzle`.
    private static let handoffDelay: Duration = .milliseconds(500)
    /// The puzzle named on the title card now over the tabs, while they settle
    /// and it is pushed under it — see `FirstPuzzleIntro`.
    @State private var firstPuzzleIntro: Puzzle?
    /// The reminder and Premium pages a new player is still owed, and the run
    /// of them now over the tabs — see `FirstRunAsks`.
    @AppStorage(FirstRunAsks.pendingKey) private var firstRunPending = false
    @State private var firstRunPlan: FirstRunAsks.Plan?
    /// Navigation stack for the Puzzles tab, held here for the same reason as
    /// `todayPath`: a season-opening notification deep-links into a pack.
    @State private var puzzlesPath = NavigationPath()
    // Sorted so `first` is the oldest profile — the survivor SyncMerge keeps
    // when CloudKit sync delivers a duplicate from another device.
    @Query(sort: \PlayerProfile.createdAt) private var profiles: [PlayerProfile]
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @AppStorage("remindersEnabled") private var remindersEnabled = false
    @AppStorage("reminderMinutes") private var reminderMinutes = ReminderTime.defaultMinutes
    @AppStorage("packNewsEnabled") private var packNewsEnabled = false
    @AppStorage("reminderAskLastDay") private var reminderAskLastDay = 0.0
    /// Set the first time the day-2 reminder prompt is shown, whatever the
    /// answer. One second ask is a nudge; a recurring one is nagging.
    /// Start-of-day stamp of the last reminder ask on any surface (this sheet,
    /// completion card, streak card) — the shared one-ask-per-day budget.
    /// Set by SettingsView when it hands the player to the Settings app to allow
    /// notifications; cleared here once they come back with an answer.
    @AppStorage("pendingReminderOptIn") private var pendingReminderOptIn = false
    /// The streak length lost on a launch where it broke, or 0 for none —
    /// what Today's comeback card is keyed on. `UserDefaults` rather than a
    /// field on `PlayerProfile`: it's a transient piece of UI state, and a new
    /// synced field would mean a CloudKit schema deploy before this could ship.
    @AppStorage("pendingStreakBreak") private var pendingStreakBreak = 0

    var body: some View {
        Group {
            if let profile = profiles.first {
                if !hasOnboarded {
                    OnboardingView {
                        context.saveLogged("onboarding finish")
                        firstRunPending = true
                        // A challenge or board link that arrived mid-onboarding
                        // was stashed; now that the tabs exist, jump into it.
                        if let id = pendingNavPuzzleID {
                            withAnimation { hasOnboarded = true }
                            pendingNavPuzzleID = nil
                            openPuzzle(id: id)
                        } else if pasteboardMayHoldChallenge {
                            // The challenge that prompted this install, carried
                            // across the App Store on the clipboard by the web
                            // landing page. Reading it asks iOS's paste
                            // permission, and the answer arrives asynchronously
                            // — "Don't Allow", or anything that isn't a
                            // challenge link, is simply the Mini path.
                            withAnimation { hasOnboarded = true }
                            pasteboardMayHoldChallenge = false
                            Task {
                                if let url = await DeferredChallenge.claimPastedLink() {
                                    handleDeepLink(url, via: "pasteboard")
                                } else {
                                    openFirstPuzzle()
                                }
                            }
                        } else {
                            openFirstPuzzle()
                        }
                    }
                } else {
                    mainTabs(profile)
                }
            } else {
                ProgressView()
            }
        }
        .overlay {
            if let puzzle = firstPuzzleIntro {
                FirstPuzzleIntro(puzzle: puzzle)
                    .transition(.opacity)
            }
        }
        .task {
            // A launch that starts on the tabs. One that starts in onboarding
            // may finish it while this task is still running.
            let openedOnTabs = hasOnboarded
            // Early, so the Premium offer's rating line is ready by the time
            // a new player reaches it (cached for a day after the first fetch).
            Task { await AppStoreRating.shared.refreshIfStale() }
            mergeSyncDuplicates()
            let profile = ensureProfile()
            #if DEBUG
            // Screenshot helper, same family as -uiFillSolved / -uiAutoSolve in
            // CrosswordGameView. Runs before normalize, which is then a no-op
            // because the seed dates the last solve to today.
            if ProcessInfo.processInfo.arguments.contains("-uiSeedShowcase") {
                seedShowcase(profile)
            }
            if ProcessInfo.processInfo.arguments.contains("-uiSeedStreakBreak") {
                seedStreakBreak(profile)
            }
            if ProcessInfo.processInfo.arguments.contains("-uiSeedRotationRepeat") {
                seedRotationRepeat()
            }
            // `-uiSeedJourney beginnings 2`: the first 2 steps solved, the rest
            // not, so the path reads in order.
            let args = ProcessInfo.processInfo.arguments
            if let flag = args.firstIndex(of: "-uiSeedJourney"), flag + 2 < args.count,
               let done = Int(args[flag + 2]) {
                seedJourney(id: args[flag + 1], done: done)
            }
            #endif
            normalizeStreak(profile)
            reconcilePackCompletions(profile)
            // Seed the auto-check default once, here, so the game and the
            // Settings toggle agree whichever is seen first.
            GameViewModel.seedAutoCheckIfNeeded(totalCompleted: profile.totalPuzzlesCompleted)
            context.saveLogged("launch normalise")
            WidgetBridge.publish(profile, context: context)
            logWidgetClueEvents()
            gameCenter.authenticate()
            analytics.log(.appOpen)
            await notifications.reschedule(
                for: profile, enabled: remindersEnabled,
                minutes: reminderMinutes, packNews: packNewsEnabled
            )
            // Read before any ask surface decides: the asks only make sense
            // while the system prompt is still unspent.
            await notifications.refreshStatus()
            // A cold launch from a notification tap sets `pendingURL` before
            // this view exists, so the change never lands on `onChange` —
            // whatever is already waiting has to be drained by hand.
            drainPendingNotificationURL()
            // A player who closed the app before the first-run asks. After
            // the splash, which a cover would otherwise slide in over.
            if openedOnTabs { showFirstRunAsks(after: .milliseconds(1500)) }
        }
        // Back on Today with the asks still owed: the first puzzle was left
        // unsolved, or its results were closed by a link to somewhere else.
        // Past the pop, and past the results cover on its way down.
        .onChange(of: isAtTodayRoot) { _, atRoot in
            if atRoot { showFirstRunAsks(after: .milliseconds(700)) }
        }
        .onChange(of: scenePhase) { _, phase in
            // Going to the background ends the sitting: the per-session ask
            // flag exists to stop two asks in one sitting, and with iOS
            // keeping the process suspended for days, a flag that only resets
            // on relaunch was blocking every re-ask a returning player was
            // otherwise due.
            if phase == .background { ReminderAskSession.asked = false }
            #if DEBUG
            if phase == .background { seedMissedDayOnResumeIfAsked() }
            #endif
            // Returning to the foreground may cross midnight or land after a solve
            // elsewhere — recompute streak-aware copy from the latest state.
            guard phase == .active, let profile = profiles.first else { return }
            mergeSyncDuplicates()
            // The launch pass again: iOS keeps the process suspended for
            // days, and a resume that skipped it let the next solve reset
            // the streak to 1 through `registerCompletion` without spending
            // the freeze that should have bridged the missed day — and left
            // Today, the widget and the reminders on the stale streak.
            normalizeStreak(profile)
            reconcilePackCompletions(profile)
            context.saveLogged("resume normalise")
            WidgetBridge.publish(profile, context: context)
            logWidgetClueEvents()
            Task {
                // Unconditionally, and before anything reads it. Notification
                // permission is the one setting that can change while the app
                // is in the background, and `reschedule` only refreshes once
                // something is switched on — so a player who allowed
                // notifications in Settings came back to a cached `.denied`,
                // and the reminder toggle sent them straight back to Settings.
                await notifications.refreshStatus()
                completePendingReminderOptIn()
                await notifications.reschedule(
                    for: profile, enabled: remindersEnabled,
                    minutes: reminderMinutes, packNews: packNewsEnabled
                )
            }
        }
        .onOpenURL { url in
            handleDeepLink(url)
        }
        // The entitlement resolving after launch, or a purchase just made:
        // the first weekly freeze arrives with Premium, not a launch later.
        .onChange(of: store.isPremium) { _, premium in
            guard let profile = profiles.first else { return }
            // Either way: the widget offers the Mini while the Daily is
            // Premium's (`DailyLimit`).
            defer { WidgetBridge.publish(profile, context: context) }
            guard premium else { return }
            let before = profile.streakFreezes
            refillPremiumFreeze(profile)
            guard profile.streakFreezes != before else { return }
            context.saveLogged("premium freeze")
        }
        .task {
            // Fresh installs only. The classification is prompt-free; the
            // clipboard itself is read once, at the end of onboarding.
            guard !hasOnboarded else { return }
            pasteboardMayHoldChallenge = await DeferredChallenge.pasteboardLooksLikeLink()
        }
        // A tapped notification arrives through the notification-centre
        // delegate rather than `onOpenURL`, so it's handed here as a URL and
        // routed by the same code — one definition of where a link goes.
        .onChange(of: notifications.pendingURL) { _, _ in
            drainPendingNotificationURL()
        }
        // Universal links (https://biblecrosswordchallenge.com/challenge/…)
        // arrive as a web-browsing activity rather than through onOpenURL.
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL { handleDeepLink(url) }
        }
        .alert("Update Needed", isPresented: $showChallengeUpdateAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("This challenge was made with a newer version of the app. Update to play it.")
        }
    }

    /// Finishes an opt-in that was interrupted by a trip to Settings.
    ///
    /// The player asked for a reminder, the switch went back off because
    /// permission was missing, and they were handed to Settings. If they come
    /// back having allowed notifications, honouring what they already asked for
    /// is the whole point of sending them; making them flip the switch a second
    /// time reads as the app having ignored them.
    private func completePendingReminderOptIn() {
        guard pendingReminderOptIn else { return }
        if notifications.canDeliver {
            pendingReminderOptIn = false
            remindersEnabled = true
            analytics.log(.reminderSettingChanged(enabled: true))
        } else if notifications.authorizationStatus == .denied {
            // They looked at Settings and left notifications off. That's an
            // answer; stop waiting for one.
            pendingReminderOptIn = false
        }
        // Otherwise still undetermined — Settings may not have been opened yet.
    }

    // The day-2 reminder sheet no longer opens here. It moved to the
    // completion screen of a return-day solve (`CompletionView`), where the
    // habit it asks about has just been demonstrated — see
    // `ReminderAsk.Surface.returnDaySheet`.

    /// Routes whatever a notification tap left behind, exactly once.
    private func drainPendingNotificationURL() {
        guard let url = notifications.pendingURL else { return }
        notifications.pendingURL = nil
        handleDeepLink(url)
    }

    /// The Clue of the Day widget plays without the app, and the extension
    /// has no analytics SDK: it queues its events in the app group and they
    /// are logged here, at launch and on each return to the foreground.
    /// `Date()` rather than `\.today`: this runs from an event, not a body,
    /// and RootView is where `\.today` is provided, not read.
    private func logWidgetClueEvents() {
        for event in WidgetBridge.takeClueEvents(today: Date()) {
            analytics.log(event)
        }
    }

    /// Deep-link entry: friend challenges (`challenge`, on the custom scheme or
    /// the https universal link), widget taps (`play-daily`, see
    /// `StreakEntry.deepLinkURL`), and notification taps (`pack`, from a
    /// season opening).
    ///
    /// `via` is how a challenge got here — `link` for a tapped link,
    /// `pasteboard` for one carried across an App Store install (see
    /// `DeferredChallenge`) — and rides on `challenge_opened`.
    private func handleDeepLink(_ url: URL, via: String = "link") {
        // Friend challenge or family board. Matched on the whole URL, not the
        // scheme: the link the app actually shares is the https universal link,
        // and until 2026-09-07 it fell at a `scheme == "biblecrossword"` guard
        // here before the parser ever saw it. 23 challenges sent in the 60 days
        // to 2026-09-04, none opened — this line was why. Accept the payload
        // even before onboarding completes so an invite that prompts a fresh
        // install still lands afterwards.
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           ChallengeService.isChallengeLink(url, components: components) {
            // A family board rides the same path and is told apart by its query,
            // so it has to be offered the link first: to the one-to-one parser a
            // board reads as a version it doesn't understand.
            switch familyBoard.parse(url, title: { puzzleProvider.puzzle(id: $0)?.title }) {
            case .valid(let board):
                let merged = familyBoard.accept(board)
                analytics.log(.familyBoardOpened(puzzleID: merged.puzzleID, size: merged.standings.count))
                if hasOnboarded {
                    openPuzzle(id: merged.puzzleID)
                } else {
                    pendingNavPuzzleID = merged.puzzleID
                }
                return
            case .needsUpdate:
                showChallengeUpdateAlert = true
                return
            case .notABoard:
                break
            }

            switch challengeService.parse(url) {
            case .valid(let challenge):
                challengeService.accept(challenge)
                analytics.log(.challengeOpened(puzzleID: challenge.puzzleID, via: via))
                if hasOnboarded {
                    openPuzzle(id: challenge.puzzleID)
                } else {
                    pendingNavPuzzleID = challenge.puzzleID
                }
            case .needsUpdate:
                showChallengeUpdateAlert = true
            case .notAChallenge:
                break
            }
            return
        }

        // Everything below is the app's own scheme.
        guard url.scheme == "biblecrossword" else { return }

        // Widget targets require a set-up player.
        guard hasOnboarded else { return }

        // A specific puzzle (`biblecrossword://puzzle?id=…`) — used by the
        // completion screen's "next in pack" to jump straight into play.
        if url.host() == "puzzle",
           let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
               .queryItems?.first(where: { $0.name == "id" })?.value,
           let puzzle = puzzleProvider.puzzle(id: id) {
            // The scheme is public: anyone can type a pack exclusive's id
            // into Safari. Every caller in the app checks first, so this is
            // the same rule again, not a new one. A locked pack puzzle opens
            // its pack, where the offer is.
            guard canOpenFromLink(puzzle) else {
                // A weekly set not yet open stays closed: no page either.
                if let pack = puzzleProvider.pack(forPuzzle: puzzle.id), pack.isAvailable() {
                    selectedTab = .puzzles
                    puzzlesPath = NavigationPath([PackRoute(pack: pack, source: .link)])
                }
                return
            }
            selectedTab = .today
            todayPath = NavigationPath([puzzle])
            return
        }

        // A memory verse (`biblecrossword://memory?ref=…&src=…`) — the
        // completion screen's "Try it from memory". A link rather than a
        // direct path write for the reason the chain above is one: the cover
        // is coming down and the grid popping in the same beat, and a path
        // replaced inside that beat pushed a practice screen that rendered
        // blank. The URL lands a turn later, once the stack has settled.
        // Only a verse already on the shelf: the link doesn't add.
        if url.host() == "memory",
           let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           let key = items.first(where: { $0.name == "ref" })?.value,
           memoryVerses.entry(for: key) != nil {
            let source = items.first(where: { $0.name == "src" })?.value ?? "link"
            selectedTab = .today
            todayPath = NavigationPath([MemoryPracticeRoute(referenceKey: key, source: source)])
            return
        }

        // A collection (`biblecrossword://pack?id=…`) — the season-opening
        // notification's target. Gated on the pack being in season, since a
        // notification can outlive its window (scheduled, then opened days
        // later) and the pack it names would be nowhere else in the app.
        if url.host() == "pack",
           let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
               .queryItems?.first(where: { $0.name == "id" })?.value,
           let pack = puzzleProvider.pack(id: id), pack.isAvailable() {
            selectedTab = .puzzles
            puzzlesPath = NavigationPath([PackRoute(pack: pack, source: .notification)])
            return
        }

        // Widget taps carry `src=widget` so their opens are attributable —
        // the same hosts are reachable from notification taps, and a
        // destination funnel that mixes the two channels reads as neither.
        // `w` names which widget it was (see `StreakEntry.deepLinkURL`).
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let fromWidget = query.contains { $0.name == "src" && $0.value == "widget" }
        let widget = query.first { $0.name == "w" }?.value ?? "unknown"

        selectedTab = .today
        // A Daily behind Premium for this player: straight into the Mini, or
        // Today when that is done too. No offer in the way of a reminder.
        let locked = url.host() == "play-daily" ? lockedDaily() : nil
        if url.host() == "play-daily", locked == nil, let daily = puzzleProvider.dailyPuzzle() {
            todayPath = NavigationPath([daily])
            if fromWidget { analytics.log(.widgetOpened(destination: "daily", widget: widget)) }
        } else if url.host() == "play-mini" || locked?.miniIsOpen == true, let mini = puzzleProvider.dailyMini() {
            // The widget offers the Mini once the daily is done. A missing
            // mini pool falls through to Home rather than a dead tap.
            todayPath = NavigationPath([mini])
            if fromWidget { analytics.log(.widgetOpened(destination: "mini", widget: widget)) }
        } else {
            todayPath = NavigationPath()
            if fromWidget { analytics.log(.widgetOpened(destination: "today", widget: widget)) }
        }
    }

    /// Nil while today's Daily is the player's to open. Otherwise whether the
    /// Mini is still there to play in its place.
    private func lockedDaily() -> (miniIsOpen: Bool, daily: Puzzle)? {
        guard DailyLimitInstall.applies, let daily = puzzleProvider.dailyPuzzle() else { return nil }
        let byID = ((try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []).byPuzzleID
        guard DailyLimit.current(provider: puzzleProvider, recordsByID: byID).locks(
            daily, hasProgress: byID[daily.id] != nil,
            isPremium: store.isPremium || StoreService.lastKnownPremium,
            challengedIDs: challengeService.pendingPuzzleIDs
        ) else { return nil }
        let mini = puzzleProvider.dailyMini()
        return (mini.map { !DailyPresentation.of(record: byID[$0.id], on: Date()).isSolvedToday } ?? false, daily)
    }

    private var isAtTodayRoot: Bool {
        selectedTab == .today && todayPath.isEmpty && readerRouter.target == nil && !showSettings
    }

    /// The asks over Today, for a player who didn't meet them on the
    /// completion screen. The delay is for whatever is still closing; if the
    /// player has gone somewhere by the end of it, they keep until next time.
    private func showFirstRunAsks(after delay: Duration) {
        guard firstRunPending else { return }
        Task {
            try? await Task.sleep(for: delay)
            guard hasOnboarded, firstRunPending, firstRunPlan == nil, isAtTodayRoot,
                  let profile = profiles.first else { return }
            firstRunPlan = FirstRunAsks.plan(
                isPremium: store.isPremium || StoreService.lastKnownPremium,
                reminderDue: ReminderAsk.decide(.onboarding, ReminderAsk.State(
                    remindersEnabled: remindersEnabled,
                    permissionUndetermined: notifications.authorizationStatus == .notDetermined,
                    totalCompleted: profile.totalPuzzlesCompleted,
                    completionAsksShown: 0,
                    lastAskDay: reminderAskLastDay == 0 ? nil : Date(timeIntervalSinceReferenceDate: reminderAskLastDay),
                    askedThisSession: ReminderAskSession.asked
                ))
            )
            if firstRunPlan == nil { firstRunPending = false }
        }
    }

    /// Push a linked-to puzzle onto the Today stack. Pushing the `Puzzle`
    /// directly plays it via `HomeView`'s destination — bypassing the Archive
    /// gate, so a free player can always take a friend's single challenge or
    /// join the family's board.
    /// Where a new player lands when onboarding ends with nothing more
    /// specific to open: straight into the Mini rather than onto Today.
    ///
    /// Straight into the Mini rather than onto Today.
    ///
    /// Finishing one puzzle on day one is what predicts
    /// coming back — 61% next-day return against 21% —
    /// and the Mini is finished by two thirds of the
    /// people who open it against fewer than half for the
    /// 15×15. This is the highest-intent moment the app
    /// gets, so it spends it on the puzzle most likely to
    /// be finished instead of a screen of choices.
    ///
    /// Not a trap: it pushes onto the Today stack, so the
    /// back button lands exactly where they'd have been.
    ///
    /// The first unfinished Your First Seven step, not today's Mini
    /// (2026-11): today's Mini is whichever one the rotation serves, and new
    /// players finished as few as 25–29% of the knowledge-heavy ones
    /// (HAMAN, VEIL, CEDAR) against 75–100% of the path's easy Gospel steps.
    /// Pushed as a `BeginnerPuzzleRoute` so the path's beginner pacing and
    /// completion flow apply. Today's Mini only if the path is missing or
    /// already done (a reinstall whose records synced back).
    ///
    /// Pushed a beat after the tabs arrive, not in the same transaction
    /// (2026-11): 13 new players in 45 days lost this screen 0.3–1.9 s after
    /// onboarding ended, and 11 of the 13 never finished a puzzle. Pushed
    /// inside the animated swap from onboarding, the stack could drop it (the
    /// memory link in `handleDeepLink` met the same beat). Not if anything
    /// else was pushed in the meantime. `FirstPuzzleIntro` covers the beat.
    private func openFirstPuzzle() {
        let records = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        if let step = BeginnerPath.next(provider: puzzleProvider, recordsByID: records.byPuzzleID) {
            // The card first, over the blue onboarding leaves, and only then
            // the tabs: building them holds the screen still for most of a
            // second, and a card put up with them was fading out by the time
            // it could be drawn.
            withAnimation(.easeOut(duration: 0.25)) { firstPuzzleIntro = step }
            Task {
                // Whatever happens below, the card can't be left up.
                defer { withAnimation(.easeOut(duration: 0.35)) { firstPuzzleIntro = nil } }
                // Until the card is fully in: the tabs stop it where it is.
                try? await Task.sleep(for: .milliseconds(400))
                hasOnboarded = true
                selectedTab = .today
                // A link opened during the card was put aside as if
                // onboarding were still up. It wins, as it does there.
                if let id = pendingNavPuzzleID {
                    pendingNavPuzzleID = nil
                    openPuzzle(id: id)
                    return
                }
                try? await Task.sleep(for: Self.handoffDelay)
                guard todayPath.isEmpty, selectedTab == .today else { return }
                // No slide: it runs under the card, and the end of it showed
                // through as the card faded.
                var push = Transaction()
                push.disablesAnimations = true
                withTransaction(push) {
                    todayPath = NavigationPath([BeginnerPuzzleRoute(puzzle: step, fromOnboarding: true)])
                }
                // Until the board is drawn. The starter word waits 900 ms
                // from here, so it isn't missed.
                try? await Task.sleep(for: .milliseconds(450))
            }
            return
        }
        withAnimation { hasOnboarded = true }
        guard let mini = puzzleProvider.dailyMini() else { return }
        openPuzzle(id: mini.id)
    }

    private func openPuzzle(id: String) {
        guard let puzzle = puzzleProvider.puzzle(id: id) else { return }
        selectedTab = .today
        todayPath = NavigationPath([puzzle])
    }

    /// Credits any fully-solved packs and Journeys not yet on the profile —
    /// solves that predate `completedPackIDs`/`completedQuestIDs`, or that
    /// finished one on another device.
    private func reconcilePackCompletions(_ profile: PlayerProfile) {
        guard !puzzleProvider.packs.isEmpty || !puzzleProvider.quests.isEmpty else { return }
        do {
            let records = try context.fetch(FetchDescriptor<PuzzleRecord>())
            let solvedIDs = Set(records.filter(\.isCompleted).map(\.puzzleID))
            PackCompletion.record(packs: puzzleProvider.packs, profile: profile) {
                solvedIDs.contains($0)
            }
            QuestCompletion.record(quests: puzzleProvider.quests, profile: profile) {
                solvedIDs.contains($0)
            }
        } catch {
            Log.persistence.error("Pack reconciliation fetch failed: \(error, privacy: .public)")
        }
    }

    /// CloudKit sync can land duplicate profiles/records created on another
    /// device before the two stores first converged — collapse them.
    private func mergeSyncDuplicates() {
        if profiles.count > 1 {
            SyncMerge.mergeProfiles(profiles, context: context)
        }
        SyncMerge.mergeDuplicateRecords(in: context)
        context.saveLogged("sync merge")
    }

    private func mainTabs(_ profile: PlayerProfile) -> some View {
        @Bindable var router = readerRouter
        // A re-tap sets the selection to the tab it already holds. With the
        // tab's stack at its root, that's the ask to go back to the top.
        let selection = Binding<RootTab>(
            get: { selectedTab },
            set: { tab in
                if tab == selectedTab {
                    switch tab {
                    case .today where todayPath.isEmpty: todayRetaps += 1
                    case .puzzles where puzzlesPath.isEmpty: puzzlesRetaps += 1
                    default: break
                    }
                }
                selectedTab = tab
            }
        )
        return TabView(selection: selection) {
            Tab("Today", systemImage: "calendar", value: RootTab.today) {
                // "Packs ›" asks for the shelf, not whichever pack the tab
                // was last left open on.
                HomeView(profile: profile, path: $todayPath) {
                    puzzlesPath = NavigationPath()
                    selectedTab = .puzzles
                }
                .environment(\.scrollToTopSignal, todayRetaps)
            }
            // Packs and Library as one tab since 2026-11-03: both were ways
            // into the same puzzles. The shelves lead; "All Puzzles" pushes
            // the searchable list that was the Library tab.
            Tab("Puzzles", systemImage: "square.grid.3x3", value: RootTab.puzzles) {
                PacksView(profile: profile, path: $puzzlesPath)
                    .environment(\.scrollToTopSignal, puzzlesRetaps)
            }
            // No Verses tab since 2026-10-13: it's pushed from Profile's
            // "Your Bible" row. About 1 in 20 actives used it in a
            // week; memory verses, its lead, were reached mostly from Today.
            // The HIG's standard symbol for Account, User and Profile.
            Tab("Profile", systemImage: "person.crop.circle", value: RootTab.profile) {
                ProfileView(profile: profile) { showSettings = true }
            }
        }
        // Hardware keyboard on iPad: ⌘, is where people reach for an app's
        // settings. It opens them over whatever tab is showing, the way it
        // does in a Mac app, rather than switching to Profile first. A
        // zero-opacity button rather than a Scene `.commands` block — the
        // sheet is this view's state, and lifting it into the App to register
        // one shortcut would be the larger change. `.opacity(0)` rather than
        // `.hidden()`, which would take the button out of the hierarchy and
        // the shortcut with it.
        .background {
            // Zero-sized as well as transparent: `.accessibilityHidden` alone
            // left a 63×20pt "Settings" button mid-screen in the accessibility
            // tree on every tab, where VoiceOver could land on it.
            Button("Settings") { showSettings = true }
                .keyboardShortcut(",", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .clipped()
                .accessibilityHidden(true)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(profile: profile)
        }
        // A verse reference tapped anywhere sets the router target and the
        // reader is presented modally over the current tab; the Read tab hosts
        // the same reader for browsing.
        .fullScreenCover(item: $router.target) { target in
            ReaderModal(target: target)
        }
        .fullScreenCover(item: $firstRunPlan) { plan in
            // A stack for its bar, as the completion screen gives it.
            NavigationStack {
                FirstRunAsksView(profile: profile, pages: plan.pages) { firstRunPlan = nil }
            }
        }
        // One day for every tab — see `TodayClock`.
        .tracksToday()
    }

    /// Whether a `biblecrossword://puzzle` link may open `puzzle`: the
    /// Library's rule (`PuzzleAccess`) or its pack's (`PuzzlePack.canPlay`,
    /// which covers free packs and a locked pack's free sample). Premium
    /// from the last known state too: a cold launch from a link lands before
    /// RevenueCat answers.
    private func canOpenFromLink(_ puzzle: Puzzle) -> Bool {
        let premium = store.isPremium || StoreService.lastKnownPremium
        if let pack = puzzleProvider.pack(forPuzzle: puzzle.id) {
            // The weekly sets ship in the bundle ahead of their day; a link
            // can't open one early, Premium or not.
            guard pack.isAvailable() else { return false }
            if pack.canPlay(puzzle.id, isPremium: premium) { return true }
        }
        let byID = ((try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []).byPuzzleID
        return PuzzleAccess(
            provider: puzzleProvider, challengedIDs: challengeService.pendingPuzzleIDs,
            dailyLimit: .current(provider: puzzleProvider, recordsByID: byID)
        ).canPlay(puzzle, isPremium: premium, hasProgress: byID[puzzle.id] != nil)
    }

    /// The streak pass, on launch and on every return to the foreground.
    ///
    /// A break is announced once, by the pass that causes it — see
    /// `Streaks.Outcome` — so running it on each resume can't re-announce
    /// one. A freeze save needs nothing here: the streak survived.
    /// The Premium top-up
    /// goes first, so a top-up that is due covers a missed day.
    private func normalizeStreak(_ profile: PlayerProfile) {
        let premium = store.isPremium || StoreService.lastKnownPremium
        if premium { refillPremiumFreeze(profile) }
        switch Streaks.normalize(profile) {
        case .broken(let previous):
            pendingStreakBreak = previous
            analytics.log(.streakBroken(previousLength: previous))
        case .freezeSaved:
            analytics.log(.streakFreezeUsed(
                streak: profile.currentStreak,
                freezesLeft: profile.streakFreezes,
                premium: premium
            ))
        case .unchanged:
            break
        }
    }

    /// Premium's weekly freeze, when a week has passed since the last one.
    private func refillPremiumFreeze(_ profile: PlayerProfile) {
        let last = premiumFreezeRefillDay == 0
            ? nil : Date(timeIntervalSinceReferenceDate: premiumFreezeRefillDay)
        guard Streaks.refillPremiumFreeze(profile, lastRefill: last) else { return }
        premiumFreezeRefillDay = Calendar.current.startOfDay(for: Date()).timeIntervalSinceReferenceDate
    }

    private func ensureProfile() -> PlayerProfile {
        if let existing = profiles.first { return existing }
        let profile = PlayerProfile()
        context.insert(profile)
        context.saveLogged("create profile")
        return profile
    }

    #if DEBUG
    /// Development-only: fill a fresh install with the history of someone who
    /// has been playing for a few weeks, so App Store captures don't advertise
    /// an abandoned app. A real first launch shows `0 day streak`, `0/5` on
    /// every pack and `0/5` on the next achievement, which reads as "nobody
    /// uses this" in a screenshot — the numbers below are ordinary for a
    /// returning player, not a flex.
    ///
    /// Idempotent: keyed off `totalPuzzlesCompleted`, so relaunching with the
    /// flag doesn't stack records. Wipe the app to reseed from scratch.
    /// Dates a long streak into the past so the next `Streaks.normalize` breaks
    /// it, which is the only way to reach the comeback card without waiting two
    /// real days. Runs before normalize, same as `-uiSeedShowcase`.
    private func seedStreakBreak(_ p: PlayerProfile) {
        let calendar = Calendar.current
        p.currentStreak = 14
        p.bestStreak = max(p.bestStreak, 14)
        p.streakFreezes = 0     // a freeze would bridge the gap instead
        p.lastCompletedDate = calendar.date(byAdding: .day, value: -4, to: Date())
        pendingStreakBreak = 0  // let normalize be the thing that reports it
    }

    /// `-uiSeedMissedDayOnResume`: on the first trip to the background, date
    /// a 5-day streak with one freeze to the day before yesterday — what a
    /// process suspended across a missed day comes back to. The resume pass
    /// should spend the freeze. Once per launch, so a second trip tests that
    /// the pass doesn't spend another.
    private func seedMissedDayOnResumeIfAsked() {
        guard ProcessInfo.processInfo.arguments.contains("-uiSeedMissedDayOnResume"),
              !Self.didSeedMissedDay, let p = profiles.first else { return }
        Self.didSeedMissedDay = true
        p.currentStreak = 5
        p.bestStreak = max(p.bestStreak, 5)
        p.streakFreezes = 1
        p.lastCompletedDate = Calendar.current.date(
            byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: Date())
        )
        context.saveLogged("seed missed day")
    }
    private static var didSeedMissedDay = false

    /// Marks today's daily and mini as solved on an earlier day — which is what
    /// the rotation wrap does to the whole cohort on 2026-09-21 and 2026-09-29.
    ///
    /// Same family as `-uiForceReminderPrompt`: the state is otherwise only
    /// reachable by moving the device clock two months forward, which makes the
    /// card that decides a streak one of the hardest in the app to look at.
    private func seedRotationRepeat() {
        let earlier = Calendar.current.date(byAdding: .day, value: -60, to: Date()) ?? Date()
        let existing = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        let byID = existing.byPuzzleID

        for puzzle in [puzzleProvider.dailyPuzzle(), puzzleProvider.dailyMini()].compactMap({ $0 }) {
            // Update in place when a record exists, so re-running the flag can't
            // leave two records for one puzzle.
            let record = byID[puzzle.id] ?? {
                let fresh = PuzzleRecord(puzzleID: puzzle.id)
                context.insert(fresh)
                return fresh
            }()
            record.isCompleted = true
            record.completedDate = earlier
            record.elapsedSeconds = 272
            record.updatedAt = earlier
        }
        context.saveLogged("seed rotation repeat")
    }

    private func seedJourney(id: String, done: Int) {
        guard let quest = puzzleProvider.quests.first(where: { $0.id == id }) else { return }
        let existing = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        let byID = existing.byPuzzleID
        let earlier = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        for (index, puzzleID) in quest.puzzleIDs.enumerated() {
            let record = byID[puzzleID] ?? {
                let fresh = PuzzleRecord(puzzleID: puzzleID)
                context.insert(fresh)
                return fresh
            }()
            let solved = index < done
            record.isCompleted = solved
            record.completedDate = solved ? earlier : nil
            record.elapsedSeconds = solved ? 300 + index * 41 : 0
            record.updatedAt = earlier
        }
        context.saveLogged("seed journey")
    }

    private func seedShowcase(_ p: PlayerProfile) {
        guard p.totalPuzzlesCompleted == 0 else { return }
        let calendar = Calendar.current
        let now = Date()

        // Joined well before the 21-day best streak, so day-one surfaces
        // (Profile's "Joined today", Today's badge gate) read as a regular's.
        p.createdAt = calendar.date(byAdding: .day, value: -40, to: now) ?? now
        p.currentStreak = 12
        p.bestStreak = 21
        p.totalPuzzlesCompleted = 47
        // Today, so `Streaks.normalize` treats the streak as current and the
        // weekday row marks today rather than resetting the whole thing to 0.
        // `-uiSeedNothingToday`: the same player before today's first solve,
        // so the newest solve is yesterday's.
        let newest = ProcessInfo.processInfo.arguments.contains("-uiSeedNothingToday") ? 1 : 0
        p.lastCompletedDate = calendar.date(byAdding: .day, value: -newest, to: now) ?? now
        p.bestSolveSeconds = 214
        p.noHintSolves = 9
        p.hardCompleted = 6
        p.streakFreezes = 2
        // Earned, not everything — a full trophy case leaves the Achievements
        // screen with nothing left to show as in-progress.
        p.unlockedAchievementIDs = ["bible-beginner", "disciple", "unaided", "quick-wit", "pathfinder"]
        p.completedPackIDs = ["first-steps"]

        // Back-dated records: the last 12 days for the streak's weekday row,
        // plus First Steps' own puzzles so that pack reads 5/5 and The Life of
        // David sits part-done at 2/4 — a finished pack and a live one.
        var ids = (1...12).map { String(format: "daily-%03d", $0) }
        ids += ["mini-001", "mini-003", "daily-014", "daily-004", "daily-013"]
        for (offset, id) in ids.enumerated() {
            let day = calendar.date(byAdding: .day, value: -(offset + newest), to: now) ?? now
            let record = PuzzleRecord(puzzleID: id)
            record.isCompleted = true
            record.completedDate = day
            record.elapsedSeconds = 230 + (offset * 17) % 400
            record.usedHint = offset % 3 == 0
            record.updatedAt = day
            context.insert(record)
        }
        context.saveLogged("seed showcase")
    }
    #endif
}
