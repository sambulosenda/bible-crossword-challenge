//
//  FirstRunAsksView.swift
//  Bible Crossword Challenge
//
//  The reminder and Premium pages a new player meets after their first real
//  puzzle. When they're due is `FirstRunAsks`; this is the pages.
//
//  Shown two ways: pushed onto the completion screen's stack when the puzzle
//  was solved, so the asks follow the celebration without a trip through
//  Today, and as a cover over Today when it wasn't.
//
//  Both pages were onboarding's until 2026-12-26 and keep its analytics names
//  (`onboarding_step` reminder and premium, source `onboarding`), so each
//  compares with its own past. What changed is the order: they now come after
//  `onboarding_completed` and the first `daily_puzzle_started`.
//

import SwiftUI
import StoreKit

struct FirstRunAsksView: View {
    let profile: PlayerProfile
    let pages: [FirstRunAsks.Page]
    var onFinish: () -> Void

    @Environment(StoreService.self) private var store
    @Environment(\.analytics) private var analytics
    @Environment(\.notifications) private var notifications
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.today) private var today

    @AppStorage(FirstRunAsks.pendingKey) private var firstRunPending = false
    @AppStorage("remindersEnabled") private var remindersEnabled = false
    @AppStorage("reminderMinutes") private var reminderMinutes = ReminderTime.defaultMinutes
    @AppStorage("reminderAskLastDay") private var reminderAskLastDay = 0.0

    @State private var index = 0
    /// Pages already counted: `onAppear` can run again, an impression can't.
    @State private var logged: Set<FirstRunAsks.Page> = []

    // Reminder page.
    @State private var reminderWorking = false
    /// The three times on offer, fixed when the page is built.
    @State private var reminderChoices: [Int] = []
    /// The page is too short for the Lock Screen's clock, so it shows the
    /// notification alone (iPhone SE).
    @State private var shortReminderPage = false

    // Offer page.
    @State private var offerArrivedAt: Date?
    @State private var didTapPremiumCTA = false
    /// The monthly (and lifetime) plans are showing.
    @State private var plansExpanded = false
    @State private var selectedPlanID = StoreService.yearlyID
    /// The page's height above the purchase bar, which decides how tall its
    /// covers are; 0 until it is laid out.
    @State private var offerRoom: CGFloat = 0

    private var page: FirstRunAsks.Page { pages[min(index, pages.count - 1)] }

    /// `onboarding_step`'s number and name for each page, as they were when
    /// onboarding held them.
    private static func step(_ page: FirstRunAsks.Page) -> (index: Int, name: String) {
        switch page {
        case .reminder: (3, "reminder")
        case .offer: (4, "premium")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch page {
                case .reminder: reminderPage.transition(pageTransition)
                case .offer: offerPage.transition(pageTransition)
                }
            }
            .clipped()

            controls
        }
        // The reminder is on the app's paper; the offer is on the Premium
        // page's blue, and the one fades into the other as the pages turn.
        .background((page == .offer ? Theme.heroDaily : Theme.background).ignoresSafeArea())
        .sensoryFeedback(.selection, trigger: index)
        .onAppear { arrive(page) }
        .onChange(of: index) { arrive(page) }
        .onChange(of: store.products.count) { _, _ in
            if selectedPlan == nil, let first = store.products.first {
                selectedPlanID = first.id
            }
        }
        .purchaseNoticeAlert(store)
        // One way forward: neither page is a step to come back to.
        .navigationBarBackButtonHidden()
        // The system's bar on both pages, so nothing moves between them: it
        // is what turns the clock and battery white on the blue.
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if page == .offer {
                // The escape every player scans for: after the 2026-08-11
                // price increase, with no visible one, a third of everyone
                // who reached this page quit the app on the spot.
                ToolbarItem(placement: .topBarLeading) {
                    Button { finish(exit: .close) } label: {
                        Label("Close and keep playing free", systemImage: "xmark")
                    }
                    .tint(.white)
                }
            }
        }
        .solidBar(Theme.heroDaily, isOn: page == .offer)
        .toolbar(.hidden, for: .bottomBar)
    }

    private var pageTransition: AnyTransition {
        reduceMotion ? .opacity : .push(from: .trailing)
    }

    /// Counts a page and spends what showing it spends.
    private func arrive(_ page: FirstRunAsks.Page) {
        guard logged.insert(page).inserted else { return }
        let step = Self.step(page)
        analytics.log(.onboardingStep(index: step.index, name: step.name))
        switch page {
        case .reminder:
            // The day's ask, so no other surface asks again this sitting.
            reminderAskLastDay = Calendar.current.startOfDay(for: Date()).timeIntervalSinceReferenceDate
            ReminderAskSession.asked = true
            analytics.log(.reminderAskShown(source: ReminderAsk.Surface.onboarding.rawValue))
        case .offer:
            // Seen, so it isn't owed again, even if the app is closed here.
            firstRunPending = false
            offerArrivedAt = Date()
            analytics.log(.paywallOpened(source: PaywallSource.onboarding.rawValue))
        }
    }

    // MARK: - Reminder

    /// The notification itself on a Lock Screen, then when to send it, so the
    /// player agrees to a thing they've seen rather than to "notifications".
    /// The system prompt only follows "Remind me".
    private var reminderPage: some View {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        // The reminder a yes schedules for tomorrow, word for word.
        let reminder = NotificationService.reminderCopy(
            dayOffset: 1, projectedLapse: nil,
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
        return OnboardingPage(spacing: Theme.Spacing.l, onVisibleHeight: { height in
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

            ReminderTimeChoices(
                choices: reminderChoices.isEmpty ? ReminderTime.choices(around: reminderMinutes) : reminderChoices,
                minutes: $reminderMinutes
            )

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

    /// The room the reminder page needs for the Lock Screen, the question and
    /// the three times without scrolling.
    private static let lockScreenRoom: CGFloat = 540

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

    // MARK: - Offer

    /// The paywall's own page, with its bar in `controls`. Top-aligned and
    /// scrolling: the plan and the button that buys it are in the controls,
    /// so nothing here has to sit on them.
    private var offerPage: some View {
        OnboardingPage(spacing: 0, alignment: .top,
                       padding: EdgeInsets(top: Theme.Spacing.m,
                                           leading: PaywallMetrics.margin,
                                           bottom: Theme.Spacing.m,
                                           trailing: PaywallMetrics.margin),
                       onVisibleHeight: { height in
            // Opening the other plans takes room from the covers.
            withAnimation(plansExpanded && !reduceMotion ? .snappy(duration: 0.3) : nil) { offerRoom = height }
        }) {
            OnboardingOfferContent(
                trial: store.isPremium ? nil : selectedPlan.flatMap { store.introOffer(for: $0) },
                room: max(0, offerRoom - Theme.Spacing.m * 2)
            )
        }
    }

    /// The plan the page has selected, or nil while products are still loading.
    private var selectedPlan: Product? {
        store.products.first { $0.id == selectedPlanID }
    }

    private func buySelectedPlan() {
        didTapPremiumCTA = true
        Task {
            guard let plan = selectedPlan else { return finish(exit: .noPlan) }
            // Named the way the sheet names it, so the two surfaces' `plan`
            // values are comparable.
            let planName = PremiumOfferView.planTitle(plan).lowercased()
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
            case .failed, .pending:
                // Stay, so the notice alert can present; the ✕ still exits.
                break
            }
        }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: Theme.Spacing.s) {
            switch page {
            case .reminder: reminderControls
            case .offer: offerControls
            }
        }
        // Match the page column above, so the button never grows wider than
        // the content it belongs to.
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, page == .offer ? PaywallMetrics.margin : Theme.Spacing.l)
        .padding(.top, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.s)
        // Take the height these labels need: at accessibility text sizes the
        // buttons truncated rather than wrapped, on the one control that has
        // to state the offer exactly. The pages scroll, so they give instead.
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var reminderControls: some View {
        Button {
            enableReminder()
        } label: {
            if reminderWorking {
                ProgressView().tint(.white)
            } else {
                Text("Remind me at \(reminderTimeText)")
                    .multilineTextAlignment(.center)
            }
        }
        .buttonStyle(.pillAccent)
        .disabled(reminderWorking)
        .accessibilityHint("Asks for notification permission")
        Button("Not now") {
            analytics.log(.reminderDeclined(source: ReminderAsk.Surface.onboarding.rawValue))
            advance()
        }
        .font(.subheadline.weight(.semibold))
        .tint(.secondary)
        .padding(.vertical, Theme.Spacing.s)
        .disabled(reminderWorking)
    }

    @ViewBuilder
    private var offerControls: some View {
        if store.isPremium {
            // A Restore on this page can land here already subscribed. A buy
            // button for a product they own would only have StoreKit refuse it.
            Button("Continue") { finish(exit: .premiumContinue) }
                .buttonStyle(.pillOnColor)
                .controlSize(.large)
        } else {
            // The ✕ is the one visible way past. A second "Not now" under the
            // button, right after the reminder page's, invited a dismissal by
            // habit. `fallbackDecline` is for products that failed to load.
            PaywallPlanBar(
                selectedID: $selectedPlanID,
                plansExpanded: $plansExpanded,
                onBuy: buySelectedPlan,
                fallbackDecline: ("Continue free", { finish(exit: .freeLink) })
            )
        }
    }

    // MARK: - Flow

    private func advance() {
        guard index + 1 < pages.count else { return finish(exit: nil) }
        withAnimation(.easeInOut(duration: 0.35)) { index += 1 }
    }

    /// `exit` names what took the player off the offer; nil when this run
    /// ended on the reminder.
    private func finish(exit: PaywallExit?) {
        if let exit, let offerArrivedAt {
            analytics.log(.paywallDismissed(
                source: "onboarding",
                secondsOnScreen: Int(Date().timeIntervalSince(offerArrivedAt).rounded()),
                ctaTapped: didTapPremiumCTA,
                exit: exit
            ))
            self.offerArrivedAt = nil
        }
        firstRunPending = false
        onFinish()
    }
}
