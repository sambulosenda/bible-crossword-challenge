//
//  BooksPoster.swift
//  Bible Crossword Challenge
//
//  Profile's lead card: the sixty-six books as a crossword that fills in, one
//  square a book, each solved book lettered with its short name (2026-12-29).
//  It was "12/66" in a white card, a number the eye passed over. The same
//  blue, white squares and white button as Today's lead card, so what a player
//  has done is drawn with the pieces they did it with.
//

import SwiftUI

struct BooksPoster<Action: View>: View {
    let rows: [BibleJourney.BookProgress]
    /// The way on: the first puzzle, or the next book.
    @ViewBuilder let action: Action

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var explored: Int { rows.count { $0.solved > 0 } }
    private var reachable: Int { rows.count { $0.available > 0 } }

    var body: some View {
        // Side by side on a phone turned sideways, as `HeroPoster` is.
        let layout = verticalSizeClass == .compact
            ? AnyLayout(HStackLayout(spacing: Theme.Spacing.l))
            : AnyLayout(VStackLayout(spacing: Theme.Spacing.m))
        layout {
            // Gone at accessibility sizes, where the title needs the room.
            if !typeSize.isAccessibilitySize {
                BookMap(rows: rows)
                    .allowsHitTesting(false)
            }
            VStack(spacing: Theme.Spacing.m) {
                VStack(spacing: Theme.Spacing.xs) {
                    Text(title)
                        .font(.scripture(.title, weight: .semibold))
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
                .allowsHitTesting(false)

                action
            }
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity)
        // The card opens the map of books, the button goes on: an App Store
        // card and its Get.
        .background {
            NavigationLink {
                JourneyView(source: "profile")
            } label: {
                Color.clear.contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel([title, detail].compactMap(\.self).joined(separator: ". "))
            .accessibilityHint("Opens the map of books")
            .accessibilityIdentifier("profileBooksExplored")
        }
        .heroCard()
    }

    private var title: String {
        switch explored {
        case 0: "Your Bible, book by book"
        case 1: "1 book explored"
        default: "\(explored) books explored"
        }
    }

    /// Counted against the books that have puzzles, as the map it opens is.
    private var detail: String? {
        if explored == 0 { return "Each puzzle you solve fills in its book." }
        let left = reachable - explored
        return left > 0 ? "\(left) more to go" : "Every book with a puzzle"
    }
}

/// The canon in reading order, eleven across and six down. A solved book is a
/// white square with its short name; the rest are empty squares, fainter where
/// there is no puzzle to solve yet.
private struct BookMap: View {
    let rows: [BibleJourney.BookProgress]

    private static let columns = 11
    private static let lines = 6
    private static let largestSquare: CGFloat = 36

    var body: some View {
        Canvas { context, size in
            let square = size.width / CGFloat(Self.columns)
            let side = square * 0.91
            for (index, row) in rows.enumerated() {
                let rect = CGRect(
                    x: CGFloat(index % Self.columns) * square + (square - side) / 2,
                    y: CGFloat(index / Self.columns) * square + (square - side) / 2,
                    width: side, height: side
                )
                let strength = row.solved > 0 ? 1 : row.available > 0 ? 0.34 : 0.14
                context.fill(
                    Path(roundedRect: rect, cornerRadius: side * 0.2),
                    with: .color(.white.opacity(strength))
                )
                if row.solved > 0 {
                    // A fixed size: it's drawn to fit its square, as the
                    // board's own letters are.
                    context.draw(
                        Text(row.book.abbreviation)
                            .font(.system(size: side * 0.36, weight: .bold))
                            .foregroundStyle(Theme.heroDaily),
                        at: CGPoint(x: rect.midX, y: rect.midY)
                    )
                }
            }
        }
        .aspectRatio(CGFloat(Self.columns) / CGFloat(Self.lines), contentMode: .fit)
        .frame(maxWidth: Self.largestSquare * CGFloat(Self.columns))
        // Decorative: the words under it carry the news.
        .accessibilityHidden(true)
    }
}
