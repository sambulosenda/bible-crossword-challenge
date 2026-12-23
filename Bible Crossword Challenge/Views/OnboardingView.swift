//
//  OnboardingView.swift
//  Bible Crossword Challenge
//
//  First-run experience. It opens on the first solve, under the welcome
//  headline (design canvas, 2026-10-25): a player is solving on screen one.
//  The welcome page that came before it went — finishing a puzzle on day 0 is
//  the strongest return signal the app has, and a page of brand ahead of it
//  was one more tap between a new player and the puzzle.
//
//    1  First solve two letters, then a verse — the whole product in ten seconds
//    3  Reminder    one nudge a day, asked while the solve is warm
//    4  Premium     the upsell, dismissible; the daily puzzle is always free
//
//  Page 2 was a celebration — "Well done." over two library counts — removed
//  2026-10-25: the solve page already celebrates (gold word, confetti, the
//  verse), it played the same confetti twice, and the counts were the
//  library's, not the player's. The tags keep their numbers so `step_index`
//  stays comparable across the change.
//
//  There is no name page any more (removed 2026-10-24). In the 60 days before,
//  13 of ~650 new players ever sent a challenge — the one feature a name is
//  for — while the page itself lost about 2% of the players who reached it.
//  The name is asked at first challenge instead (`CompletionView`'s name
//  prompt), the moment a player has a reason to give it; until then the
//  profile keeps the placeholder "Friend".
//
//  The reminder page sits between the solve and the offer (2026-10-25).
//  An earlier one asked before the app had proved anything — of 102 players
//  who answered it in the 30 days to 2026-08-24, 86 tapped "Not now" — and was
//  cut that day. Without it opt-ins fell from ~25% of installs to ~3%: the
//  later asks (`ReminderAsk`) reach far fewer players. It's back after the
//  first solve, the warmest moment the flow has. Decliners keep the later
//  paths.
//
//  Everything sits on the app's paper canvas with serif hero titles, so the
//  first screen a player sees is the same app as the hundredth.
//
//  Each page's content animates in (staggered fade + rise) when it becomes
//  active, and all motion respects the Reduce Motion accessibility setting.
//

import SwiftUI
import Lottie
import StoreKit

struct OnboardingView: View {
    @Bindable var profile: PlayerProfile
    var onFinish: () -> Void

