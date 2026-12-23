//
//  PaywallSheet.swift
//  Bible Crossword Challenge
//
//  The Premium page and its pinned purchase bar, shared by `PaywallView`
//  (in-app entry points) and `OnboardingView` (first-run offer).
//
//  Redesigned 2026-12-22 to be read in one pass, top to bottom, with nothing
//  moving and nothing said twice:
//  - Three whole covers from the Puzzles tab, or the one collection the
//    player just ran into with the puzzles inside it.
//  - The promise, three benefits, the App Store rating.
//  - The bar: one price, one blue button, one line of terms, the small links.
//    Yearly alone; "Other plans" opens the rest in place.
//  - No trial timeline, charge date or trial reminder: removed on 2026-10-13
//    at Sambulo's request and they stay out.
//  - Blue is the button. The covers wear the Puzzles tab's own washes.
//

import SwiftUI
import SwiftData
import StoreKit

// MARK: - Copy

enum PaywallSheetCopy {
    /// The promise wherever the entry point has nothing more specific to
    /// say, onboarding included. The catalogue runs Genesis to Revelation
    /// (49 of 66 books): never "the whole Bible".
    static let headline = "Play your way\nthrough the Bible."

    /// The collection a player came from, as its benefit line names it.
    struct Collection: Equatable {
        enum Kind: String { case pack, journey = "Journey", set }
        let kind: Kind
        let count: Int
    }

    /// Three lines, the one the player came for first. Each fits one line on
    /// a 375pt phone; check any rewrite on screen.
    static func benefits(
        for source: PaywallSource, catalogueFloor: Int, hasLiveWeekly: Bool, collection: Collection? = nil
    ) -> [String] {
        let all = "All \(catalogueFloor)+ Bible crosswords"
        let past = "Every past daily puzzle"
        let hints = "Unlimited hints"
        let weekly = "3 new puzzles every Wednesday"
        if let collection {
            let own = "All \(collection.count) puzzles in this \(collection.kind.rawValue)"
            switch collection.kind {
            case .pack: return [own, "Every other pack and past puzzle", hasLiveWeekly ? weekly : hints]
            case .journey: return [own, "Every pack and past puzzle", hasLiveWeekly ? weekly : hints]
            case .set: return [own, weekly, all]
            }
        }
        let lead: String? = switch source {
        case .hintLimit, .hintLimitCard, .hintSheet: hints
        case .archive, .pastPuzzles: past
        case .streakFreeze: "A streak freeze every week"
        case .print: "Print any puzzle or pack"
        case .weeklyDrop: weekly
        default: nil
        }
        let standing = hasLiveWeekly ? [all, weekly, past, hints] : [all, past, hints]
        return Array(([lead].compactMap(\.self) + standing.filter { $0 != lead }).prefix(3))
    }

    /// Primary action label. Names the trial's length when there is one: it
    /// outperforms a generic "Start free trial", and stays clear of App
    /// Review 3.1.2's limits on "$0.00".
    static func ctaTitle(for product: Product?, store: StoreService) -> String {
        guard let product else { return "Continue" }
        if let offer = store.introOffer(for: product) {
            return "Try \(offer.duration) free"
        }
        if store.periodText(for: product) != nil { return "Unlock Premium" }
        return "Unlock Lifetime"
    }
}

// MARK: - Page

enum PaywallMetrics {
    /// The page's side margin on both surfaces.
    static let margin: CGFloat = Theme.Spacing.m + Theme.Spacing.xs
    /// Between the covers and the promise.
    static let heroGap: CGFloat = Theme.Spacing.l
    /// The covers' height before the page has been measured.
    static let standardCover: CGFloat = 196
    /// Under this a cover has no room for its grid over a two-line name.
    static let shortestCover: CGFloat = 120
    /// Past this three across stop looking like books.
    static let tallestCover: CGFloat = 220

    /// How tall the covers can be and still leave the words on the first
    /// screen: `room` is the page above the bar, `words` everything under
    /// the covers. Nil when there is no room for a cover worth showing (a
    /// 4.7" phone at large text); the words lead then.
    static func coverHeight(room: CGFloat, words: CGFloat) -> CGFloat? {
        guard room > 0, words > 0 else { return standardCover }
        let free = (room - words - heroGap).rounded(.down)
        return free < shortestCover ? nil : min(free, tallestCover)
    }
}

