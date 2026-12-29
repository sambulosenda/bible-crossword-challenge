//
//  AnswerSquares.swift
//  Bible Crossword Challenge
//
//  One answer as the board holds it: a row of squares with the letters found
//  so far (2026-12-29). The hint sheet, the verse hint and the clue list all
//  talk about a word on the board while covering the board, so each now shows
//  the word itself: how long it is, and what the crossings have given.
//

import SwiftUI

struct AnswerSquares: View {
    /// What the player has in each square, in order. Nil is an empty square.
    let letters: [Character?]
    /// The square under the cursor, outlined in blue.
    var focus: Int? = nil
    /// Every letter in and right: the board's green.
    var isSolved = false
    /// The largest a square is drawn; a long answer shrinks to its width.
    var side: CGFloat = 36
    /// On a white card, where the board's white square would vanish.
    var isOnCard = false

    private var gap: CGFloat { max(2, side * 0.09) }

    var body: some View {
        let count = CGFloat(max(letters.count, 1))
        Canvas { context, size in
            let cell = min(side, (size.width + gap) / count - gap)
            guard cell > 0 else { return }
            for (index, letter) in letters.enumerated() {
                let rect = CGRect(x: CGFloat(index) * (cell + gap), y: (size.height - 1 - cell) / 2,
                                  width: cell, height: cell)
                let shape = Path(roundedRect: rect, cornerRadius: cell * 0.18, style: .continuous)
                if !isOnCard {
                    // The board's own lower edge, one point.
                    context.fill(shape.offsetBy(dx: 0, dy: 1), with: .color(Theme.gridEdge))
                    context.fill(shape, with: .color(CellPalette.empty))
                }
                let isFocus = index == focus && !isSolved
                context.fill(shape, with: .color(fill(isFocus: isFocus)))
                if isFocus {
                    let line = max(1.5, cell * 0.06)
                    context.stroke(
                        Path(roundedRect: rect.insetBy(dx: line / 2, dy: line / 2),
                             cornerRadius: cell * 0.18, style: .continuous),
                        with: .color(Theme.accent), lineWidth: line
                    )
                }
                if let letter {
                    // A fixed size: it's drawn to fit its square, as the
                    // board's own letters are.
                    context.draw(
                        Text(String(letter).uppercased())
                            .font(.system(size: cell * 0.56, weight: .semibold))
                            .foregroundStyle(CellPalette.textColor()),
                        at: CGPoint(x: rect.midX, y: rect.midY)
                    )
                }
            }
        }
        .frame(maxWidth: count * (side + gap) - gap)
        .frame(height: side + 1)
        .accessibilityElement()
        .accessibilityLabel(spokenLetters)
    }

    private func fill(isFocus: Bool) -> Color {
        if isFocus || isSolved {
            return CellPalette.fill(isSelected: isFocus, isInWord: false, isCorrect: isSolved)
        }
        return isOnCard ? Color(.tertiarySystemFill) : .clear
    }

    /// "5 letters, S blank blank blank L". Just the count while it's empty.
    private var spokenLetters: String {
        let total = "\(letters.count) letters"
        guard letters.contains(where: { $0 != nil }) else { return total }
        return total + ", " + letters.map { $0.map(String.init) ?? "blank" }.joined(separator: " ")
    }
}

#Preview {
    VStack(spacing: 24) {
        AnswerSquares(letters: ["D", nil, "V", nil, nil], focus: 1, side: 44)
        AnswerSquares(letters: Array("DEVIL"), isSolved: true, side: 22, isOnCard: true)
        AnswerSquares(letters: Array(repeating: nil, count: 15), focus: 0, side: 44)
    }
    .padding()
    .background(Theme.background)
}
