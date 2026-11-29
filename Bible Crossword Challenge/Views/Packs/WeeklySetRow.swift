//
//  WeeklySetRow.swift
//  Bible Crossword Challenge
//
//  Today's "New This Week" row: the weekly Premium set, under the day's
//  short games (2026-11-29).
//
//  Premium had no reason for a daily player: the free tier covers the daily
//  habit, and "more puzzles" means nothing to someone who plays once a day.
//  New puzzles every week is a reason that recurs. Showing specific content
//  is what has sold here (Today's Premium row and locked Journeys, 14–31% of
//  openers); walls haven't (~2%). So the row names the set, and its first
//  puzzle is free for everyone.
//
//  The impression is Today's to log, not this row's: the row sits in an `if`
//  a purchase or a new week changes, and a guard it owned would reset.
//

import SwiftUI

struct WeeklySetRow: View {
    let pack: PuzzlePack
    let recordsByID: [String: PuzzleRecord]
    /// Whether the row is on screen, for Today's once-per-visit impression.
    var onVisibilityChange: (Bool) -> Void = { _ in }

    @Environment(StoreService.self) private var store

    var body: some View {
        let progress = PackProgress(pack: pack, recordsByID: recordsByID)
        let subtitle = "\(pack.title) · \(Self.meta(pack: pack, progress: progress, isPremium: store.isPremium, recordsByID: recordsByID))"
        NavigationLink(value: PackRoute(pack: pack, source: .weekly)) {
            CoverRow(
                symbol: progress.isComplete ? "checkmark" : pack.coverSymbol,
                tint: FeatureTint.daily,
                title: "New This Week",
                subtitle: subtitle
            )
            .cardRowPadding()
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("New this week. \(subtitle)")
        .accessibilityIdentifier("weeklySetRow")
        .onScrollVisibilityChange(threshold: 0.6, onVisibilityChange)
    }

    /// The line after the set's title, in the words a pack tile uses: locked,
    /// its size or that the first one is free; open, the progress. No
    /// "· Premium": the free puzzle is the offer, and the page says the rest.
    static func meta(
        pack: PuzzlePack, progress: PackProgress, isPremium: Bool,
        recordsByID: [String: PuzzleRecord]
    ) -> String {
        let size = "\(progress.total) puzzle\(progress.total == 1 ? "" : "s")"
        if pack.isPremium && !isPremium {
            let freeLeft = pack.unsolvedFreePuzzleID(isPremium: isPremium, recordsByID: recordsByID) != nil
            return freeLeft ? PuzzlePack.freeSampleMeta : size
        }
        if progress.isComplete { return "Complete" }
        return progress.solved > 0 ? "\(progress.solved) of \(progress.total) solved" : size
    }
}
