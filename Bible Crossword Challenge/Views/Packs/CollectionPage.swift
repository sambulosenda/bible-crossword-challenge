//
//  CollectionPage.swift
//  Bible Crossword Challenge
//
//  The parts a collection's page is built from, a pack's and a Journey's
//  alike: the words on its poster, the verse it opens on, and the offer
//  pinned to the bottom when it's locked. One set, so the two pages can't
//  drift apart again.
//
//  The page leads with a `HeroPoster` in the collection's own colour
//  (2026-12-29): its board, its name and the one button. It was a serif title
//  on the grey page over a white card with a 72pt grid, and every pack opened
//  onto the same screen.
//

import SwiftUI

/// Under the name on a collection's poster: how far along it is, once begun,
/// then what the button plays.
struct CollectionWords: View {
    let detail: String
    var done = 0
    var total = 0

    var body: some View {
        VStack(spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Text(detail)
            if done > 0 {
                StepBar(done: done, total: total)
            }
        }
    }
}

/// One bar a puzzle, filled as they are solved. White, for a poster's fill.
struct StepBar: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<total, id: \.self) { index in
                Capsule().fill(.white.opacity(index < done ? 1 : 0.3))
            }
        }
        .frame(maxWidth: 240, minHeight: 5, maxHeight: 5)
        // The kicker over the name says it in words.
        .accessibilityHidden(true)
    }
}

/// What the collection is and the verse it opens on, at the foot of its page.
struct CollectionAbout: View {
    let heading: String
    let first: Puzzle?
    /// Nil when the poster has already said it.
    let blurb: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            Text(heading).sectionHeader()
            if let blurb {
                Text(blurb)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, Theme.Spacing.xs)
            }
            // Set like the verse on every other screen: body serif, the
            // reference in ink.
            if let first, !first.verse.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    Text(first.verse)
                        .font(.scripture(.body))
                        .lineSpacing(6)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(first.reference)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.l)
                .elevatedCard()
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// A locked collection's one offer, pinned where the thumb is: the blue pill
/// every trial button on paper is (black until 2026-12-29), over a fade into the paper so the list
/// scrolls away under it rather than ending at a hard edge. The words are
/// every Premium card's — never "Unlock", which overstates a tap that only
/// opens the paywall (see `PremiumCopy.cardCTA`).
struct CollectionLockedOffer: View {
    let onOpen: () -> Void

    @Environment(StoreService.self) private var store

    var body: some View {
        VStack(spacing: 10) {
            Button(PremiumCopy.cardCTA(store), action: onOpen)
                .buttonStyle(.pillAccent)
                .accessibilityHint("Opens Premium plans")
            Text(terms)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.Spacing.m + Theme.Spacing.xs)
        .padding(.top, Theme.Spacing.xl)
        .padding(.bottom, Theme.Spacing.s)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(
                stops: [.init(color: Theme.background.opacity(0), location: 0),
                        .init(color: Theme.background, location: 0.3)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }

    /// The price behind the button, in the buy screens' words (see
    /// `PremiumCopy.terms`).
    private var terms: String {
        PremiumCopy.terms(store) ?? "Every pack and Journey included"
    }
}
