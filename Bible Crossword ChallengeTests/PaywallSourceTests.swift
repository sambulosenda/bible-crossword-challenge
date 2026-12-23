//
//  PaywallSourceTests.swift
//  Bible Crossword ChallengeTests
//
//  Two contracts the paywall's entry points have to keep.
//
//  The first is copy: every surface that puts a player in front of a wall says
//  something about *that* wall. This is a regression test with a real history —
//  the source used to be a bare string matched with a failable
//  `init(rawValue:)`, and four live entry points (the memory-verse cap, a
//  locked Journey step, a locked book on the map, a locked chip in the reader)
//  fell through it to the standing promise. Nothing failed and nothing logged;
//  the copy just went missing at the moment it mattered most. The type makes
//  that uncompilable now, and this pins the intent behind it.
//
//  The second is analytics: the raw values are the labels on every
//  `paywall_opened`, `paywall_cta_tapped`, `paywall_dismissed` and
//  `premium_purchased` event ever recorded. Renaming one silently splits a
//  series in PostHog and makes its history read as a drop to zero.
//

import Foundation
import Testing
@testable import Bible_Crossword_Challenge

struct PaywallSourceTests {

    /// The entry points that put the player in front of something they can't
    /// have. Each owes them a line about that, not the standing promise.
    private static let wallSources: [PaywallSource] = [
        .hintLimit, .hintLimitCard, .archive, .pastPuzzles, .packLocked, .packCompletion,
        .questLocked, .journey, .print, .weeklyDrop,
        // Not a wall, but asked mid-solve from the hint sheet, so it opens
        // on the hint line rather than the standing promise.
        .hintSheet,
    ]

    /// The entry points a player reaches without hitting anything — a card they
    /// chose to tap, or an offer being made again. These are *meant* to open
    /// with the standing promise.
    private static let browseSources: [PaywallSource] = [
        .profile, .onboarding, .trialAbandon, .homeCard, .streakCard, .completionOffer,
        .pathGraduation, .streakFreeze,
    ]

    @Test("every source has a headline")
    func everySourceHasAHeadline() {
        for source in PaywallSource.allCases {
            #expect(!source.headline.isEmpty, "\(source.rawValue) has no promise")
        }
    }

