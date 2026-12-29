//
//  ActionTile.swift
//  Bible Crossword Challenge
//
//  Things to do with a verse, as equal grey tiles side by side: a picture over
//  a word. The results screen's Listen, Read and Memorize, and the verse
//  hint's Read and Learn (2026-12-29).
//

import SwiftUI

struct ActionTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(ActionTile())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == ActionTileStyle {
    static var actionTile: ActionTileStyle { ActionTileStyle() }
}

/// The tile itself, for one that has nothing left to tap ("In Memory Verses").
struct ActionTile: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .labelStyle(Stacked(isStacked: !typeSize.isAccessibilitySize))
            .foregroundStyle(.primary)
            .padding(.horizontal, Theme.Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect)
    }

    private struct Stacked: LabelStyle {
        let isStacked: Bool

        func makeBody(configuration: Configuration) -> some View {
            let layout = isStacked ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                configuration.icon
                    .font(.body.weight(.medium))
                    // One height, so the words share a line.
                    .frame(minHeight: 22)
                configuration.title
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}
