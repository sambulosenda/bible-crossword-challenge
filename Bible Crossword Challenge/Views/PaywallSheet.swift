//
//  PaywallSheet.swift
//  Bible Crossword Challenge
//
//  The paywall page and pinned plan bar shared by `PaywallView` (in-app
//  entry points) and `OnboardingView` (first-run offer).
//
//  Redesigned 2026-12-05 around one object, one sentence, one button. People
//  who leave this page spend about five seconds on it, so the first screen
//  has to carry the offer by itself:
//  - The hero is the library, drifting past (`PaywallLibraryWall`): real
//    puzzles, each with its own grid, title and passage, ink on white cards
//    like the Packs shelf. A player who came from a locked pack, Journey or
//    weekly set sees that collection instead (`PaywallContentCard`).
//  - Under it: the promise, one supporting line, the App Store rating.
//    Everything else Premium includes waits below the fold.
//  - The pinned bar holds one plan (Yearly, the plan every buyer so far has
//    chosen), the reassurance, the button and its terms. "Other plans" opens
//    Monthly and Lifetime in place.
//  - No trial timeline and no charge date: both were removed on 2026-10-13
//    at Sambulo's request and stay out.
//  - Colour: blue is the button, gold is the Premium chip and the stars,
//    green is the solved check. Nothing else is tinted.
//

import SwiftUI
import SwiftData
import StoreKit

// MARK: - Copy

enum PaywallSheetCopy {
    /// Headline for browse entry points that have no specific wall behind
    /// them (Profile, Settings, fallback). It names the library, because a
    /// player who is already in the app knows what the library is.
    static func browseHeadline(catalogueFloor: Int, hasLiveWeekly: Bool) -> String {
        hasLiveWeekly
            ? "Unlock \(catalogueFloor)+ puzzles\n& new ones weekly."
            : "Unlock all \(catalogueFloor)+\nBible crosswords."
    }

    /// Supporting line for browse entry points.
    static func browseSubhead(hasLiveWeekly: Bool) -> String {
        hasLiveWeekly
            ? "Every Journey, pack and past puzzle, plus 3 new ones every Wednesday."
            : "Every Journey, pack and past puzzle, ready to play today."
    }

    /// Supporting line under a wall-specific headline (Archive, Hints, Print, etc.).
    static func wallSubhead(catalogueFloor: Int, hasLiveWeekly: Bool) -> String {
        hasLiveWeekly
            ? "Plus all \(catalogueFloor)+ puzzles, every Journey and pack, and a new set every Wednesday."
            : "Plus all \(catalogueFloor)+ puzzles, every Journey and pack, and unlimited hints."
    }

    /// Onboarding's headline: what the player gets, not what is locked. On
    /// day 0 they have solved one clue and seen none of the library, so
    /// "unlock" has nothing to point at yet.
    static let onboardingHeadline = "Play your way\nthrough the Bible."

    /// Onboarding's supporting line, in words a player needs no tour to
    /// read: no "Journey", no "pack". The catalogue runs Genesis to
    /// Revelation (49 books at 373 puzzles), which is what this says and
    /// all it says: never "the whole Bible".
    static func onboardingSubhead(catalogueFloor: Int, hasLiveWeekly: Bool) -> String {
        hasLiveWeekly
            ? "\(catalogueFloor)+ crosswords from Genesis to Revelation, plus 3 new ones every Wednesday."
            : "\(catalogueFloor)+ crosswords from Genesis to Revelation. Play any of them, any time."
    }

    /// Primary action label. Names the trial duration when eligible ("Try 7 days free")
    /// because naming the duration measurably outperforms generic "Start free trial",
    /// while staying clear of App Review 3.1.2's restriction on "$0.00" prominence.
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
    /// The page's side margin on both surfaces. The wall bleeds through it.
    static let margin: CGFloat = Theme.Spacing.m + Theme.Spacing.xs
}

/// In-app paywall scroll content: the library wall (or the collection the
/// player came from), the Premium chip, the promise, and what's included.
struct PaywallSheetContent: View {
    let headline: String
    let subhead: String
    /// The pack that opened the sheet (seasonal, evergreen, or weekly).
    var contextPackID: String? = nil
    /// The Journey that opened the sheet, when reached from `QuestDetailView`.
    var contextQuestID: String? = nil
    /// The page's height above the plan bar, less its own top padding; 0
    /// until it is laid out. See `PaywallFirstScreen`.
    var room: CGFloat = 0

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar

    private var hasLiveWeekly: Bool {
        PaywallContentCard.hasOpenedWeeklySet(in: puzzleProvider.packs, on: today, calendar: calendar)
    }

    /// A player who ran into a specific pack or Journey is shown that, not
    /// the library at large: two heroes would compete.
    private var hasContext: Bool { contextPackID != nil || contextQuestID != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaywallFirstScreen(
                room: hasContext ? 0 : room,
                // The chip, a two-line headline, a two-line subhead and the
                // rating, at the default text size.
                promiseHeight: 204,
                showsWall: !hasContext
            ) {
                PremiumChip()
                    // With no wall above it the chip is the page's first
                    // line, and needs air under the toolbar.
                    .padding(.top, hasContext ? Theme.Spacing.s : 0)
                PaywallPromise(headline: headline, subhead: subhead)
                    .padding(.top, Theme.Spacing.m - 4)
            }
            PaywallContentCard(contextPackID: contextPackID, contextQuestID: contextQuestID)
            .padding(.top, Theme.Spacing.m + Theme.Spacing.xs)
            PaywallBenefitsList(hasLiveWeekly: hasLiveWeekly, isOnboarding: false)
                .padding(.top, Theme.Spacing.l)
        }
    }
}

/// Onboarding's offer page: the library wall, the solve they just made, the
/// promise, and what's included.
struct OnboardingOfferContent: View {
    let solvedFirstClue: Bool
    /// The page's height above the plan bar, less its own top padding; 0
    /// until it is laid out. See `PaywallFirstScreen`.
    var room: CGFloat = 0

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar

    /// The catalogue, rounded down to a fifty: "350+" stays true as the sets
    /// that ship ahead of their day are counted in.
    private var catalogueFloor: Int { max(50, puzzleProvider.totalPuzzleCount / 50 * 50) }

    private var hasLiveWeekly: Bool {
        PaywallContentCard.hasOpenedWeeklySet(in: puzzleProvider.packs, on: today, calendar: calendar)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaywallFirstScreen(
                room: room,
                // The solve line, a two-line headline, a two-line subhead and
                // the rating, at the default text size.
                promiseHeight: 192,
                showsWall: true
            ) {
                if solvedFirstClue {
                    // The moment they are in: the page asks right after a win.
                    Label("You solved your first clue.", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FeatureTint.solved)
                } else {
                    PremiumChip()
                }
                PaywallPromise(
                    headline: PaywallSheetCopy.onboardingHeadline,
                    subhead: PaywallSheetCopy.onboardingSubhead(
                        catalogueFloor: catalogueFloor, hasLiveWeekly: hasLiveWeekly
                    )
                )
                .padding(.top, Theme.Spacing.s + 2)
            }
            // Empty until the weekly sets open (2027-01-06).
            PaywallContentCard()
                .padding(.top, Theme.Spacing.m + Theme.Spacing.xs)
            PaywallBenefitsList(hasLiveWeekly: hasLiveWeekly, isOnboarding: true)
                .padding(.top, Theme.Spacing.l)
        }
    }
}

/// The page's first screen: the library wall and the promise under it, and
/// nothing else. It is at least as tall as the room above the plan bar, so
/// whatever follows starts below the fold rather than leaving a heading or
/// half a row stranded on the bar's edge.
struct PaywallFirstScreen<Promise: View>: View {
    /// The page's height above the plan bar, less its top padding. 0 while
    /// unknown, or when the page leads with something other than the wall.
    let room: CGFloat
    /// What `promise` needs at the default text size: the wall gets the rest.
    let promiseHeight: CGFloat
    let showsWall: Bool
    @ViewBuilder let promise: () -> Promise

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var fit: PaywallLibraryWall.Fit {
        .forRoom(room, promiseHeight: promiseHeight, largeType: dynamicTypeSize.isAccessibilitySize)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsWall, fit.rows > 0 {
                PaywallLibraryWall(fit: fit)
                    .padding(.horizontal, -PaywallMetrics.margin)
                    .padding(.bottom, PaywallLibraryWall.Fit.spaceBelow)
            }
            promise()
        }
        .frame(minHeight: showsWall && room > 0 ? room : nil, alignment: .top)
    }
}