/// The page above the bar: covers, promise, benefits, rating.
struct PaywallSheetContent: View {
    let headline: String
    let benefits: [String]
    /// The pack that opened the sheet (seasonal, evergreen, or weekly).
    var contextPackID: String? = nil
    /// The puzzle in that pack the entry point named; it leads the list.
    var contextPuzzleID: String? = nil
    /// The Journey that opened the sheet, when reached from `QuestDetailView`.
    var contextQuestID: String? = nil
    /// The page's height above the bar, less its own padding; 0 until it is
    /// laid out.
    var room: CGFloat = 0

    /// Everything under the covers, measured, so larger text takes its room
    /// from the covers rather than from the last benefit.
    @State private var wordsHeight: CGFloat = 0

    var body: some View {
        let height = PaywallMetrics.coverHeight(room: room, words: wordsHeight)
        VStack(alignment: .leading, spacing: 0) {
            if contextPackID != nil || contextQuestID != nil {
                // Always drawn: this is the thing they tapped.
                PaywallCollectionHero(
                    packID: contextPackID, puzzleID: contextPuzzleID, questID: contextQuestID,
                    height: height ?? PaywallMetrics.shortestCover
                )
                .padding(.bottom, PaywallMetrics.heroGap)
            } else if let height {
                PaywallCoverRow(height: height)
                    .padding(.bottom, PaywallMetrics.heroGap)
            }
            words
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Here rather than on the rating line: while there is no rating to
        // show the line draws nothing, and a task on nothing never runs.
        .task { await AppStoreRating.shared.refreshIfStale() }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(headline)
                .font(.scripture(.largeTitle, weight: .semibold))
                .tracking(-0.4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(benefits, id: \.self) { benefit in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m - 4) {
                        Image(systemName: "checkmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(benefit)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 14)
            PaywallRatingLine()
        }
    }
}

/// Onboarding's offer page: the same page with nothing to refer back to.
struct OnboardingOfferContent: View {
    /// The page's height above the bar, less its own padding.
    var room: CGFloat = 0

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar

    var body: some View {
        PaywallSheetContent(
            headline: PaywallSheetCopy.headline,
            benefits: PaywallSheetCopy.benefits(
                for: .onboarding,
                // Rounded down to a fifty: "350+" stays true as the sets that
                // ship ahead of their day are counted in.
                catalogueFloor: max(50, puzzleProvider.totalPuzzleCount / 50 * 50),
                hasLiveWeekly: PuzzlePack.hasOpenedWeeklySet(in: puzzleProvider.packs, on: today, calendar: calendar)
            ),
            room: room
        )
    }
}

/// "★ 4.9 on the App Store, 50 ratings", read from Apple's live lookup with
/// the US-storefront fallback when a local storefront has under 20 votes.
/// Draws nothing, and takes no room, when there is no rating worth showing.
struct PaywallRatingLine: View {
    var body: some View {
        if let rating = AppStoreRating.shared.displayableOrFallback {
            let value = AppStoreRating.formatted(rating.average)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.badgeRim)
                Text("\(value) on the App Store, \(rating.count) ratings")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, Theme.Spacing.m)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rated \(value) out of 5 from \(rating.count) App Store ratings")
        }
    }
}

// MARK: - Covers

/// Three collections off the Puzzles tab, whole and still. Decoration, so
/// it's hidden from VoiceOver and its type is a fixed size: the benefits
/// under it say what it shows.
private struct PaywallCoverRow: View {
    let height: CGFloat

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar

    var body: some View {
        HStack(spacing: 10) {
            ForEach(PuzzlePack.paywallCovers(from: puzzleProvider.packs, on: today, calendar: calendar)) { pack in
                let puzzles = puzzleProvider.puzzles(in: pack)
                PaywallCover(
                    // "Psalm 23" for a pack from one book, its title otherwise.
                    name: PackCoverLabel(puzzles: puzzles, title: pack.title).coverName,
                    count: puzzles.count, grid: puzzles.first?.grid ?? [], accent: pack.accent, height: height,
                    // A 4.7" phone's short cover: the grid needs the room more.
                    nameSize: height < 136 ? 15 : 18
                )
            }
        }
        .accessibilityHidden(true)
    }
}

/// A collection's cover at paywall size: grid, name, how many puzzles.
private struct PaywallCover: View {
    let name: String
    let count: Int
    let grid: [String]
    let accent: Color
    let height: CGFloat
    let nameSize: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    private static let padding: CGFloat = 12

    private var gridShape: CGFloat {
        guard let bounds = GridThumbnail.contentBounds(grid) else { return 1 }
        return CGFloat(bounds.columns.count) / CGFloat(bounds.rows.count)
    }

