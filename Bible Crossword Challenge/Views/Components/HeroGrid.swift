//
//  HeroGrid.swift
//  Bible Crossword Challenge
//
//  A puzzle's real board in white on its card's colour, the picture Today's
//  lead card, the title card before a first puzzle, and a pack's or Journey's
//  page are built around. Large
//  enough since 2026-12-29 to hold the letters: a puzzle left half done shows
//  the board as the player left it, and a solved one the finished crossword.
//

import SwiftUI

struct HeroGrid: View {
    let puzzle: Puzzle
    /// The player's letters so far, keyed "row,column".
    var letters: [String: String] = [:]
    /// Every letter in, from the puzzle itself.
    var isSolved = false
    /// The card it sits on, which the letters are cut out of.
    var ground: Color = Theme.heroDaily
    /// The tallest a board is drawn. A Mini stops short of it: past
    /// `largestSquare` seven squares read as a toy.
    var height: CGFloat = 176

    private static let largestSquare: CGFloat = 26
    /// Under this a letter is a smudge, and a filled square says it better.
    private static let smallestLetteredSquare: CGFloat = 10

    var body: some View {
        if let bounds = GridThumbnail.contentBounds(puzzle.grid) {
            let rows = puzzle.grid.map(Array.init)
            let square = min(height / CGFloat(bounds.rows.count),
                             height * 1.4 / CGFloat(bounds.columns.count),
                             Self.largestSquare)
            Canvas { context, _ in
                let side = square - max(1, square * 0.09)
                for row in bounds.rows {
                    for column in bounds.columns where rows[row].indices.contains(column) && rows[row][column] != "." {
                        let letter = isSolved ? String(rows[row][column]) : letters["\(row),\(column)"]
                        let rect = CGRect(
                            x: CGFloat(column - bounds.columns.lowerBound) * square,
                            y: CGFloat(row - bounds.rows.lowerBound) * square,
                            width: side, height: side
                        )
                        context.fill(
                            Path(roundedRect: rect, cornerRadius: side * 0.2),
                            with: .color(.white.opacity(letter == nil ? 0.55 : 1))
                        )
                        if let letter, square >= Self.smallestLetteredSquare {
                            // A fixed size: it's drawn to fit its square, as
                            // the board's own letters are.
                            context.draw(
                                Text(letter.uppercased())
                                    .font(.system(size: side * 0.64, weight: .semibold))
                                    .foregroundStyle(ground),
                                at: CGPoint(x: rect.midX, y: rect.midY)
                            )
                        }
                    }
                }
            }
            // The board's own shape, so the zoom grows out of the board and
            // not out of a box around it.
            .frame(width: square * CGFloat(bounds.columns.count), height: square * CGFloat(bounds.rows.count))
            .puzzleZoomSource(puzzle.id, backdrop: ground)
            // Decorative: the words beside it carry the news.
            .accessibilityHidden(true)
        }
    }
}
