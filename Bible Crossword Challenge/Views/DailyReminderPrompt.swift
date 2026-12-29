//
//  DailyReminderPrompt.swift
//  Bible Crossword Challenge
//
//  The second ask for a daily reminder, shown once, over the completion screen
//  of a solve on a later day than the install (see
//  `ReminderAsk.Surface.returnDaySheet`). It used to open at launch on that
//  day; 29 of the 34 players who met it there tapped it away to reach the
//  puzzle. Now the puzzle is done and the sheet asks about a habit the player
//  has just demonstrated.
//
//  Why a second ask exists at all: of 66 players who reached the onboarding
//  reminder step, 48 tapped "Not now" and 8 more declined the system dialog —
//  10 ended up with a reminder. The Profile toggle that could fix that has, on
//  the same period's data, never been used once. Retention is the app's binding
//  constraint, and a reminder is the only mechanism that brings anyone back, so
//  leaving 48 players with no second chance was the largest fixable gap.
//
//  The 48 who tapped "Not now" never called `requestAuthorization()`, so iOS
//  has not spent their one system prompt. That is what makes this worth doing:
//  the re-ask can be the real thing, not a plea to visit Settings. Players who
//  reached the system dialog and denied it are deliberately excluded — for them
//  a prompt does nothing, and Settings is a separate piece of work.
//

import SwiftUI

/// A mock of the reminder being asked for. Shared with onboarding so both asks
/// show the same notification: the player agrees to a thing they have seen,
/// rather than to "notifications".
struct NotificationPreviewCard: View {
    /// The day-2 sheet's words by default; onboarding passes the reminder it
    /// is about to schedule.
    var title = "Bible Crossword"
    var message = "A fresh Bible crossword is waiting for you."
    var fill: Color = Theme.surface

    /// The app's own icon, as iOS draws it on the real thing. Read from the
    /// bundle so it can't fall behind the one on the Home Screen.
    private static let appIcon: UIImage? = {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let primary = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        let files = primary?["CFBundleIconFiles"] as? [String]
        return files?.last.flatMap { UIImage(named: $0) }
    }()

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            if let icon = Self.appIcon {
                Image(uiImage: icon)
                    .resizable()
                    .frame(width: 38, height: 38)
                    .clipShape(.rect(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 1) {
                // "now" on the title's line, as iOS sets it, so the message
                // has the card's full width.
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                    Spacer(minLength: Theme.Spacing.s)
                    Text("now")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

        }
        .padding(Theme.Spacing.m)
        .elevatedCard(fill: fill, cornerRadius: 18)
    }
}

struct DailyReminderPrompt: View {
    let profile: PlayerProfile
    /// Called when the sheet should close, whichever way it ended. The caller
    /// records that the ask has happened — this view never asks twice.
    let onFinish: () -> Void

    @Environment(\.analytics) private var analytics
    @Environment(\.notifications) private var notifications
    @AppStorage("remindersEnabled") private var remindersEnabled = false
    @AppStorage("reminderMinutes") private var reminderMinutes = ReminderTime.defaultMinutes
    @Environment(\.today) private var today
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var working = false
    /// Morning, afternoon and evening, one of them the hour they play at.
    @State private var choices: [Int] = []

    private var reminderTimeText: String {
        ReminderTime.date(fromMinutes: reminderMinutes)
            .formatted(date: .omitted, time: .shortened)
    }

