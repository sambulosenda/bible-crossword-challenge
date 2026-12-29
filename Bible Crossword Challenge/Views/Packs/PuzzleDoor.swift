//
//  PuzzleDoor.swift
//  Bible Crossword Challenge
//
//  The two ways into every puzzle, side by side at the top of the Puzzles tab:
//  the days gone by and the whole list. Each shows what is behind it. They
//  were two rows with grey symbols until 2026-12-29, and read as settings,
//  though more puzzles are started from them than from every pack together.
//

import SwiftUI

struct PuzzleDoor<Picture: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let picture: Picture

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            picture
                .frame(height: 64, alignment: .topLeading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .elevatedCard()
    }
}

/// The last four weeks as a calendar the size of a thumbnail, a square a day:
/// solid for a solved one, as on the calendar it opens.
struct RecentWeeks: View {
    /// The days from four weeks back to today, oldest first, starting on the
    /// first day of a week.
    let solved: [Bool]

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let pale = CoverTint(Theme.heroDaily, dark: colorScheme == .dark).ground
        Canvas { context, _ in
            for (index, isSolved) in solved.enumerated() {
                let rect = CGRect(x: CGFloat(index % 7) * 16.4, y: CGFloat(index / 7) * 16.8, width: 13.6, height: 13.6)
                context.fill(Path(roundedRect: rect, cornerRadius: 3.5),
                             with: .color(isSolved ? Theme.heroDaily : pale))
            }
        }
        .frame(width: 112, height: 64)
    }

    static func days(
        provider: PuzzleProvider, recordsByID: [String: PuzzleRecord], today: Date, calendar: Calendar
    ) -> [Bool] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: today)?.start,
              let start = calendar.date(byAdding: .weekOfYear, value: -3, to: week) else { return [] }
        return (0..<28).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start), day <= today else { return nil }
            let puzzle = provider.dailyPuzzle(for: day, calendar: calendar)
            return puzzle.map { recordsByID[$0.id]?.isCompleted == true } ?? false
        }
    }
}

/// A Mini, a daily and a weekly board, overlapping: the three sizes the list
/// holds.
struct BoardStack: View {
    let boards: [[String]]

    var body: some View {
        HStack(spacing: -24) {
            ForEach(Array(boards.enumerated()), id: \.offset) { index, board in
                BoardTile(board: board, side: 60)
                    .padding(2)
                    .background(Theme.surface, in: .rect(cornerRadius: 16, style: .continuous))
                    .zIndex(Double(boards.count - index))
            }
        }
    }
}
