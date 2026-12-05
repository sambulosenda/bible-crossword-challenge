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
            // 2026-10-07: the hint offer card and the one-time completion row.
            "hint_limit_card", "completion_offer",
            // 2026-10-24: the hint sheet's "Unlimited with Premium" link.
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

        #expect(!PaywallContentCard.hasOpenedWeeklySet(in: [pack], on: december, calendar: calendar))
        #expect(PaywallContentCard.hasOpenedWeeklySet(in: [pack], on: launchDay, calendar: calendar))
    }

    @Test("browse copy avoids promising weekly drops before they launch")
    func browseCopyMatchesLiveWeeklyState() {
        let before = PaywallSheetCopy.browseHeadline(catalogueFloor: 350, hasLiveWeekly: false)
        let after = PaywallSheetCopy.browseHeadline(catalogueFloor: 350, hasLiveWeekly: true)
        #expect(before.contains("350+"))
        #expect(!before.lowercased().contains("week"))
        #expect(after.lowercased().contains("week"))
    }

    @Test("onboarding copy uses no name a new player hasn't met, and no weekly promise before launch")
    func onboardingCopyIsPlainAndHonest() {
        let before = PaywallSheetCopy.onboardingSubhead(catalogueFloor: 350, hasLiveWeekly: false)
        let after = PaywallSheetCopy.onboardingSubhead(catalogueFloor: 350, hasLiveWeekly: true)
        for line in [PaywallSheetCopy.onboardingHeadline, before, after] {
            #expect(!line.contains("Journey"), "\(line) uses the app's own name for a series")
            #expect(!line.lowercased().contains("pack"), "\(line) uses the app's own name for a set")
            // 49 of 66 books have a puzzle. "Genesis to Revelation" is the claim.
            #expect(!line.lowercased().contains("whole bible"))
            #expect(!line.lowercased().contains("every book"))
        }
        #expect(before.contains("350+"))
        #expect(after.contains("350+"))
        #expect(!before.contains("Wednesday"))
        #expect(after.contains("Wednesday"))
    }

    // MARK: - Library wall fit

    /// `free` is what the wall has: the room, less the promise and the space
    /// under the wall.
    private func fit(free: CGFloat, largeType: Bool = false) -> PaywallLibraryWall.Fit {
        .forRoom(free + 200 + PaywallLibraryWall.Fit.spaceBelow, promiseHeight: 200, largeType: largeType)
    }

    @Test("a phone gets one tall row, not two rows of small covers")
    func phoneWallIsOneTallRow() {
        // 6.3" phone, onboarding: about 250pt for the wall.
        #expect(fit(free: 250) == .init(rows: 1, coverHeight: 232))
        // The in-app sheet and smaller phones: the row takes what there is.
        #expect(fit(free: 226) == .init(rows: 1, coverHeight: 226))
        #expect(fit(free: 150) == .init(rows: 1, coverHeight: 150))
        #expect(fit(free: 104) == .init(rows: 1, coverHeight: 104))
    }

    @Test("no wall when a row would push the promise off the first screen")
    func noWallWithoutRoom() {
        #expect(fit(free: 103).rows == 0)
        #expect(fit(free: -40).rows == 0)
    }

    @Test("a second row only where one would leave a hole, and never small")
    func secondRowFillsAHole() {
        // Up to the slack, the room under a lone row is breathing space.
        #expect(fit(free: 272) == .init(rows: 1, coverHeight: 232))
        // Past it (a 6.9" phone), two rows fill the room.
        #expect(fit(free: 273) == .init(rows: 2, coverHeight: 131))
        #expect(fit(free: 332) == .init(rows: 2, coverHeight: 161))
        // An iPad: two rows at their tallest.
        #expect(fit(free: 700) == .init(rows: 2, coverHeight: 180))
        for free in stride(from: CGFloat(104), through: 900, by: 7) {
            let wall = fit(free: free)
            if wall.rows == 2 { #expect(wall.coverHeight > 130, "two small rows at \(free)pt") }
            let used = CGFloat(wall.rows) * wall.coverHeight + CGFloat(max(0, wall.rows - 1)) * PaywallLibraryWall.gap
            #expect(used <= free, "the wall overflows \(free)pt")
        }
    }

    @Test("the room isn't known on the first pass: one row, not none")
    func unknownRoomStartsWithOneRow() {
        #expect(PaywallLibraryWall.Fit.forRoom(0, promiseHeight: 200) == .standard)
        #expect(PaywallLibraryWall.Fit.standard.rows == 1)
    }

    @Test("larger text keeps the wall to one short row at most")
    func largeTypeKeepsTheWallSmall() {
        #expect(fit(free: 250, largeType: true).rows == 0)
        #expect(fit(free: 320, largeType: true) == .init(rows: 1, coverHeight: 112))
        #expect(fit(free: 900, largeType: true) == .init(rows: 1, coverHeight: 112))
    }

    @Test("a cover keeps a book's shape as it grows")
    func coverWidensWithHeight() {
        #expect(PaywallLibraryWall.Fit(rows: 2, coverHeight: 131).coverWidth == 124)
        #expect(PaywallLibraryWall.Fit(rows: 1, coverHeight: 180).coverWidth == 124)
        #expect(PaywallLibraryWall.Fit(rows: 1, coverHeight: 232).coverWidth == 160)
    }
}
