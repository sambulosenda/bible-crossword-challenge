//
//  SolvedPoster.swift
//  Bible Crossword Challenge
//
//  The results screen's lead card: the finished board, the time, and what the
//  solve earned (2026-12-29). It was the time on bare grey with the board as a
//  2.5% texture behind it, so the one screen that is about the puzzle just
//  finished was the only one that didn't show it. The same blue card the
//  puzzle was opened from on Today, now with every letter in.
//

import SwiftUI

struct SolvedPoster: View {
    let puzzle: Puzzle
    /// "Daily solved", "Mini solved", or plain "Solved".
    let kicker: String
    let seconds: Int
    /// "New best time · No hints". Nil when there is nothing to say.
    var facts: String? = nil
    /// "2 free Dailies left", over a new player's last few. See `DailyLimit`.
    var notice: String? = nil
    /// The book this solve filled in on the player's map, when it's a new one.
    var newBook: NewBook? = nil
    /// Half the height, the board beside the words, when the screen has an
    /// offer to show under the verse.
    var isLow = false

    struct NewBook: Equatable {
        let book: BibleCanon.Book
        /// How many books the player has now solved a puzzle in.
        let count: Int

        /// "Psalms is your 13th book".
        var line: String {
            guard count > 1 else { return "Your first book: \(book.displayName)" }
            let formatter = NumberFormatter()
            formatter.numberStyle = .ordinal
            let place = formatter.string(from: count as NSNumber) ?? "\(count)"
            return "\(book.displayName) is your \(place) book"
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// The time is the headline. It scales from a display size, and shrinks to
    /// fit rather than wrap.
    @ScaledMetric(relativeTo: .largeTitle) private var timeSize: CGFloat = 56

    var body: some View {
        // Side by side on a phone turned sideways, as `HeroPoster` is.
        let isBeside = isLow || verticalSizeClass == .compact
        let layout = isBeside
            ? AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
            : AnyLayout(VStackLayout(spacing: Theme.Spacing.m))
        layout {
            // Gone at accessibility sizes, where the words need the room.
            if !typeSize.isAccessibilitySize {
                HeroGrid(puzzle: puzzle, isSolved: true, height: isLow ? 116 : 176)
                    .padding(isBeside ? .leading : .top, isBeside ? Theme.Spacing.xs : Theme.Spacing.s)
                    // The board on Today is this screen's zoom source; a
                    // second one under the same name would steal the way back.
                    .environment(\.puzzleZoom, nil)
            }
            VStack(spacing: Theme.Spacing.xs) {
                Label(kicker, systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                Text(TimeFormat.clock(seconds))
                    .font(.system(size: isLow ? timeSize * 0.75 : timeSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(puzzle.title)
                    .font(.scripture(isLow ? .headline : .title3, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let facts {
                    Text(facts)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let notice {
                    Text(notice)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let newBook {
                    bookLine(newBook)
                        .padding(.top, Theme.Spacing.s)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity)
        .heroCard()
        // One stop: "Daily solved, 4:12, The New Jerusalem".
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("solvedPoster")
    }

    /// The square as it now stands on Profile's map of books.
    private func bookLine(_ new: NewBook) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            if !typeSize.isAccessibilitySize {
                Text(new.book.abbreviation)
                    // A fixed size: it's drawn to fit its square.
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.heroDaily)
                    .frame(width: 28, height: 28)
                    .background(.white, in: .rect(cornerRadius: 6))
                    .accessibilityHidden(true)
            }
            Text(new.line)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
