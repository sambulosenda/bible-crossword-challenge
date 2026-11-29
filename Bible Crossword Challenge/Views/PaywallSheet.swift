//
//  PaywallSheet.swift
//  Bible Crossword Challenge
//
//  The in-app paywall's page and its pinned plan bar, as the Paywall Redesign
//  canvas draws them (2026-11-29). `PaywallView` presents them; onboarding
//  keeps `PremiumOfferView` for now, so its numbers can be read against the
//  in-app ones before it switches.
//
//  Why it changed. In the 30 days to 2026-11-29 the sheet's Free | Premium
//  table sold "more of the same" to players who rarely hit a limit, people
//  who left spent about 5 seconds on it, and half of those who tapped the
//  button backed out at Apple's sheet. What has sold is specific content:
//  Today's Premium row and locked Journeys, 14–31% of openers, against about
//  2% for walls. So the page shows the weekly sets themselves — this week's
//  three grids and the next two Wednesdays — under one promise, with one plan
//  chosen and the reassurance right above the button.
//

import SwiftUI
import SwiftData
import StoreKit

// MARK: - Copy

enum PaywallSheetCopy {
    /// The sheet's one promise, whatever opened it. The entry point's own line
    /// goes under it (`subhead`), as it did under "Go deeper in the Word".
    static let headline = "New puzzles\nevery week."

    /// The line under the promise for an entry point with nothing of its own
    /// to say (`PremiumCopy.promise`).
    static let browseSubhead = "Plus every past puzzle, Journey and pack."

    /// The rest of Premium, after the card. Names the catalogue too when the
    /// line above it was the entry point's own.
    static func alsoLine(subheadIsBrowse: Bool) -> String {
        subheadIsBrowse
            ? "Also: unlimited verses and a weekly streak freeze."
            : "Also: every past puzzle, Journey and pack, unlimited verses and a weekly streak freeze."
    }

    /// The button. "Start free trial" says what happens; "Try for $0.00" made
    /// the trial louder than the price it turns into, which App Review has
    /// been rejecting under 3.1.2 in 2026. The terms under the button carry
    /// the trial's length and the price.
    static func ctaTitle(for product: Product?, store: StoreService) -> String {
        guard let product else { return "Continue" }
        if store.introOffer(for: product) != nil { return "Start free trial" }
        if store.periodText(for: product) != nil { return "Subscribe" }
        return "Unlock Lifetime"
    }
}

// MARK: - Page

/// What scrolls: the chip and rating, the promise, the entry point's line,
/// the weekly card, and the rest of Premium in one line.
struct PaywallSheetContent: View {
    let subhead: String
    let subheadIsBrowse: Bool
    /// The pack that opened the sheet, when it was a weekly set: the card then
    /// lists that set with what the player has played.
    var contextPackID: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                PremiumChip()
                Spacer(minLength: Theme.Spacing.s)
                PaywallRatingLine()
            }
            Text(PaywallSheetCopy.headline)
                .font(.scripture(.largeTitle, weight: .semibold))
                .tracking(-0.4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Theme.Spacing.m - 4)
            Text(subhead)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            WeeklyPaywallCard(contextPackID: contextPackID)
                .padding(.top, Theme.Spacing.m)
            Text(PaywallSheetCopy.alsoLine(subheadIsBrowse: subheadIsBrowse))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Spacing.s + 2)
                .padding(.horizontal, Theme.Spacing.xs)
        }
    }
}

/// Onboarding's version of the page (2026-11-29). The promise fits the
/// moment: they just solved the tutorial clue, so it leads with momentum and
/// the size of the catalogue, with the weekly sets as the reason to stay. One
/// line above the headline (the solve and the rating) and no chip: the page
/// is plainly the offer. No streak freeze in the last line: a new player has
/// no streak.
struct OnboardingOfferContent: View {
    let solvedFirstClue: Bool

    @Environment(\.puzzleProvider) private var puzzleProvider

