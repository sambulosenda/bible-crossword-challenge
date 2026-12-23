//
//  NextPuzzleOffer.swift
//  Bible Crossword Challenge
//
//  The one Premium puzzle the completion screen offers by name once a free
//  player has finished the day's Daily and Mini. A pure decision over plain
//  values, same pattern as `TrialReoffer`: `CompletionView` owns the row and
//  the paywall; this owns when it is due and which puzzle it names.
//
//  Why this exists: the row it replaced said "Every pack and Journey" once
//  per device, on whatever solve came first. 60 players saw it in the 30 days
//  to 2026-12-22 and none opened it, and the generic card before it got 0
//  taps of 15. What has sold inside the app names something the player can
//  see. Free players finish both of the day's puzzles on about 4 days in 10
//  that they play, and that is when the day has no new puzzle left for them.
//

import Foundation

enum NextPuzzleOffer {
    struct Pick: Equatable {
        let puzzle: Puzzle
        let pack: PuzzlePack

        static func == (a: Pick, b: Pick) -> Bool {
            a.puzzle.id == b.puzzle.id && a.pack.id == b.pack.id
        }
    }

    struct State {
        var isPremium: Bool
        /// The day's Daily and Mini are both solved.
        var finishedToday: Bool
        /// The screen already carries an ask, or a next puzzle the player can
        /// have for free.
        var screenIsTaken: Bool
        /// When the row was last seen. Nil when it never has been.
        var lastShown: Date?
        var now: Date = Date()
        var calendar: Calendar = .current
    }

    /// At most once a calendar day, and only once the day's own puzzles are
    /// done. The Sunday Special doesn't hold it back: it stays up all week.
    static func isDue(_ s: State) -> Bool {
        guard !s.isPremium, s.finishedToday, !s.screenIsTaken else { return false }
        guard let last = s.lastShown else { return true }
        return !s.calendar.isDate(last, inSameDayAs: s.now)
    }

    /// The puzzle to name. Packs in season and this week's set come first;
    /// the evergreen shelf fills in when neither has one. The day picks the
    /// pack and then the puzzle, so tomorrow's row names something else.
    ///
    /// `isOpen` is the free tier's own answer (`PuzzleAccess`): a pack that
    /// borrows dailies can hold one that is free this week, and offering a
    /// trial for it would be selling what the player already has.
    static func pick(
        from packs: [PuzzlePack],
        dayIndex: Int,
        recordsByID: [String: PuzzleRecord],
        puzzlesIn: (PuzzlePack) -> [Puzzle],
        isOpen: (Puzzle) -> Bool,
        isThisWeeks: (PuzzlePack) -> Bool
    ) -> Pick? {
        let shelves: [(pack: PuzzlePack, locked: [Puzzle])] = packs.compactMap { pack in
            // A free sample still waiting is a better next step than a trial.
            guard pack.isPremium,
                  pack.unsolvedFreePuzzleID(isPremium: false, recordsByID: recordsByID) == nil
            else { return nil }
            let locked = puzzlesIn(pack).filter {
                !pack.canPlay($0.id, isPremium: false) && !isOpen($0)
                    && recordsByID[$0.id]?.isCompleted != true
            }
            return locked.isEmpty ? nil : (pack, locked)
        }
        let timely = shelves.filter { $0.pack.isSeasonal || isThisWeeks($0.pack) }
        let pool = timely.isEmpty ? shelves.filter { !$0.pack.isWeekly } : timely
        guard !pool.isEmpty else { return nil }
        let day = max(0, dayIndex)
        let shelf = pool[day % pool.count]
        return Pick(puzzle: shelf.locked[(day / pool.count) % shelf.locked.count], pack: shelf.pack)
    }
}
