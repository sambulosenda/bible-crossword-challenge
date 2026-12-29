//
//  GameRow.swift
//  Bible Crossword Challenge
//
//  One of the day's games under Today's hero: a picture of its board, its
//  name, the puzzle, and Play. Text and a chevron until 2026-12-29, which
//  made the second game of the day look like a line in Settings.
//
//  Its own card, in a `CardStack`; inside a `CardGroup` it is a row of the
//  group's card.
//

import SwiftUI

struct GameRow: View {
    /// What the row ends in.
    enum Trailing {
        /// The game opens: "Play", "Continue".
        case play(String)
        /// Finished today, with its time when the words don't already say it.
        case done(String?)
        /// Opens a page, not a game.
        case page
        /// Premium opens it.
        case locked
        /// It only says how far along.
        case nothing
    }

    let title: String
    /// Beside the title in grey: how long, how big, until when.
    var note: String? = nil
    let detail: String
    /// The board to draw, "." for a block.
    let board: [String]
    /// A collection's own colour, for its board. Brand blue by default.
    var accent: Color? = nil
    var trailing: Trailing = .play("Play")

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Under the words at accessibility sizes, where a row can't hold both.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
        layout {
            BoardTile(board: board, accent: accent)
            VStack(alignment: .leading, spacing: 2) {
                heading
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            end
        }
        .multilineTextAlignment(.leading)
        // The hero's own inset at the sides, which is a `CoverRow`'s too: one
        // edge for the pictures and one for the words, down the page.
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, 12)
        .contentShape(.rect)
        .elevatedCard()
    }

    private var heading: Text {
        let name = Text(title).font(.headline)
        guard let note else { return name }
        return Text("\(name) \(Text(note).font(.subheadline).foregroundStyle(.secondary))")
    }

    @ViewBuilder private var end: some View {
        switch trailing {
        case .play(let label):
            PlayCapsule(label)
        case .done(let label):
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "checkmark.circle.fill")
                if let label { Text(label).monospacedDigit() }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(FeatureTint.solved)
            .fixedSize()
        case .page:
            // Stacked, it would point at nothing from a line of its own.
            if !typeSize.isAccessibilitySize {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        case .locked:
            Image(systemName: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .accessibilityLabel("Premium")
        case .nothing:
            EmptyView()
        }
    }
}

/// The App Store's Get: blue on grey, so the hero's button stays the loud one.
/// A picture of a button, for a row that is one as a whole.
struct PlayCapsule: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Theme.accentText)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, 7)
            .background(Color(.tertiarySystemFill), in: .capsule)
            .fixedSize()
    }
}

/// A board the size of an app icon: the hero, small. White squares on the same
/// blue, so what can be played today is one family down the page.
///
/// In a list of puzzles the tile is also the score: pale until the puzzle is
/// solved, then solid, so a pack fills with colour as it is played.
struct BoardTile: View {
    enum Look { case solid, pale, grey }

    let board: [String]
    /// A collection's own colour. Brand blue by default.
    var accent: Color? = nil
    var look: Look = .solid
    var side: CGFloat = CoverRow.coverSide

    @Environment(\.colorScheme) private var colorScheme

    /// The short games have no crossword of their own to show. One answer's
    /// squares, and a board come apart.
    static let clueOfTheDay = ["AAAAA"]
    static let pieceByPiece = ["AA.A.", "A..AA", ".....", ".AAA.", "..A.."]

    var body: some View {
        let pale = CoverTint(accent ?? Theme.heroDaily, dark: colorScheme == .dark)
        let (ground, squares): (Color, Color) = switch look {
        case .solid: (accent?.coverFill ?? Theme.heroDaily, .white)
        case .pale: (pale.ground, pale.grid)
        case .grey: (Color.primary.opacity(0.06), Color.secondary)
        }
        GridThumbnail(grid: board, tint: squares, gap: board.count > 9 ? 0.5 : 1, cropsToContent: true)
            .padding(side * 0.15)
            .frame(width: side, height: side)
            .background(ground, in: .rect(cornerRadius: side * 0.23, style: .continuous))
    }
}
