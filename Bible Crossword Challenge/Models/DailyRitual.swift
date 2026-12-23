//
//  DailyRitual.swift
//  Bible Crossword Challenge
//
//  The day's memory verse on Today: solve a puzzle, then practice one verse.
//  Growth & Award Plan, Bet 2 items 1–2. It was "Daily Bread", with reading
//  the verse as a step in between, until 2026-12-22: the results screen
//  already offers that.
//
//  Why: memory-verse players hold D7 near 50% against 8% for all installs,
//  but the mode sat behind a row in Keep going (35 players opened it in the
//  30 days to 2026-10-03). The ritual puts one review inside the daily loop
//  for everyone, and the solved puzzle's verse feeds the shelf for players
//  who have nothing on it yet.
//
//  Pure and derived, the `BibleJourney` pattern: beat one comes from today's
//  completed records and beat two from `MemoryVerseStore`. Nothing of its own
//  is stored: no `PuzzleRecord`, no CloudKit schema change.
//

import Foundation

struct DailyRitual: Equatable {

    enum Beat: String, CaseIterable, Sendable {
        case puzzle, review
    }

    /// The verse of a puzzle solved today. Never today's unsolved
    /// verse: it would spoil the answers (see `TodayHeader`).
    struct Verse: Equatable, Hashable, Identifiable {
        let reference: String
        let text: String
        /// The puzzle it came from. Named on the row: a second verse on Today
        /// reads as a muddle without it (2026-12-05).
        var puzzleTitle: String? = nil
        var id: String { MemoryCloze.referenceKey(reference) }
    }

    /// What beat two opens.
    enum Review: Equatable {
        /// A verse already on the shelf: due, new today, or the stalest.
        case practice(referenceKey: String, reference: String, isDue: Bool)
        /// Nothing on the shelf yet: today's verse becomes the first one.
        case learn(Verse)
        /// Nothing on the shelf and no verse to start from yet — it waits
        /// for beat one.
        case waitingForVerse
        /// Nothing on the shelf and today's verse doesn't fit the memory
        /// grid: the list's starter verses instead.
        case choose
    }

    let done: Set<Beat>
    /// Nil once a verse has been practiced today.
    let review: Review?

    var isComplete: Bool { done.count == Beat.allCases.count }
    var doneCount: Int { done.count }

    // MARK: - Building

    /// A puzzle finished on the ritual's day: its verse and when.
    struct Solve {
        let reference: String
        let verse: String
        let completedAt: Date
        var title: String? = nil
    }

    /// The ritual for `day` (any moment in it).
    ///
    /// - Parameter solvesToday: puzzles completed on `day`. The latest one's
    ///   verse is the one offered to a player with none on the shelf.
    @MainActor
    static func make(
        day: Date,
        calendar: Calendar = .current,
        solvesToday: [Solve],
        memory: MemoryVerseStore
    ) -> DailyRitual {
        let latest = solvesToday.max { $0.completedAt < $1.completedAt }
        let verse = latest.map { Verse(reference: $0.reference, text: $0.verse, puzzleTitle: $0.title) }

        var done = Set<Beat>()
        if latest != nil { done.insert(.puzzle) }
        let practicedToday = memory.entries.contains {
            $0.lastPracticedAt.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        }
        if practicedToday { done.insert(.review) }

        let review: Review? = practicedToday ? nil : {
            if let pick = reviewPick(memory: memory, day: day, calendar: calendar) {
                return .practice(referenceKey: pick.referenceKey, reference: pick.reference,
                                 isDue: memory.isDue(pick))
            }
            guard let verse else { return .waitingForVerse }
            return MemoryCloze.isEligible(verseText: verse.text) ? .learn(verse) : .choose
        }()
        return DailyRitual(done: done, review: review)
    }

    /// The one verse beat two practices. In order:
    /// 1. a verse started today and never practised — the player just pressed
    ///    Memorize on the results screen, and anything else would be a swap;
    /// 2. the most overdue verse due for review (spaced repetition);
    /// 3. an older verse never practised;
    /// 4. a learning verse, stalest first;
    /// 5. a mastered verse, stalest first — the occasional full-recall pass.
    /// Nil only when the shelf is empty.
    @MainActor
    static func reviewPick(memory: MemoryVerseStore, day: Date, calendar: Calendar = .current) -> MemoryVerseStore.Entry? {
        let entries = memory.entries
        guard !entries.isEmpty else { return nil }

        if let fresh = entries
            .filter({ $0.lastPracticedAt == nil && calendar.isDate($0.startedAt, inSameDayAs: day) })
            .max(by: { $0.startedAt < $1.startedAt }) {
            return fresh
        }
        if let due = entries
            .filter({ memory.isDue($0) })
            .min(by: { (memory.dueDate($0) ?? .distantPast) < (memory.dueDate($1) ?? .distantPast) }) {
            return due
        }
        if let unpracticed = entries
            .filter({ $0.lastPracticedAt == nil })
            .min(by: { $0.startedAt < $1.startedAt }) {
            return unpracticed
        }
        let stalest: (MemoryVerseStore.Entry, MemoryVerseStore.Entry) -> Bool = {
            ($0.lastPracticedAt ?? .distantPast) < ($1.lastPracticedAt ?? .distantPast)
        }
        return entries.filter { !$0.isMastered }.min(by: stalest)
            ?? entries.min(by: stalest)
    }
}
