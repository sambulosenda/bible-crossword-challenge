//
//  PackShelf.swift
//  Bible Crossword Challenge
//
//  The pieces of the Puzzles tab's shelves: a titled grid of cover tiles and
//  the tile itself.
//

import SwiftUI

/// A titled shelf of cover tiles. Two columns on a phone, four on a regular
/// width — an even count either way, so the grid divides cleanly at an
/// iPhone Duo's fold.
struct PackShelf<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    @Environment(\.horizontalSizeClass) private var sizeClass
    /// In one of Today's two columns a regular window is half its width:
    /// four covers there came out narrower than a phone's two.
    @Environment(\.inCardColumnSplit) private var inSplit

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + 4) {
            Text(title)
                .sectionHeader()
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: 14, alignment: .top),
                    count: sizeClass == .regular && !inSplit ? 4 : 2
                ),
                alignment: .leading,
                spacing: Theme.Spacing.l
            ) {
                content
            }
        }
    }
}

/// One cover on a shelf: the cover with the collection's name on it, then
/// where the player stands. The name is said once — under the cover too, it
/// read "Advent, Advent" (Today and Puzzles alike since 2026-12-22).
struct ShelfTile: View {
    let title: String
    let meta: String
    /// Leads with the title (`PackCoverLabel(leadsWithTitle: true)`): nothing
    /// else on the tile names the collection.
    let label: PackCoverLabel
    /// The collection's first grid, drawn on the cover.
    var grid: [String]? = nil
    let accent: Color
    let fallbackSymbol: String
    let isLocked: Bool
    var badge: PackBadge? = nil

    /// Room for a two-line name under the board: at 162 those covers stood
    /// taller than their neighbours and their last line shrank.
    @ScaledMetric(relativeTo: .title) private var coverHeight: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PackCover(
                label: label,
                grid: grid,
                gridSide: 80,
                accent: accent,
                fallbackSymbol: fallbackSymbol,
                isLocked: isLocked
            )
            .frame(height: coverHeight)

            // One line, badge and all (2026-12-29). As a chip over the count
            // it pushed that cover's caption a line below its neighbours'.
            caption
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .padding(.horizontal, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    private var caption: Text {
        guard let badge else { return Text(meta) }
        return Text("\(Text(badge.label).fontWeight(.semibold).foregroundStyle(badge.captionColor)) · \(meta)")
    }

    private var spokenLabel: String {
        var parts = [title]
        if !label.caption.isEmpty { parts.append(label.caption) }
        if let badge { parts.append(badge.label) }
        parts.append(meta)
        // The cover's lock is the only sign of it on screen; the caption
        // no longer repeats it.
        if isLocked { parts.append("Premium") }
        return parts.joined(separator: ". ")
    }
}

