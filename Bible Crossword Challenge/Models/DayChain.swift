//
//  DayChain.swift
//  Bible Crossword Challenge
//
//  Which of the day's two puzzles a results screen hands on to. A pure
//  decision over plain values; `CompletionView` owns the button.
//
//  It ran one way until 2026-12-22, Mini to Daily, so the player who solved
//  the Daily with the Mini still waiting was asked to challenge a friend
//  instead. Today counts the two as one goal ("Daily and Mini: 1 of 2").
//

import Foundation

enum DayChain {
    /// The day's other puzzle, or nil when it's solved or `puzzle` isn't one
    /// of the two — a past Daily from the calendar leads nowhere.
    static func next(
        after puzzle: Puzzle, daily: Puzzle?, mini: Puzzle?, isSolved: (Puzzle) -> Bool
    ) -> Puzzle? {
        // Any Mini hands on to today's Daily, as it always has.
        let other = puzzle.isMini ? daily : (puzzle.id == daily?.id ? mini : nil)
        guard let other, other.id != puzzle.id, !isSolved(other) else { return nil }
        return other
    }
}
