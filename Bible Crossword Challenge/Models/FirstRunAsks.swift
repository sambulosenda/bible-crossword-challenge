//
//  FirstRunAsks.swift
//  Bible Crossword Challenge
//
//  The two questions a new player is asked, the daily reminder and Premium,
//  and when. Both were onboarding pages until 2026-12-26, between a
//  three-letter practice clue and the first real puzzle. On 2.28 a third of
//  new players never finished that puzzle, and finishing it is what goes with
//  coming back (28% next day against 11%), so now it comes first.
//
//  Owed from the end of onboarding (`pendingKey`) and paid once:
//  - puzzle solved: from the completion screen's Continue;
//  - puzzle left unsolved, or the app closed: over Today, the offer alone.
//    The reminder waits for a first solve (`ReminderAsk.decide`).
//
//  A pure decision over plain values, same pattern as `ReminderAsk`.
//

import Foundation

enum FirstRunAsks {
    /// `UserDefaults` flag, set as onboarding ends and cleared once the offer
    /// is on screen. Absent for everyone who onboarded before this shipped,
    /// who met both asks back then.
    static let pendingKey = "firstRunAsksPending"

    enum Page: Hashable { case reminder, offer }

    /// The pages of one run, fixed when it's decided so none can appear or
    /// vanish while the player is on it.
    struct Plan: Identifiable, Equatable {
        let id = UUID()
        let pages: [Page]

        static func == (a: Plan, b: Plan) -> Bool { a.pages == b.pages }
    }

    /// Nil when there is nothing left to ask.
    static func plan(isPremium: Bool, reminderDue: Bool) -> Plan? {
        let pages: [Page] = (reminderDue ? [.reminder] : []) + (isPremium ? [] : [.offer])
        return pages.isEmpty ? nil : Plan(pages: pages)
    }
}
