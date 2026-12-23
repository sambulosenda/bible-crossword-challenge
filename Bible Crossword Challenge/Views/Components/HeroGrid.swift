//
//  HeroGrid.swift
//  Bible Crossword Challenge
//
//  Today's lead puzzle, drawn as its real grid and filling in as it's played
//  (2026-12-22): without it the card could have been an article. Greys, not a
//  colour, and beside the words so it costs little height. At 88pt and
//  near-white it read as a watermark; it's the one thing on the page that
//  says "crossword". Shared by the daily's card and the new player's.
//

import SwiftUI

struct HeroGrid: View {
    let puzzle: Puzzle
    /// Cells with a letter in, "row,column".
    var filled: Set<String> = []
    var isSolved = false

    private static let side: CGFloat = 132

    var body: some View {
        // The box takes the grid's own shape, so a narrow one still ends on
        // the button's edge rather than floating in a square.
        let bounds = GridThumbnail.contentBounds(puzzle.grid)
        let shape = CGFloat(bounds?.columns.count ?? 1) / CGFloat(bounds?.rows.count ?? 1)
        GridThumbnail(
            grid: puzzle.grid,
            tint: Color.primary.opacity(isSolved ? 0.85 : 0.22),
            gap: puzzle.size > 9 ? 1 : 2,
            cropsToContent: true,
            filled: filled,
            filledTint: Color.primary.opacity(0.85)
        )
        .frame(width: Self.side * min(1, shape), height: Self.side / max(1, shape))
        // The grid grows into the board when the puzzle opens.
        .puzzleZoomSource(puzzle.id)
    }
}
