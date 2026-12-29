//
//  ReminderAsk.swift
//  Bible Crossword Challenge
//
//  Whether a reminder opt-in ask may be shown on a given surface, as a pure
//  decision over plain values — same pattern as `DailyPresentation`. The views
//  own persistence (@AppStorage) and side effects; this owns the rules, so the
//  cross-surface guarantees (one ask per day, one per session, silence once
//  answered) are testable without SwiftUI.
//
//  Only players iOS has never asked are eligible: `.notDetermined` is the one
//  state where a tap can still reach the real system dialog. Players who
//  reached it and said no recover through the Settings reminder toggle's
//  deep-link to the system's notification settings, not another prompt.
//

import Foundation

enum ReminderAsk {
    /// Where an ask can appear. Raw values are the analytics `source`.
    ///
    /// Today had one too (`streak_card`), from a two-day streak, until
    /// 2026-12-22: nobody who saw it in 60 days turned reminders on.
    enum Surface: String {
        /// Completion screen, first few solves — asked at the moment the
        /// product just proved its value.
        case completion
        /// The full sheet (`DailyReminderPrompt`), once ever, over the
        /// completion screen of a solve on a later day than the install. It
        /// used to open at launch on that day: of 34 players who met it there
        /// (2.2–2.6, 45 days to 2026-09-02) 29 tapped "No thanks" and 2
        /// reached the dialog — a sheet in the way of the puzzle they came
        /// back for. After the solve the same sheet asks about a habit the
        /// player has just demonstrated. Raw value kept as `prompt` so the
        /// two placements compare directly in analytics.
        case returnDaySheet = "prompt"
        /// The first run's own page. Since 2026-12-26 it follows the first
        /// real puzzle (`FirstRunAsks`); before that it sat in onboarding,
        /// after the practice clue. Dropping the page altogether (2026-08-24
        /// to 2026-10-25) took opt-ins from ~25% of installs to ~3%.
        case onboarding
    }

    /// The completion ask retries across the first few solves until answered;
    /// beyond this it stops competing with a screen that has other work to do.
    static let maxCompletionAsks = 3

    struct State {
        var remindersEnabled: Bool
        /// `UNAuthorizationStatus == .notDetermined`, passed as a plain Bool so
        /// the model (and its tests) never import UserNotifications.
        var permissionUndetermined: Bool
        var totalCompleted: Int
        /// Impressions the completion ask has already spent.
        var completionAsksShown: Int
        /// Start-of-day stamp of the last ask on ANY surface, including the
        /// day-2 sheet. Encoded as start-of-day `timeIntervalSinceReferenceDate`.
        var lastAskDay: Date?
        /// True once any surface asked since process launch — two asks in one
        /// sitting reads as nagging even when the daily cap would allow it.
        var askedThisSession: Bool
        /// The return-day sheet has been shown (once ever).
        var returnDaySheetShown: Bool = false
        /// Today is the day the profile was created — a first sitting, not a
        /// return, so the return-day sheet has nothing true to say yet.
        var isInstallDay: Bool = false
        var now: Date = Date()
        var calendar: Calendar = .current
    }

    static func decide(_ surface: Surface, _ s: State) -> Bool {
        guard !s.remindersEnabled,
              s.permissionUndetermined,
              !s.askedThisSession
        else { return false }
        if let last = s.lastAskDay, s.calendar.isDate(last, inSameDayAs: s.now) {
            return false
        }
        switch surface {
        case .completion:
            return s.totalCompleted >= 1 && s.completionAsksShown < Self.maxCompletionAsks
        case .returnDaySheet:
            return s.totalCompleted >= 1 && !s.returnDaySheetShown && !s.isInstallDay
        case .onboarding:
            // A solved puzzle first: until then there is nothing to be
            // reminded of. The guards above cover the rest.
            return s.totalCompleted >= 1
        }
    }
}

/// Process-lifetime flag behind `State.askedThisSession`. A type rather than a
/// stored default deliberately: "this session" should reset on relaunch.
/// Main-actor isolated — every reader/writer is view code, and an unisolated
/// mutable static is a data race under strict concurrency.
enum ReminderAskSession {
    @MainActor static var asked = false
}
