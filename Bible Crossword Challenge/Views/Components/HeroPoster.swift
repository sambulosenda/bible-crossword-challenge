//
//  HeroPoster.swift
//  Bible Crossword Challenge
//
//  Today's lead card: the puzzle's board, then its name, then the button
//  (2026-12-29). The board was a 132pt picture beside the words, and the card
//  read as an article with an illustration. It is the composition of
//  `FirstPuzzleIntro`, so the first puzzle a player is handed and every one
//  after it are introduced the same way. Shared by the daily's card, the new
//  player's, and since the same day a pack's and a Journey's, each in its own
//  colour with the collection's name for a title.
//

import SwiftUI

struct HeroPoster<Route: Hashable, Words: View, Action: View>: View {
    let puzzle: Puzzle
    /// Where a tap on the card goes: the button's own way in. Nil for a solved
    /// puzzle, which opens blank to be played again: not what a tap on the
    /// finished board is asking for.
    let route: Route?
    /// What a tap does with nowhere to go: a locked collection's offer.
    var onTap: (() -> Void)? = nil
    /// `route` is a page of its own and only the button plays, as an App Store
    /// card and its Get button. VoiceOver then gets both.
    var opensPage = false
    var letters: [String: String] = [:]
    var isSolved = false
    var fill: Color = Theme.heroDaily
    /// The collection's name, for a card that stands for one. The puzzle's by
    /// default.
    var title: String? = nil
    /// The Premium chip stands where the kicker would.
    var isLocked = false
    /// Which puzzle this is: "Daily Puzzle", "Your first seven · step 1 of 7".
    let kicker: String
    /// What VoiceOver says for the kicker, title and `words` together.
    let spokenLabel: String
    /// Under the title: how hard, how long, or the time it took.
    @ViewBuilder let words: Words
    @ViewBuilder let action: Action

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        // Side by side on a phone turned sideways, where the stack is taller
        // than the screen. One layout that changes, not two.
        let layout = verticalSizeClass == .compact
            ? AnyLayout(HStackLayout(spacing: Theme.Spacing.l))
            : AnyLayout(VStackLayout(spacing: Theme.Spacing.m))
        layout {
            // Gone at accessibility sizes, where the title needs the room.
            if !typeSize.isAccessibilitySize {
                HeroGrid(puzzle: puzzle, letters: letters, isSolved: isSolved, ground: fill)
                    .padding(.top, Theme.Spacing.s)
                    .allowsHitTesting(false)
            }
            VStack(spacing: Theme.Spacing.m) {
                VStack(spacing: Theme.Spacing.xs) {
                    if isLocked {
                        PremiumChip().padding(.bottom, Theme.Spacing.xs)
                    } else {
                        Text(kicker)
                            .font(.footnote.weight(.semibold))
                    }
                    Text(title ?? puzzle.title)
                        .font(.scripture(.title, weight: .semibold))
                    words
                        .font(.subheadline)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenLabel)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHidden(opensPage)
                .allowsHitTesting(false)

                action
            }
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity)
        // The whole card is a way in: the board is what a thumb goes to.
        // Hidden from VoiceOver where the button goes to the same place.
        .background {
            if let route {
                NavigationLink(value: route) { Color.clear.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(spokenLabel)
                    .accessibilityHidden(!opensPage)
            } else if let onTap {
                Button(action: onTap) { Color.clear.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
            }
        }
        .heroCard(fill: fill)
    }
}
