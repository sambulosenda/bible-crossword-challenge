//
//  HintUpgradeSheet.swift
//  Bible Crossword Challenge
//
//  The offer a free player meets the first time in a puzzle they tap a hint
//  their daily pool can't cover.
//
//  It replaces, for that first refusal, the caption-sized chip above the grid:
//  in the 30 days to 2026-10-06 the chip fired 163 times for 56 people and was
//  tapped 5 times — it faded after ten seconds, its button was `.mini`, and it
//  sat beside "the verse and checks are still free". Of the 5 who did tap
//  through, 2 bought, so the intent is real; the surface just never asked.
//
//  Not an interruption: it only ever answers a tap on a hint the player chose.
//  It draws the word they are stuck on, sells revealing it as the trial, and on
//  a purchase the caller applies the hint straight away — the thing they paid
//  for happens at once. The free way out stays, but as its own button rather
//  than as copy beside the offer.
//
//  The Premium page in small since 2026-12-29: the same blue, white tiles and
//  white button, and the same price and terms lines.
//

import StoreKit
import SwiftUI

/// The hint the card was raised for, as a `.sheet(item:)` value.
struct HintUpgrade: Identifiable {
    let type: HintType
    /// The word under the cursor, drawn as tiles. Nil when there is no active
    /// slot to draw.
    let word: Word?
    var id: String { type.rawValue }

    struct Word {
        /// "6 Down" — the clue's name as the clue bar says it.
        let label: String
        /// The answer, one character per cell; the tiles self-describe from it.
        let solution: [Character]
        /// What the player has in each cell so far (nil = empty).
        let entries: [Character?]
        /// The cursor's cell within the word, accented for a letter hint.
        let focus: Int?
    }
}

struct HintUpgradeSheet: View {
    let upgrade: HintUpgrade
    /// Whether the active clue has a passage behind it, so the free rung can
    /// be offered by name.
    let canUseVerse: Bool
    /// Called once, with how the card ended. The caller dismisses and, after a
    /// purchase, applies the hint; after `.verse`, opens the verse hint.
    let onFinish: (Outcome) -> Void

    enum Outcome { case purchased, verse, dismissed }

    @Environment(\.analytics) private var analytics
    @Environment(StoreService.self) private var store

    @State private var openedAt = Date()
    @State private var didTapCTA = false
    /// Set by whichever path ends the card; `onDisappear` logs a swipe when
    /// nothing did.
    @State private var exit: PaywallExit?
    @State private var working = false
    /// The card's natural height, so the sheet hugs it instead of floating it
    /// in the middle of a half-screen detent.
    @State private var contentHeight: CGFloat = 0

    private static let source = PaywallSource.hintLimitCard

    private var type: HintType { upgrade.type }
    private var product: Product? { store.yearly }
    private var trial: StoreService.IntroOffer? { product.flatMap { store.introOffer(for: $0) } }

    private var headline: String {
        switch type {
        case .letter: "Reveal this letter now"
        case .word: "Reveal this word now"
        case .puzzle: "Reveal the whole puzzle now"
        case .verse: "Read the verse now"
        }
    }

    /// The Premium page's own label, so one offer never has two wordings.
    private var ctaTitle: String {
        PaywallSheetCopy.ctaTitle(for: product, store: store)
    }

    var body: some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity)
        // The sheet's own material otherwise shows around the card.
        .presentationBackground(Theme.heroDaily)
        // Fitted to the card; the system caps an over-tall detent at the
        // screen, and the scroll view takes over at accessibility sizes.
        .presentationDetents([.height(max(contentHeight, 280))])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(working)
        .purchaseNoticeAlert(store)
        .onAppear {
            openedAt = Date()
            analytics.log(.paywallOpened(source: Self.source.rawValue))
        }
        .onDisappear {
            analytics.log(.paywallDismissed(
                source: Self.source.rawValue,
                secondsOnScreen: Int(Date().timeIntervalSince(openedAt).rounded()),
                ctaTapped: didTapCTA,
                exit: exit ?? .swipe
            ))
            // A swipe never reached `finish`; the caller still needs to know.
            if exit == nil { onFinish(.dismissed) }
        }
    }

    private var content: some View {
        VStack(spacing: Theme.Spacing.l) {
            VStack(spacing: Theme.Spacing.m) {
                hero

                VStack(spacing: Theme.Spacing.s) {
                    Text(headline)
                        .font(.scripture(.title, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)

                    Text("Plus unlimited hints in every puzzle.")
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(spacing: Theme.Spacing.m - 4) {
                if let product { PaywallPriceLine(product: product) }

                Button(action: buy) {
                    Group {
                        if working {
                            ProgressView().tint(Color(white: 0.07))
                        } else {
                            Text(ctaTitle)
                        }
                    }
                }
                .buttonStyle(.pillOnColor)
                .controlSize(.large)
                .disabled(working || product == nil)

                if let product { PaywallTermsLine(product: product) }

                Button(canUseVerse ? "Use the verse instead" : "Not now") {
                    finish(canUseVerse ? .verse : .dismissed,
                           exit: canUseVerse ? .freeLink : .close)
                }
                .font(.subheadline.weight(.semibold))
                .tint(.white)
                .frame(minHeight: 44)
                .disabled(working)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.xl)
        .padding(.bottom, Theme.Spacing.m)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    /// The word they are stuck on, in the grid's own tiles — what "reveal
    /// this word" would act on, rather than a generic bulb.
    @ViewBuilder
    private var hero: some View {
        if let word = upgrade.word, !word.solution.isEmpty {
            VStack(spacing: Theme.Spacing.s) {
                MiniCrossword(
                    layout: [word.solution.map { MiniTile.blank($0) }],
                    entries: Dictionary(uniqueKeysWithValues: word.entries.enumerated().compactMap { i, c in
                        c.map { (MiniPoint(row: 0, col: i), $0) }
                    }),
                    focus: type == .letter ? word.focus.map { MiniPoint(row: 0, col: $0) } : nil,
                    animatesIn: false,
                    tileSide: Self.tileSide(for: word.solution.count),
                    onColor: true
                )
                Text(word.label)
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
        } else {
            Image(systemName: "lightbulb.max.fill")
                .font(.title.weight(.semibold))
                .frame(width: 56, height: 56)
                .background(.black.opacity(0.18), in: .circle)
                .accessibilityHidden(true)
        }
    }

    /// Big enough to read as the grid, small enough that a Sunday Special's
    /// fifteen-letter answer still fits a phone's width.
    private static func tileSide(for count: Int) -> CGFloat {
        switch count {
        case ...7: 36
        case ...10: 28
        default: 21
        }
    }

    private func buy() {
        guard let product else { return finish(.dismissed, exit: .noPlan) }
        didTapCTA = true
        working = true
        let planName = PremiumOfferView.planTitle(product).lowercased()
        analytics.log(.paywallCTATapped(
            plan: planName,
            source: Self.source.rawValue,
            offersTrial: trial != nil
        ))
        Task {
            let outcome = await store.purchase(product, source: Self.source.rawValue)
            working = false
            switch outcome {
            case .purchased:
                finish(.purchased, exit: .purchase)
            case .cancelled:
                // Stay: they backed out of Apple's sheet, not out of the card,
                // and the free way out is still right there.
                break
            case .failed, .pending:
                break
            }
        }
    }

    private func finish(_ outcome: Outcome, exit: PaywallExit) {
        guard self.exit == nil else { return }
        self.exit = exit
        onFinish(outcome)
    }
}
