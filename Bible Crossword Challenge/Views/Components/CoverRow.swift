//
//  CoverRow.swift
//  Bible Crossword Challenge
//
//  A row for something the player is partway through — a Journey, their
//  memory verses, the next badge, a reading plan — drawn the way YouVersion
//  lists plans: a cover in the feature's colour, the title, where they stand,
//  and a slim bar when there's a count to fill, and the system chevron:
//  every row opens something.
//
//  It replaced the settings-style row (36pt grey icon square, hairline
//  divider, chevron) on Today's "Keep going", where a Journey halfway done
//  looked the same as a menu item.
//

import SwiftUI

struct CoverRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let subtitle: String
    /// 0...1 when the row has a count to fill; nil draws no bar.
    var progress: Double? = nil
    var showsChevron = true

    /// The cover's side. Fixed, with the glyph capped like `RowIcon`'s, so a
    /// large text size grows the text column rather than the artwork.
    static let coverSide: CGFloat = 52

    @Environment(\.rowIconsNeutral) private var neutral
    @Environment(\.coverRowsCompact) private var compact

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            // Pale, every row alike, Premium's crown included (2026-10-25):
            // its solid gold block was the loudest thing on Today. The
            // feature's colour lives on the glyph and its wash, nowhere else
            // in the row.
            CollectionCover(
                symbol: symbol,
                // Grey on Today (2026-11-02): one colour per feature put five
                // hues on one screen. Blue is for actions only.
                accent: neutral ? Color.secondary : tint,
                isLocked: false,
                side: compact ? RowIcon.side : Self.coverSide,
                font: compact ? .body : .title3,
                cornerRadius: compact ? 9 : 12
            )
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: compact ? 2 : Theme.Spacing.xs) {
                Text(title)
                    .font(compact ? .subheadline.weight(.semibold) : .headline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(compact ? .footnote : .subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let progress {
                    ProgressView(value: progress)
                        .tint(Theme.progressBar)
                        .padding(.top, 2)
                }
            }

            Spacer(minLength: 0)

            // Off only for a row that's done. Without the system chevron the
            // rows read as information, not as places to go (2026-11-04).
            if showsChevron {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

#Preview {
    VStack(spacing: Theme.Spacing.m) {
        CoverRow(symbol: "leaf", tint: .green, title: "Beginnings",
                 subtitle: "2 of 5 done", progress: 0.4)
        CoverRow(symbol: "brain.fill", tint: .indigo, title: "Memory verses",
                 subtitle: "Pick one from a puzzle you solved")
    }
    .padding()
    .background(Theme.background)
}