    var body: some View {
        let tint = CoverTint(accent, dark: colorScheme == .dark)
        VStack(alignment: .leading, spacing: 0) {
            GridThumbnail(grid: grid, tint: tint.grid, gap: grid.count > 9 ? 0.5 : 1, cropsToContent: true)
                // The puzzle's own shape: in a square box a wide one hung low.
                .aspectRatio(gridShape, contentMode: .fit)
                // What two lines of name and the count leave.
                .frame(maxHeight: height - Self.padding * 2 - nameSize * 2.5 - 24, alignment: .top)
                .layoutPriority(1)
            Spacer(minLength: Theme.Spacing.s)
            Text(name)
                .font(.system(size: nameSize, weight: .semibold, design: .serif))
                .tracking(-0.3)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(count) puzzles")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 2)
        }
        .foregroundStyle(.primary)
        .padding(Self.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .frame(height: height)
        .background(tint.ground, in: .rect(cornerRadius: 16, style: .continuous))
    }
}

/// The pack, weekly set or Journey the player just ran into: its cover, and
/// what they'd open.
struct PaywallCollectionHero: View {
    let packID: String?
    /// Moved to the top of the list: a puzzle the player was offered by name
    /// can't be one of the "and 3 more".
    let puzzleID: String?
    let questID: String?
    let height: CGFloat

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var records: [PuzzleRecord]

    var body: some View {
        if let packID, let pack = puzzleProvider.pack(id: packID) {
            hero(
                title: pack.title, accent: pack.accent, puzzles: puzzleProvider.puzzles(in: pack),
                free: Set(pack.freePuzzleIDs ?? []), until: pack.seasonEnd(on: today, calendar: calendar)
            )
        } else if let questID, let quest = puzzleProvider.quest(id: questID) {
            hero(title: quest.title, accent: quest.accent, puzzles: puzzleProvider.puzzles(in: quest))
        }
    }

    /// The order the list shows a collection in: the puzzle the player was
    /// offered by name, then the ones Premium would open, then the ones they
    /// already have. A Journey's steps are also Dailies, so in plain order a
    /// regular player was offered puzzles they had already played.
    static func offerOrder(
        _ puzzles: [Puzzle], leading leadID: String?, isOpen: (String) -> Bool
    ) -> [Puzzle] {
        let rest = puzzles.filter { $0.id != leadID }
        return puzzles.filter { $0.id == leadID }
            + rest.filter { !isOpen($0.id) }
            + rest.filter { isOpen($0.id) }
    }

    /// How many names fit beside a cover with `rows` rows, one of them kept
    /// for the closing line when there is one. A long name wraps to a second
    /// line rather than losing its end, which costs half a row more.
    static func shownCount(_ titles: [String], rows: Int, hasClosing: Bool) -> Int {
        func cost(_ title: String) -> Double { title.count > 21 ? 1.5 : 1 }
        if !hasClosing, titles.map(cost).reduce(0, +) <= Double(rows) { return titles.count }
        var left = Double(rows - 1)
        return titles.prefix { title in
            left -= cost(title)
            return left >= 0
        }.count
    }