/// The three things read before the price: the promise, its supporting
/// line, and the rating.
struct PaywallPromise: View {
    let headline: String
    let subhead: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(headline)
                .font(.scripture(.largeTitle, weight: .semibold))
                .tracking(-0.4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(subhead)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            PaywallRatingLine()
        }
        // Here rather than on the rating line: while there is no rating to
        // show the line draws nothing, and a task on nothing never runs.
        .task { await AppStoreRating.shared.refreshIfStale() }
    }
}

/// "★★★★★ 4.9 · 47 ratings", read from Apple's live lookup with the
/// US-storefront fallback when a local storefront has under 20 votes. Draws
/// nothing, and takes no room, when there is no rating worth showing.
struct PaywallRatingLine: View {
    var body: some View {
        if let rating = AppStoreRating.shared.displayableOrFallback {
            let value = AppStoreRating.formatted(rating.average)
            HStack(spacing: 6) {
                HStack(spacing: 1.5) {
                    ForEach(0..<5, id: \.self) { _ in Image(systemName: "star.fill") }
                }
                .font(.caption)
                .foregroundStyle(Theme.badgeRim)
                Text("\(value) · \(rating.count) ratings")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.top, Theme.Spacing.m - 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rated \(value) out of 5 from \(rating.count) App Store ratings")
        }
    }
}

// MARK: - Library wall

/// The offer's hero: the library itself, drifting past. Real puzzles from
/// the catalogue, each on a cover with its own grid, its title and its
/// passage, in the Packs shelf's language (ink on a white card). It shows
/// "350+ Bible crosswords" rather than saying it a fourth time, and the
/// titles do the selling: "In the Beginning", "Such a Time as This".
///
/// Decoration, so it's hidden from VoiceOver and its type is a fixed size:
/// the headline under it says what it shows. Still under Reduce Motion.
struct PaywallLibraryWall: View {
    var fit: Fit = .standard

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Cover: Identifiable, Equatable {
        let id: String
        let title: String
        let reference: String
        let grid: [String]
        /// From this week's set: the cover wears a "New" tag.
        var isNew = false
    }

    /// How much wall a page has room for: one tall row where one row can
    /// fill the room (most phones), two where it would leave a hole (the
    /// tallest phones, an iPad), none when even one would push the promise
    /// off the first screen.
    ///
    /// One row first, because a cover is only worth showing at a size
    /// where its grid reads as a puzzle. Two rows on a 6.3" phone were two
    /// rows of 40pt grids: texture, not a library. The covers take the
    /// height the room has and keep a book's shape as they grow, so the
    /// wall fills the screen it is on.
    struct Fit: Equatable {
        var rows: Int
        var coverHeight: CGFloat

        /// A cover is a book: it widens as it grows, from the standard
        /// width at `tall` and under.
        var coverWidth: CGFloat {
            max(PaywallLibraryWall.coverWidth, (coverHeight * Self.shape).rounded())
        }

        static let standard = Fit(rows: 1, coverHeight: tall)
        /// The shortest cover: two lines of title under a small grid.
        static let shortest: CGFloat = 104
        /// A cover whose grid is as wide as the standard cover: as tall
        /// as a cover in two rows gets.
        static let tall: CGFloat = 180
        /// The tallest lone row. Past this a cover is a poster and barely
        /// two are on a phone's screen at once.
        static let tallest: CGFloat = 232
        /// Room a lone row may leave under the promise before it reads as
        /// a hole, and a second row is the better use of it.
        static let slack: CGFloat = 40
        /// Width over height: the standard cover at `tall`.
        static let shape: CGFloat = PaywallLibraryWall.coverWidth / tall
        /// Between the wall and the line under it.
        static let spaceBelow: CGFloat = Theme.Spacing.m