    /// The catalogue, rounded down to a fifty: "350+" stays true as the sets
    /// that ship ahead of their day are counted in.
    private var catalogueFloor: Int { puzzleProvider.totalPuzzleCount / 50 * 50 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                if solvedFirstClue {
                    Label("You solved your first clue.", systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FeatureTint.solved)
                }
                Spacer(minLength: Theme.Spacing.s)
                PaywallRatingLine(compact: true)
            }
            Text("Now unlock all\n\(catalogueFloor)+ puzzles.")
                .font(.scripture(.largeTitle, weight: .semibold))
                .tracking(-0.4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Theme.Spacing.s + 2)
            Text("Plus new ones every week.")
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            WeeklyPaywallCard(catalogueCount: catalogueFloor)
                .padding(.top, Theme.Spacing.m)
            Text("Also: every Journey and pack, and unlimited verses.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Spacing.s + 2)
                .padding(.horizontal, Theme.Spacing.xs)
        }
    }
}

/// "★★★★★ 4.9 on the App Store", the store's own figure for this storefront,
/// shown only when it has enough ratings (`AppStoreRating`).
struct PaywallRatingLine: View {
    /// Stars and the figure only, for a row it shares with another line.
    var compact = false

    var body: some View {
        Group {
            if let rating = AppStoreRating.shared.displayable {
                let value = AppStoreRating.formatted(rating.average)
                HStack(spacing: 5) {
                    HStack(spacing: 1) {
                        ForEach(0..<5, id: \.self) { _ in Image(systemName: "star.fill") }
                    }
                    .font(.caption2)
                    .foregroundStyle(Theme.badgeRim)
                    Text(compact ? value : "\(value) on the App Store")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Rated \(value) out of 5 on the App Store")
            }
        }
        .task { await AppStoreRating.shared.refreshIfStale() }
    }
}

// MARK: - Weekly card

/// The weekly sets, shown rather than described: this week's three puzzles,
/// then the next two Wednesdays.
///
/// "This week" is the newest set that has opened. Before the first one opens
/// (a build that ships ahead of Jan 6) the card shows the first set and when
/// it starts; once the bundled sets run out it calls the newest one "Latest"
/// rather than claim a set is this week's. No weekly sets at all: no card.
struct WeeklyPaywallCard: View {
    var contextPackID: String? = nil
    /// Onboarding: the card leads with the catalogue ("350+ PUZZLES · 3 NEW
    /// EVERY WEEK") so it backs up a headline about size before it shows this
    /// week's set.
    var catalogueCount: Int? = nil

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar
    @Query private var records: [PuzzleRecord]

    private static let dateFormat = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()

