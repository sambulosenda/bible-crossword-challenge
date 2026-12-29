//
//  FirstPuzzleIntro.swift
//  Bible Crossword Challenge
//
//  The title card between onboarding and a new player's first puzzle: which
//  puzzle it is and how long it takes, on onboarding's own blue.
//
//  It covers a wait that has to be there. The tabs take most of a second to
//  build, and the puzzle can only be pushed once they have settled
//  (`RootView.openFirstPuzzle`). Until 2026-12-29
//  that second showed Today, packs, locks and all, before a puzzle nobody had
//  picked slid over it. About half of the early quitters backed out of that
//  puzzle within six seconds.
//

import SwiftUI

struct FirstPuzzleIntro: View {
    let puzzle: Puzzle

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            HeroGrid(puzzle: puzzle)
            VStack(spacing: Theme.Spacing.s) {
                Text(puzzle.title)
                    .font(.scripture(.largeTitle, weight: .semibold))
                Text(puzzle.effortLine)
                    .font(.body)
            }
            .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.heroDaily.ignoresSafeArea())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("firstPuzzleIntro")
    }
}