    @ViewBuilder
    private func hero(
        title: String, accent: Color, puzzles: [Puzzle], free: Set<String> = [], until: Date? = nil
    ) -> some View {
        let recordsByID = records.byPuzzleID
        let ordered = Self.offerOrder(
            puzzles, leading: puzzleID,
            isOpen: { free.contains($0) || recordsByID[$0]?.isCompleted == true }
        )
        let shown = Self.shownCount(ordered.map(\.title), rows: height >= 164 ? 5 : 4, hasClosing: until != nil)
        let list = VStack(alignment: .leading, spacing: Theme.Spacing.m - 4) {
            ForEach(ordered.prefix(shown)) { puzzle in
                let played = recordsByID[puzzle.id]?.isCompleted == true
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(puzzle.title)
                        .font(.subheadline)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Group {
                        if played {
                            Image(systemName: "checkmark").accessibilityLabel("Played")
                        } else if free.contains(puzzle.id) {
                            Text("Free")
                        } else {
                            Image(systemName: "lock.fill").accessibilityLabel("Unlocks with Premium")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            if let closing = closingLine(remaining: ordered.count - shown, until: until) {
                Text(closing)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        // Side by side leaves half a phone for the names, which is no room
        // at the largest sizes: the names matter more than the cover there.
        if dynamicTypeSize.isAccessibilitySize {
            list
        } else {
            HStack(spacing: Theme.Spacing.m + 2) {
                PaywallCover(
                    // "Joshua: Be Strong and Courageous" is the book's name here.
                    name: title.count <= 20 ? title : PackCoverLabel(puzzles: puzzles, title: title).coverName,
                    count: puzzles.count, grid: puzzles.first?.grid ?? [], accent: accent,
                    height: height, nameSize: 21
                )
                .frame(width: 136)
                .accessibilityHidden(true)
                list
            }
        }
    }

    private func closingLine(remaining: Int, until: Date?) -> String? {
        let season = until.map { "here until \($0.formatted(.dateTime.month(.abbreviated).day()))" }
        guard remaining > 0 else { return season?.capitalizedFirst }
        return (["and \(remaining) more"] + [season].compactMap(\.self)).joined(separator: ", ")
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

private extension PackCoverLabel {
    /// The name a paywall cover sets. One psalm is "Psalm 23", where the
    /// shelf's one-book cover would say "Psalms" over "Chapter 23".
    var coverName: String {
        headlineIsTitle ? headline : (caption.contains("–") ? mark : caption)
    }
}

extension PuzzlePack {
    /// True once at least one weekly set's `releaseOn` day has arrived.
    static func hasOpenedWeeklySet(in packs: [PuzzlePack], on date: Date, calendar: Calendar) -> Bool {
        let todayStart = calendar.startOfDay(for: date)
        return packs.contains { pack in
            pack.isWeekly && (pack.releaseDay(calendar: calendar) ?? .distantFuture) <= todayStart
        }
    }

    /// The three collections on the Premium page: two that are always there,
    /// then whatever is freshest: this week's set, else the season's pack.
    /// Every one can be opened today. A pack out of its season can't.
    static func paywallCovers(from packs: [PuzzlePack], on date: Date, calendar: Calendar) -> [PuzzlePack] {
        let standing = ["psalm-23", "life-of-david", "exodus"].compactMap { id in packs.first { $0.id == id } }
        let fresh = thisWeeksSet(in: packs, on: date, calendar: calendar)
            ?? packs.first { $0.isSeasonal && $0.isAvailable(on: date, calendar: calendar) }
        return Array((standing.prefix(2) + [fresh].compactMap(\.self) + standing.dropFirst(2)).prefix(3))
    }
}

// MARK: - Pinned purchase bar

/// The pinned bottom purchase bar: the price, the button that pays it, its
/// terms, then the small links.
///
/// Yearly stands alone until "Other plans" is tapped: since that became the
/// default (2026-11-29) nobody has tapped Monthly.
struct PaywallPlanBar: View {
    @Binding var selectedID: String
    @Binding var plansExpanded: Bool
    let onBuy: () -> Void
    /// Fallback exit shown only when StoreKit products fail to load on a screen
    /// without a navigation bar escape, or when explicitly requested.
    var fallbackDecline: (title: String, action: () -> Void)? = nil

    @Environment(StoreService.self) private var store
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title3) private var radioSize: CGFloat = 22

    private var selectedProduct: Product? {
        store.products.first { $0.id == selectedID }
    }

    /// The rest wait behind "Other plans" until asked for, or until one of
    /// them is the plan chosen (the trial re-offer can open on either), or
    /// when Yearly didn't load.
    private var showsAllPlans: Bool {
        plansExpanded || selectedID != StoreService.yearlyID || store.yearly == nil
    }

    private var plans: [Product] {
        [store.yearly, store.monthly, store.lifetime].compactMap(\.self)
    }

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
                Group {
                    if showsAllPlans {
                        planList
                    } else if let selectedProduct {
                        priceLine(selectedProduct)
                    }
                }
                .transition(.opacity)
                .padding(.bottom, Theme.Spacing.m - 4)

                buyButton

                if let selectedProduct {
                    let terms = Text(terms(selectedProduct))
                    // One line on a 375pt phone too, a point smaller: a
                    // second line there takes the covers' room.
                    ViewThatFits(in: .horizontal) {
                        terms.font(.footnote).lineLimit(1)
                        terms.font(.caption).lineLimit(1)
                        terms.font(.footnote).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, Theme.Spacing.m - 4)
                }
            }

            // Always give a way past if products failed to load.
            if store.products.isEmpty, !store.isPremium, let fallbackDecline {
                Button(fallbackDecline.title, action: fallbackDecline.action)
                    .font(.subheadline.weight(.semibold))
                    .tint(.secondary)
                    .frame(minHeight: 44)
            }
            links
        }
    }

    private var buyButton: some View {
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
        .buttonStyle(.pillAccent)
        .sensoryFeedback(.impact(weight: .medium), trigger: store.purchaseInFlight) { _, started in started }
        .disabled(store.purchaseInFlight || selectedProduct == nil)
    }

    // MARK: Price and terms

    /// "7 days free, then $9.99/year", the billed amount heaviest (App
    /// Review 3.1.2: it must be the clearest price on the page).
    private func priceLine(_ product: Product) -> some View {
        let price = Text(billed(product)).fontWeight(.semibold)
        return Group {
            if let offer = store.introOffer(for: product) {
                Text("\(offer.duration) free, then \(price)")
            } else {
                price
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func billed(_ product: Product) -> String {
        "\(product.displayPrice)\(store.periodText(for: product) ?? "")"
    }

    /// The line under the button. It names the subscription, how often it
    /// renews and that it can be stopped, all of which App Review looks for
    /// beside the button; the price is right above it.
    private func terms(_ product: Product) -> String {
        guard store.periodText(for: product) != nil else { return "One payment, yours forever." }
        let cadence = product.id == StoreService.monthlyID ? "monthly" : "yearly"
        let renews = "Premium renews \(cadence) until you cancel."
        return store.introOffer(for: product) == nil ? renews : "No payment now. " + renews
    }

    // MARK: Links

    /// Housekeeping, in grey: small type, full-size targets. Each is 44pt
    /// tall and the gaps between them belong to them, so none is a 16pt strip
    /// to aim at. Two rows where one won't fit (large text).
    private var links: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { planLinks; legalLinks }
            VStack(spacing: 0) {
                HStack(spacing: 0) { planLinks }
                HStack(spacing: 0) { legalLinks }
            }
        }
        .font(.footnote)
        .tint(.secondary)
    }

    @ViewBuilder private var planLinks: some View {
        if !showsAllPlans, plans.count > 1 {
            Button {
                withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3)) {
                    plansExpanded = true
                }
            } label: {
                linkLabel("Other plans")
            }
        }
        Button { Task { await store.restore() } } label: { linkLabel("Restore") }
            .disabled(store.purchaseInFlight)
            .accessibilityLabel("Restore purchases")
    }

    @ViewBuilder private var legalLinks: some View {
        Link(destination: LegalLinks.terms) { linkLabel("Terms") }
        Link(destination: LegalLinks.privacy) { linkLabel("Privacy") }
    }

    private func linkLabel(_ title: String) -> some View {
        Text(title)
            .fixedSize()
            .padding(.horizontal, 11)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }

    // MARK: Other plans

    /// Every plan in one grouped card, the way a system list offers a choice.
    private var planList: some View {
        VStack(spacing: 0) {
            ForEach(plans, id: \.id) { product in
                if product.id != plans.first?.id {
                    Divider().padding(.leading, Theme.Spacing.m * 2 + radioSize - 4)
                }
                planRow(product)
            }
        }
        .background(Theme.surface, in: .rect(cornerRadius: Theme.cornerRadius - 4, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(plans.count) plans")
        .sensoryFeedback(.selection, trigger: selectedID)
    }

    private func planRow(_ product: Product) -> some View {
        let selected = product.id == selectedID
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        return Button {
            selectedID = product.id
        } label: {
            HStack(spacing: Theme.Spacing.m - 4) {
                radio(selected)
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PremiumOfferView.planTitle(product)).font(.headline)
                        Text(note(product))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(billed(product)).font(.headline).fixedSize()
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Filled accent disc with a check when chosen, empty ring when not.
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

    /// The line under a plan's name: its trial, and what Yearly saves.
    private func note(_ product: Product) -> String {
        guard product.id != StoreService.lifetimeID else { return "One payment, yours forever" }
        let trial = store.introOffer(for: product).map { "\($0.duration) free" }
        if product.id == StoreService.yearlyID {
            let saving = PremiumOfferView.savingsPercent(product, store: store).map { "Saves \($0)%" }
            let parts = [trial, saving].compactMap(\.self)
            return parts.isEmpty ? "Billed yearly" : parts.joined(separator: ". ")
        }
        if let trial { return trial }
        let yearlyHasTrial = store.yearly.flatMap { store.introOffer(for: $0) } != nil
        return yearlyHasTrial ? "No free trial" : "Billed monthly"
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
