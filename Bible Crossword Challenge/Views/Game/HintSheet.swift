//
//  HintSheet.swift
//  Bible Crossword Challenge
//
//  The hints, as a sheet over the grid (design canvas, 2026-10-24).
//
//  They were the first section of the toolbar's one Menu, beside the checks
//  and two settings toggles. A menu row has a title and one grey line, so the
//  price and the reason behind it shared that line, and the day's pool sat in
//  a section header. The sheet names the clue it acts on, prices each rung on
//  its own trailing edge and states the pool once, with the way past it.
//
//  Checks stay in the More menu: they judge the grid without giving anything
//  away, which is play rather than aid.
//

import SwiftUI

/// What a rung costs this player right now, as its row's trailing edge says it.
enum HintPrice: Equatable {
    /// Spends one of today's free hints — the accented chip.
    case freeHint
    /// Costs nothing: the verse always, every rung in the learning window.
    case free
    case hints(Int)
    /// More than a day's pool will ever cover.
    case premium
    /// The pool covers it, just not what's left of today's.
    case backTomorrow
    /// Premium: unmetered, nothing to price.
    case included
}

struct HintSheet: View {
    /// The clue under the cursor.
    struct Clue {
        /// "12 Across" — as the clue bar names it.
        let label: String
        let text: String
        /// What the player has in each square so far, drawn as the board has it.
        let letters: [Character?]
        /// The cursor's square within the word: the one a letter hint fills.
        let focus: Int?
        /// The passage behind the answer. Nil drops the verse row: most clues
        /// don't have one yet, and a dimmed row would advertise a hint they
        /// can't offer.
        let reference: String?
    }

    enum Choice { case letter, word, verse, premium }

    /// Nil only with no active clue, when the sheet opens on its rows.
    let clue: Clue?
    let price: (HintType) -> HintPrice
    /// "1 free hint today". Nil for Premium, which has no pool to state.
    let quota: String?
    /// The footer's way past the pool, in the words of the live offer
    /// (`PremiumCopy.unlimitedHints`). Nil for Premium, and in the learning
    /// window, where nothing is metered yet.
    let premiumOffer: String?
    /// Called once, with the row tapped. The caller dismisses and acts once
    /// the sheet has gone, so a reveal lands on a grid the player can see.
    let onChoose: (Choice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var fittedHeight: CGFloat = 0

    /// The word itself, in the board's own squares, then what can be done to
    /// it, each on its own card (2026-12-29). It was a settings list on glass:
    /// the clue in grey as a section header, three rows alike in one card, and
    /// the word it was all about hidden under the sheet.
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.l) {
                    if let clue { word(clue) }
                    CardStack {
                        row(.letter, symbol: "character", title: "Reveal a letter",
                            detail: "Fills the blue square")
                        row(.word, symbol: "textformat.abc", title: "Reveal the word",
                            detail: clue.map { "Fills all \($0.letters.count) squares" } ?? "Fills the whole word")
                        if let reference = clue?.reference {
                            row(.verse, symbol: "book", title: "Read the verse", detail: reference)
                        }
                    }
                    footer
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.top, Theme.Spacing.s)
                .padding(.bottom, Theme.Spacing.m)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.background)
            // Fitted to the rows: at the medium detent a third of the sheet
            // was empty under the footer (open Duo, 2026-11-05).
            .onScrollGeometryChange(for: CGFloat.self) { @Sendable geometry in
                // The bottom safe area is the system's to add.
                geometry.contentSize.height + geometry.contentInsets.top
            } action: { _, height in
                fittedHeight = height
            }
            .navigationTitle(clue?.label ?? "Hint")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    closeButton
                }
            }
        }
        // Fitted to the rows, as HintUpgradeSheet is; the system caps an
        // over-tall detent at the screen and the list scrolls at large sizes.
        .presentationDetents([.height(max(fittedHeight, 280))])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var closeButton: some View {
        if #available(iOS 26.0, *) {
            Button(role: .close) { dismiss() }
        } else {
            Button("Close") { dismiss() }
        }
    }

    private func word(_ clue: Clue) -> some View {
        VStack(spacing: Theme.Spacing.m) {
            Text(clue.text)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            AnswerSquares(letters: clue.letters, focus: clue.focus, side: 40)
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ choice: Choice, symbol: String, title: String, detail: String) -> some View {
        Button {
            onChoose(choice)
        } label: {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12, style: .continuous))
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Spacing.s)
                priceTag(price(choice.hintType))
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, 12)
            .elevatedCard()
            .contentShape(.rect)
        }
        .buttonStyle(PressableCardStyle())
    }

    @ViewBuilder
    private func priceTag(_ price: HintPrice) -> some View {
        switch price {
        case .freeHint:
            capsule(Text("Free"), ink: .white, fill: Theme.accent)
        case .free:
            quietTag(Text("Free"))
        case .hints(let count):
            quietTag(Text(count == 1 ? "1 hint" : "\(count) hints"))
        case .premium:
            quietTag(Text("\(Image(systemName: "lock.fill")) Premium"))
        case .backTomorrow:
            quietTag(Text("Back tomorrow"))
        case .included:
            EmptyView()
        }
    }

    private func quietTag(_ text: Text) -> some View {
        capsule(text, ink: .secondary, fill: Color(.tertiarySystemFill))
    }

    private func capsule(_ text: Text, ink: Color, fill: Color) -> some View {
        text
            .font(.footnote.weight(.semibold))
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(fill, in: .capsule)
    }

    /// The pool, said once, and the way past it.
    @ViewBuilder
    private var footer: some View {
        if quota != nil || premiumOffer != nil {
            VStack(spacing: 0) {
                if let quota {
                    Text(quota)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let premiumOffer {
                    Button(premiumOffer) {
                        onChoose(.premium)
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(Theme.accentText)
                    .frame(minHeight: 44)
                    .accessibilityHint("Opens Premium upgrade options")
                }
            }
            .multilineTextAlignment(.center)
        }
    }
}

private extension HintSheet.Choice {
    var hintType: HintType {
        switch self {
        case .letter: .letter
        case .word: .word
        // Never priced: the footer link has no row.
        case .verse, .premium: .verse
        }
    }
}

#Preview {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            HintSheet(
                clue: .init(label: "12 Across", text: "Son of Jesse who became king of Israel",
                            letters: ["D", nil, "V", nil, nil], focus: 1, reference: "1 Samuel 16:13"),
                price: { type in
                    switch type {
                    case .letter: .freeHint
                    case .word, .puzzle: .premium
                    case .verse: .free
                    }
                },
                quota: "1 free hint today",
                premiumOffer: "Unlimited hints, free for 7 days",
                onChoose: { _ in }
            )
        }
}
