//
//  GameRow.swift
//  Bible Crossword Challenge
//
//  One of the day's games in the card under Today's hero: its name, the
//  puzzle or what it is, and where the player stands. Half-width tiles until
//  2026-12-22: four of them under the hero read as four more headlines, and
//  the Mini alone left the right half of its card empty.
//
//  No icon and no button of its own. It draws inside a `CardGroup`, which
//  makes the rows one card.
//

import SwiftUI

struct GameRow: View {
    let title: String
    let detail: String
    /// Where the player stands, at the trailing edge.
    var state: String? = nil
    /// Green with a check, on the state or on the detail without one. The
    /// only colour in the row, and only when it means done.
    var isDone = false

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                line(detail, isDone: isDone && state == nil)
                // Under the name at accessibility sizes, where the row can't
                // hold both side by side.
                if let state, typeSize.isAccessibilitySize {
                    line(state, isDone: isDone)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let state, !typeSize.isAccessibilitySize {
                line(state, isDone: isDone)
                    .multilineTextAlignment(.trailing)
                    .layoutPriority(1)
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 16)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, 12)
        .contentShape(.rect)
    }

    private func line(_ text: String, isDone: Bool) -> some View {
        Group {
            if isDone {
                Label(text, systemImage: "checkmark.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .fontWeight(.semibold)
                    .foregroundStyle(FeatureTint.solved)
            } else {
                Text(text).foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
    }
}