        /// The fit for a first screen `room` points tall whose promise
        /// needs `promiseHeight` of them. The standard wall while the room
        /// isn't known yet, so the common case never starts short and grows.
        /// Larger text needs more than `promiseHeight` knows, so it gets one
        /// short row at most.
        static func forRoom(_ room: CGFloat, promiseHeight: CGFloat, largeType: Bool = false) -> Fit {
            guard room > 0 else { return largeType ? Fit(rows: 1, coverHeight: 112) : .standard }
            let free = room - promiseHeight - spaceBelow
            if largeType {
                // The words need the room: the wall stays small.
                let oneRow = (free - promiseHeight).rounded(.down)
                return oneRow >= shortest ? Fit(rows: 1, coverHeight: min(oneRow, 112)) : Fit(rows: 0, coverHeight: 0)
            }
            let oneRow = min(free.rounded(.down), tallest)
            guard oneRow >= shortest else { return Fit(rows: 0, coverHeight: 0) }
            if free - oneRow <= slack {
                return Fit(rows: 1, coverHeight: oneRow)
            }
            // Past the slack two rows are each over 130pt: never the
            // small covers this rule exists to avoid.
            let twoRows = ((free - PaywallLibraryWall.gap) / 2).rounded(.down)
            return Fit(rows: 2, coverHeight: min(twoRows, tall))
        }
    }

    static let coverWidth: CGFloat = 124
    static let gap: CGFloat = 10
    /// Slow enough to read a title as it passes.
    private static let pointsPerSecond: Double = 9

    /// Two strips of covers sampled evenly through the catalogue, the kinds
    /// mixed so each row has full-size, mini and Sunday grids. The daily,
    /// mini and Sunday pools only: every one of them is playable today,
    /// which a seasonal pack out of its window or a weekly set ahead of its
    /// Wednesday is not. Sampled by position, so the wall is the same wall
    /// every time it is drawn.
    ///
    /// `newSet` is this week's set once the weekly sets have opened: its
    /// puzzles go into the top row, spaced so one is always on screen.
    static func strips(from provider: PuzzleProvider, newSet: PuzzlePack? = nil) -> [[Cover]] {
        func sample(_ pool: [Puzzle], _ count: Int) -> [Cover] {
            // A title has two lines of a cover to fit in.
            let fits = pool.filter { $0.title.count <= 22 }
            guard !fits.isEmpty else { return [] }
            let step = max(1, fits.count / count)
            return (0..<min(count, fits.count)).map { index in
                let puzzle = fits[(index * step + step / 2) % fits.count]
                return Cover(id: puzzle.id, title: puzzle.title, reference: puzzle.reference, grid: puzzle.grid)
            }
        }
        var dailies = sample(provider.puzzles, 8)[...]
        var minis = sample(provider.minis, 6)[...]
        var sundays = sample(provider.sundays, 2)[...]
        var fresh = (newSet.map(provider.puzzles(in:)) ?? []).map {
            Cover(id: $0.id, title: $0.title, reference: $0.reference, grid: $0.grid, isNew: true)
        }[...]
        func strip(_ pattern: String) -> [Cover] {
            pattern.compactMap { kind in
                switch kind {
                // A slot for a new puzzle falls back to a daily before the
                // sets open, so the row is the same length either way.
                case "n": fresh.popFirst() ?? dailies.popFirst()
                case "d": dailies.popFirst()
                case "m": minis.popFirst()
                default: sundays.popFirst()
                }
            }
        }
        return [strip("nmdnsmnm"), strip("mdmdsdmd")].filter { !$0.isEmpty }
    }

    /// Where a strip sits `elapsed` seconds in. Even rows drift left, odd
    /// rows right, half a cover apart so their edges never line up.
    static func offset(elapsed: Double, row: Int, count: Int, coverWidth: CGFloat = PaywallLibraryWall.coverWidth) -> CGFloat {
        let pitch = coverWidth + gap
        let period = pitch * CGFloat(count)
        guard period > 0 else { return 0 }
        let leftward = row.isMultiple(of: 2)
        let travelled = CGFloat(elapsed * pointsPerSecond) + (leftward ? 0 : pitch / 2)
        let phase = travelled.truncatingRemainder(dividingBy: period)
        return leftward ? -phase : phase - period
    }

    var body: some View {
        let newSet = PuzzlePack.thisWeeksSet(in: puzzleProvider.packs, on: today, calendar: calendar)
        let strips = Array(Self.strips(from: puzzleProvider, newSet: newSet).prefix(fit.rows))
        // Only the offsets change per frame: the strips are equatable, so
        // their covers and grids are drawn once.
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let elapsed = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            VStack(spacing: Self.gap) {
                ForEach(Array(strips.enumerated()), id: \.offset) { row, covers in
                    Color.clear
                        .frame(height: fit.coverHeight)
                        .overlay(alignment: .leading) {
                            LibraryWallStrip(covers: covers, coverWidth: fit.coverWidth, coverHeight: fit.coverHeight)
                                .equatable()
                                .offset(x: Self.offset(elapsed: elapsed, row: row, count: covers.count,
                                                       coverWidth: fit.coverWidth))
                        }
                }
            }
        }
        .frame(maxWidth: .infinity)
        // Covers dissolve at the screen's edges rather than being cut by them.
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.07),
                    .init(color: .black, location: 0.93),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .leading, endPoint: .trailing
            )
        }
        .accessibilityHidden(true)
    }
}

