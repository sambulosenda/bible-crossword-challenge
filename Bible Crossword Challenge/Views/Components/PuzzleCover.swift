//
//  PuzzleCover.swift
//  Bible Crossword Challenge
//
//  A puzzle's small typographic cover, on the completion screen's offer: the
//  short mark of the book its verse comes from ("Lk", "Ex", "Ps") in serif,
//  ink on a light grey square like every row icon (2026-11-03; it was the
//  kind's colour — blue, teal, rust — and a list of them read as a rainbow).
//
//  The Library wore it too until 2026-12-29, when its rows took the board
//  itself (`BoardTile`), solid once solved.
//

import SwiftUI

struct PuzzleCover: View {
    let puzzle: Puzzle
    var side: CGFloat = 44

    /// The book's short mark, or nil when the reference doesn't parse.
    private var mark: String? {
        guard let ref = ScriptureRef(puzzle.reference),
              let book = BibleCanon.book(named: ref.book) else { return nil }
        return book.abbreviation
    }

    private var fill: Color { Color.primary.opacity(0.06) }

    var body: some View {
        Group {
            if let mark {
                Text(mark)
                    .font(.system(size: side * 0.4, weight: .semibold, design: .serif))
                    .tracking(-0.3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 4)
            } else {
                Image(systemName: "square.grid.3x3")
                    .font(.system(size: side * 0.4))
            }
        }
        .foregroundStyle(.primary)
        .frame(width: side, height: side)
        .background(fill, in: .rect(cornerRadius: side * 0.23, style: .continuous))
        // The row's title and passage say it all.
        .accessibilityHidden(true)
    }
}
