//
//  WidgetStyle.swift
//  BibleCrosswordWidget
//
//  The look every Home Screen widget shares since 2026-12-29: the brand blue
//  of Today's lead card, white type, a white button, and the day's own board
//  drawn in white. They were system grey with an SF Symbol, and could have
//  been any app's.
//

import SwiftUI
import WidgetKit

enum WidgetStyle {
    /// `Theme.heroDaily`, which this target can't see. Keep the two in step.
    static let ground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x1C / 255, green: 0x5F / 255, blue: 0xBF / 255, alpha: 1)
            : UIColor(red: 0x0A / 255, green: 0x6C / 255, blue: 0xD6 / 255, alpha: 1)
    })
}

extension View {
    /// White on the brand blue on the Home Screen; the system's own surface
    /// on the Lock Screen, where it draws the background itself.
    func widgetGround() -> some View { modifier(WidgetGround()) }
}

private struct WidgetGround: ViewModifier {
    @Environment(\.widgetFamily) private var family

    private var isAccessory: Bool {
        [.accessoryCircular, .accessoryRectangular, .accessoryInline].contains(family)
    }

    func body(content: Content) -> some View {
        if isAccessory {
            content.containerBackground(.fill.tertiary, for: .widget)
        } else {
            content
                .foregroundStyle(.white)
                .containerBackground(WidgetStyle.ground, for: .widget)
        }
    }
}

/// A white capsule with blue words. On a tinted or clear Home Screen the
/// system paints everything one colour, where white under blue would leave a
/// blank pill, so there it's a pale capsule with solid words.
struct WidgetPill: View {
    let title: String
    var symbol: String? = nil

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let isFullColor = renderingMode == .fullColor
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
        }
        .font(.footnote.weight(.semibold))
        .lineLimit(1)
        .foregroundStyle(isFullColor ? WidgetStyle.ground : .white)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.white.opacity(isFullColor ? 1 : 0.25), in: .capsule)
    }
}

/// One letter in a white square; pale and empty until it has one.
struct WidgetSquare: View {
    let letter: String
    let side: CGFloat
    var isWrong = false

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let isFullColor = renderingMode == .fullColor
        Text(letter)
            .font(.system(size: side * 0.56, weight: .bold))
            .foregroundStyle(!isFullColor ? .white : isWrong ? Color(red: 0.78, green: 0.12, blue: 0.12) : WidgetStyle.ground)
            .frame(width: side, height: side)
            .background(
                .white.opacity(letter.isEmpty ? 0.3 : isFullColor ? 1 : 0.25),
                in: .rect(cornerRadius: side * 0.2, style: .continuous)
            )
    }
}

/// The day's board in white: pale squares while it waits, solid once it's
/// done. Shape only; the app never sends the letters.
struct WidgetBoard: View {
    /// Rows of "#" for a square and "." for a gap, already cut to the board.
    let rows: [String]
    var isSolved = false

    /// A small crossword for a day the app hasn't published yet.
    static let standIn = ["..#..", "#####", "..#.#", "..###", "....#"]

    var body: some View {
        let board = (rows.isEmpty ? Self.standIn : rows).map(Array.init)
        let columns = board.map(\.count).max() ?? 1
        Canvas { context, size in
            let pitch = min(size.width / CGFloat(columns), size.height / CGFloat(board.count))
            let side = pitch * 0.9
            for (row, line) in board.enumerated() {
                for (column, square) in line.enumerated() where square != "." {
                    let rect = CGRect(x: CGFloat(column) * pitch, y: CGFloat(row) * pitch, width: side, height: side)
                    context.fill(
                        Path(roundedRect: rect, cornerRadius: side * 0.2),
                        with: .color(.white.opacity(isSolved ? 1 : 0.6))
                    )
                }
            }
        }
        .aspectRatio(CGFloat(columns) / CGFloat(board.count), contentMode: .fit)
        .widgetAccentable()
        .accessibilityHidden(true)
    }
}

extension String {
    /// Wrapped in quotes unless the verse already carries its own: a verse
    /// that opens or closes on speech read as “… helper.”” with both.
    var quotedVerse: String {
        let quotes: Set<Character> = ["“", "”", "\""]
        return contains(where: quotes.contains) ? self : "“\(self)”"
    }
}