    @Test("a wall names itself rather than falling back to the standing promise")
    func wallsDoNotUseTheGenericPromise() {
        for source in Self.wallSources {
            #expect(
                source.headline != PremiumCopy.promise,
                "\(source.rawValue) sells Premium with the line written for a player who hasn't hit a wall"
            )
        }
    }

    /// The `home_card` is the one deliberate exception in either direction: it
    /// is browsing, but the card that opens it is about the daily habit, so it
    /// keeps its own line. Pinned so the exception stays a decision.
    private static let browseSourcesWithTheirOwnLine: Set<PaywallSource> = [.homeCard, .streakCard, .completionOffer, .pathGraduation, .streakFreeze]

    @Test("the browse surfaces open with the standing promise, bar the one about the habit")
    func browseSourcesUseTheStandingPromise() {
        for source in Self.browseSources where !Self.browseSourcesWithTheirOwnLine.contains(source) {
            #expect(source.headline == PremiumCopy.promise, "\(source.rawValue) drifted off the standing promise")
        }
        for source in Self.browseSourcesWithTheirOwnLine {
            #expect(source.headline != PremiumCopy.promise, "\(source.rawValue) lost its own line")
        }
    }

    @Test("every case is covered by exactly one of the two groups")
    func groupsCoverEveryCase() {
        let grouped = Set(Self.wallSources + Self.browseSources)
        #expect(
            grouped == Set(PaywallSource.allCases),
            "a new entry point was added without deciding whether it names a wall"
        )
        #expect(grouped.count == Self.wallSources.count + Self.browseSources.count)
    }

    /// The analytics contract. These strings are years of history in PostHog;
    /// changing one is a deliberate act, not a rename. `mini_completion`,
    /// `read_chip`, `premium_ask` and `memory_verse_limit` were retired on
    /// 2026-10-03 — 30 days of opens with zero CTA taps between them — so
    /// their series end there.
    @Test("raw values are the analytics labels and do not drift")
    func rawValuesAreStable() {
        let expected: Set<String> = [
            "hint_limit", "home_card", "streak_card", "profile", "archive", "pack_locked",
            "pack_completion", "quest_locked", "journey",
            "trial_abandon", "onboarding",
            // 2026-10-07: the hint offer card and the completion screen's offer.
            "hint_limit_card", "completion_offer",
            // 2026-10-24: the hint sheet's "Unlimited hints" link.
            "hint_sheet",
            // 2026-11-07: the row under Your First Seven's finished card.
            "path_graduation",
            // 2026-11-10: the calendar of past puzzles.
            "past_puzzles",
            // 2026-11-24: Premium's weekly freeze, under the streak in its sheet.
            "streak_freeze",
            // 2026-11-26: printable PDF export from puzzle, pack, or Journey.
            "print",
            // 2026-11-29: a locked puzzle in a weekly Premium set.
            "weekly_drop",
        ]
        #expect(Set(PaywallSource.allCases.map(\.rawValue)) == expected)
    }

    @Test("the re-offer keeps its own funnel label")
    func trialReofferSourceIsItsOwn() {
        #expect(TrialReoffer.source == .trialAbandon)
        #expect(TrialReoffer.source.rawValue == "trial_abandon")
    }

    @Test("weekly sets are not treated as live before their release date")
    @MainActor
    func weeklySetsRespectReleaseDate() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let pack = PuzzlePack(
            id: "week-epiphany",
            title: "Epiphany",
            blurb: "Test",
            coverSymbol: "star",
            accentHex: nil,
            isPremium: true,
            puzzleIDs: [],
            season: nil,
            addedOn: nil,
            releaseOn: "2027-01-06",
            weekly: true
        )
        let december = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4)))
        let launchDay = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 6)))

        #expect(!PuzzlePack.hasOpenedWeeklySet(in: [pack], on: december, calendar: calendar))
        #expect(PuzzlePack.hasOpenedWeeklySet(in: [pack], on: launchDay, calendar: calendar))
    }

    @Test("a collection's offer leads with puzzles the player hasn't played")
    @MainActor
    func offerLeadsWithUnplayed() throws {
        let provider = PuzzleProvider()
        let quest = try #require(provider.quest(id: "life-of-david"))
        let steps = quest.puzzleIDs.compactMap { provider.puzzle(id: $0) }
        try #require(steps.count >= 4)
        let played: Set = [steps[0].id, steps[1].id]

        let order = PaywallCollectionHero.offerOrder(steps, leading: nil) { played.contains($0) }
        #expect(order.map(\.id) == (steps.dropFirst(2) + steps.prefix(2)).map(\.id))

        // The puzzle offered by name stays first, even once played.
        let named = PaywallCollectionHero.offerOrder(steps, leading: steps[1].id) { played.contains($0) }
        #expect(named.first?.id == steps[1].id)
        #expect(named.count == steps.count)

        // Nothing played: the Journey's own order.
        #expect(PaywallCollectionHero.offerOrder(steps, leading: nil) { _ in false }.map(\.id) == steps.map(\.id))
    }

    @Test("the names beside a cover fit its height, long ones on two lines")
    @MainActor
    func namesFitBesideTheCover() {
        let short = Array(repeating: "King David", count: 9)
        let long = Array(repeating: "They Shall Call His Name Emmanuel", count: 6)
        #expect(PaywallCollectionHero.shownCount(short, rows: 5, hasClosing: false) == 4)
        // Five fit with nothing left to say after them.
        #expect(PaywallCollectionHero.shownCount(Array(short.prefix(5)), rows: 5, hasClosing: false) == 5)
        #expect(PaywallCollectionHero.shownCount(Array(short.prefix(5)), rows: 5, hasClosing: true) == 4)
        #expect(PaywallCollectionHero.shownCount(long, rows: 5, hasClosing: true) == 2)
        #expect(PaywallCollectionHero.shownCount([], rows: 5, hasClosing: false) == 0)
    }

    // MARK: - Benefits

    private func benefits(
        _ source: PaywallSource, live: Bool = false, _ collection: PaywallSheetCopy.Collection? = nil
    ) -> [String] {
        PaywallSheetCopy.benefits(for: source, catalogueFloor: 350, hasLiveWeekly: live, collection: collection)
    }

    @Test("every entry point gets three different benefits, and no weekly promise before launch", arguments: PaywallSource.allCases)
    func benefitsAreThreeAndHonest(source: PaywallSource) {
        for live in [false, true] {
            let lines = benefits(source, live: live)
            #expect(lines.count == 3)
            #expect(Set(lines).count == 3, "\(lines) says something twice")
        }
        // The weekly sets' own offer only exists once one has opened.
        if source != .weeklyDrop {
            #expect(!benefits(source).contains { $0.contains("Wednesday") })
        }
        #expect(benefits(source, live: true).contains { $0.contains("Wednesday") })
    }

    @Test("a wall's own benefit leads")
    func wallBenefitLeads() {
        for source in [PaywallSource.hintLimit, .hintLimitCard, .hintSheet] {
            #expect(benefits(source).first == "Unlimited hints")
        }
        #expect(benefits(.archive).first == "Every past daily puzzle")
        #expect(benefits(.streakFreeze).first == "A streak freeze every week")
        #expect(benefits(.print).first == "Print any puzzle or pack")
        #expect(benefits(.packLocked, .init(kind: .pack, count: 9)).first == "All 9 puzzles in this pack")
        #expect(benefits(.questLocked, .init(kind: .journey, count: 9)).first == "All 9 puzzles in this Journey")
        #expect(benefits(.weeklyDrop, live: true, .init(kind: .set, count: 3)).first == "All 3 puzzles in this set")
    }

    @Test("onboarding uses no name a new player hasn't met, and claims no more than the catalogue has")
    func onboardingCopyIsPlainAndHonest() {
        for line in benefits(.onboarding) + benefits(.onboarding, live: true) + [PaywallSheetCopy.headline] {
            #expect(!line.contains("Journey"), "\(line) uses the app's own name for a series")
            #expect(!line.lowercased().contains("pack"), "\(line) uses the app's own name for a set")
            // 49 of 66 books have a puzzle.
            #expect(!line.lowercased().contains("whole bible"))
            #expect(!line.lowercased().contains("every book"))
        }
        #expect(benefits(.onboarding).first == "All 350+ Bible crosswords")
    }

    // MARK: - Covers

    @Test("the page shows three collections that can be opened that day", arguments: [
        ("2026-12-22", "advent"), ("2026-12-28", "christmas"),
        ("2027-01-06", "week-epiphany"), ("2027-07-01", "exodus"),
    ])
    @MainActor
    func coversCanBeOpened(day: String, third: String) throws {
        let calendar = Calendar.current
        let parts = day.split(separator: "-").compactMap { Int($0) }
        let date = try #require(calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)))
        let covers = PuzzlePack.paywallCovers(from: PuzzleProvider().packs, on: date, calendar: calendar)
        #expect(covers.map(\.id) == ["psalm-23", "life-of-david", third])
        #expect(covers.allSatisfy { $0.isAvailable(on: date, calendar: calendar) })
    }

    @Test("the covers take the room the words leave, or give way to them")
    func coverHeightFollowsRoom() {
        // Not measured yet: the standard cover, so the page doesn't start bare.
        #expect(PaywallMetrics.coverHeight(room: 0, words: 0) == PaywallMetrics.standardCover)
        #expect(PaywallMetrics.coverHeight(room: 424, words: 220) == 180)
        #expect(PaywallMetrics.coverHeight(room: 900, words: 220) == PaywallMetrics.tallestCover)
        #expect(PaywallMetrics.coverHeight(room: 364, words: 220) == PaywallMetrics.shortestCover)
        #expect(PaywallMetrics.coverHeight(room: 363, words: 220) == nil)
        #expect(PaywallMetrics.coverHeight(room: 400, words: 600) == nil)
    }
}
