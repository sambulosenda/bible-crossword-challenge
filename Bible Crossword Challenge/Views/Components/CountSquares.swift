//
//  CountSquares.swift
//  Bible Crossword Challenge
//
//  A number of things as that many squares, filled as they're done: a reading
//  plan's days, a testament's books (2026-12-29). The board's own pieces, so
//  "21 days" can be seen as well as read.
//

import SwiftUI

struct CountSquares: View {
    /// One per square, in order: whether it's filled.
    let filled: [Bool]
    /// How many across before the next line.
    var columns = 25
    /// The largest a square is drawn; it shrinks to fit the width.
    var side: CGFloat = 14
    let ink: Color
    let empty: Color

    private var lines: Int { (filled.count + columns - 1) / max(columns, 1) }

    var body: some View {
        Canvas { context, size in
            let pitch = min(side * 1.18, (size.width + side * 0.18) / CGFloat(columns))
            let square = pitch / 1.18
            for (index, isFilled) in filled.enumerated() {
                let rect = CGRect(x: CGFloat(index % columns) * pitch, y: CGFloat(index / columns) * pitch,
                                  width: square, height: square)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: square * 0.22, style: .continuous),
                    with: .color(isFilled ? ink : empty)
                )
            }
        }
        .aspectRatio(CGFloat(columns) / CGFloat(max(lines, 1)), contentMode: .fit)
        .frame(maxWidth: CGFloat(columns) * side * 1.18)
        // Decorative: the words beside it carry the count.
        .accessibilityHidden(true)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 24) {
        CountSquares(filled: (0..<21).map { $0 < 4 }, ink: .black, empty: .gray.opacity(0.3))
        CountSquares(filled: (0..<150).map { $0 < 40 }, ink: .black, empty: .gray.opacity(0.3))
        CountSquares(filled: (0..<39).map { $0 % 5 == 0 }, columns: 9, side: 11, ink: .blue, empty: .blue.opacity(0.2))
    }
    .padding()
}