    /// The first-run page's own picture and choices (2026-12-29): the
    /// reminder on a Lock Screen, and three times to tap. This sheet showed a
    /// bare notification over a system time picker.
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                question
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.top, Theme.Spacing.xl)
                    .padding(.bottom, Theme.Spacing.m)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            buttons
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.bottom, Theme.Spacing.m)
                .frame(maxWidth: 520)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .interactiveDismissDisabled(working)
        // This sheet appears right after a solve, so "now" is the play hour
        // worth reminding them at — see `seedSuggestionIfUnset`. The times are
        // fixed once, so tapping Morning can't lose the player's own hour.
        .onAppear {
            ReminderTime.seedSuggestionIfUnset()
            if choices.isEmpty {
                choices = ReminderTime.choices(around: UserDefaults.standard.integer(forKey: "reminderMinutes"))
            }
        }
    }

    private var question: some View {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        // The reminder a yes schedules for tomorrow, word for word.
        let reminder = NotificationService.reminderCopy(
            dayOffset: 1, projectedLapse: nil,
            verse: NotificationService.verseLine(on: tomorrow, calendar: .current)
        )
        return VStack(spacing: Theme.Spacing.l) {
            if !typeSize.isAccessibilitySize {
                Group {
                    if verticalSizeClass == .compact {
                        NotificationPreviewCard(title: reminder.title, message: reminder.body)
                    } else {
                        ReminderLockScreen(minutes: reminderMinutes, day: tomorrow, title: reminder.title, message: reminder.body)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Example reminder: \(reminder.title). \(reminder.body)")
            }

            VStack(spacing: Theme.Spacing.s) {
                Text("You came back and solved it")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                // Names what they already did rather than what the app wants:
                // they returned of their own accord and finished — the
                // reminder is for repeating that, not for starting it.
                Text("Same time\ntomorrow?")
                    .font(.scripture(.largeTitle, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            ReminderTimeChoices(
                choices: choices.isEmpty ? ReminderTime.choices(around: reminderMinutes) : choices,
                minutes: $reminderMinutes
            )
        }
    }

    private var buttons: some View {
            VStack(spacing: Theme.Spacing.s) {
                Button {
                    enable()
                } label: {
                    Group {
                        if working {
                            ProgressView().tint(Theme.onInk)
                        } else {
                            Text("Remind me at \(reminderTimeText)")
                        }
                    }
                }
                // Blue, the app's action colour (2026-11-03); it was the ink
                // pill, the last black button in the solve flow.
                .buttonStyle(.pillAccent)
                .disabled(working)

                // Same weight as onboarding's. A second ask is already pushing
                // it; a hard-to-refuse one would be worse than not asking.
                Button("No thanks") {
                    // Same event as onboarding's decline, so the two asks can be
                    // compared directly — see `Analytics.reminderDeclined`.
                    analytics.log(.reminderDeclined(source: "prompt"))
                    onFinish()
                }
                .font(.subheadline.weight(.semibold))
                .tint(.secondary)
                .padding(.top, Theme.Spacing.xs)
                .disabled(working)
            }
    }

    private func enable() {
        working = true
        Task {
            // Same events as onboarding, so the two asks can be compared
            // directly rather than needing a separate funnel.
            let granted = await ReminderOptIn.enable(
                source: "prompt", profile: profile,
                notifications: notifications, analytics: analytics,
                minutes: reminderMinutes
            )
            if granted { remindersEnabled = true }
            working = false
            onFinish()
        }
    }
}

// MARK: - Shared accept flow

/// The one place a reminder ask reaches the system dialog. Every surface
/// (day-2 sheet, completion card, streak card) funnels through here so the
/// grant is logged with its source and the schedule lands the same way.
enum ReminderOptIn {
    /// Returns whether permission was granted. The caller flips its own
    /// `remindersEnabled` @AppStorage on true — this writes the shared default
    /// so out-of-view readers agree, but SwiftUI bindings refresh from the
    /// caller's wrapper.
    @MainActor
    static func enable(
        source: String,
        profile: PlayerProfile,
        notifications: NotificationService,
        analytics: AnalyticsService,
        minutes: Int
    ) async -> Bool {
        let granted = await notifications.requestAuthorization()
        analytics.log(.notificationPermission(granted: granted, source: source))
        if granted {
            UserDefaults.standard.set(true, forKey: "remindersEnabled")
            analytics.log(.reminderSettingChanged(enabled: true))
            await notifications.reschedule(
                for: profile, enabled: true, minutes: minutes,
                // Granting a reminder never turns on pack news: that is a
                // separate, explicit opt-in in Settings.
                packNews: UserDefaults.standard.bool(forKey: "packNewsEnabled")
            )
        }
        return granted
    }
}

// MARK: - Inline ask row

/// The smallest form of the ask: one row for a card the player is already
/// looking at (the completion scorecard, under the week row). No preview, no
/// kicker — the surrounding card supplies the context, and the row's job is
/// to be seen. Same accept path and analytics as the other surfaces.
struct ReminderAskRow: View {
    let profile: PlayerProfile
    let surface: ReminderAsk.Surface
    /// Called once the ask is answered either way, so the owner can remove
    /// the row. Impressions are recorded by the owner when it decides to show.
    let onFinish: () -> Void

    @Environment(\.analytics) private var analytics
    @Environment(\.notifications) private var notifications
    @AppStorage("remindersEnabled") private var remindersEnabled = false
    @AppStorage("reminderMinutes") private var reminderMinutes = ReminderTime.defaultMinutes
    @State private var working = false

    private var reminderTimeText: String {
        ReminderTime.date(fromMinutes: reminderMinutes)
            .formatted(date: .omitted, time: .shortened)
    }

    var body: some View {
        // One row (2026-11-03): bell, what it does, the button, and a quiet ✕
        // to decline. It was a title, a two-line pitch and a row of two
        // buttons, which made the scorecard two cards in one.
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "bell.badge")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Remind me at \(reminderTimeText)")
                    .font(.subheadline.weight(.semibold))
                Text("Once a day. Change it in Settings.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button {
                enable()
            } label: {
                Group {
                    if working {
                        ProgressView().tint(.white)
                    } else {
                        Text("Remind me")
                            .foregroundStyle(.white)
                    }
                }
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Theme.accent)
            .disabled(working)
            .accessibilityLabel("Remind me at \(reminderTimeText)")
            .accessibilityHint("Asks for notification permission")

            Button {
                analytics.log(.reminderDeclined(source: surface.rawValue))
                onFinish()
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(working)
            .accessibilityLabel("Not now")
        }
        // Mid-play, so "now" is the play hour the button should offer — see
        // `seedSuggestionIfUnset`.
        .onAppear { ReminderTime.seedSuggestionIfUnset() }
    }

    private func enable() {
        working = true
        Task {
            let granted = await ReminderOptIn.enable(
                source: surface.rawValue, profile: profile,
                notifications: notifications, analytics: analytics,
                minutes: reminderMinutes
            )
            if granted { remindersEnabled = true }
            working = false
            onFinish()
        }
    }
}