    @Environment(StoreService.self) private var store
    @Environment(\.analytics) private var analytics
    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.today) private var today
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Hardware-keyboard focus for the first-solve page. The game screen takes
    /// typed letters (iPad, Bluetooth keyboards); the one puzzle a new player
    /// meets before it should too, or the first screen teaches that keys
    /// don't work here.
    @FocusState private var solveFocused: Bool
    /// Starts on the first solve: there is no page 0 any more. The tags keep
    /// their numbers so `step_index` in analytics stays comparable.
    @State private var page = 1
    @State private var didLogPaywallOpen = false
    @State private var didLogFirstSolve = false

    @Environment(\.notifications) private var notifications
    @AppStorage("remindersEnabled") private var remindersEnabled = false
    @AppStorage("reminderMinutes") private var reminderMinutes = ReminderTime.defaultMinutes
    @AppStorage("reminderAskLastDay") private var reminderAskLastDay = 0.0
    /// Whether this run shows the reminder page: only where iOS has never
    /// asked and reminders are off — a reinstall that already granted skips
    /// it. Decided once, on appear, so the pages can't change under a swipe.
    @State private var asksReminder = false
    @State private var didLogReminderAsk = false
    @State private var reminderWorking = false
    /// The three times on offer, fixed when the page is built.
    @State private var reminderChoices: [Int] = []
    /// The reminder page is too short for the Lock Screen's clock, so it
    /// shows the notification alone (iPhone SE).
    @State private var shortReminderPage = false

    // Dismissal telemetry for the offer page, mirroring `PaywallView`'s. Every
    // exit from onboarding goes through `finish()`, so that is where the event
    // fires; what's tracked here is when the page arrived and whether the buy
    // button was pressed. A quit-the-app exit emits nothing — the 34% who
    // leave that way stay visible only as an absent `onboarding_completed`.
    @State private var premiumArrivedAt: Date?
    @State private var didTapPremiumCTA = false
    /// The offer page's monthly (and lifetime) plans are showing.
    @State private var plansExpanded = false

    /// Which plan the premium page has selected. Lives here rather than in
    /// `PremiumOfferView` because the CTA that buys it is down in `controls`,
    /// outside the TabView the offer is a page of.
    @State private var selectedPlanID = StoreService.yearlyID

    // First-solve state.
    @State private var entries: [MiniPoint: Character] = [:]
    @State private var focus: MiniPoint? = MiniCrossword.firstSolveBlanks.first
    @State private var solved = false
    /// Whether the solve page is short: under `welcomeRoom` above the keys,
    /// measured while unsolved and kept once solved (the keys going changes
    /// the height, not the window). The welcome lines give way to the
    /// puzzle, and once solved the clue and spare gaps give way to the
    /// verse — see `firstSolvePage`.
    @State private var shortSolvePage = false
    /// The offer page's height above its purchase bar, which decides how tall
    /// its covers are; 0 until the page is laid out.
    @State private var offerRoom: CGFloat = 0
    @State private var wrongAttempts = 0
    /// The first letter has been filled in for a player who paused or guessed
    /// wrong. It stays put: Delete and a second wrong guess leave it.
    @State private var helped = false
    /// The offer is the last stop. Swiping back only reached a solved clue or
    /// an answered reminder, and left the offer without the ✕ (2026-12-06).
    /// `.scrollDisabled` doesn't stop a page TabView's swipe, so once the
    /// player has settled on the offer the earlier pages leave the TabView
    /// and there is nothing behind it to swipe to.
    @State private var offerLocked = false

    private let reminderPage = 3
    private let lastPage = 4

    /// The reminder page is for a player who solved the clue. One who skipped
    /// it has done nothing to be reminded of, and "Same time tomorrow?" then
    /// stood between them and the offer as a second ask with no first value
    /// (2026-11-11). Their ask is unspent, so the first completion's row
    /// makes it instead. Not a page of the TabView either until then, so a
    /// swipe can't reach it. Funnels: `reminder` now counts solvers only.
    private var showsReminderPage: Bool { asksReminder && solved }

    /// Analytics labels, indexed by page number. "welcome" is no longer
    /// logged (2026-10-25): funnels start at first_solve. Labels are stable
    /// across the name page's removal; `step_index` for celebration and
    /// premium dropped by one on 2026-10-24 and premium's rose by one again
    /// with the reminder page on 2026-10-25, so funnels should key on the name.
    /// "celebration" is no longer logged (page removed 2026-10-25).
    private let stepNames = ["welcome", "first_solve", "celebration", "reminder", "premium"]

    var body: some View {
        VStack(spacing: 0) {
            progressBar

            TabView(selection: $page) {
                if !offerLocked {
                    firstSolvePage.tag(1)
                }
                if showsReminderPage && !offerLocked {
                    reminderAskPage.tag(reminderPage)
                }
                premiumPage.tag(lastPage)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut, value: page)

            controls
        }
        .background(canvas)
        .sensoryFeedback(.selection, trigger: page)
        .sensoryFeedback(.success, trigger: solved)
        .onChange(of: solved) { _, isSolved in
            if isSolved { SoundEffects.shared.play(.puzzleComplete) }
        }
        .sensoryFeedback(.error, trigger: wrongAttempts)
        .onChange(of: page) { oldPage, newPage in
            // Logged on the way out of the solve page, not on solving, so a
            // skip is recorded too — the two outcomes are the comparison.
            // Before the step event, so the stream reads in the order it
            // happened rather than the order the handler is written.
            if oldPage == 1 && !didLogFirstSolve {
                didLogFirstSolve = true
                analytics.log(.onboardingFirstSolve(solved: solved, attempts: wrongAttempts, helped: helped))
            }
            logStep(newPage)
            if newPage == reminderPage && !didLogReminderAsk {
                didLogReminderAsk = true
                // Spends the day's ask, so the first puzzle's completion row
                // doesn't ask again in the same sitting.
                reminderAskLastDay = Calendar.current.startOfDay(for: Date()).timeIntervalSinceReferenceDate
                ReminderAskSession.asked = true
                analytics.log(.reminderAskShown(source: ReminderAsk.Surface.onboarding.rawValue))
            }
            // The premium page is a paywall view like any other — count it so
            // onboarding conversion can be compared against in-app sources.
            if newPage == lastPage && !didLogPaywallOpen {
                didLogPaywallOpen = true
                analytics.log(.paywallOpened(source: PaywallSource.onboarding.rawValue))
            }
            // First arrival only, like the open above: swiping back a page
            // and returning shouldn't reset the clock.
            if newPage == lastPage && premiumArrivedAt == nil {
                premiumArrivedAt = Date()
            }
            // After the slide in has finished: removing the pages mid-slide
            // would yank the page under the animation.
            if newPage == lastPage && !offerLocked {
                Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    if page == lastPage { offerLocked = true }
                }
            }
        }
        .onAppear {
            logStep(page)
        }
        // Restarts on every key, so the letter only lands on an untouched
        // clue. Not under VoiceOver, where ten seconds is still reading.
        .task(id: [page, entries.count]) {
            guard page == 1, !solved, !helped, entries.isEmpty, !voiceOverEnabled else { return }
            try? await Task.sleep(for: .seconds(Self.helpSeconds))
            guard !Task.isCancelled else { return }
            giveFirstLetter()
        }
        .task {
            // Warm the live App Store rating during page 1 so social proof is
            // already in memory before the player arrives at the offer page.
            async let ratingPrefetch: Void = AppStoreRating.shared.refreshIfStale()
            await notifications.refreshStatus()
            asksReminder = ReminderAsk.decide(.onboarding, ReminderAsk.State(
                remindersEnabled: remindersEnabled,
                permissionUndetermined: notifications.authorizationStatus == .notDetermined,
                totalCompleted: profile.totalPuzzlesCompleted,
                completionAsksShown: 0,
                lastAskDay: reminderAskLastDay == 0 ? nil : Date(timeIntervalSinceReferenceDate: reminderAskLastDay),
                askedThisSession: ReminderAskSession.asked
            ))
            await ratingPrefetch
        }
        .onChange(of: store.products.count) { _, _ in
            if selectedPlan == nil, let first = store.products.first {
                selectedPlanID = first.id
            }
        }
        .purchaseNoticeAlert(store)
    }

    /// Plain paper on every page. The offer had a warm gold wash until
    /// 2026-12-22; beside the covers' own colours it read as a stain.
    private var canvas: some View {
        Theme.background.ignoresSafeArea()
    }

    /// The bar over the pages: on the solve page, a quiet Skip on the
    /// trailing edge (2026-10-25) — it sat between the grid and the keys,
    /// where a thumb typing the answer could catch it. On the offer, the ✕
    /// and Restore of `offerBar`. Elsewhere nothing: one step needs no
    /// progress segments.
    private var progressBar: some View {
        let onOffer = page == lastPage
        return Group {
            if onOffer {
                offerBar
                    .transition(.opacity)
            } else {
                HStack {
                    Spacer(minLength: 0)
                    if page == 1 && !solved {
                        // Never trap a player on a puzzle; quiet, so it
                        // doesn't compete with the clue.
                        Button("Skip") { advance() }
                            .font(.body.weight(.semibold))
                            .tint(.secondary)
                            .frame(minHeight: 44)
                            .transition(.opacity)
                    }
                }
                .frame(height: 44)
            }
        }
        .padding(.horizontal, onOffer ? PaywallMetrics.margin : Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .animation(.spring(duration: 0.35), value: page)
        .animation(.easeInOut, value: solved)
        .accessibilityElement(children: .contain)
    }

    /// The offer page's bar, as the paywall sheet's: the ✕ on the leading
    /// edge, in glass, and nothing else. Restore is in the purchase bar's
    /// links (2026-12-22).
    ///
    /// The ✕ is the paywall escape every player scans for. After the
    /// 2026-08-11 price increase, with no visible one, a third of everyone
    /// who reached this page quit the app on the spot (34% of reachers left
    /// without ever playing, up from 6%). It exits to the free daily.
    private var offerBar: some View {
        HStack {
            Button {
                finish(exit: .close)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .offerBarGlass(in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close and continue with the free puzzle")

            Spacer(minLength: 0)
        }
        .foregroundStyle(.primary)
    }

    // MARK: - Pages

    private var firstSolvePage: some View {
        let active = page == 1
        let compactSolved = solved && shortSolvePage
        return pageFrame(spacing: Theme.Spacing.l, onVisibleHeight: { height in
            if !solved { shortSolvePage = height < Self.welcomeRoom }
        }) {
            // The welcome, on the page where the playing starts (2026-10-25):
            // what the app is, in a line, over the clue that shows it. It
            // folds away once the word is solved — the verse needs the room,
            // and by then the puzzle has said it better.
            if !solved && !shortSolvePage {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text("Bible Crossword")
                        .kicker()
                    Text("Know the Word,\none clue at a time.")
                        .font(.scripture(.largeTitle, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .entrance(active: active, delay: 0, reduceMotion: reduceMotion)
                .transition(.opacity)
            }

            // Two spacers to the one below the grid: the clue and grid sit in
            // the lower part of the space above the keypad, near the thumb
            // and the keys they answer to, instead of floating mid-screen
            // with a dead band under them.
            // One, not two, on a short page once solved: there the page was
            // overflowing, the spacers took no room, and the page's gap after
            // each was 24pt the verse needed. One still centres the word and
            // the verse with the one below them.
            if compactSolved {
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                Spacer(minLength: 0)
            }

            VStack(spacing: Theme.Spacing.xs) {
                // The puzzle's own clue line (`ClueBarView.labelTail`), so the
                // instruction reads the same on both screens. "Try it" told a
                // first-time player nothing about how.
                (Text("1 Down · ").foregroundStyle(.secondary) + clueInstruction)
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
                // On a short page the clue folds away once solved, as the
                // welcome does: the verse under the word says it again, and on
                // iPhone Duo closed its reference sat under Continue.
                if !compactSolved {
                    Text("Noah built one to save his family")
                        .font(.scripture(.title2, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }
            }
            .entrance(active: active, delay: 0.05, reduceMotion: reduceMotion)
            .animation(.easeInOut, value: solved)

            MiniCrossword(
                layout: MiniCrossword.firstSolve,
                entries: entries,
                focus: solved ? nil : focus,
                activeWord: solved ? [] : MiniCrossword.firstSolveWord,
                celebrated: solved ? MiniCrossword.firstSolveWord : [],
                numbers: [MiniPoint(row: 0, col: 2): 1],
                // Already assembled by the time the page slides in — the page's
                // own entrance carries it, so the cascade would double up.
                animatesIn: false
            ) { tapped in
                if !isGift(tapped) { focus = tapped }
            }
            .modifier(Shake(travel: CGFloat(wrongAttempts)))
            // The solved word glowing gold is the celebration; the confetti
            // bursts from it, not from a second badge lower down.
            .background {
                if solved, !reduceMotion {
                    LottieView(animation: .named("puzzle_complete"))
                        .configure { $0.contentMode = .scaleAspectFit }
                        .playing(loopMode: .playOnce)
                        .frame(width: 320, height: 320)
                        .allowsHitTesting(false)
                }
            }
            .entrance(active: active, delay: 0.12, reduceMotion: reduceMotion)

            // Unsolved: the keypad stays down by the thumb, so the gap above
            // it flexes. Solved: the verse follows the word it came from, so
            // the gap is fixed and the clue–grid–verse group centres as one.
            if solved {
                Spacer().frame(height: compactSolved ? Theme.Spacing.s : Theme.Spacing.xl)
            } else {
                Spacer(minLength: Theme.Spacing.l)
            }

            if solved {
                verseReveal
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .opacity
                            )
                    )
                Spacer(minLength: 0)
            }
        }
        // The game's keys, so the first keyboard a player meets is the one
        // they'll solve every puzzle with. Pinned under the page, not in its
        // scroll: there, on iPhone Duo closed, the bottom row and Delete sat
        // below the fold and the first word couldn't be finished (2026-11-16).
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !solved {
                LetterKeyboardView(onLetter: type(_:), onDelete: deleteLetter)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Theme.Spacing.l)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.3) : .spring(duration: 0.55, bounce: 0.15), value: solved)
        // Same routing as CrosswordGameView: the page takes focus and feeds
        // letters and backspace into the mini. Only while unsolved — after
        // the solve the keypad is gone and Continue is the only action.
        .focusable()
        .focusEffectDisabled()
        .focused($solveFocused)
        .onKeyPress(characters: .letters, phases: .down) { press in
            guard !solved, let letter = press.characters.uppercased().first else { return .ignored }
            type(letter)
            return .handled
        }
        .onKeyPress(.delete, phases: .down) { _ in
            guard !solved else { return .ignored }
            deleteLetter()
            return .handled
        }
        // Focus follows the page, not `onAppear`: the paged TabView builds
        // every page up front, so an appear-time write would land on an
        // unsettled tree. The flow opens on this page, so it takes focus
        // once the tree has settled, and again on a swipe back.
        .onChange(of: page) { _, new in solveFocused = (new == 1) }
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            if page == 1 { solveFocused = true }
        }
    }

    private var clueInstruction: Text {
        if solved { return Text("Solved").foregroundStyle(.secondary) }
        return Text(helped ? "One more letter" : "Tap a letter below").foregroundStyle(Theme.accentText)
    }

    /// The payoff. Same shape as the verse card on the completion screen, so a
    /// player meets the app's one moment of ceremony before their first puzzle.
    /// The payoff, set on the paper like the completion screen's verse: the
    /// line, the verse at reading size, the reference. No second badge (the
    /// gold word above is the celebration) and no tinted panel around the one
    /// thing on the page that is content rather than chrome.
    private var verseReveal: some View {
        VStack(spacing: Theme.Spacing.s) {
            Text("That’s the whole game.")
                .font(.headline)

            Text("“By faith Noah, when warned about things not yet seen, in godly fear built an ark to save his family.”")
                .font(.scripture(.title3))
                .lineSpacing(4)
                .multilineTextAlignment(.center)

            // A label, not a link: secondary, semibold so it clears contrast.
            Text("Hebrews 11:7")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// The same offer the sheet makes, in a page instead of a sheet.
    ///
    /// Everything below the promise — the trial line, the benefits, the plans —
    /// is `PremiumOfferView`, so this page can't drift from `PaywallView` again.
    /// It also means onboarding now shows the *whole* offer: it used to sell the
    /// yearly plan alone, with no monthly, no lifetime, no per-month figure and
    /// no savings badge, to nine in ten of everyone who ever saw a paywall here.
    ///
    /// No progress line: the most the player can have solved by now is the
    /// tutorial clue, and a tally of one reads as a tally of nothing.
    /// The reminder ask, between the solve and the offer: the notification
    /// itself on a Lock Screen, then when to send it, so
    /// the player agrees to a thing they've seen rather than to
    /// "notifications". Until 2026-12-22 it led with a bell and a time wheel,
    /// and 78% of the players who reached it tapped "Not now". The system prompt only follows "Remind me"; "Not now"
    /// and a swipe both go on to the offer.
    private var reminderAskPage: some View {
        let active = page == reminderPage
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        // The reminder a yes schedules for tomorrow, word for word: nothing
        // solved yet, so there is no streak to mention.
        let reminder = NotificationService.reminderCopy(
            dayOffset: 1, streak: 0, completedToday: false, projectedLapse: nil,
            verse: NotificationService.verseLine(on: tomorrow, calendar: .current)
        )
        let example = Group {
            if shortReminderPage || dynamicTypeSize.isAccessibilitySize {
                NotificationPreviewCard(title: reminder.title, message: reminder.body)
            } else {
                ReminderLockScreen(
                    minutes: reminderMinutes, day: tomorrow,
                    title: reminder.title, message: reminder.body
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example reminder: \(reminder.title). \(reminder.body)")
        .entrance(active: active, delay: 0.05, reduceMotion: reduceMotion)
        return pageFrame(spacing: Theme.Spacing.l, onVisibleHeight: { height in
            shortReminderPage = height < Self.lockScreenRoom
        }) {
            if !dynamicTypeSize.isAccessibilitySize { example }

            VStack(spacing: Theme.Spacing.s) {
                // Asks when, not whether: the time is the useful part of the
                // answer, and "Not now" is still one tap away.
                Text("When would you like\ntomorrow’s puzzle?")
                    .font(.scripture(shortReminderPage ? .title : .largeTitle, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Change or stop it any time in Settings.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            .entrance(active: active, delay: 0.14, reduceMotion: reduceMotion)

            ReminderTimeChoices(
                choices: reminderChoices.isEmpty ? ReminderTime.choices(around: reminderMinutes) : reminderChoices,
                minutes: $reminderMinutes
            )
            .entrance(active: active, delay: 0.24, reduceMotion: reduceMotion)

            // Last at the largest text sizes, where above the question it
            // filled the screen and hid what was being asked.
            if dynamicTypeSize.isAccessibilitySize { example }
        }
        // A first sitting, so "now" is the hour this player plays — see
        // `seedSuggestionIfUnset`. The three times are fixed once: worked out
        // from the selection, tapping Morning would lose the player's own
        // evening hour.
        .onAppear {
            ReminderTime.seedSuggestionIfUnset()
            if reminderChoices.isEmpty {
                reminderChoices = ReminderTime.choices(around: UserDefaults.standard.integer(forKey: "reminderMinutes"))
            }
        }
    }

    /// The offer page: the paywall's own page, with its bar in `controls`.
    /// Top-aligned and scrolling: the plan and the button that buys it are in
    /// the controls, so nothing here has to sit on them.
    private var premiumPage: some View {
        let active = page == lastPage
        return pageFrame(spacing: 0, alignment: .top,
                         padding: EdgeInsets(top: Theme.Spacing.m,
                                             leading: PaywallMetrics.margin,
                                             bottom: Theme.Spacing.m,
                                             trailing: PaywallMetrics.margin),
                         onVisibleHeight: { height in
            // Opening the other plans takes room from the covers.
            withAnimation(plansExpanded && !reduceMotion ? .snappy(duration: 0.3) : nil) { offerRoom = height }
        }) {
            OnboardingOfferContent(room: max(0, offerRoom - Theme.Spacing.m * 2))
            .entrance(active: active, delay: 0.05, reduceMotion: reduceMotion)
        }
    }

    // MARK: - Building blocks

    /// The room above the keys the solve page needs to keep its welcome
    /// lines and still show the clue and the whole grid without scrolling.
    /// iPhone Duo closed has about 390; an iPhone 17e about 520. Under it the
    /// page is short — see `shortSolvePage`.
    private static let welcomeRoom: CGFloat = 500
    /// The room the reminder page needs for the Lock Screen, the question and
    /// the three times without scrolling.
    private static let lockScreenRoom: CGFloat = 540
    /// How long an untouched clue waits before its first letter lands. One
    /// more than the first puzzle's (`GameViewModel.firstLetterHelpSeconds`),
    /// because the splash covers the first.
    private static let helpSeconds = 9

    /// Every page shares one frame: scrollable (so a long clue or a large text
    /// size can never clip), centred, with the same gutters.
    private func pageFrame<Content: View>(
        spacing: CGFloat,
        alignment: Alignment = .center,
        padding: EdgeInsets = EdgeInsets(top: Theme.Spacing.l, leading: Theme.Spacing.l,
                                         bottom: Theme.Spacing.l, trailing: Theme.Spacing.l),
        onVisibleHeight: ((CGFloat) -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        // Centred when it fits, scrollable when it doesn't — which is what
        // keeps a long clue, a large text size or a small phone from clipping.
        // Built up front: GeometryReader's closure escapes, so the non-escaping
        // content builder can't be called inside it.
        let stack = VStack(spacing: spacing, content: content)
        return GeometryReader { geo in
            ScrollView {
                stack
                    // Same readable column every tab screen uses — on iPad a
                    // full-bleed onboarding page reads as a stretched phone.
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .padding(padding)
                    .frame(minHeight: geo.size.height, alignment: alignment)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .onChange(of: geo.size.height, initial: true) { _, height in
                onVisibleHeight?(height)
            }
        }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: Theme.Spacing.s) {
            switch page {
            case 1:
                // Skip is in the bar above while unsolved — see `progressBar`.
                if solved {
                    Button("Continue") { advance() }
                        .buttonStyle(.pillAccent)
                }

            case lastPage:
                premiumControls

            case reminderPage:
                Button {
                    enableReminder()
                } label: {
                    Group {
                        if reminderWorking {
                            ProgressView().tint(.white)
                        } else {
                            Text("Remind me at \(reminderTimeText)")
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                .buttonStyle(.pillAccent)
                .disabled(reminderWorking)
                .accessibilityHint("Asks for notification permission")
                // As quiet as the solve page's Skip: declining costs nothing, and the
                // offer is the next page either way.
                Button("Not now") {
                    analytics.log(.reminderDeclined(source: ReminderAsk.Surface.onboarding.rawValue))
                    advance()
                }
                .font(.subheadline.weight(.semibold))
                .tint(.secondary)
                .padding(.vertical, Theme.Spacing.s)
                .disabled(reminderWorking)

            default:
                Button("Continue") { advance() }
                    .buttonStyle(.pillAccent)
            }
        }
        // Match the page column above, so the CTA never grows wider than the
        // content it belongs to.
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        // The offer page's column is 20pt in, the others' 24.
        .padding(.horizontal, page == lastPage ? PaywallMetrics.margin : Theme.Spacing.l)
        .padding(.top, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.s)
        // Take the height these labels actually need instead of being
        // compressed by the TabView above. Without this the controls are the
        // only thing that gives at accessibility text sizes, and the buttons
        // truncate rather than wrap — "Start 3-day fr…" on the one control
        // that has to state the offer exactly. The pages absorb the loss
        // instead, which they can: each is its own ScrollView.
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeInOut, value: page)
        .animation(.easeInOut, value: solved)
    }

    @ViewBuilder
    private var premiumControls: some View {
        if store.isPremium {
            // A Restore on this page can land here already subscribed. The
            // offer above has swapped to its premium badge; a buy button for
            // a product they own would only have StoreKit refuse it.
            Button("Continue") { finish(exit: .premiumContinue) }
                .buttonStyle(.pillAccent)
        } else {
            // The top-left glass ✕ in `offerBar` is the visible escape (fixing
            // the earlier quit-on-page spike). Removing a second "Not now"
            // button beneath the blue CTA prevents muscle-memory dismissal
            // right after Page 3's "Not now" and keeps the billing terms
            // directly attached to the buy button. `fallbackDecline` still
            // provides a bottom exit if StoreKit products fail to load.
            PaywallPlanBar(
                selectedID: $selectedPlanID,
                plansExpanded: $plansExpanded,
                onBuy: buySelectedPlan,
                fallbackDecline: ("Continue free", { finish(exit: .freeLink) })
            )
        }
    }

    /// The plan the page has selected, or nil while products are still loading.
    private var selectedPlan: Product? {
        store.products.first { $0.id == selectedPlanID }
    }

    // MARK: - First solve

    private func type(_ letter: Character) {
        guard let target = focus ?? nextBlank() else { return }
        entries[target] = letter
        focus = nextBlank(after: target)
        check()
    }

    private func deleteLetter() {
        // Backspace clears the focused cell if it holds a letter, otherwise it
        // steps back — the same rule the real grid uses.
        if let focus, entries[focus] != nil {
            entries[focus] = nil
            return
        }
        if let previous = MiniCrossword.firstSolveBlanks.last(where: { entries[$0] != nil && !isGift($0) }) {
            entries[previous] = nil
            focus = previous
        }
    }

    private func nextBlank(after point: MiniPoint? = nil) -> MiniPoint? {
        let blanks = MiniCrossword.firstSolveBlanks
        if let point, let i = blanks.firstIndex(of: point), i + 1 < blanks.count {
            return blanks[i + 1]
        }
        return blanks.first { entries[$0] == nil }
    }

    private func check() {
        let blanks = MiniCrossword.firstSolveBlanks
        guard blanks.allSatisfy({ entries[$0] != nil }) else { return }

        let correct = blanks.allSatisfy { point in
            if case .blank(let answer) = MiniCrossword.firstSolve[point.row][point.col] {
                return entries[point] == answer
            }
            return false
        }

        if correct {
            solved = true
            focus = nil
        } else {
            withAnimation(.spring(duration: 0.4, bounce: 0.5)) { wrongAttempts += 1 }
            // Clear and hand the first cell back rather than leaving the player
            // to work out which letter was wrong on a two-letter word.
            entries.removeAll()
            focus = blanks.first
            // Two wrong letters and an empty grid is where a stuck player
            // skipped. The first letter goes in, and one is left to find.
            giveFirstLetter()
        }
    }

    /// Fills the word's first missing letter and moves on to the next.
    private func giveFirstLetter() {
        guard !solved, let first = MiniCrossword.firstSolveBlanks.first,
              case .blank(let answer) = MiniCrossword.firstSolve[first.row][first.col] else { return }
        entries[first] = answer
        focus = nextBlank(after: first)
        if !helped {
            helped = true
            AccessibilityNotification.Announcement("The next letter is \(answer). One more to find.").post()
        }
    }

    private func isGift(_ point: MiniPoint) -> Bool {
        helped && point == MiniCrossword.firstSolveBlanks.first
    }

    // MARK: - Flow

    private func advance() {
        // Over page 2's tag (the removed celebration), and past the reminder
        // page's when this run doesn't show it.
        var next = page == 1 ? reminderPage : page + 1
        if next == reminderPage && !showsReminderPage { next = lastPage }
        withAnimation { page = next }
    }

    private var reminderTimeText: String {
        ReminderTime.date(fromMinutes: reminderMinutes).formatted(date: .omitted, time: .shortened)
    }

    private func enableReminder() {
        reminderWorking = true
        Task {
            let granted = await ReminderOptIn.enable(
                source: ReminderAsk.Surface.onboarding.rawValue, profile: profile,
                notifications: notifications, analytics: analytics,
                minutes: reminderMinutes
            )
            if granted { remindersEnabled = true }
            reminderWorking = false
            advance()
        }
    }

    private func buySelectedPlan() {
        didTapPremiumCTA = true
        Task {
            guard let plan = selectedPlan else { return finish(exit: .noPlan) }
            // The plan is named the same way the sheet names it, so the two
            // surfaces' `plan` values are comparable rather than one of them
            // always reading "yearly" because that was all it could sell.
            let planName = PremiumOfferView.planTitle(plan).lowercased()
            // Logged here as well as on the paywall, because this screen is
            // where roughly nine in ten players meet the offer — measuring the
            // commit rate everywhere except the busiest surface would answer
            // the question for almost nobody.
            analytics.log(.paywallCTATapped(
                plan: planName,
                source: "onboarding",
                offersTrial: store.introOfferText(for: plan) != nil
            ))
            // StoreService emits `premium_purchased` for every grant, including
            // ones that land after this screen is gone — see its `report`.
            switch await store.purchase(plan, source: "onboarding") {
            case .purchased:
                finish(exit: .purchase)
            case .cancelled:
                // Nothing to explain, continue on in.
                finish(exit: .afterCancel)
            case .failed(let reason):
                analytics.log(.purchaseFailed(plan: planName, source: "onboarding", reason: reason))
            case .pending:
                break
            }
            // Failure/pending: stay here so the notice alert can present; the
            // free-puzzle button below still exits.
        }
    }

    private func logStep(_ index: Int) {
        guard stepNames.indices.contains(index) else { return }
        analytics.log(.onboardingStep(index: index, name: stepNames[index]))
    }

    /// `exit` names what took the player off the offer page — only read when
    /// the offer page was reached, but every caller passes one so the label
    /// can't be forgotten when a new exit is added.
    private func finish(exit: PaywallExit) {
        // Only when the offer page was actually reached — `finish()` is also
        // how a player who never got there would leave, if that ever happens.
        if let premiumArrivedAt {
            analytics.log(.paywallDismissed(
                source: "onboarding",
                secondsOnScreen: Int(Date().timeIntervalSince(premiumArrivedAt).rounded()),
                ctaTapped: didTapPremiumCTA,
                exit: exit
            ))
            self.premiumArrivedAt = nil
        }
        // The username is left alone: a new profile is already "Friend", and
        // the first challenge asks for a real name when one is needed.
        // Carries the solve outcome so completion can be split by it without
        // joining two events downstream.
        analytics.log(.onboardingCompleted(solvedFirstClue: solved))
        onFinish()
    }
}

// MARK: - Upper-third anchor

extension VerticalAlignment {
    /// A third of the way down a view. Aligning a page's content to the
    /// page's upper third leaves one part of the spare height above it and two
    /// below: the composition statement screens use, where dead-centre
    /// content floats with an equal band of empty paper either side.
    /// `nonisolated`: called from layout, like `ClueBarView`'s `ClueText`.
    nonisolated enum UpperThird: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d.height / 3 }
    }
    static let upperThird = VerticalAlignment(UpperThird.self)
}

extension Alignment {
    static let upperThird = Alignment(horizontal: .center, vertical: .upperThird)
}

// MARK: - Staggered entrance

/// Internal rather than file-private so `PremiumOfferView` can stagger its own
/// blocks the way this file's pages do — the offer moved out, the page
/// treatment around it did not.
struct Entrance: ViewModifier {
    let active: Bool
    let delay: Double
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(active ? 1 : 0)
            .offset(y: reduceMotion ? 0 : (active ? 0 : 18))
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.25)
                    : .spring(duration: 0.55).delay(active ? delay : 0),
                value: active
            )
    }
}

extension View {
    func entrance(active: Bool, delay: Double = 0, reduceMotion: Bool) -> some View {
        modifier(Entrance(active: active, delay: delay, reduceMotion: reduceMotion))
    }
}

// MARK: - Wrong-answer shake

/// A single damped wobble, driven by an incrementing attempt count so repeated
/// wrong answers each get their own shake.
/// `nonisolated`: SwiftUI may evaluate an effect on its async render thread,
/// and under the target's main-actor default a Swift 6 isolation check would
/// trap there (as `Theme.adaptive`'s colour provider did).
nonisolated private struct Shake: GeometryEffect {
    var travel: CGFloat
    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(translationX: 9 * sin(travel * .pi * 3), y: 0)
        )
    }
}

private extension View {
    /// The bar buttons' glass on iOS 26, as the sheet's toolbar draws them;
    /// a material before it.
    @ViewBuilder
    func offerBarGlass<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }
}
