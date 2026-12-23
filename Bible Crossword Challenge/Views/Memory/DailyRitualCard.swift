//
//  DailyRitualCard.swift
//  Bible Crossword Challenge
//
//  The day's memory verse on Today, once a puzzle is solved: one row that
//  opens one verse's grid, and says so when it's done. It was a card called
//  "Daily Bread" with a ring and two steps, read the verse then learn it,
//  until 2026-12-22. The results screen has just offered Listen, Read and
//  Memorize for that same verse, so Today asked again, and at length.
//
//  Narrow value inputs, like the other Today cards, and no navigation of its
//  own: HomeView owns that, and the row only says it was tapped.
//

import SwiftUI

struct DailyRitualCard: View {
    let ritual: DailyRitual
    let onOpen: () -> Void
    /// The row is on screen — the impression.
    let onSeen: () -> Void

    private var isDone: Bool { ritual.isComplete }

    var body: some View {
        CardGroup {
            Button(action: onOpen) {
                CoverRow(
                    symbol: isDone ? "checkmark" : "brain",
                    tint: isDone ? FeatureTint.solved : FeatureTint.memory,
                    title: title,
                    subtitle: subtitle,
                    showsChevron: !isDone
                )
                // Green is status here, not decoration: it means done.
                .environment(\.rowIconsNeutral, !isDone)
                .cardRowPadding()
            }
            .buttonStyle(PressableCardStyle())
            .disabled(isDone)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title). \(subtitle)")
            .accessibilityAddTraits(isDone ? [] : .isButton)
            .accessibilityIdentifier("ritualReview")
        }
        .onScrollVisibilityChange(threshold: 0.6) { visible in
            if visible { onSeen() }
        }
    }

    private var title: String {
        switch ritual.review {
        case .practice(_, let reference, _): "Practice \(reference)"
        case .learn(let verse): "Learn \(verse.reference) by heart"
        case .choose, .waitingForVerse: "Learn a verse by heart"
        case nil: "Memory verse practiced"
        }
    }

    private var subtitle: String {
        switch ritual.review {
        case .practice(_, _, let isDue): isDue ? "Due today · one minute" : "One minute"
        // Named, or it's a third verse on the page with no reason to be there.
        case .learn(let verse): verse.puzzleTitle.map { "From \($0) · one minute" } ?? "One minute"
        case .choose, .waitingForVerse: "Pick one to start with"
        case nil: "Done for today"
        }
    }
}
