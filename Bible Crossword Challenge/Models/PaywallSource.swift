//
//  PaywallSource.swift
//  Bible Crossword Challenge
//
//  Every place in the app that can open the paywall, as a type instead of a
//  string.
//
//  It used to be a bare `String`, matched inside `PaywallView` with a failable
//  `init(rawValue:)` that fell through to the standing promise when nothing
//  matched. That fallback was doing far more work than it looked: four live
//  entry points — the memory-verse cap, a locked step on a Journey, a locked
//  book on the map, and a locked puzzle chip under a chapter — had never been
//  added to the switch, so four walls in the app sold Premium with the line
//  written for a player who hadn't hit one. Nothing failed and nothing logged;
//  the copy just quietly went missing at the moment it mattered most.
//
//  As a type the same mistake can't compile. `headline` switches over every
//  case with no `default`, so a new entry point cannot be added without
//  deciding what it says.
//
//  The raw values are the analytics labels, unchanged — every `paywall_opened`,
//  `paywall_cta_tapped` and `premium_purchased` series keeps its history across
//  this change.
//

/// Where a paywall was opened from. Drives both the promise at the top of the
/// screen and the attribution on every event the screen emits.
enum PaywallSource: String, CaseIterable, Hashable, Identifiable {
    var id: String { rawValue }
    /// The daily hint quota ran out and the player tapped "Unlimited" on the
    /// inline notice.
    case hintLimit = "hint_limit"
    /// The offer card raised the first time in a puzzle a hint is refused.
    /// Its own label so it reads against the old chip's `hint_limit` taps.
    /// See `HintUpgradeSheet`.
    case hintLimitCard = "hint_limit_card"
    /// The "Unlimited hints" link under the hint sheet — asked before any
    /// wall, so its own label rather than either of the two above.
    case hintSheet = "hint_sheet"
    /// The next puzzle, named under the verse on the completion screen once
    /// the day's free puzzles are done (`NextPuzzleOffer`). Until 2.28 it was
    /// a generic line shown once per device. Not `completion`: that label is
    /// a pre-2.0 mis-attribution artifact and must stay filtered out of readouts.
    case completionOffer = "completion_offer"
    /// The upgrade card on Today.
    case homeCard = "home_card"
    /// The same card once the player has a streak of a week or more, when it
    /// speaks to the habit instead of the catalogue. Its own label so the
    /// streak copy can be judged against the plain card.
    case streakCard = "streak_card"
    /// The line under the streak in the sheet the flame opens: Premium's
    /// weekly freeze, offered where the freezes are counted.
    case streakFreeze = "streak_freeze"
    /// The upsell card on the profile screen.
    case profile
    /// A locked row, or the footer button, in the archive.
    case archive
    /// A locked day, or the offer row, on the calendar of past puzzles.
    /// Its own label so the calendar reads apart from the Library list.
    case pastPuzzles = "past_puzzles"
    /// A premium collection the player opened but can't play.
    case packLocked = "pack_locked"
    /// Finishing a puzzle inside a pack whose remainder is locked.
    case packCompletion = "pack_completion"
    /// A locked puzzle, or the offer, in one of the weekly Premium sets —
    /// reached from Today's "New This Week" row or the Weekly shelf. Its own
    /// label: the weekly sets are the Premium reason being tested from
    /// 2026-11-29, and `pack_locked` would bury them under the packs.
    case weeklyDrop = "weekly_drop"
    /// A premium Journey's detail screen.
    case questLocked = "quest_locked"
    case pathGraduation = "path_graduation"
    /// A locked puzzle in a book on the Bible map.
    case journey
    /// Exporting a printable PDF of a puzzle, pack, or Journey.
    case print
    /// The one re-offer a player gets after backing out of Apple's sheet.
    /// See `TrialReoffer`.
    case trialAbandon = "trial_abandon"
    /// Onboarding's own premium page. It never presents `PaywallView` — the
    /// page builds `PremiumOfferView` itself and picks its own promise — but
    /// it shares the label so both surfaces land in one funnel.
    case onboarding

    /// The promise this entry point opens with.
    ///
    /// Someone who just hit a hint wall and someone browsing from their profile
    /// are asking different questions, and `source` is already threaded through
    /// for attribution — so the copy follows it with no new plumbing, and
    /// `premium_purchased` carries the same value to judge it by later.
    ///
    /// Deliberately exhaustive, with no `default`. The generic promise is a
    /// real answer for the surfaces that have no wall to name, but it has to be
    /// chosen rather than inherited: as a fallback it silently absorbed four
    /// entry points that each had something specific to say.
    ///
    /// Two of these are refined at the point of use, where the screen knows
    /// something this type can't — the season a pack is leaving in, and the
    /// length of the trial a player walked away from. See
    /// `PaywallView.headlineText`.
    var headline: String {
        switch self {
        case .hintLimit, .hintLimitCard, .hintSheet:
            return "Never stuck for long."
        case .completionOffer:
            // They just finished one; the offer is the rest of it.
            return "There's so much more\nwhere that came from."
        case .homeCard:
            return "Make it part of the morning."
        case .streakCard:
            // They already have the habit; the offer is what's beyond the
            // daily. Nothing about the streak itself here: this card was
            // written when Premium didn't touch it. `streakFreeze` is the
            // surface that sells the weekly freeze.
            return "You've made it a habit.\nHere's the rest of it."
        case .streakFreeze:
            // The perk, as what it does for them. True as of 2026-11-24:
            // Premium adds a freeze each week (`Streaks.refillPremiumFreeze`).
            return "Miss a day.\nKeep your streak."
        case .archive:
            return PremiumCopy.archive
        case .pastPuzzles:
            // The wall is a day they can see and can't open.
            return "Every day's puzzle\nis still here."
        case .packLocked:
            // The evergreen line. A seasonal pack states its own constraint —
            // see `PaywallView.headlineText`.
            return "The packs are waiting."
        case .packCompletion:
            return "The rest of the pack is waiting."
        case .weeklyDrop:
            // The offer is the cadence, not this one set.
            return "New puzzles\nevery week."
        case .questLocked:
            // No pacing: a Journey is steps, taken whenever they like.
            return "Every Journey,\nat your own pace."
        case .pathGraduation:
            // They just finished Your First Seven; the offer is what's next.
            return "Seven down.\nEvery Journey is next."
        case .journey:
            // A locked puzzle inside a book: the gap is the rest of the book,
            // not the shelf. Said as puzzles, because every benefit under it
            // is about play — "all the way through" read as a reading offer.
            return "Every puzzle, in every book."
        case .print:
            // Printing for small groups, Sunday school, and family tables.
            return "Print any puzzle\nfor the table."
        case .profile, .onboarding, .trialAbandon:
            // No wall behind them. A player who hasn't hit one needs telling
            // what the app is for, not what it withholds — and the re-offer
            // names the trial itself when the offer is still live.
            return PremiumCopy.promise
        }
    }
}