/// One row of the wall, drawn twice end to end so it can wrap without a seam.
private struct LibraryWallStrip: View, Equatable {
    let covers: [PaywallLibraryWall.Cover]
    let coverWidth: CGFloat
    let coverHeight: CGFloat

    var body: some View {
        HStack(spacing: PaywallLibraryWall.gap) {
            ForEach(0..<2, id: \.self) { _ in
                ForEach(covers) { cover in
                    LibraryWallCover(cover: cover, width: coverWidth, height: coverHeight)
                }
            }
        }
        .fixedSize()
    }
}

/// A puzzle's cover on the wall: its grid where a book has its emblem, its
/// title in the serif, its passage under it. `PackCover` at wall size.
private struct LibraryWallCover: View {
    let cover: PaywallLibraryWall.Cover
    let width: CGFloat
    let height: CGFloat

    private static let padding: CGFloat = 11

    /// The grid takes what the two lines of title and the passage leave,
    /// up to the cover's own width.
    private var gridSide: CGFloat {
        min(width - Self.padding * 2, max(26, height - 78))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GridThumbnail(
                grid: cover.grid,
                tint: Color.primary.opacity(0.8),
                gap: cover.grid.count > 9 ? 0.5 : 1,
                cropsToContent: true
            )
            .frame(width: gridSide, height: gridSide)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) {
                if cover.isNew {
                    Text("New")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.accent, in: .capsule)
                }
            }
            Spacer(minLength: 0)
            Text(cover.title)
                .font(.system(size: 14, weight: .semibold, design: .serif))
                .tracking(-0.2)
                .lineSpacing(-1)
                .lineLimit(2)
                // One long word ("Commandments") gives a little rather
                // than losing its end to an ellipsis.
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
            Text(cover.reference)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 3)
        }
        .padding(Self.padding)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(Theme.surface, in: .rect(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Content preview card

/// The collection behind the sheet, shown as itself:
/// 1. The exact pack or Journey the player tapped, when there is one.
/// 2. This week's live Wednesday set, once weekly drops have opened.
/// Otherwise nothing: the library wall above is the hero. Never a future
/// start date, which makes starting a trial today feel pointless.
struct PaywallContentCard: View {
    var contextPackID: String? = nil
    var contextQuestID: String? = nil

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar
    @Query private var records: [PuzzleRecord]

    private static let dateFormat = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()

    /// True once at least one weekly set's `releaseOn` day has arrived.
    static func hasOpenedWeeklySet(
        in packs: [PuzzlePack],
        on date: Date,
        calendar: Calendar
    ) -> Bool {
        let todayStart = calendar.startOfDay(for: date)
        return packs.contains { pack in
            pack.isWeekly && (pack.releaseDay(calendar: calendar) ?? .distantFuture) <= todayStart
        }
    }

    var body: some View {
        Group {
            if let pack = contextPack {
                contextPackCard(pack)
            } else if let quest = contextQuest {
                contextQuestCard(quest)
            } else if let weekly = openedWeeklyLead {
                weeklyCard(weekly)
            }
        }
    }

    // MARK: Data selection

    private var contextPack: PuzzlePack? {
        guard let contextPackID else { return nil }
        return puzzleProvider.pack(id: contextPackID)
    }

    private var contextQuest: QuestLine? {
        guard let contextQuestID else { return nil }
        return puzzleProvider.quest(id: contextQuestID)
    }

    private var weeklySets: [PuzzlePack] {
        puzzleProvider.packs.filter(\.isWeekly).sorted {
            ($0.releaseDay(calendar: calendar) ?? .distantFuture) < ($1.releaseDay(calendar: calendar) ?? .distantFuture)
        }
    }

    private struct WeeklyLead {
        let pack: PuzzlePack
        let label: String
    }

    private var openedWeeklyLead: WeeklyLead? {
        let sets = weeklySets
        let todayStart = calendar.startOfDay(for: today)
        guard let newest = sets.last(where: { ($0.releaseDay(calendar: calendar) ?? .distantFuture) <= todayStart }) else {
            return nil
        }
        let isThisWeek = PuzzlePack.thisWeeksSet(in: sets, on: today, calendar: calendar)?.id == newest.id
        return WeeklyLead(pack: newest, label: "\(isThisWeek ? "This week" : "Latest") · \(newest.title)")
    }

    private func upcoming(after pack: PuzzlePack) -> [PuzzlePack] {
        guard let opens = pack.releaseDay(calendar: calendar) else { return [] }
        return Array(weeklySets.filter { ($0.releaseDay(calendar: calendar) ?? .distantPast) > opens }.prefix(2))
    }

    // MARK: Card variants

    private func contextPackCard(_ pack: PuzzlePack) -> some View {
        let puzzles = puzzleProvider.puzzles(in: pack)
        let recordsByID = records.byPuzzleID
        let visibleCount = pack.isWeekly ? 3 : 2
        return cardContainer {
            HStack(spacing: Theme.Spacing.m - 4) {
                coverBadge(symbol: pack.coverSymbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pack.title)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(packSubtitle(pack, puzzleCount: puzzles.count))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Divider().padding(.top, Theme.Spacing.s + 4)
            puzzleRows(Array(puzzles.prefix(visibleCount)), pack: pack, recordsByID: recordsByID)
            if puzzles.count > visibleCount {
                Text("+ \(puzzles.count - visibleCount) more crossword\(puzzles.count - visibleCount == 1 ? "" : "s") in this pack")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            }
            if pack.isWeekly {
                upcomingSection(after: pack)
            }
        }
    }

    private func contextQuestCard(_ quest: QuestLine) -> some View {
        let steps = quest.puzzleIDs.compactMap { puzzleProvider.puzzle(id: $0) }
        let recordsByID = records.byPuzzleID
        return cardContainer {
            HStack(spacing: Theme.Spacing.m - 4) {
                coverBadge(symbol: quest.coverSymbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(quest.title)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(quest.puzzleIDs.count)-step Journey · one puzzle a day")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Divider().padding(.top, Theme.Spacing.s + 4)
            puzzleRows(Array(steps.prefix(2)), pack: nil, recordsByID: recordsByID)
            if steps.count > 2 {
                Text("+ \(steps.count - 2) more step\(steps.count - 2 == 1 ? "" : "s") in this Journey")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            }
        }
    }

    private func weeklyCard(_ lead: WeeklyLead) -> some View {
        let puzzles = puzzleProvider.puzzles(in: lead.pack)
        return cardContainer {
            HStack(alignment: .firstTextBaseline) {
                Text(lead.label.uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer(minLength: Theme.Spacing.s)
                if let opens = lead.pack.releaseDay(calendar: calendar) {
                    Text(opens.formatted(Self.dateFormat))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            weeklyTiles(puzzles: puzzles)
                .padding(.top, Theme.Spacing.s + 4)
            upcomingSection(after: lead.pack)
        }
    }

    // MARK: Shared subviews

    private func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.cornerRadius - 4, style: .continuous))
    }

    /// The collection's symbol, ink on grey like every row icon in the app.
    private func coverBadge(symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 40, height: 40)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }

    private func packSubtitle(_ pack: PuzzlePack, puzzleCount: Int) -> String {
        var parts = ["\(puzzleCount) crossword\(puzzleCount == 1 ? "" : "s")"]
        if let end = pack.seasonEnd(on: today, calendar: calendar) {
            parts.append("here until \(end.formatted(.dateTime.month(.abbreviated).day()))")
        }
        return parts.joined(separator: " · ")
    }

    private func weeklyTiles(puzzles: [Puzzle]) -> some View {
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
                    Text(puzzle.isMini ? "Mini" : "\(puzzle.size)×\(puzzle.size)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func puzzleRows(
        _ puzzles: [Puzzle],
        pack: PuzzlePack?,
        recordsByID: [String: PuzzleRecord]
    ) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(puzzles.enumerated()), id: \.element.id) { index, puzzle in
                HStack(spacing: Theme.Spacing.m - 4) {
                    thumbnail(puzzle, inset: 6)
                        .frame(width: 40, height: 40)
                        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(puzzle.title)
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(puzzle.isMini ? "Mini crossword" : "\(puzzle.size)×\(puzzle.size) crossword")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: Theme.Spacing.s)
                    if recordsByID[puzzle.id]?.isCompleted == true {
                        Label("Played", systemImage: "checkmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(FeatureTint.solved)
                            .labelStyle(.titleAndIcon)
                    } else {
                        Image(systemName: "lock.open.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Unlocks with Premium")
                    }
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                if index < puzzles.count - 1 { Divider() }
            }
        }
    }

    @ViewBuilder
    private func upcomingSection(after pack: PuzzlePack) -> some View {
        let next = upcoming(after: pack)
        if !next.isEmpty {
            Divider().padding(.top, Theme.Spacing.s + 2)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(next) { upcomingPack in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s + 2) {
                        if let opens = upcomingPack.releaseDay(calendar: calendar) {
                            Text(opens.formatted(.dateTime.month(.abbreviated).day()))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 46, alignment: .leading)
                        }
                        Text(upcomingPack.title)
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

    private func thumbnail(_ puzzle: Puzzle, inset: CGFloat? = nil) -> some View {
        GridThumbnail(grid: puzzle.grid, tint: Color.primary.opacity(0.75), gap: puzzle.size >= 15 ? 1.3 : 1.2)
            .padding(inset ?? (puzzle.size >= 15 ? 10 : 14))
    }
}

// MARK: - What's included

/// The rest of Premium, for whoever scrolls: one short line each, with the
/// catalogue first because the wall and the headline above are about it.
/// Below the first screen on purpose. The promise, the price and the button
/// are what a five-second reader gets; this is for the reader who stays.
struct PaywallBenefitsList: View {
    let hasLiveWeekly: Bool
    let isOnboarding: Bool

    private struct Row: Identifiable {
        let icon: String
        let text: String
        var id: String { text }
    }

    private var rows: [Row] {
        var rows: [Row] = []
        if hasLiveWeekly {
            rows.append(Row(icon: "calendar.badge.plus", text: "3 new puzzles every Wednesday"))
        }
        rows += [
            // "Pack" and "Journey" are the app's names for these, and a new
            // player hasn't met either yet.
            Row(icon: "books.vertical", text: isOnboarding
                ? "Every themed set and story series"
                : "Every pack and Bible Journey"),
            Row(icon: "calendar", text: isOnboarding
                ? "Every past daily puzzle"
                : "Every past puzzle, back to day one"),
            Row(icon: "lightbulb", text: "Unlimited hints"),
            Row(icon: "brain", text: "Unlimited memory verses"),
            Row(icon: "printer", text: "Print any puzzle or pack"),
        ]
        // A new player has no streak to protect.
        if !isOnboarding {
            rows.append(Row(icon: "snowflake", text: "A streak freeze every week"))
        }
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m - 4) {
            Text("INCLUDED WITH PREMIUM")
                .font(.caption.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m - 4) {
                    Image(systemName: row.icon)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .center)
                        .accessibilityHidden(true)
                    Text(row.text)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Pinned plan bar

/// The pinned bottom purchase bar: one plan, the reassurance, the button and
/// its terms, then the small links.
///
/// Yearly stands alone until "Other plans" is tapped. Every purchase to
/// 2026-11-29 was Yearly, so a second card was a decision nobody needed and
/// a fifth of the screen; the saving against Monthly is still on the card.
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
    @ScaledMetric(relativeTo: .title3) private var radioSize: CGFloat = 20

    private var selectedProduct: Product? {
        store.products.first { $0.id == selectedID }
    }

    private var yearly: Product? { store.products.first { $0.id == StoreService.yearlyID } }
    private var monthly: Product? { store.products.first { $0.id == StoreService.monthlyID } }
    private var lifetime: Product? { store.products.first { $0.id == StoreService.lifetimeID } }

    /// Monthly and Lifetime wait behind "Other plans" until asked for, or
    /// until one of them is the plan chosen (the trial re-offer can open on
    /// either), or when Yearly didn't load.
    private var showsAllPlans: Bool {
        plansExpanded || selectedID != StoreService.yearlyID || yearly == nil
    }

    private var visiblePlans: [Product] {
        (showsAllPlans ? [yearly, monthly, lifetime] : [yearly]).compactMap { $0 }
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
                VStack(spacing: Theme.Spacing.s) {
                    ForEach(visiblePlans, id: \.id) { product in
                        planCard(product, choosable: visiblePlans.count > 1)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(visiblePlans.count == 1 ? "Plan" : "\(visiblePlans.count) plans")
                .animation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3), value: showsAllPlans)
                .animation(.snappy(duration: 0.2), value: selectedID)
                .sensoryFeedback(.selection, trigger: selectedID)

                if selectedID == StoreService.monthlyID, let yearly, let monthly, let saving = yearlySaving(yearly: yearly, monthly: monthly) {
                    Button("Switch to yearly and save \(saving) a year") {
                        selectedID = StoreService.yearlyID
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.top, Theme.Spacing.s)
                    .frame(minHeight: 36)
                }

                PremiumReassurance(product: selectedProduct)
                    .padding(.top, Theme.Spacing.s + 4)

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
                .padding(.top, Theme.Spacing.s)

                if let terms = PremiumOfferView.buyTerms(for: selectedProduct, store: store) {
                    Text(terms)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Theme.Spacing.s)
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

    /// Other plans (until they're open), Terms, Privacy: housekeeping, in grey.
    /// Small type, full-size targets: each is 44pt tall and the gaps between
    /// them belong to them, so none is a 16pt strip to aim at. The row is
    /// laid out 8pt shorter than its targets, which reach into the terms
    /// above and the margin below: nothing there can be tapped.
    private var links: some View {
        HStack(spacing: 0) {
            if !showsAllPlans, monthly != nil || lifetime != nil {
                Button {
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3)) {
                        plansExpanded = true
                    }
                } label: {
                    linkLabel("Other plans")
                }
            }
            Link(destination: LegalLinks.terms) { linkLabel("Terms") }
            Link(destination: LegalLinks.privacy) { linkLabel("Privacy") }
        }
        .font(.footnote)
        .tint(.secondary)
        .padding(.vertical, -4)
    }

    private func linkLabel(_ title: String) -> some View {
        Text(title)
            .padding(.horizontal, (Theme.Spacing.m + Theme.Spacing.xs) / 2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }

    // MARK: Plan card

    /// A plan. Alone it is a statement of the offer: no radio, no border,
    /// nothing to choose. Beside others it is a choice: a radio, and the
    /// accent border on the one chosen.
    private func planCard(_ product: Product, choosable: Bool) -> some View {
        let selected = product.id == selectedID
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius - 4, style: .continuous)
        return Button {
            selectedID = product.id
        } label: {
            HStack(spacing: Theme.Spacing.s + 4) {
                if choosable { radio(selected) }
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
                    VStack(alignment: .leading, spacing: 3) {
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
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(Theme.surface, in: shape)
            .overlay {
                if choosable, selected {
                    shape.strokeBorder(Theme.accent, lineWidth: 2)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(PressableCardStyle())
        // Nothing to choose between: the card states the offer, and the
        // button under it is the action.
        .allowsHitTesting(choosable)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(choosable && selected ? .isSelected : [])
        .accessibilityRemoveTraits(choosable ? [] : .isButton)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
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
            // Quiet: the saving is a fact about the plan, not a second
            // button. Neutral grey, not blue: blue is for actions only, and
            // a blue badge competed with the CTA (2026-12-06).
            Text("Save \(save)%")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color(.tertiarySystemFill), in: .capsule)
                .fixedSize()
        }
    }

    /// The line under the plan name: trial + billing cadence.
    private func note(_ product: Product) -> String? {
        let trial = store.introOffer(for: product)
        switch product.id {
        case StoreService.yearlyID:
            return trial.map { "\($0.duration) free, then billed yearly" } ?? "Billed yearly"
        case StoreService.monthlyID:
            if let trial { return "\(trial.duration) free, then billed monthly" }
            let yearlyHasTrial = yearly.flatMap { store.introOffer(for: $0) } != nil
            // One line beside the price, which already says "/month".
            return yearlyHasTrial ? "No free trial" : "Billed monthly"
        default:
            return "One payment, yours forever"
        }
    }

    /// The billed amount leads and is heavier; per-month is smaller and
    /// secondary (App Review Guideline 3.1.2).
    private func price(_ product: Product) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text("\(product.displayPrice)\(store.periodText(for: product) ?? "")")
                .font(.headline)
            if product.id == StoreService.yearlyID {
                Text("\((product.price / 12).formatted(product.priceFormatStyle))/month")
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
