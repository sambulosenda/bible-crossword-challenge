//
//  CompletionView.swift
//  Bible Crossword Challenge
//
//  Shown when a puzzle is solved: time, streak, the day's verse, any new
//  achievements, plus Share and Home actions.
//

import SwiftUI
import TipKit
import SwiftData
import StoreKit
import Lottie

struct CompletionView: View {
    let puzzle: Puzzle
    let profile: PlayerProfile
    let seconds: Int
    /// Read only by the review prompt's timing; never shown (2026-12-29).
    let streak: Int
    let newAchievements: [Achievement]
    /// The solve, rendered for sharing. Built in `CrosswordGameView` where the
    /// finished grid is in scope — this screen has no other use for cell state.
    let resultGrid: ShareGrid.Render
    /// Hints the player actually asked for. The starter gift is free by design
    /// and never lands here, which is what lets the stat line say "no hints"
    /// honestly for a player who was handed a foothold.
    let hintsUsed: Int
    var totalCompleted: Int = 0
    /// This solve finished a pack or Journey for the first time — a review
    /// moment (`ReviewAsk`).
    var finishedCollection: Bool = false
    /// The solve as `InviteAsk` needs it: the first time this puzzle was
    /// finished, and whether it set the profile's best time. Set by the game screen's completion hook.
    var isFirstSolve: Bool = true
    var isNewBest: Bool = false
    let onHome: () -> Void

    /// The reminder and Premium pages this new player is owed, decided once on
    /// appear, and pushed by `leave` when they move on. Nil on every solve but
    /// the first run's. While it's set this screen asks for nothing itself:
    /// the pages are the next thing they'll see. See `FirstRunAsks`.
    @AppStorage(FirstRunAsks.pendingKey) private var firstRunPending = false
    @State private var firstRunPlan: FirstRunAsks.Plan?
    @State private var showsFirstRunAsks = false