    var body: some View {
        if let lead = leadSet {
            let puzzles = puzzleProvider.puzzles(in: lead.pack)
            VStack(alignment: .leading, spacing: 0) {
                if let catalogueCount {
                    Text("\(catalogueCount)+ puzzles · 3 new every week".uppercased())
                        .font(.caption.weight(.semibold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, Theme.Spacing.s)
                }
                HStack(alignment: .firstTextBaseline) {
                    if catalogueCount != nil {
                        Text(lead.label.replacingOccurrences(of: " · ", with: ": "))
                            .font(.subheadline.weight(.semibold))
                    } else {
                        Text(lead.label.uppercased())
                            .font(.caption.weight(.semibold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: Theme.Spacing.s)
                    if let opens = lead.pack.releaseDay(calendar: calendar) {
                        Text(lead.isUpcoming ? "Starts \(opens.formatted(Self.dateFormat))" : opens.formatted(Self.dateFormat))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if isContextSet(lead.pack) {
                    setRows(lead.pack, puzzles: puzzles)
                } else {
                    tiles(lead.pack, puzzles: puzzles)
                        .padding(.top, Theme.Spacing.s + 4)
                }
                let next = upcoming(after: lead.pack)
                if !next.isEmpty {
                    Divider().padding(.top, Theme.Spacing.s + 2)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(next) { pack in
                            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s + 2) {
                                if let opens = pack.releaseDay(calendar: calendar) {
                                    Text(opens.formatted(.dateTime.month(.abbreviated).day()))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 46, alignment: .leading)
                                }
                                Text(pack.title)
                                    .font(.subheadline.weight(.semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, 4)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.top, 14)
            .padding(.bottom, Theme.Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.cornerRadius - 4, style: .continuous))
        }
    }

    // MARK: Which sets

    private struct Lead {
        let pack: PuzzlePack
        let label: String
        let isUpcoming: Bool
    }

    /// Weekly sets by the day they open.
    private var weeklySets: [PuzzlePack] {
        puzzleProvider.packs.filter(\.isWeekly).sorted {
            ($0.releaseDay(calendar: calendar) ?? .distantFuture) < ($1.releaseDay(calendar: calendar) ?? .distantFuture)
        }
    }

    private var leadSet: Lead? {
        let sets = weeklySets
        let todayStart = calendar.startOfDay(for: today)
        if let contextPackID, let pack = sets.first(where: { $0.id == contextPackID }) {
            return Lead(pack: pack, label: "This week · \(pack.title)", isUpcoming: false)
        }
        let opened = sets.filter { ($0.releaseDay(calendar: calendar) ?? .distantFuture) <= todayStart }
        if let newest = opened.last {
            let isThisWeek = PuzzlePack.thisWeeksSet(in: sets, on: today, calendar: calendar)?.id == newest.id
            return Lead(pack: newest, label: "\(isThisWeek ? "This week" : "Latest") · \(newest.title)", isUpcoming: false)
        }
        if let first = sets.first {
            return Lead(pack: first, label: "First set · \(first.title)", isUpcoming: true)
        }
        return nil
    }

    private func upcoming(after pack: PuzzlePack) -> [PuzzlePack] {
        guard let opens = pack.releaseDay(calendar: calendar) else { return [] }
        return Array(weeklySets.filter { ($0.releaseDay(calendar: calendar) ?? .distantPast) > opens }.prefix(2))
    }

    private func isContextSet(_ pack: PuzzlePack) -> Bool {
        pack.id == contextPackID
    }

    // MARK: Layouts

    /// Three tiles: grid, title (two lines kept so the meta lines align), and
    /// what it is.
    private func tiles(_ pack: PuzzlePack, puzzles: [Puzzle]) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(puzzles.prefix(3)) { puzzle in
                VStack(alignment: .leading, spacing: 0) {
                    thumbnail(puzzle)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(1.2, contentMode: .fit)
                        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 10, style: .continuous))
                    Text(puzzle.title)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(2, reservesSpace: true)
                        .padding(.top, 6)
                    Text(meta(puzzle, in: pack))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The set the player came from, as rows with where they stand in it.
    private func setRows(_ pack: PuzzlePack, puzzles: [Puzzle]) -> some View {
        let recordsByID = records.byPuzzleID
        return VStack(spacing: 0) {
            ForEach(Array(puzzles.enumerated()), id: \.element.id) { index, puzzle in
                HStack(spacing: Theme.Spacing.m - 4) {
                    thumbnail(puzzle, inset: 6)
                        .frame(width: 44, height: 44)
                        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(puzzle.title)
                            .font(.callout.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(rowMeta(puzzle, in: pack))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: Theme.Spacing.s)
                    status(puzzle, in: pack, recordsByID: recordsByID)
                }
                .padding(.vertical, Theme.Spacing.m - 4)
                .accessibilityElement(children: .combine)
                if index < puzzles.count - 1 { Divider() }
            }
        }
    }

    @ViewBuilder
    private func status(_ puzzle: Puzzle, in pack: PuzzlePack, recordsByID: [String: PuzzleRecord]) -> some View {
        if recordsByID[puzzle.id]?.isCompleted == true {
            Label("Played", systemImage: "checkmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(FeatureTint.solved)
                .labelStyle(.titleAndIcon)
        } else if pack.canPlay(puzzle.id, isPremium: false) {
            Text("Free")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        } else {
            Image(systemName: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Locked")
        }
    }

    /// `inset` nil: the tile's own room, a little less round a 15×15 so the
    /// big grid isn't the smallest drawing of the three.
    private func thumbnail(_ puzzle: Puzzle, inset: CGFloat? = nil) -> some View {
        // Airier dots on a big grid, so a 15×15 doesn't read as a QR code
        // beside the minis.
        GridThumbnail(grid: puzzle.grid, tint: Color.secondary, gap: puzzle.size >= 15 ? 1.3 : 1.2)
            .padding(inset ?? (puzzle.size >= 15 ? 10 : 14))
    }

    private func meta(_ puzzle: Puzzle, in pack: PuzzlePack) -> String {
        let kind = puzzle.isMini ? "Mini" : "\(puzzle.size)×\(puzzle.size)"
        return (pack.freePuzzleIDs ?? []).contains(puzzle.id) ? "\(kind) · free" : kind
    }

    private func rowMeta(_ puzzle: Puzzle, in pack: PuzzlePack) -> String {
        if (pack.freePuzzleIDs ?? []).contains(puzzle.id) {
            return "\(puzzle.isMini ? "Mini" : "\(puzzle.size)×\(puzzle.size)") · free this week"
        }
        return puzzle.isMini ? "Mini" : "\(puzzle.size)×\(puzzle.size) · the week's big one"
    }
}

// MARK: - Pinned plan bar

/// The pinned bar: one plan, chosen (yearly), the reassurance, the button and
/// its terms, then the small links. "Other plans" opens the rest in place.
struct PaywallPlanBar: View {
    @Binding var selectedID: String
    @Binding var plansExpanded: Bool
    let onBuy: () -> Void
    /// Onboarding's way past the offer, under the terms: quiet, but a full
    /// 44pt target, since it's an exit.
    var decline: (title: String, action: () -> Void)? = nil

    @Environment(StoreService.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title3) private var radioSize: CGFloat = 22

    private var selectedProduct: Product? {
        store.products.first { $0.id == selectedID }
    }

    private var yearly: Product? { store.products.first { $0.id == StoreService.yearlyID } }
    private var monthly: Product? { store.products.first { $0.id == StoreService.monthlyID } }
    private var lifetime: Product? { store.products.first { $0.id == StoreService.lifetimeID } }

    /// Monthly and lifetime are behind "Other plans" until asked for, or when
    /// the sheet opened on one of them (the trial re-offer).
    private var showsAllPlans: Bool {
        plansExpanded || yearly == nil || selectedID != StoreService.yearlyID
    }

    private var hasOtherPlans: Bool { monthly != nil || lifetime != nil }

    var body: some View {
        VStack(spacing: 0) {
            if store.isPremium {
                Label("You're Premium — thank you!", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(FeatureTint.solved)
                    .padding(.vertical, Theme.Spacing.m)
            } else if store.products.isEmpty {
                placeholder
            } else {
                VStack(spacing: Theme.Spacing.s) {
                    if let yearly { planCard(yearly) }
                    if showsAllPlans {
                        if let monthly { planCard(monthly) }
                        if let lifetime { planCard(lifetime) }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(showsAllPlans ? "\(planCount) plans" : "Plan")
                .animation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3), value: showsAllPlans)
                .animation(.snappy(duration: 0.2), value: selectedID)
                .sensoryFeedback(.selection, trigger: selectedID)

                if selectedID == StoreService.monthlyID, let yearly, let monthly, let saving = yearlySaving(yearly: yearly, monthly: monthly) {
                    Button("Switch to yearly and save \(saving) a year") {
                        selectedID = StoreService.yearlyID
                    }
                    .font(.subheadline)
                    .padding(.top, Theme.Spacing.s)
                    .frame(minHeight: 44)
                }

                PremiumReassurance(product: selectedProduct)
                    .padding(.top, Theme.Spacing.m - 4)

                Button(action: onBuy) {
                    Group {
                        if store.purchaseInFlight {
                            ProgressView().tint(.white)
                        } else {
                            Text(PaywallSheetCopy.ctaTitle(for: selectedProduct, store: store))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .buttonStyle(PillButtonStyle(emphasis: .accent))
                .premiumOfferButton(purchasing: store.purchaseInFlight)
                .disabled(store.purchaseInFlight || selectedProduct == nil)
                .padding(.top, Theme.Spacing.s + 2)

                if let decline {
                    Button(decline.title, action: decline.action)
                        .font(.subheadline.weight(.semibold))
                        .tint(.secondary)
                        .frame(minHeight: 44)
                        .padding(.top, 2)
                }

                if let terms = PremiumOfferView.buyTerms(for: selectedProduct, store: store) {
                    Text(terms)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, decline == nil ? Theme.Spacing.s : 0)
                }
            }
            // An exit is always there, plans loaded or not.
            if store.products.isEmpty, !store.isPremium, let decline {
                Button(decline.title, action: decline.action)
                    .font(.subheadline.weight(.semibold))
                    .tint(.secondary)
                    .frame(minHeight: 44)
            }
            links.padding(.top, Theme.Spacing.xs)
        }
    }

    private var planCount: Int {
        [yearly, monthly, lifetime].compactMap { $0 }.count
    }

    /// Other plans (until they're open), Terms, Privacy — in grey: housekeeping,
    /// and blue beside the button would read as a second call to action.
    private var links: some View {
        HStack(spacing: Theme.Spacing.m + Theme.Spacing.xs) {
            if !showsAllPlans && hasOtherPlans {
                Button("Other plans") {
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3)) {
                        plansExpanded = true
                    }
                }
                .frame(minHeight: 44)
            }
            Link("Terms", destination: LegalLinks.terms)
            Link("Privacy", destination: LegalLinks.privacy)
        }
        .font(.footnote)
        .tint(.secondary)
    }

    // MARK: Plan card

    private func planCard(_ product: Product) -> some View {
        let selected = product.id == selectedID
        return Button {
            selectedID = product.id
        } label: {
            HStack(spacing: Theme.Spacing.m - 4) {
                radio(selected)
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) {
                        heading(product)
                        Text(priceLine(product))
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                        if let note = note(product) {
                            Text(note).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        heading(product)
                        if let note = note(product) {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: Theme.Spacing.s)
                    price(product)
                }
            }
            .padding(.horizontal, Theme.Spacing.m - 2)
            .padding(.vertical, Theme.Spacing.m - 4)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.cornerRadius - 4, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius - 4, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Color.clear, lineWidth: 2)
            }
            .contentShape(.rect(cornerRadius: Theme.cornerRadius - 4, style: .continuous))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    /// A filled accent disc with a check when chosen, an empty ring when not:
    /// the shape changes, not only the colour.
    private func radio(_ selected: Bool) -> some View {
        ZStack {
            if selected {
                Circle().fill(Theme.accent)
                Image(systemName: "checkmark")
                    .font(.system(size: radioSize * 0.5, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle().strokeBorder(Color(.secondaryLabel), lineWidth: 1.5)
            }
        }
        .frame(width: radioSize, height: radioSize)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func heading(_ product: Product) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.s) { headingParts(product) }
            VStack(alignment: .leading, spacing: 3) { headingParts(product) }
        }
    }

    @ViewBuilder
    private func headingParts(_ product: Product) -> some View {
        Text(PremiumOfferView.planTitle(product))
            .font(.headline)
            .lineLimit(1)
            .fixedSize()
        if let save = PremiumOfferView.savingsPercent(product, store: store) {
            // Gold, as the Premium chip: the saving is the plan's anchor now
            // that Monthly waits behind "Other plans".
            Text("SAVE \(save)%")
                .font(.caption2.weight(.heavy))
                .tracking(0.3)
                .foregroundStyle(Color(white: 0.1))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Theme.badgeRim, in: .rect(cornerRadius: 6, style: .continuous))
                .fixedSize()
                .accessibilityLabel("Save \(save)%")
        }
    }

    /// The line under the name: the trial and how it bills, or how it bills.
    private func note(_ product: Product) -> String? {
        let trial = store.introOffer(for: product)
        switch product.id {
        case StoreService.yearlyID:
            return trial.map { "\($0.duration) free, then billed yearly" } ?? "Billed yearly"
        case StoreService.monthlyID:
            return trial == nil ? "Billed monthly, no free trial" : "Then \(product.displayPrice)/month"
        default:
            return "One payment, yours forever"
        }
    }

    /// The billed amount leads and is the heavier; per month is smaller and
    /// secondary (Guideline 3.1.2).
    private func price(_ product: Product) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(product.displayPrice)\(store.periodText(for: product) ?? "")")
                .font(.headline)
            if product.id == StoreService.yearlyID {
                Text("\((product.price / 12).formatted(product.priceFormatStyle)) a month")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
    }

    private func priceLine(_ product: Product) -> String {
        "\(product.displayPrice)\(store.periodText(for: product) ?? "")"
    }

    /// What a year of Monthly costs over Yearly, in the store's format.
    private func yearlySaving(yearly: Product, monthly: Product) -> String? {
        let saving = monthly.price * 12 - yearly.price
        guard saving > 0 else { return nil }
        return saving.formatted(yearly.priceFormatStyle)
    }

    @ViewBuilder private var placeholder: some View {
        VStack(spacing: Theme.Spacing.s) {
            if store.productsLoadFailed {
                Label("Couldn't load plans", systemImage: "wifi.exclamationmark")
                    .font(.headline)
                Button("Retry") { Task { await store.refresh() } }
                    .buttonStyle(.bordered)
            } else {
                ProgressView("Loading plans…")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 120)
    }
}
