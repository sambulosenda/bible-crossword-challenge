//
//  DailyLimit.swift
//  Bible Crossword Challenge
//
//  A new player's first seven big Dailies are free, and from then on the Daily
//  is Premium's. The Mini is free for good, and so are the week's Special and
//  the free pack and Journey.
//
//  Why (2026-12-29): the free tier covered the whole daily habit. Of 70 players
//  active on seven or more days in a month, 14 had Premium, and the screens
//  inside the app sold 6 subscriptions in 60 days against onboarding's 28.
//
//  Only for copies first downloaded from `DailyLimitInstall.firstBuild` on.
//  Everyone who had the app before keeps what they had.
//
//  Pure and derived, as `PuzzleAccess` is: the count is the `PuzzleRecord`s
//  the game already writes, so there is no counter to lose, reset or sync.
//

import Foundation
import StoreKit

struct DailyLimit: Equatable {
    static let freeDailies: Int = {
        #if DEBUG
        // `-uiFreeDailies 12` stands a seeded player anywhere in the count.
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "-uiFreeDailies"), flag + 1 < arguments.count,
           let count = Int(arguments[flag + 1]) { return count }
        #endif
        return 7
    }()
    /// How many are left when the app starts saying so. Nobody should meet
    /// the lock without having been told it was coming.
    static let noticeFrom = 3

    /// Whether this copy of the app has a limit at all.
    let applies: Bool
    /// Different Dailies solved. Solved, not opened or started: a puzzle given
    /// up on hasn't been had.
    let solved: Int
    /// Dailies that are also a step of something free, First Steps and the
    /// Beginnings Journey. They don't count and never lock.
    let exemptIDs: Set<String>

    static let none = DailyLimit(applies: false, solved: 0, exemptIDs: [])

    var left: Int { max(0, Self.freeDailies - solved) }
    var isReached: Bool { applies && left == 0 }

    /// "3 free Dailies left", for the last few. Nil before that, and once
    /// there are none: the locked Daily says that itself.
    var notice: String? {
        guard applies, (1...Self.noticeFrom).contains(left) else { return nil }
        return left == 1 ? "Your last free Daily" : "\(left) free Dailies left"
    }

    /// Said under a Daily just solved.
    var noticeAfterSolve: String? {
        guard applies, left <= Self.noticeFrom else { return nil }
        switch left {
        case 0: return "That was your last free Daily"
        case 1: return "1 free Daily left"
        default: return "\(left) free Dailies left"
        }
    }

    static func current(
        provider: PuzzleProvider, recordsByID: [String: PuzzleRecord],
        applies: Bool = DailyLimitInstall.applies
    ) -> DailyLimit {
        guard applies else { return .none }
        let exempt = Set(
            provider.packs.filter { !$0.isPremium }.flatMap(\.puzzleIDs)
                + provider.quests.filter { !$0.isPremium }.flatMap(\.puzzleIDs)
        )
        let solved = recordsByID.values.count {
            $0.isCompleted && isDaily($0.puzzleID) && !exempt.contains($0.puzzleID)
        }
        return DailyLimit(applies: true, solved: solved, exemptIDs: exempt)
    }

    /// Whether `puzzle` is a Daily this player has to have Premium for. One
    /// they've begun stays theirs, and so does one a friend dared them to.
    func locks(
        _ puzzle: Puzzle, hasProgress: Bool, isPremium: Bool, challengedIDs: Set<String> = []
    ) -> Bool {
        isReached && !isPremium && !hasProgress
            && counts(puzzle.id) && !challengedIDs.contains(puzzle.id)
    }

    struct Offer: Equatable {
        let puzzle: Puzzle
        let isTomorrows: Bool
        static func == (a: Offer, b: Offer) -> Bool {
            a.puzzle.id == b.puzzle.id && a.isTomorrows == b.isTomorrows
        }
    }

    /// The Daily a results screen offers once the seven are gone: today's, or
    /// tomorrow's when today's was the last of them.
    func offer(
        today: Puzzle?, tomorrow: Puzzle?, isPremium: Bool, challengedIDs: Set<String> = [],
        hasProgress: (Puzzle) -> Bool
    ) -> Offer? {
        for (puzzle, isTomorrows) in [(today, false), (tomorrow, true)] {
            if let puzzle, locks(puzzle, hasProgress: hasProgress(puzzle), isPremium: isPremium,
                                 challengedIDs: challengedIDs) {
                return Offer(puzzle: puzzle, isTomorrows: isTomorrows)
            }
        }
        return nil
    }

    /// Whether solving `id` uses up one of the seven.
    func counts(_ id: String) -> Bool { Self.isDaily(id) && !exemptIDs.contains(id) }

    private static func isDaily(_ id: String) -> Bool { id.hasPrefix("daily-") }
}

/// Which copies of the app have the limit, told from Apple's signed record of
/// the build the player first downloaded. It follows the Apple Account, so an
/// old player who deletes the app or changes phone is still an old player.
enum DailyLimitInstall {
    /// The first build to carry the limit. 2.29, the release before it, is 59,
    /// the highest build number the App Store has had. Raise this if another
    /// release goes out first without it.
    static let firstBuild = 60

    /// The PostHog property on every event: "limited" or "exempt". The two
    /// groups' return rates and trials are the readout.
    static let propertyName = "daily_limit"
    static let cacheKey = "dailyLimit.applies"

    /// False until Apple has answered, and whenever it can't be trusted: the
    /// mistake to avoid is taking something from a player who had it.
    static var applies: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-uiDailyLimit")
        #else
        UserDefaults.standard.bool(forKey: cacheKey)
        #endif
    }

    /// On iOS `originalAppVersion` is the first build's number, not "2.30".
    /// The sandbox answers "1.0" for everyone, so TestFlight and App Review
    /// are treated as new: they have to see what a new player will.
    static func applies(environment: String, originalBuild: String) -> Bool {
        switch environment {
        case AppStore.Environment.production.rawValue:
            originalBuild.split(separator: ".").first.flatMap { Int($0) }.map { $0 >= firstBuild } ?? false
        case AppStore.Environment.sandbox.rawValue:
            true
        default:
            false
        }
    }

    /// At launch. `shared`, never `refresh()`, for the reason
    /// `StoreEnvironment.resolve` gives. Seven solves away from mattering, so
    /// nothing waits for it.
    static func resolve() async {
        guard let result = try? await AppTransaction.shared, case .verified(let app) = result else { return }
        let limited = applies(environment: app.environment.rawValue, originalBuild: app.originalAppVersion)
        UserDefaults.standard.set(limited, forKey: cacheKey)
        PostHogAnalyticsService.register([propertyName: limited ? "limited" : "exempt"])
    }
}