    /// Which entry point opened the paywall, carried *as* the sheet's item.
    ///
    /// This used to be a `Bool` plus a separate `paywallSource` string, set one
    /// line apart. `.sheet(isPresented:)` builds its content from the body pass
    /// that flipped the flag, which still held the previous source — so every
    /// paywall opened from this screen logged `paywall_opened` with the initial
    /// `"completion"`, whatever had actually triggered it. SwiftUI then
    /// re-evaluated with the real value, so `paywall_cta_tapped` from the *same*
    /// sheet carried the correct source: `first_completion` taps existed against
    /// zero `first_completion` opens, and `streak_3`, `pack_completion` and
    /// `mini_completion` read as dead triggers for three weeks.
    ///
    /// With `.sheet(item:)` the value that presents the sheet is the value the
    /// sheet is built from, so the two can't drift apart again.
    @State private var paywallEntry: PaywallEntry?
    /// True once this appearance scheduled the system review prompt — the
    /// reminder ask stands down rather than stacking asks.
    @State private var didRequestReview = false
    /// A friend's challenge for this puzzle, captured on appear so consuming it
    /// doesn't make the result card vanish mid-view. Nil = a plain solve.
    @State private var challenge: ChallengeService.Challenge?
    @State private var didProcessChallenge = false
    /// Set to present the system share sheet for an outgoing challenge link.
    @State private var challengeShare: ChallengeShare?
    /// The solved puzzle's pack, if any, with progress and the next unsolved
    /// puzzle — computed once on appear so the card doesn't shift mid-view.
    @State private var packContext: PackContext?
    @State private var questContext: QuestContext?
    /// A board needs a display name before it leaves the device; a one-to-one
    /// challenge doesn't (see `sendChallenge`) and asks after its first send.
    @State private var showNamePrompt = false
    @State private var draftName = ""
    /// The name prompt was raised after a nameless challenge went out, so
    /// saving it only saves it.
    @State private var pendingNameOnly = false
    /// A nameless challenge was just sent; the prompt waits for the share
    /// sheet to finish closing. Once ever, spent when it is raised.
    @State private var nameAskDue = false
    @AppStorage("challengeNameAskedAfterSend") private var nameAskedAfterSend = false
    /// True when the name prompt was raised by a board action rather than a
    /// one-to-one challenge, so saving the name resumes the right one.
    @State private var pendingBoardIntent = false
    /// The last friend we have a recorded head-to-head against on *this* puzzle,
    /// captured on appear. Only read when no challenge arrived with this solve —
    /// otherwise the result card is already naming an opponent.
    @State private var lastOpponent: ChallengeHistory.Entry?
    /// This puzzle's family board once this solve has been folded in, or nil
    /// when the player isn't part of one. Captured on appear so the card can't
    /// appear or re-rank mid-view.
    @State private var board: FamilyBoardService.Board?
    /// The day's other puzzle while it's still unsolved (`DayChain`), or the
    /// next in this one's pack or path — the highest-value next step this screen can offer, so it
    /// takes the primary slot. Captured on appear.
    @State private var chainTarget: Puzzle?
    /// The book this solve added to the player's map. Captured on appear.
    @State private var newBook: SolvedPoster.NewBook?
    /// This week's Game Center standing, fetched after a Mini solve so the
    /// leaderboard button can say where the player sits instead of just that
    /// a board exists. Nil until it loads (or when it can't).
    @State private var weeklyRank: (rank: Int, total: Int)?
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.gameCenter) private var gameCenter
    @Environment(\.requestReview) private var requestReview
    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.readerRouter) private var readerRouter
    @Environment(\.scriptureAudio) private var audio
    @Environment(\.memoryVerses) private var memoryVerses
    @Environment(\.analytics) private var analytics
    @Environment(\.challengeService) private var challengeService
    @Environment(\.challengeHistory) private var challengeHistory
    @Environment(\.familyBoard) private var familyBoard
    @Environment(\.modelContext) private var context
    @Environment(StoreService.self) private var store
    /// Review-ask bookkeeping — the rules live in `ReviewAsk.decide`.
    @AppStorage("reviewPromptMilestone") private var reviewPromptMilestone = 0
    @AppStorage("streakReviewPromptShown") private var streakReviewPromptShown = false
    @AppStorage("reviewPromptLastAsk") private var reviewPromptLastAsk = 0.0
    /// Reminder-ask bookkeeping shared with the day-2 sheet — the rules live
    /// in `ReminderAsk.decide`.
    @Environment(\.notifications) private var notifications
    @AppStorage("remindersEnabled") private var remindersEnabled = false
    @AppStorage("completionReminderAsksShown") private var completionReminderAsksShown = 0
    @AppStorage("reminderAskLastDay") private var reminderAskLastDay = 0.0
    /// The return-day sheet is once ever; this is the spent flag. Same key
    /// the launch-time sheet used, so players who already met it there are
    /// not asked twice across the move.
    @AppStorage("didAskReminderAgain") private var didAskReminderAgain = false
    /// When the next-puzzle offer was last on screen: at most once a day —
    /// see `NextPuzzleOffer`. Spent when it's seen, not when it's decided.
    @AppStorage("nextPuzzleOfferLastShown") private var nextPuzzleOfferLastShown = 0.0
    /// The Premium puzzle this screen offers, latched on appear so the card
    /// stays put once the day above is spent. Outlives a purchase made from
    /// it: the card then plays the puzzle the player just paid for.
    @State private var nextOffer: NextPuzzleOffer.Pick?
    /// The Daily, in the same card, once a new player's free ones are gone.
    @State private var dailyOffer: DailyLimit.Offer?
    /// "2 free Dailies left", under a Daily just solved.
    @State private var limitNotice: String?
    /// Tomorrow's can't be played on the spot, so buying it takes the card away.
    private var shownDailyOffer: DailyLimit.Offer? {
        dailyOffer.flatMap { $0.isTomorrows && store.isPremium ? nil : $0 }
    }
    private var showsCompletionOffer: Bool { nextOffer != nil || shownDailyOffer != nil }
    /// The row is on screen (scrolled into view, not under a sheet) — the
    /// impression is logged only then, so the tap rate isn't diluted by
    /// views nobody saw.
    @State private var completionOfferVisible = false
    @State private var didLogCompletionOffer = false
    /// The graduation row under Your First Seven's finished card — see
    /// `graduationRow`. Impression once, only when on screen.
    @State private var graduationRowVisible = false
    @State private var didLogGraduation = false
    /// The widget line, once ever, from the third solve — see `widgetOffer`.
    @AppStorage("widgetOfferShown") private var widgetOfferShown = false
    @State private var showsWidgetOffer = false
    @State private var didLogWidgetOffer = false
    @State private var showWidgetHow = false
    @State private var showsBoardOffer = false
    @State private var didLogBoardOffer = false
    @State private var showReturnDaySheet = false
    /// The review prompt and the return-day sheet wait for the celebration to
    /// land. Cancelled if the screen closes first, so an ask the player never
    /// saw isn't logged as shown or spent.
    @State private var delayedAsks: [Task<Void, Never>] = []
    /// Decided once on appear so spending an impression can't hide the card
    /// mid-view.
    @State private var showReminderAsk = false
    /// The return-day sheet is on its way up, so nothing else asks.
    @State private var returnDaySheetPending = false
    /// The scorecard's invite row, when this solve earned one — the rules
    /// live in `InviteAsk.decide`. Latched on appear; the week's budget is
    /// spent only once the row is seen (`logInviteAskIfSeen`).
    @State private var inviteMoment: InviteAsk.Moment?
    @State private var inviteRowVisible = false
    @State private var didLogInviteAsk = false
    @AppStorage("inviteAskLastShown") private var inviteAskLastShown = 0.0
    /// Rows shown since the player last sent a challenge.
    @AppStorage("inviteAskUnanswered") private var inviteAskUnanswered = 0

    private var kindLabel: String {
        switch puzzle.kind ?? .daily {
        case .mini: return "Mini"
        case .sunday: return "Weekly"
        case .daily: return "Daily"
        }
    }

    /// Time and help taken — the two things two players can compare.
    private var statLine: String {
        let help = hintsUsed == 0
            ? "no hints"
            : "\(hintsUsed) hint\(hintsUsed == 1 ? "" : "s")"
        return "\(TimeFormat.clock(seconds)) · \(help)"
    }

    /// Plain text on purpose: the whole mechanic is that this can be pasted
    /// into any thread. Nothing here is a link preview or an attachment.
    private var shareCaption: String {
        var text = "Bible Crossword · \(kindLabel) · “\(puzzle.title)”"
        if !resultGrid.isEmpty { text += "\n\n\(resultGrid.text)" }
        text += "\n\n\(statLine)"
        if let url = ShareConfig.storeURL(kind: "share_card") { text += "\n\n\(url.absoluteString)" }
        return text
    }

    /// The scorecard share, wrapped so `.sheet(item:)` presents it; a fresh id
    /// per tap re-presents after a cancel.
    private struct CardShare: Identifiable {
        let id = UUID()
        let items: [Any]
    }
    @State private var cardShare: CardShare?
    /// Whether the bars are a side rail. The bar's primary actions keep
    /// their words on a phone, which takes a custom view — a bottom bar
    /// reduces a Label to its glyph — and a rail can't carry a custom view,
    /// so they become Labels there. See `barLabel`.
    @State private var barsVertical = false
    /// Whether the window is wider than it is tall. See `twoPanes`.
    @State private var windowIsWide = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // A navigation stack for its bars alone. The close button and the
        // action bar are toolbar items, so the system owns where they go —
        // top and bottom on a phone, the side rail on iPhone Duo — along
        // with the scroll edges under them.
        NavigationStack {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarContent }
                .observeVerticalBars($barsVertical)
                .navigationDestination(isPresented: $showsFirstRunAsks) {
                    FirstRunAsksView(profile: profile, pages: firstRunPlan?.pages ?? [.offer], onFinish: onHome)
                }
        }
    }

    /// The way out of this screen: through the first-run asks when they're
    /// owed, else straight home.
    private func leave() {
        if firstRunPlan != nil, firstRunPending {
            showsFirstRunAsks = true
        } else {
            onHome()
        }
    }

    private func planFirstRunAsks() {
        guard firstRunPending, firstRunPlan == nil else { return }
        firstRunPlan = FirstRunAsks.plan(
            isPremium: store.isPremium || StoreService.lastKnownPremium,
            reminderDue: ReminderAsk.decide(.onboarding, reminderAskState)
        )
        if firstRunPlan == nil { firstRunPending = false }
    }

    private var content: some View {
        // Short content leaves paper under the verse rather than centring:
        // the solved board is the top of the page and has to stay there.
        GeometryReader { viewport in
            if twoPanes {
                panes
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        hero

                        // Every block under the hero is the same white card
                        // (2026-12-22), so the cards do the grouping and 16
                        // between them is enough. It was 32 between cards,
                        // bare type and grey lines, which put the next
                        // puzzle under the bar.
                        VStack(spacing: Theme.Spacing.m) {
                            resultCards
                            laterCards
                        }
                        .padding(.horizontal, Theme.Spacing.m + Theme.Spacing.xs)
                        .padding(.top, Theme.Spacing.m)
                        .padding(.bottom, Theme.Spacing.l)
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity)
                    }
                    .frame(minHeight: viewport.size.height, alignment: .top)
                }
                .modifier(SoftScrollEdges())
            }
        }
        // Whether the window is wider than tall, kept in state so the bar
        // below can read it too. See `twoPanes`.
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width > proxy.size.height
        } action: { wide in
            windowIsWide = wide
        }
        .background(Theme.background)
        // A bar, not an inset, so the page fades under it as it does under
        // the system's bars. Only reachable where bars go vertical (27.1+).
        // In two panes it belongs to the result's pane instead — see `panes`.
        .modifier(RailPrimaryBar(isOn: primaryOnPage && !twoPanes && !challengeInMenu) { railPrimary })
        // One presenter for every Share entry in the bar — the pill, the icon,
        // and the menu item — so none of them has to own the sheet.
        .sheet(item: $cardShare) { share in
            ShareSheet(items: share.items) { completed in
                analytics.log(.shareCompleted(kind: "share_card", completed: completed))
            }
        }
        .onAppear {
            planFirstRunAsks()
            if firstRunPlan == nil { maybeRequestReview() }
            processIncomingChallenge()
            loadLastOpponent()
            loadFamilyBoard()
            loadPackContext()
            loadQuestContext()
            loadChainTarget()
            loadLimitNotice()
            loadNewBook()
            loadWeeklyRank()
            guard firstRunPlan == nil else { return }
            // Sheet first: it spends the day's ask budget, and the inline
            // card below yields to it through `ReminderAsk.decide`.
            maybeShowReturnDaySheet()
            maybeShowReminderAsk()
            // The Daily that needs Premium goes first: this solve is the
            // moment for it, and the invite is back in a week.
            maybeShowDailyOffer()
            // Before the other offers under the verse, which wait unspent for
            // a later solve.
            maybeShowInviteAsk()
            maybeShowCompletionOffer()
            maybeShowWidgetOffer()
            maybeShowBoardOffer()
        }
        .onDisappear {
            delayedAsks.forEach { $0.cancel() }
            audio.stopIfActive(sessionID: verseAudioSessionID)
        }
        .sheet(isPresented: $showReturnDaySheet, onDismiss: {
            // Marked on the way out, whichever way it closed — a swipe-down
            // counts as an answer; the single sheet this player gets is spent.
            didAskReminderAgain = true
        }) {
            DailyReminderPrompt(profile: profile) {
                showReturnDaySheet = false
            }
        }
        .sheet(isPresented: $showWidgetHow) {
            WidgetHowToSheet()
        }
        .sheet(item: $paywallEntry) { entry in
            PaywallView(
                source: entry.source, contextPackID: entry.contextPackID,
                contextPuzzleID: entry.contextPuzzleID, contextQuestID: entry.contextQuestID
            )
        }
        .sheet(item: $challengeShare, onDismiss: {
            // The name, asked once the first nameless challenge has gone:
            // here rather than in the sheet's callback, which runs while the
            // sheet is still on its way down and can't present over it.
            guard nameAskDue else { return }
            nameAskDue = false
            nameAskedAfterSend = true
            pendingNameOnly = true
            draftName = ""
            showNamePrompt = true
        }) { share in
            // History and analytics record the send, not the intent: a share
            // sheet the player backs out of never happened, and a list (or a
            // `challenge_sent` count) claiming otherwise is the one thing a
            // brag sheet can't afford. The cancel is logged too — 22 "sent" to
            // 0 opened was undiagnosable while the split was invisible.
            ShareSheet(items: [share.caption, share.url]) { completed in
                guard !share.isBoard else { return }
                guard completed else {
                    analytics.log(.challengeShareCancelled(puzzleID: puzzle.id, source: share.source))
                    return
                }
                analytics.log(share.isRematch
                    ? .challengeRematchSent(puzzleID: puzzle.id, source: share.source)
                    : .challengeSent(puzzleID: puzzle.id, source: share.source))
                recordOutgoing(rematch: share.isRematch)
                // Answered, from whichever button: the row has done its work
                // and the next one is a week off, not a month.
                inviteAskUnanswered = 0
                withAnimation { inviteMoment = nil }
                if !hasChosenName, !nameAskedAfterSend { nameAskDue = true }
            }
        }
        .alert("What should we call you?", isPresented: $showNamePrompt) {
            TextField("Your name", text: $draftName)
                .textContentType(.nickname) // masked in session replay
            // Alert buttons always dismiss, and a Save on an empty field would
            // silently drop the pending challenge/board intent — so it can't
            // be tapped until there's a name to save.
            Button("Save") { saveNameAndSend() }
                .disabled(draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(pendingNameOnly ? "Not Now" : "Cancel", role: .cancel) { pendingNameOnly = false }
        } message: {
            Text(pendingNameOnly
                 ? "Friends will see it on the next challenge you send."
                 : "We'll show this name to friends you challenge.")
        }
    }

    // MARK: - Friend challenge

    /// Capture any incoming challenge once, record the head-to-head, and clear it
    /// from the pending store so a replay won't re-show the comparison.
    private func processIncomingChallenge() {
        guard !didProcessChallenge else { return }
        didProcessChallenge = true
        guard let incoming = challengeService.pending(for: puzzle.id) else { return }
        challenge = incoming
        analytics.log(.challengeCompleted(
            puzzleID: puzzle.id,
            won: seconds < incoming.seconds,
            deltaSeconds: incoming.seconds - seconds
        ))
        challengeHistory.recordPlayed(
            puzzleID: puzzle.id,
            puzzleTitle: puzzle.title,
            opponentName: incoming.challengerName,
            opponentSeconds: incoming.seconds,
            mySeconds: seconds
        )
        challengeService.consume(puzzleID: puzzle.id)
    }

    /// The opponent this screen offers a rematch against — only when no
    /// challenge came in with this solve, since that case already has the result
    /// card and its own "Send Result Back". Read after `processIncomingChallenge`
    /// so the row it just wrote can't be mistaken for a past matchup.
    private func loadLastOpponent() {
        guard challenge == nil else { return }
        lastOpponent = challengeHistory.lastOpponent(for: puzzle.id)
    }

    /// Write an outgoing challenge to history once the share has gone through.
    /// A rematch marks the row it answers rather than opening a second one.
    private func recordOutgoing(rematch: Bool) {
        if rematch {
            challengeHistory.markRematchSent(
                puzzleID: puzzle.id, puzzleTitle: puzzle.title, mySeconds: seconds
            )
        } else {
            challengeHistory.recordSent(
                puzzleID: puzzle.id, puzzleTitle: puzzle.title, mySeconds: seconds
            )
        }
    }

    /// Two panes when the window is a wide regular one: iPhone Duo open on
    /// its side, an iPad in landscape. One 520pt column in an 867pt window
    /// left the verse and its two doors under the fold, behind the bar, with
    /// a third of the width blank on each side.
    private var twoPanes: Bool {
        horizontalSizeClass == .regular && windowIsWide
    }

    /// The hero's room under the top bar, shared with the second pane so the
    /// two start level.
    private static let heroTopInset: CGFloat = Theme.Spacing.s

    /// Whether the primary action is drawn on the page rather than as a bar
    /// item: where the bars are a side rail, and in two panes.
    private var primaryOnPage: Bool {
        barsVertical || twoPanes
    }

    /// What you did on the left, what it was for on the right: the time, the
    /// streak and the next puzzle; then the verse and everything after it.
    /// The system's split owns the seam, so a partial fold puts one pane on
    /// each panel.
    @ViewBuilder
    private var panes: some View {
        if #available(iOS 27.1, *) {
            ArrangementView {
                resultPane
            } secondary: {
                laterPane
            }
            .arrangementViewStyle(.split.axes(.horizontal))
        } else {
            HStack(spacing: 0) {
                resultPane
                laterPane
            }
        }
    }

    private var resultPane: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero

                VStack(spacing: Theme.Spacing.m) {
                    resultCards
                }
                .padding(.horizontal, Theme.Spacing.m + Theme.Spacing.xs)
                .padding(.top, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.l)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        // The next puzzle follows from the result, so its button stands
        // under the result. Across the window it floated over the verse's
        // doors, and on a partial fold the system moved it to one panel.
        // An inset of the pane, not a bar item: open on its side the Duo
        // keeps its bottom bar horizontal, and the system floats the item as
        // a pill over the middle of the window, on top of whatever is there.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            railPrimary
        }
    }

    private var laterPane: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.m) {
                laterCards
            }
            .padding(.horizontal, Theme.Spacing.m + Theme.Spacing.xs)
            .padding(.top, Self.heroTopInset)
            .padding(.bottom, Theme.Spacing.l)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    /// The solve's own payoffs: an ask when one is due, and a challenge or board the
    /// player came here from.
    @ViewBuilder
    private var resultCards: some View {
        if showReminderAsk || inviteMoment != nil {
            askCard
        }

        if let challenge {
            resultCard(challenge)
        }

        // A board the player is already part of is why they're on this
        // screen, so it sits above the verse with the other payoffs.
        if let board {
            familyBoardCard(board)
        }
    }

    /// The verse and everything offered after it.
    @ViewBuilder
    private var laterCards: some View {
        verseCard

        if showsWidgetOffer {
            widgetOffer
                .onScrollVisibilityChange(threshold: 0.6) { visible in
                    guard visible, !didLogWidgetOffer else { return }
                    didLogWidgetOffer = true
                    analytics.log(.widgetOfferShown)
                }
        }

        // Gone once the board exists: it moves up beside the scorecard.
        if showsBoardOffer, board == nil {
            boardOffer
                .onScrollVisibilityChange(threshold: 0.6) { visible in
                    guard visible, !didLogBoardOffer else { return }
                    didLogBoardOffer = true
                    analytics.log(.familyBoardOfferShown)
                }
        }

        if showsCompletionOffer {
            offerSlot
                .onScrollVisibilityChange(threshold: 0.6) { visible in
                    completionOfferVisible = visible
                    logCompletionOfferIfSeen()
                }
                // Already in view under the day-2 sheet: counts
                // once the sheet goes.
                .onChange(of: showReturnDaySheet) { logCompletionOfferIfSeen() }
        }

        if let packContext {
            packCard(packContext)
        }

        if let questContext {
            questCard(questContext)
            if let next = graduationJourney(questContext) {
                graduationRow(next)
                    .onScrollVisibilityChange(threshold: 0.6) { visible in
                        graduationRowVisible = visible
                        logGraduationIfSeen()
                    }
                    .onChange(of: showReturnDaySheet) { logGraduationIfSeen() }
            }
        }

        if !newAchievements.isEmpty {
            achievementsCard
        }

        // The completion reminder ask lives in `askCard` now, not
        // here: this slot sat two to four screens below the fold, and
        // of 79 players whose screen included the card (2.2–2.6, 45
        // days to 2026-09-02) 76 never touched it. See `askCard`.
    }

    /// The head-to-head against a friend's time, crowning the screen above the
    /// verse. Its primary action is the rematch — send *your* time back.
    private func resultCard(_ challenge: ChallengeService.Challenge) -> some View {
        let won = seconds < challenge.seconds
        let tied = seconds == challenge.seconds
        let title = tied ? "Dead heat with \(challenge.challengerName)!"
            : won ? "You beat \(challenge.challengerName)!"
            : "\(challenge.challengerName) still leads"

        return VStack(spacing: Theme.Spacing.m) {
            Text(title)
                .font(.scripture(.title3, weight: .semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: Theme.Spacing.s) {
                comparisonStat(label: "You", value: seconds, highlight: won || tied)
                comparisonStat(label: challenge.challengerName, value: challenge.seconds, highlight: !won && !tied)
            }

            Button {
                sendChallenge(rematch: true, source: "result_card")
            } label: {
                Label("Send Result Back", systemImage: "arrow.uturn.left")
            }
            .buttonStyle(.pillAccent)
        }
        .completionCard()
    }

    /// One side of the head to head: the faster time on the board's blue.
    private func comparisonStat(label: String, value: Int, highlight: Bool) -> some View {
        VStack(spacing: 2) {
            Text(TimeFormat.clock(value))
                .font(.system(.title, design: .rounded, weight: .bold))
                .monospacedDigit()
            Text(label)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(highlight ? .white : .primary)
        .padding(.vertical, 12)
        .padding(.horizontal, Theme.Spacing.s)
        .frame(maxWidth: .infinity)
        .background(
            highlight ? Theme.heroDaily : Color(.tertiarySystemFill),
            in: .rect(cornerRadius: 14, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }

    /// The secondary CTA's title. Naming the last opponent turns a generic
    /// "Challenge a Friend" into a specific person to beat, which is the whole
    /// reason the rematch loop exists.
    private var challengeTitle: String {
        guard let name = lastOpponent?.opponentName else { return "Challenge a Friend" }
        return "Challenge \(name) Again"
    }

    /// One quiet line under the CTA: how this puzzle's last matchup stands, or —
    /// for someone who has never sent one — what tapping actually does.
    private var hasChosenName: Bool {
        let name = profile.username.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name != ChallengeService.placeholderName
    }

    /// Share a challenge carrying this solve's time. `source` is the control
    /// that asked, for `challenge_tapped` and the sheet's outcome events.
    ///
    /// No name prompt in front of it any more (2026-11-18): an alert between
    /// the tap and the share sheet was a step with nothing in it for the
    /// sender. A nameless link reads "A friend" on the other side
    /// (`ChallengeService.parse`), and the name is asked once the first one
    /// has gone.
    private func sendChallenge(rematch: Bool, source: String) {
        analytics.log(.challengeTapped(puzzleID: puzzle.id, source: source))
        // The https universal link is tappable everywhere: it opens the app for
        // installed friends and the web landing page (→ App Store) for the rest.
        guard let url = challengeService.challengeWebURL(
            puzzleID: puzzle.id, seconds: seconds, name: hasChosenName ? profile.username : ""
        ) else { return }
        let caption = "Can you beat me? I solved \"\(puzzle.title)\" in \(TimeFormat.clock(seconds)) — Bible Crossword"
        challengeShare = ChallengeShare(url: url, caption: caption, isRematch: rematch, source: source)
        // Sent/cancelled is logged by the share sheet's callback — presenting
        // the sheet proves intent, not a send.
    }

    private func saveNameAndSend() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let previous = boardName
        profile.username = String(name.prefix(20))
        context.saveLogged("challenge name")

        if pendingNameOnly {
            pendingNameOnly = false
            return
        }
        guard pendingBoardIntent else { return }
        pendingBoardIntent = false
        // A board joined before the name was chosen carries the placeholder;
        // relabel that row rather than letting a second one appear beside it.
        familyBoard.rename(puzzleID: puzzle.id, from: previous, to: profile.username)
        if board == nil {
            startBoard()
        } else if let refreshed = familyBoard.board(for: puzzle.id) {
            board = refreshed
            shareBoard(refreshed)
        }
    }

    // MARK: - Family board

    /// Fold this solve into the puzzle's board, if the player is on one.
    ///
    /// Only an existing board is joined here — starting one is a deliberate tap,
    /// because a board is a thing you send to people and creating them silently
    /// on every solve would fill the list with boards of one.
    private func loadFamilyBoard() {
        guard familyBoard.board(for: puzzle.id) != nil else { return }
        board = familyBoard.record(
            puzzleID: puzzle.id,
            puzzleTitle: puzzle.title,
            name: boardName,
            seconds: seconds
        )
    }

    /// What this device is called on a board. Falls back to the placeholder
    /// rather than blocking on a prompt: the board is local until it's shared,
    /// and `shareBoard` collects a real name before it leaves the device.
    private var boardName: String {
        hasChosenName ? profile.username : ChallengeService.placeholderName
    }

    /// The ranked board, with this player's row marked. The whole feature is
    /// this list — everything else is plumbing to get names onto it.
    private func familyBoardCard(_ board: FamilyBoardService.Board) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text("Family board")
                    .font(.headline)
                Spacer(minLength: 0)
                Text("\(board.standings.count) playing")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: Theme.Spacing.s) {
                ForEach(Array(board.standings.enumerated()), id: \.element.id) { index, standing in
                    standingRow(index: index, standing: standing, isMe: standing.name == boardName)
                }
            }

            Button {
                shareBoard(board)
            } label: {
                Label("Share the Board", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.pillTonal)
        }
        .completionCard()
        .accessibilityElement(children: .contain)
    }

    private func standingRow(index: Int, standing: FamilyBoardService.Standing, isMe: Bool) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            Text("\(index + 1)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .trailing)
            Text(standing.name)
                .font(.subheadline.weight(isMe ? .bold : .regular))
                .lineLimit(1)
            Spacer(minLength: Theme.Spacing.s)
            Text(TimeFormat.clock(standing.seconds))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(index + 1). \(standing.name)\(isMe ? ", you" : ""), \(TimeFormat.clock(standing.seconds))")
    }

    /// The invitation, for a puzzle with no board yet.
    private func startBoard() {
        guard hasChosenName else {
            pendingBoardIntent = true
            draftName = ""
            showNamePrompt = true
            return
        }
        let created = familyBoard.record(
            puzzleID: puzzle.id,
            puzzleTitle: puzzle.title,
            name: profile.username,
            seconds: seconds
        )
        board = created
        analytics.log(.familyBoardStarted(puzzleID: puzzle.id))
        shareBoard(created)
    }

    private func shareBoard(_ board: FamilyBoardService.Board) {
        guard hasChosenName else {
            pendingBoardIntent = true
            draftName = ""
            showNamePrompt = true
            return
        }
        guard let url = familyBoard.boardURL(board) else { return }
        challengeShare = ChallengeShare(
            url: url,
            caption: board.shareText + "\n\nBeat us:",
            isRematch: false,
            isBoard: true
        )
        analytics.log(.familyBoardShared(puzzleID: board.puzzleID, size: board.standings.count))
    }

    // MARK: - Pack continuation

    /// The solved puzzle's place in its pack: overall progress plus the next
    /// unsolved puzzle in authored order (nil once the pack is finished).
    private struct PackContext {
        let pack: PuzzlePack
        let progress: PackProgress
        let next: Puzzle?
    }

    private func loadPackContext() {
        // A pack a Journey already covers is the Journey here, as on every
        // other screen (`notShadowedByQuests`). Both cards showed on a Life
        // of David daily (2026-11-04): the pack's said "play the next one
        // now" and drove Next Puzzle, the Journey's said "the next step will
        // be waiting tomorrow".
        guard let pack = puzzleProvider.pack(forPuzzle: puzzle.id),
              !PuzzlePack.notShadowedByQuests([pack], quests: puzzleProvider.quests).isEmpty
        else { return }
        let records = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        let recordsByID = records.byPuzzleID
        let next = puzzleProvider.puzzles(in: pack).first {
            $0.id != puzzle.id && recordsByID[$0.id]?.isCompleted != true
        }
        packContext = PackContext(
            pack: pack,
            progress: PackProgress(pack: pack, recordsByID: recordsByID),
            next: next
        )
    }

    // MARK: - Quest continuation

    /// The solved puzzle's place in its Journey. Unlike the pack card there is
    /// deliberately no "next puzzle" button: the quest's whole frame is one
    /// step a day, so the card banks today's step and points at tomorrow.
    private struct QuestContext {
        let quest: QuestLine
        let progress: QuestProgress
    }

    private func loadQuestContext() {
        guard let quest = puzzleProvider.quests(containing: puzzle.id).first else { return }
        let records = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        let recordsByID = records.byPuzzleID
        questContext = QuestContext(
            quest: quest,
            progress: QuestProgress(quest: quest, recordsByID: recordsByID)
        )
    }

    @ViewBuilder
    private func questCard(_ ctx: QuestContext) -> some View {
        // The board just solved, in the Journey's own colour, as its page and
        // Today's row draw it.
        GameRow(
            title: ctx.quest.title,
            // A Premium Journey's step can come round as a daily: for a free
            // player the next one isn't theirs to open.
            detail: ctx.progress.isComplete ? "Journey complete"
                : ctx.quest.isPremium && !store.isPremium ? "Premium Journey · \(ctx.progress.total) steps"
                : QuestProgress.countLine(ctx.progress),
            board: puzzle.grid,
            accent: ctx.quest.accent,
            trailing: ctx.progress.isComplete ? .done(nil) : .nothing
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ctx.progress.isComplete
            ? "\(ctx.quest.title) Journey complete."
            : "\(ctx.quest.title), \(ctx.progress.solved) of \(ctx.progress.total) completed.")
    }

    /// The Premium Journey to offer when this solve finished Your First Seven,
    /// for a player without Premium. Nil otherwise.
    ///
    /// Graduation is the path's natural "what's next" (theme B, 2026-11): of
    /// the in-app paywall sources, the ones that showed specific content sold
    /// (Today's Premium row 4 of 13, a locked Journey 2 of 14) and the walls
    /// didn't (hint limit 1 of 46). The path itself never pitches, so this is
    /// the first Premium content a new player is shown after onboarding.
    private func graduationJourney(_ ctx: QuestContext) -> QuestLine? {
        guard ctx.quest.id == BeginnerPath.questID, ctx.progress.isComplete,
              !store.isPremium else { return nil }
        let records = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        let byID = records.byPuzzleID
        return puzzleProvider.quests.first {
            $0.isPremium && !QuestProgress(quest: $0, recordsByID: byID).isComplete
        }
    }

    /// The next Journey by name under the finished path card, in the same
    /// card as the next-puzzle offer. The player taps it, below the verse —
    /// never a sheet.
    private func graduationRow(_ quest: QuestLine) -> some View {
        Button {
            paywallEntry = PaywallEntry(source: .pathGraduation, contextQuestID: quest.id)
        } label: {
            offerCard(
                eyebrow: "Next Journey", title: quest.title,
                detail: "\(quest.puzzleIDs.count) steps",
                action: PremiumCopy.cardCTA(store)
            ) {
                BoardTile(
                    board: quest.puzzleIDs.first.flatMap { puzzleProvider.puzzle(id: $0)?.grid } ?? BoardTile.pieceByPiece,
                    accent: quest.accent
                )
            }
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens Premium options")
        .accessibilityIdentifier("graduationOffer")
    }

    private func logGraduationIfSeen() {
        guard graduationRowVisible, !didLogGraduation,
              !showReturnDaySheet, paywallEntry == nil else { return }
        didLogGraduation = true
        analytics.log(.upsellShown(source: PaywallSource.pathGraduation.rawValue))
    }

    /// Where this solve sits in its pack. Finished → a celebratory seal; more
    /// to go → one tap into the next puzzle (or the paywall when the pack is
    /// premium and the player isn't — a natural discovery moment for overlay
    /// puzzles reached via the daily feed).
    @ViewBuilder
    private func packCard(_ ctx: PackContext) -> some View {
        if ctx.progress.isComplete {
            GameRow(
                title: ctx.pack.title, detail: "Pack complete",
                board: puzzle.grid, accent: ctx.pack.accent, trailing: .done(nil)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(ctx.pack.title) complete. Every puzzle in the pack is solved.")
        } else if let next = ctx.next {
            let locked = !ctx.pack.canPlay(next.id, isPremium: store.isPremium)
            Button {
                if locked {
                    paywallEntry = PaywallEntry(
                        source: .packCompletion, contextPackID: ctx.pack.id, contextPuzzleID: next.id
                    )
                } else if let url = URL(string: "biblecrossword://puzzle?id=\(next.id)") {
                    openURL(url)
                    onHome()
                }
            } label: {
                // Locked, what Premium opens: "3 more puzzles in this pack" is
                // the reason to keep going, said when the pack has just proved
                // itself. Open, how far along: the bar's Next Puzzle already
                // names the next step.
                GameRow(
                    title: ctx.pack.title,
                    detail: locked ? lockedPackLine(ctx) : "\(ctx.progress.solved) of \(ctx.progress.total) done",
                    board: next.grid, accent: ctx.pack.accent,
                    trailing: locked ? .locked : .page
                )
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(ctx.pack.title), \(ctx.progress.solved) of \(ctx.progress.total) solved.")
            .accessibilityHint(locked ? "Opens Premium upgrade options" : "Plays the next puzzle, \(next.title)")
        }
    }

    private func lockedPackLine(_ ctx: PackContext) -> String {
        let left = max(ctx.progress.total - ctx.progress.solved, 0)
        let noun = left == 1 ? "puzzle" : "puzzles"
        return "\(left) more \(noun) with Premium"
    }

    /// The finished board, the time and what the solve earned, on the blue card
    /// the puzzle was opened from. Until 2026-12-29 it was the time alone on
    /// the page's grey, with the board as a texture behind it.
    /// The confetti bursts over it.
    private var hero: some View {
        SolvedPoster(
            puzzle: puzzle, kicker: solvedKicker, seconds: seconds,
            facts: solvedFacts, notice: store.isPremium ? nil : limitNotice, newBook: newBook,
            // Low when there is an offer to make room for: under the tall
            // card the offer started behind the button bar.
            isLow: showsCompletionOffer || questContext.flatMap(graduationJourney) != nil
        )
        .overlay {
            if !reduceMotion {
                LottieView(animation: .named("puzzle_complete"))
                    .configure { $0.contentMode = .scaleAspectFit }
                    .playing(loopMode: .playOnce)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        // The cards' own column, so they share its edges.
        .padding(.horizontal, Theme.Spacing.m + Theme.Spacing.xs)
        .frame(maxWidth: 520)
        .padding(.top, Self.heroTopInset)
        .frame(maxWidth: .infinity)
    }

    /// Which of the day's puzzles was solved. A pack's puzzle is just solved.
    private var solvedKicker: String {
        if puzzle.isMini { return "Mini solved" }
        if puzzle.isSunday { return "Weekly solved" }
        return puzzle.id == puzzleProvider.dailyPuzzle()?.id ? "Daily solved" : "Solved"
    }

    /// What was good about this solve. Silent with a friend's result on
    /// screen: that card tells the story, and a solve opened again to answer
    /// one carries no count of hints. Silent too on what the invite row says.
    private var solvedFacts: String? {
        guard challenge == nil else { return nil }
        var facts: [String] = []
        if isNewBest, inviteMoment != .bestTime { facts.append("New best time") }
        if hintsUsed == 0, inviteMoment != .noHints { facts.append("No hints") }
        return facts.isEmpty ? nil : facts.joined(separator: " · ")
    }

    /// The book this solve put on the player's map: its first puzzle in it.
    private func loadNewBook() {
        guard isFirstSolve, challenge == nil, let book = BibleJourney.book(for: puzzle) else { return }
        let records = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        // This one counts whether or not its record has landed yet.
        let before = Set(records.filter(\.isCompleted).map(\.puzzleID)).subtracting([puzzle.id])
        let books = BibleJourney.booksTouched(completedPuzzleIDs: before, puzzles: puzzleProvider.allPuzzles)
        guard !books.contains(book.name) else { return }
        newBook = SolvedPoster.NewBook(book: book, count: books.count + 1)
    }

    /// The reminder ask or the invite, whichever is due, in one compact row
    /// near the top: as a card of its own far below the fold, 76 of 79 players
    /// never reached the reminder. It sat under the streak and the week until
    /// both left the app on 2026-12-29; with neither ask due there is no card.
    private var askCard: some View {
        VStack(spacing: Theme.Spacing.m) {
            if showReminderAsk {
                ReminderAskRow(
                    profile: profile,
                    surface: .completion,
                    onFinish: { withAnimation { showReminderAsk = false } }
                )
                .transition(.opacity)
            } else if let inviteMoment {
                inviteRow(inviteMoment)
                    .transition(.opacity)
                    .onScrollVisibilityChange(threshold: 0.6) { visible in
                        inviteRowVisible = visible
                        logInviteAskIfSeen()
                    }
            }
        }
        .completionCard()
    }

    // MARK: - Invite ask

    /// The invite, named on the solves worth sending (`InviteAsk`): what the
    /// player just did, what sending it earns, one button and a quiet ✕. Same
    /// shape and slot as the reminder ask, which outranks it. It opens the
    /// same share as the bar's Challenge pill — this is that action, said at
    /// the moment there is something to say, and reachable when Next Puzzle
    /// has the bar and the pill is in the overflow menu.
    private func inviteRow(_ moment: InviteAsk.Moment) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "flag.checkered")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(inviteTitle(moment))
                    .font(.subheadline.weight(.semibold))
                Text(inviteDetail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            // Tinted beside the bar's Next Puzzle; filled when the bar has
            // none, since the bar's own Challenge stands down for this row.
            Button {
                sendChallenge(rematch: lastOpponent != nil, source: "invite_row")
            } label: {
                Text("Challenge")
                    .font(.subheadline.weight(.semibold))
            }
            .modifier(ProminentWhen(isOn: chainTarget == nil))
            .buttonBorderShape(.capsule)
            .tint(Theme.accent)
            .accessibilityLabel(challengeTitle)
            .accessibilityHint("Shares this puzzle and your time with a friend")
            .accessibilityIdentifier("inviteAskSend")

            Button {
                analytics.log(.inviteAskDismissed(moment: moment.analyticsValue))
                withAnimation { inviteMoment = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Not now")
            .accessibilityIdentifier("inviteAskDismiss")
        }
    }

    private func inviteTitle(_ moment: InviteAsk.Moment) -> String {
        switch moment {
        case .bestTime: "Your best time yet"
        case .noHints: "Solved with no hints"
        }
    }

    private var inviteDetail: String {
        "See if a friend can beat \(TimeFormat.clock(seconds))"
    }

    private func maybeShowInviteAsk() {
        #if DEBUG
        // The eligible state takes a second full solve to reach;
        // the flag puts the row up for UI tests. Gating is unit-tested
        // (InviteAskTests).
        if ProcessInfo.processInfo.arguments.contains("-uiForceInviteAsk") {
            inviteMoment = .bestTime
            // A clean slate's first solve is due the reminder ask, which
            // holds the same slot.
            showReminderAsk = false
            return
        }
        #endif
        inviteMoment = InviteAsk.decide(InviteAsk.State(
            isFirstSolve: isFirstSolve,
            isMini: puzzle.isMini,
            hintsUsed: hintsUsed,
            isNewBest: isNewBest,
            totalCompleted: totalCompleted,
            otherAskOnScreen: challenge != nil || didRequestReview
                || showReminderAsk || returnDaySheetPending || dailyOffer != nil,
            lastShown: inviteAskLastShown == 0
                ? nil : Date(timeIntervalSinceReferenceDate: inviteAskLastShown),
            unanswered: inviteAskUnanswered
        ))
    }

    /// The impression, and the week's budget with it, once the row is really
    /// on screen: scrolled into view and not under a sheet. A row decided on
    /// appear but never seen costs nothing and is not counted as ignored.
    private func logInviteAskIfSeen() {
        guard let inviteMoment, inviteRowVisible, !didLogInviteAsk,
              !showReturnDaySheet, paywallEntry == nil,
              cardShare == nil, challengeShare == nil else { return }
        didLogInviteAsk = true
        inviteAskLastShown = Date().timeIntervalSinceReferenceDate
        inviteAskUnanswered += 1
        analytics.log(.inviteAskShown(moment: inviteMoment.analyticsValue))
    }

    /// The mini→daily chain target: today's full puzzle, offered only when this
    /// solve was a Mini and the daily hasn't been solved yet. Day-one puzzle
    /// completion is the strongest D1 signal we have; this is the moment the
    /// appetite for "one more" exists, so the next solve is one tap away.
    private func loadChainTarget() {
        // A pack's next puzzle, when this solve was in one and the next is
        // open to this player (2026-11-03): "play another" is the screen's
        // most valuable action, and it sat in the pack card below the verse.
        // Journeys stay out — their frame is one step a day.
        if let ctx = packContext, let next = ctx.next,
           ctx.pack.canPlay(next.id, isPremium: store.isPremium) {
            chainTarget = next
            return
        }
        if BeginnerPath.contains(puzzle, provider: puzzleProvider) {
            let records = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
            chainTarget = BeginnerPath.next(provider: puzzleProvider, recordsByID: records.byPuzzleID)
            return
        }
        let byID = ((try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []).byPuzzleID
        let limit = DailyLimit.current(provider: puzzleProvider, recordsByID: byID)
        chainTarget = DayChain.next(
            after: puzzle, daily: puzzleProvider.dailyPuzzle(), mini: puzzleProvider.dailyMini(),
            isSolved: { byID[$0.id]?.isCompleted == true || isLockedDaily($0, limit: limit, recordsByID: byID) }
        )
    }

    private func isLockedDaily(
        _ puzzle: Puzzle, limit: DailyLimit, recordsByID: [String: PuzzleRecord]
    ) -> Bool {
        limit.locks(
            puzzle, hasProgress: recordsByID[puzzle.id] != nil,
            isPremium: store.isPremium || StoreService.lastKnownPremium,
            challengedIDs: challengeService.pendingPuzzleIDs
        )
    }

    /// How many free Dailies this one leaves. Said once, on the solve that
    /// used one up.
    private func loadLimitNotice() {
        guard isFirstSolve, DailyLimitInstall.applies else { return }
        let byID = ((try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []).byPuzzleID
        let limit = DailyLimit.current(provider: puzzleProvider, recordsByID: byID)
        guard limit.counts(puzzle.id) else { return }
        limitNotice = limit.noticeAfterSolve
    }

    /// Fetch this week's standing for the leaderboard button. The solve's score
    /// was submitted moments ago, so give Game Center a beat to fold it in;
    /// if the fetch loses that race the button just keeps its generic title.
    private func loadWeeklyRank() {
        guard puzzle.isMini, gameCenter.isAuthenticated else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            weeklyRank = await gameCenter.weeklyMiniRank()
        }
    }

    /// The leaderboard button's title: the player's own standing once it loads.
    private var weeklyRankTitle: String {
        guard let weeklyRank else { return "Weekly Leaderboard" }
        return "#\(weeklyRank.rank) of \(weeklyRank.total) this week"
    }

    /// Star mark crowning the new-achievements card.

    /// The verse is the emotional payoff of the solve — the one card that gets
    /// special treatment (accent wash) while everything else recedes.
    /// The verse is content, not chrome: set straight on the paper, with the
    /// reference and a text link under it. It used to be a tinted card, the
    /// third container style on one screen.

    /// The next puzzle, by name, for a free player who has finished the day's
    /// Daily and Mini: its cover, its title, and the trial. The paywall it
    /// opens shows the pack it's in.
    /// The rules live in `NextPuzzleOffer`.
    ///
    /// It was one grey line, "Every pack and Journey, free for 7 days", shown
    /// once per device: 60 players saw it in the 30 days to 2026-12-22 and
    /// none opened it. Below the verse, never above it (the verse is this
    /// screen's reward), and a card the player taps rather than a sheet: the
    /// auto-paywall on completion was removed 2026-09-02.
    @ViewBuilder private var offerSlot: some View {
        if let daily = shownDailyOffer {
            offerButton(
                daily.puzzle, opening: PaywallEntry(source: .dailyLimit),
                eyebrow: daily.isTomorrows ? "Tomorrow's Daily" : "Today's Daily",
                detail: "Every Daily, with Premium", accent: Theme.accent
            )
        } else if let nextOffer {
            offerButton(
                nextOffer.puzzle,
                opening: PaywallEntry(
                    source: .completionOffer, contextPackID: nextOffer.pack.id,
                    contextPuzzleID: nextOffer.puzzle.id
                ),
                eyebrow: "Next puzzle", detail: nextOffer.pack.title, accent: nextOffer.pack.accent
            )
        }
    }

    private func offerButton(
        _ puzzle: Puzzle, opening entry: PaywallEntry, eyebrow: String, detail: String, accent: Color
    ) -> some View {
        Button {
            guard store.isPremium else {
                paywallEntry = entry
                return
            }
            if let url = URL(string: "biblecrossword://puzzle?id=\(puzzle.id)") {
                openURL(url)
                onHome()
            }
        } label: {
            offerCard(
                eyebrow: eyebrow, title: puzzle.title, detail: detail,
                action: store.isPremium ? "Play" : PremiumCopy.cardCTA(store)
            ) {
                BoardTile(board: puzzle.grid, accent: accent)
            }
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(store.isPremium ? "Plays this puzzle" : "Opens Premium options")
        .accessibilityIdentifier("completionOffer")
    }

    /// What to play next, and the one filled button on the screen while it's
    /// up: the bar's Challenge goes quiet (`barIsQuiet`). As one row with
    /// blue words it read as a third verse link, and half of it sat in the
    /// bar's fade.
    private func offerCard(
        eyebrow: String, title: String, detail: String, action: String,
        @ViewBuilder cover: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.m) {
                cover()
                VStack(alignment: .leading, spacing: 2) {
                    Text(eyebrow)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !store.isPremium {
                    Image(systemName: "crown.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.badgeRim)
                        .accessibilityLabel("Premium")
                }
            }
            Text(action)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Theme.accent, in: .capsule)
        }
        .completionCard()
    }

    private func maybeShowCompletionOffer() {
        let records = (try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        let recordsByID = records.byPuzzleID
        #if DEBUG
        // The day's two puzzles and a screen with no other ask; the flag puts
        // the card up on a clean slate's first solve, for the UI test. The
        // rule itself is unit-tested (NextPuzzleOfferTests).
        if ProcessInfo.processInfo.arguments.contains("-uiForceCompletionOffer") {
            showReminderAsk = false
            inviteMoment = nil
            nextOffer = pickNextOffer(recordsByID)
            return
        }
        #endif
        guard dailyOffer == nil, NextPuzzleOffer.isDue(offerState(recordsByID)) else { return }
        nextOffer = pickNextOffer(recordsByID)
    }

    /// The Daily before any pack: it's what they came back for.
    private func maybeShowDailyOffer() {
        guard DailyLimitInstall.applies else { return }
        let recordsByID = ((try? context.fetch(FetchDescriptor<PuzzleRecord>())) ?? []).byPuzzleID
        guard NextPuzzleOffer.isDue(offerState(recordsByID)) else { return }
        dailyOffer = DailyLimit.current(provider: puzzleProvider, recordsByID: recordsByID).offer(
            today: puzzleProvider.dailyPuzzle(),
            tomorrow: Calendar.current.date(byAdding: .day, value: 1, to: RotationClock.now)
                .flatMap { puzzleProvider.dailyPuzzle(for: $0) },
            isPremium: StoreService.lastKnownPremium, challengedIDs: challengeService.pendingPuzzleIDs
        ) { recordsByID[$0.id] != nil }
    }

    private func offerState(_ recordsByID: [String: PuzzleRecord]) -> NextPuzzleOffer.State {
        let limit = DailyLimit.current(provider: puzzleProvider, recordsByID: recordsByID)
        let today = [puzzleProvider.dailyPuzzle(), puzzleProvider.dailyMini()].compactMap(\.self)
        // One ask on the screen at a time, and none beside a puzzle they can
        // play for free (the bar's Next Puzzle) or a pack card that already
        // names what Premium opens.
        let packCardSells = packContext.map { ctx in
            ctx.next.map { !ctx.pack.canPlay($0.id, isPremium: store.isPremium) } ?? false
        } ?? false
        return NextPuzzleOffer.State(
            isPremium: store.isPremium,
            // A Daily they can't open isn't one left to play.
            finishedToday: !today.isEmpty && today.allSatisfy {
                recordsByID[$0.id]?.isCompleted == true
                    || isLockedDaily($0, limit: limit, recordsByID: recordsByID)
            },
            screenIsTaken: showReminderAsk || returnDaySheetPending || didRequestReview
                || inviteMoment != nil || chainTarget != nil || packCardSells
                || BeginnerPath.contains(puzzle, provider: puzzleProvider),
            lastShown: nextPuzzleOfferLastShown == 0
                ? nil : Date(timeIntervalSinceReferenceDate: nextPuzzleOfferLastShown)
        )
    }

    private func pickNextOffer(_ recordsByID: [String: PuzzleRecord]) -> NextPuzzleOffer.Pick? {
        let packs = PuzzlePack.notShadowedByQuests(
            puzzleProvider.availablePacks(), quests: puzzleProvider.quests
        )
        let thisWeeks = PuzzlePack.thisWeeksSet(in: packs)?.id
        let access = PuzzleAccess(
            provider: puzzleProvider, challengedIDs: challengeService.pendingPuzzleIDs,
            dailyLimit: .current(provider: puzzleProvider, recordsByID: recordsByID)
        )
        return NextPuzzleOffer.pick(
            from: packs,
            dayIndex: puzzleProvider.dayIndex(),
            recordsByID: recordsByID,
            puzzlesIn: { puzzleProvider.puzzles(in: $0) },
            isOpen: { access.canPlay($0, isPremium: false, hasProgress: recordsByID[$0.id] != nil) },
            isThisWeeks: { $0.id == thisWeeks }
        )
    }

    /// The Clue of the Day widget, offered once, from the third solve: by
    /// then the player has a habit for it to serve. Pointed at the
    /// interactive clue rather than the verse since 2026-11-10: a widget
    /// that can be played is a reason to look, and its solve shows the verse
    /// anyway. One quiet line like the
    /// board's, and never on the same screen as the offer — one ask under the
    /// verse at a time.
    private var widgetOffer: some View {
        Button {
            analytics.log(.widgetOfferTapped)
            showWidgetHow = true
        } label: {
            askRow("square.text.square", "Home Screen widget", "Solve a clue a day without opening the app")
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows how to add the widget")
    }

    private func maybeShowWidgetOffer() {
        // Not beside the graduation row either: one ask under the verse.
        guard !widgetOfferShown, !showsCompletionOffer, !showReminderAsk, inviteMoment == nil,
              questContext.flatMap(graduationJourney) == nil,
              profile.totalPuzzlesCompleted >= 3 else { return }
        widgetOfferShown = true
        showsWidgetOffer = true
    }

    /// The family board, said in the open. Since 2026-09-07 its only way in
    /// was the overflow menu, and no board was started after 2026-09-26 (9
    /// players had in the five weeks before). Same quiet line and slot as the
    /// widget offer, and it yields to every other ask: one under the verse at
    /// a time. Unlike those it isn't once-ever — a board belongs to a puzzle,
    /// so the line is true again on the next one.
    private var boardOffer: some View {
        Button {
            analytics.log(.familyBoardOfferTapped)
            startBoard()
        } label: {
            askRow("person.2", "Family board", "Race your family on this puzzle")
        }
        .buttonStyle(.plain)
        .accessibilityHint("Starts a family board and shares its link")
        .accessibilityIdentifier("familyBoardOffer")
    }

    /// A tappable row under the verse: the widget and the family board. The
    /// same row as Profile's (2026-12-29), a grey picture, a name and what it
    /// does. As one grey line it read as a caption (the widget line: 2 taps
    /// from 173 players in the 30 days to 2026-11-24). Still no blue: the bar
    /// keeps the screen's one coloured action.
    private func askRow(_ symbol: String, _ title: String, _ detail: String) -> some View {
        CoverRow(symbol: symbol, tint: .secondary, title: title, subtitle: detail)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, 12)
            .elevatedCard()
    }

    private func maybeShowBoardOffer() {
        #if DEBUG
        // The row needs a second solve and a screen with no other ask; the
        // flag puts it up on a clean slate's first, for the UI test.
        if ProcessInfo.processInfo.arguments.contains("-uiForceBoardOffer") {
            nextOffer = nil
            dailyOffer = nil
            showsWidgetOffer = false
            showsBoardOffer = true
            return
        }
        #endif
        // After the other offers, which keep the slot when they're due.
        // Not on the first solve (the celebration's), nor beside a friend's
        // result, which already has its own send-back.
        guard board == nil, challenge == nil,
              !showsWidgetOffer, !showsCompletionOffer, !showReminderAsk, inviteMoment == nil,
              questContext.flatMap(graduationJourney) == nil,
              profile.totalPuzzlesCompleted >= 2 else { return }
        showsBoardOffer = true
    }

    private func logCompletionOfferIfSeen() {
        guard completionOfferVisible, !didLogCompletionOffer,
              !showReturnDaySheet, paywallEntry == nil else { return }
        didLogCompletionOffer = true
        nextPuzzleOfferLastShown = Date().timeIntervalSinceReferenceDate
        let source: PaywallSource = dailyOffer == nil ? .completionOffer : .dailyLimit
        analytics.log(.upsellShown(source: source.rawValue))
    }

    /// The verse on the paper, left-aligned as the rest of the app sets
    /// Scripture (design canvas, 2026-10-24): serif, the reference under it on
    /// the left and "Read the passage" on the right, then the memory door as
    /// one quiet link. It was centred under a "Today's Verse" label with the
    /// memory door as a full-width grey pill — the biggest control on the
    /// screen after the bar.
    private var verseCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            // A size down from title2 (2026-11-03): at title2 under a large
            // time and a full card the screen read as crowded.
            Text(puzzle.verse)
                .font(.scripture(.title3))
                .tracking(-0.2)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Text(puzzle.reference)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            // Three buttons of one size, as Contacts sets call, message and
            // mail (2026-12-29). They were bare words in a row, and 33 of the
            // month's 314 solvers read on. One under another at large text.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
                : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
            layout { verseLinks }
                .buttonStyle(.actionTile)
                .padding(.top, Theme.Spacing.s)
        }
        .completionCard()
    }

    private var verseAudioSessionID: String { "completion:\(puzzle.id)" }

    /// Ink on grey, not blue: three blue links under the verse outshouted the
    /// one thing on the screen that should be blue, what to do next.
    @ViewBuilder
    private var verseLinks: some View {
        if !puzzle.verse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let listening = audio.isActive(sessionID: verseAudioSessionID)
            Button {
                if !listening {
                    analytics.log(.audioPlayed(source: "completion", mode: "verse", count: 1))
                }
                audio.speakVerse(
                    sessionID: verseAudioSessionID,
                    reference: puzzle.reference,
                    text: puzzle.verse
                )
            } label: {
                Label(
                    listening ? "Stop" : "Listen",
                    systemImage: listening ? "stop.circle.fill" : "speaker.wave.2"
                )
            }
            .accessibilityHint(listening ? "Stops reading the verse aloud" : "Reads the verse aloud")
            .popoverTip(NaturalVoiceTip())
        }
        Button {
            analytics.log(.scriptureOpened(reference: puzzle.reference, source: "puzzle_completion"))
            readerRouter.open(reference: puzzle.reference, source: "puzzle_completion")
            onHome()
        } label: {
            Label("Read", systemImage: "book")
        }
        .accessibilityLabel("Read the passage")
        .accessibilityHint("Closes this screen and opens the passage in the reader")
        memorizeButton
    }

    /// "Memorize": the verse they just filled in, as the level-1
    /// cloze grid, one tap away. A quiet link since 2026-10-24 (design
    /// canvas). It was a pill on the evidence that the chain pill is tapped by
    /// 111 of 203 solvers a month and the "Read the passage" link by 2 —
    /// watch `memory_verse_added` with source "completion" for the cost. Absent when
    /// the free shelf is full rather than shown to bounce off the paywall
    /// (38 opens, 0 buys in the 30 days to 2026-09-10). A verse already on
    /// the shelf offers practice instead of a second add.
    @ViewBuilder
    private var memorizeButton: some View {
        if MemoryCloze.isEligible(verseText: puzzle.verse) {
            let key = MemoryCloze.referenceKey(puzzle.reference)
            let held = memoryVerses.entry(for: key) != nil
            if held || memoryVerses.canStartNewVerse(isPremium: store.isPremium) {
                Button {
                    if !held {
                        memoryVerses.start(reference: puzzle.reference, verseText: puzzle.verse)
                        analytics.log(.memoryVerseAdded(reference: puzzle.reference, source: "completion"))
                    }
                    // The same route as the chain pill: a link, so the push
                    // lands a turn after this cover and the grid are gone.
                    var link = URLComponents()
                    link.scheme = "biblecrossword"
                    link.host = "memory"
                    link.queryItems = [
                        URLQueryItem(name: "ref", value: key),
                        URLQueryItem(name: "src", value: "completion"),
                    ]
                    if let url = link.url {
                        openURL(url)
                        onHome()
                    }
                } label: {
                    Label(held ? "Practice" : "Memorize", systemImage: "brain")
                }
                .accessibilityLabel(held ? "Practice it from memory" : "Try it from memory")
                .accessibilityHint("Closes this screen and opens the verse as a memory grid")
            }
        }
    }

    /// The badge just earned, as Profile → Badges shows it (2026-11-03): its
    /// own medal, "Badge earned", its name and what earned it. It was a
    /// generic blue star in a gold ring over "New Achievement!" and a second,
    /// different icon per badge — clip art, and not the object the player
    /// then finds in Profile.
    private var achievementsCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ForEach(Array(newAchievements.enumerated()), id: \.element.id) { index, achievement in
                HStack(spacing: Theme.Spacing.m) {
                    BadgeMedal(symbol: achievement.symbol, size: 56)
                        .overlay {
                            // The burst on the first medal only; Reduce Motion
                            // keeps the medal and drops the confetti.
                            if index == 0, !reduceMotion {
                                LottieView(animation: .named("achievement_unlock"))
                                    .configure { $0.contentMode = .scaleAspectFit }
                                    .playing(loopMode: .playOnce)
                                    .frame(width: 140, height: 140)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Badge earned")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(achievement.title)
                            .font(.headline)
                        Text(achievement.detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Theme.Spacing.m + Theme.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .elevatedCard()
    }

    /// Tomorrow hook, demoted to a quiet footer line — the streak already
    /// carries the retention message up in the stat line.

    /// Ask for a rating at the happiest moments in the loop — the triggers and
    /// their spacing live in `ReviewAsk.decide`; this just spends the flag the
    /// verdict names and calls the system prompt, which Apple further
    /// rate-limits. No sentiment card in front of it any more: in 2.5–2.6 the
    /// card sat below the fold and 15 of 15 players who were shown it never
    /// answered, so the ladder produced zero prompts while the direct call in
    /// 2.3–2.4 produced 28 in the same span — and the store rating it was
    /// meant to protect stood at 4.86.
    private func maybeRequestReview() {
        let state = ReviewAsk.State(
            totalCompleted: totalCompleted,
            currentStreak: streak,
            milestoneAsked: reviewPromptMilestone,
            streakAsked: streakReviewPromptShown,
            finishedCollection: finishedCollection,
            lastAsk: reviewPromptLastAsk == 0
                ? nil : Date(timeIntervalSinceReferenceDate: reviewPromptLastAsk),
            installedAt: profile.createdAt
        )
        guard let trigger = ReviewAsk.decide(state) else { return }
        // Claimed now so the other asks on this screen yield to it; spent
        // only once the prompt is actually requested.
        didRequestReview = true
        delayedAsks.append(Task {
            // Let the celebration land before the system sheet appears. A
            // screen closed in the meantime cancels the sleep: nothing spent.
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            switch trigger {
            case .milestone(let milestone): reviewPromptMilestone = milestone
            case .streak: streakReviewPromptShown = true
            // Nothing to spend: each finished collection is its own moment,
            // and the gap and Apple's cap pace them.
            case .collection, .periodic: break
            }
            reviewPromptLastAsk = Date().timeIntervalSinceReferenceDate
            analytics.log(.reviewPromptRequested(
                trigger: trigger.analyticsValue, totalCompleted: totalCompleted))
            #if DEBUG
            // Screenshot helper: the system sheet would sit over the shot.
            if ProcessInfo.processInfo.arguments.contains("-uiNoReview") { return }
            #endif
            requestReview()
        })
    }

    // No auto-presented paywall here any more. The first-solve and 3-day-streak
    // sheets (`first_completion`, `streak_3`) were shown to 88 free players in
    // the 30 days to 2026-09-02 and produced one CTA tap and zero purchases,
    // while covering the celebration and pre-empting the reminder ask. The
    // paywall is still reachable from this screen through the locked-pack
    // row — an ask the player chooses to tap. The mini upsell card went on
    // 2026-10-03: 15 players opened it in 30 days and none tapped through.

    /// Offer the daily reminder at the moment the product just proved its
    /// value — but only when this screen carries no other ask: a challenge
    /// result or a review sheet outrank it, and `ReminderAsk.decide` enforces
    /// the cross-surface caps (one ask per day anywhere, one per session,
    /// first three solves only).
    private var reminderAskEligible: Bool {
        guard challenge == nil, !didRequestReview else { return false }
        // No mini-upsell suppression here any more. It used to stand this ask
        // down on every Mini solve past the first — and for a free player
        // almost every completion is a Mini, so of 78 onboarding decliners in
        // the 30 days to 2026-08-23, only 8 ever met a re-ask and 1 reached
        // the system dialog. The completion ask has three impressions ever,
        // aimed at the permission grant that gates every retention loop.
        return ReminderAsk.decide(.completion, reminderAskState)
    }

    private var reminderAskState: ReminderAsk.State {
        ReminderAsk.State(
            remindersEnabled: remindersEnabled,
            permissionUndetermined: notifications.authorizationStatus == .notDetermined,
            totalCompleted: totalCompleted,
            completionAsksShown: completionReminderAsksShown,
            lastAskDay: reminderAskLastDay == 0 ? nil : Date(timeIntervalSinceReferenceDate: reminderAskLastDay),
            askedThisSession: ReminderAskSession.asked,
            returnDaySheetShown: didAskReminderAgain,
            isInstallDay: Calendar.current.isDateInToday(profile.createdAt)
        )
    }

    /// The once-ever full ask, over the completion screen of a solve on a
    /// later day than the install. It used to open at app launch on that day
    /// and 29 of 34 players tapped it away to get to the puzzle; here the
    /// puzzle is done and the habit is a fact. Yields to a challenge result
    /// and the review sheet like every other ask, and takes the day's budget
    /// so the inline card stands down. Slides up after the celebration lands.
    /// Long enough for the celebration to land. UI tests stretch it with
    /// `-uiAskDelay <seconds>` so closing the screen inside it is
    /// deterministic rather than a race with the simulator's speed.
    private static var returnDaySheetDelay: Duration {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let flag = args.firstIndex(of: "-uiAskDelay"), flag + 1 < args.count,
           let seconds = Double(args[flag + 1]) {
            return .seconds(seconds)
        }
        #endif
        return .seconds(1.5)
    }

    private func maybeShowReturnDaySheet() {
        guard challenge == nil, !didRequestReview else { return }
        #if DEBUG
        // Reaching the eligible state takes a real second day; the flag makes
        // the sheet inspectable. Gating is unit-tested (ReminderAskTests).
        let forced = ProcessInfo.processInfo.arguments.contains("-uiForceReminderPrompt")
        #else
        let forced = false
        #endif
        guard forced || ReminderAsk.decide(.returnDaySheet, reminderAskState) else { return }

        // The budget is taken now so the inline card decided next yields to
        // the sheet, and handed back if the screen closes before it slides up.
        let previousDay = reminderAskLastDay
        let previousAsked = ReminderAskSession.asked
        reminderAskLastDay = Calendar.current.startOfDay(for: Date()).timeIntervalSinceReferenceDate
        ReminderAskSession.asked = true
        returnDaySheetPending = true
        delayedAsks.append(Task {
            guard (try? await Task.sleep(for: Self.returnDaySheetDelay)) != nil else {
                reminderAskLastDay = previousDay
                ReminderAskSession.asked = previousAsked
                return
            }
            analytics.log(.reminderAskShown(source: ReminderAsk.Surface.returnDaySheet.rawValue))
            showReturnDaySheet = true
        })
    }

    private func maybeShowReminderAsk() {
        #if DEBUG
        // Same family as -uiForceReminderPrompt: the eligible state needs a
        // prior day's paywall and an unanswered onboarding, which takes two
        // real days to reach. Gating itself is unit-tested (ReminderAskTests).
        if ProcessInfo.processInfo.arguments.contains("-uiForceReminderAsk") {
            showReminderAsk = true
            analytics.log(.reminderAskShown(source: ReminderAsk.Surface.completion.rawValue))
            return
        }
        #endif
        let today = Calendar.current.startOfDay(for: Date()).timeIntervalSinceReferenceDate
        guard reminderAskEligible else { return }

        showReminderAsk = true
        completionReminderAsksShown += 1
        reminderAskLastDay = today
        ReminderAskSession.asked = true
        analytics.log(.reminderAskShown(source: ReminderAsk.Surface.completion.rawValue))
    }

    /// The bar: one primary action, Share beside it when it isn't the
    /// primary, and everything else social in the system overflow menu.
    /// Separate items rather than one HStack, because the system can only
    /// carry an item it can name — an icon on a side rail, icon and title in
    /// the overflow — and never a custom view.
    ///
    /// The exit is leading since 2026-10-24, as the design draws it and as
    /// the Premium page sets its ✕: the cover opens over the game, whose back
    /// button sits at that spot, so the exit lands under the hand that just
    /// used it. "…" moved down to the action bar beside Share.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                leave()
            } label: {
                Label("Close", systemImage: "xmark")
            }
        }
        // On a side rail the primary leaves the bar for the foot of the page
        // (`railPrimary`): the rail draws an item as its glyph alone, and the
        // screen's one call to action read as an unlabeled ▶ (iPhone Duo,
        // 2026-11-05).
        if !primaryOnPage, !hidesPrimary {
            ToolbarItem(placement: .bottomBar) {
                primaryAction
            }
        }
        if chainTarget == nil && challenge == nil {
            ToolbarItem(placement: .bottomBar) {
                shareButton(prominent: false)
            }
        }
        if hasOverflowActions {
            ToolbarItem(placement: .bottomBar) {
                Menu {
                    overflowActions
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
    }

    /// The screen's one primary: the next puzzle when there is one, else
    /// the challenge, else (a challenge arrived for this puzzle, and the
    /// result card already offers "Send Result Back") Share.
    @ViewBuilder
    private var primaryAction: some View {
        if firstRunPlan != nil {
            Button {
                leave()
            } label: {
                barLabel("Continue", systemImage: "arrow.forward")
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .accessibilityIdentifier("completionContinue")
        } else if let chainTarget {
            Button {
                analytics.log(.completionChainTapped(
                    fromPuzzleID: puzzle.id, toPuzzleID: chainTarget.id
                ))
                if let url = URL(string: "biblecrossword://puzzle?id=\(chainTarget.id)") {
                    openURL(url)
                    onHome()
                }
            } label: {
                barLabel(chainTitle, systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .accessibilityHint("Opens \(chainTarget.title)")
            .accessibilityIdentifier("completionNextPuzzle")
        } else if challenge == nil {
            challengeButton
        } else {
            // Plain: "Send Result Back" on the page is the filled one.
            shareButton(prominent: false)
        }
    }

    /// The primary as a full-width button pinned at the foot of the page,
    /// for when the bars are a side rail. Same column as the cards above.
    @ViewBuilder
    private var railPrimary: some View {
        if !hidesPrimary {
            primaryAction
                .controlSize(.large)
                .buttonBorderShape(.capsule)
                .padding(.horizontal, Theme.Spacing.m + Theme.Spacing.xs)
                .padding(.vertical, Theme.Spacing.s)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
        }
    }

    /// The page already carries the filled button, so the bar's Challenge
    /// stays in reach without competing with it.
    private var barIsQuiet: Bool {
        showsCompletionOffer || showReminderAsk || questContext.flatMap(graduationJourney) != nil
    }

    /// One column beside a side rail (the closed Duo): the quiet Challenge
    /// would float over the offer it stands down for, so it goes in "…".
    private var challengeInMenu: Bool {
        barsVertical && !twoPanes && barIsQuiet
            && chainTarget == nil && challenge == nil && !hidesPrimary
    }

    /// The scorecard's invite row is this same challenge, said with a reason.
    private var hidesPrimary: Bool {
        inviteMoment != nil && chainTarget == nil && challenge == nil
    }

    /// The bar's "next" label: the pack's next puzzle, the beginner path's
    /// next Mini, or the day's other puzzle.
    private var chainTitle: String {
        if let next = packContext?.next, next.id == chainTarget?.id { return "Next Puzzle" }
        if BeginnerPath.contains(puzzle, provider: puzzleProvider) { return "Next Mini" }
        return chainTarget?.isMini == true ? "Play the Mini" : "Play Today's Full Puzzle"
    }

    /// The invite, in the bar. Same action and name prompt as the menu item had.
    private var challengeButton: some View {
        Button {
            sendChallenge(rematch: lastOpponent != nil, source: "bar")
        } label: {
            barLabel(challengeTitle, systemImage: "flag.checkered", quiet: barIsQuiet)
        }
        // Blue, the app's action colour, since the hero left blue (2026-11-03).
        .modifier(ProminentWhen(isOn: !barIsQuiet))
        .tint(barIsQuiet ? Color.primary : Theme.accent)
        .accessibilityHint("Shares this puzzle and your time with a friend")
    }

    /// A bar primary's label: the words alone on a phone, where a bottom bar
    /// would reduce a Label to its glyph and the design sets the pill as text;
    /// icon and words across the column when the rail sends it to the page.
    @ViewBuilder
    private func barLabel(_ title: String, systemImage: String, quiet: Bool = false) -> some View {
        if primaryOnPage {
            Label(title, systemImage: systemImage)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
        } else {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(quiet ? Color.primary : .white)
                .padding(.horizontal, Theme.Spacing.s)
        }
    }

    /// Whether the overflow menu has anything in it — an empty ellipsis is
    /// a button that does nothing.
    private var hasOverflowActions: Bool {
        chainTarget != nil
            || challengeInMenu
            || (board == nil && !showsBoardOffer)
            || (puzzle.isMini && gameCenter.isAuthenticated)
    }

    /// Everything social that isn't the primary: same actions, same name
    /// prompt and share sheets, same events, one tap further away.
    @ViewBuilder
    private var overflowActions: some View {
        // When the chain owns the primary slot, Share and the challenge
        // step in here; otherwise both are in the bar already. A challenge
        // that arrived for this puzzle offers "Send Result Back" in the
        // result card — don't double up.
        if chainTarget != nil {
            Button {
                openShareCard()
            } label: {
                shareLabel
            }
        }
        if (challenge == nil && chainTarget != nil) || challengeInMenu {
            Button {
                sendChallenge(rematch: lastOpponent != nil, source: "menu")
            } label: {
                Label(challengeTitle, systemImage: "flag.checkered")
            }
        }
        // The row under the verse says it when it's up; not twice.
        if board == nil && !showsBoardOffer {
            Button {
                startBoard()
            } label: {
                Label("Start a Family Board", systemImage: "person.3")
            }
        }
        if puzzle.isMini && gameCenter.isAuthenticated {
            Button {
                gameCenter.showWeeklyMiniLeaderboard()
            } label: {
                Label(weeklyRankTitle, systemImage: "trophy")
            }
        }
    }

    /// Share in the bar: prominent when it leads the row, plain beside the
    /// challenge.
    @ViewBuilder
    private func shareButton(prominent: Bool) -> some View {
        if prominent {
            Button {
                openShareCard()
            } label: {
                barLabel("Share", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
        } else {
            Button {
                openShareCard()
            } label: {
                shareLabel
            }
        }
    }

    /// Builds the result block and hands it to the sheet on `content`.
    private func openShareCard() {
        analytics.log(.resultShareOpened(
            puzzleID: puzzle.id,
            puzzleKind: (puzzle.kind ?? .daily).rawValue,
            hintsUsed: hintsUsed,
            seconds: seconds,
            gridCells: resultGrid.cells
        ))
        // Text only. An image alongside it makes Messages render a photo
        // attachment and bury the block underneath — and the block, pasteable
        // into any thread, is the thing worth sending.
        cardShare = CardShare(items: [shareCaption])
    }

    private var shareLabel: some View {
        Label("Share", systemImage: "square.and.arrow.up")
    }

    /// An outgoing challenge to hand to the share sheet. Identifiable so it can
    /// drive `.sheet(item:)`; a fresh id each time forces re-presentation.
    private struct ChallengeShare: Identifiable {
        let id = UUID()
        let url: URL
        let caption: String
        /// Carried through the sheet so the completion handler knows whether to
        /// open a history row or mark the one this answers.
        let isRematch: Bool
        /// The control that opened the sheet — see `AnalyticsEvent.challengeSent`.
        var source = "bar"
        /// A board share is not a one-to-one challenge and must not land in the
        /// head-to-head history — there's no single opponent to record.
        var isBoard = false
    }

}

/// The paywall's entry point, as a sheet item.
///
/// A one-field wrapper exists only so the source can drive `.sheet(item:)`
/// rather than ride alongside a separate `isPresented` flag — see the comment
/// on `CompletionView.paywallEntry` for the mis-attribution that cost.
struct PaywallEntry: Identifiable {
    let source: PaywallSource
    /// The pack, puzzle or Journey the entry point named, so the paywall
    /// shows it.
    var contextPackID: String? = nil
    var contextPuzzleID: String? = nil
    var contextQuestID: String? = nil
    var id: String { source.rawValue }
}

/// How to add the Clue of the Day widget. iOS has no call that adds one for
/// the player, so the three steps are the whole of it.
private struct WidgetHowToSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let steps = [
        "Touch and hold an empty spot on your Home Screen.",
        "Tap Edit, then Add Widget.",
        "Search for Bible Crossword and choose Clue of the Day.",
    ]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                Text("One clue a day, solved by tapping letters right on your Home Screen. Get it and today's verse appears.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
                            Text("\(index + 1)")
                                .font(.headline)
                                .monospacedDigit()
                                .foregroundStyle(Theme.accent)
                            Text(step)
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Spacing.m + Theme.Spacing.xs)
            .navigationTitle("Add the clue widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// The page fading out under the close button and the action bar. Without
/// it the solve time scrolled up crisp behind the close button and the clock,
/// and a card at rest sat behind the bar's pill.
private struct SoftScrollEdges: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            content
        }
    }
}

/// Pins the completion's primary at the foot of the page while the bars are
/// a side rail. `safeAreaBar` gives it the scroll edge the system bars get;
/// before iOS 26 the rail never appears, so there is nothing to pin.
private struct RailPrimaryBar<Bar: View>: ViewModifier {
    var isOn: Bool
    @ViewBuilder var bar: () -> Bar

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.safeAreaBar(edge: .bottom, spacing: 0) {
                if isOn { bar() }
            }
        } else {
            content
        }
    }
}

/// Filled where it's the screen's one main action, plain where something else
/// on the page is.
private struct ProminentWhen: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

private extension View {
    /// The one container on the results screen: same fill, corner and inset
    /// for the week, the verse, and whatever comes next.
    func completionCard() -> some View {
        padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .elevatedCard()
    }
}
