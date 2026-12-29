//
//  CrosswordModels.swift
//  Bible Crossword Challenge
//
//  Value types describing a puzzle and its runtime grid. These are decoded
//  from the bundled `puzzles.json` and consumed by the game engine.
//

import SwiftUI

// MARK: - Difficulty

enum PuzzleDifficulty: String, Codable, CaseIterable, Hashable {
    case easy, medium, hard

    var label: String { rawValue.capitalized }

    var tint: Color {
        switch self {
        case .easy: return .green
        case .medium: return .orange
        // Not red: red means a mistake in this app (the wrong-letter
        // mark), and the design system keeps it out of everything else.
        case .hard: return .purple
        }
    }
}

// MARK: - Direction

enum ClueDirection: String, Codable, Hashable, CaseIterable {
    case across, down

    var label: String { self == .across ? "Across" : "Down" }
    var toggled: ClueDirection { self == .across ? .down : .across }
}

// MARK: - Grid position

struct GridPos: Hashable, Codable {
    let row: Int
    let col: Int

    var storageKey: String { "\(row),\(col)" }
}

// MARK: - Kind

/// Full-size daily crossword vs the quick 7×7 Mini vs the weekly 21×21 Sunday
/// Special. Absent in older JSON, so it decodes as optional and defaults to
/// `.daily`.
enum PuzzleKind: String, Codable, Hashable {
    case daily, mini, sunday
}

// MARK: - Puzzle (decoded from JSON)

struct Puzzle: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let difficulty: PuzzleDifficulty
    let verse: String
    let reference: String
    let publishDate: String
    let size: Int
    let grid: [String]
    let clues: [ClueData]
    var kind: PuzzleKind? = nil

    var clueCount: Int { clues.count }
    var isMini: Bool { kind == .mini }
    var isSunday: Bool { kind == .sunday }
}

struct ClueData: Codable, Hashable {
    let number: Int
    let direction: ClueDirection
    let row: Int
    let col: Int
    let text: String
    let answer: String
    /// Where this clue's answer comes from, e.g. "1 Samuel 9:1". Optional
    /// because references land pack by pack — a puzzle without them decodes and
    /// plays exactly as before. Shown only after the clue is solved, never as a
    /// hint.
    var reference: String? = nil

    var start: GridPos { GridPos(row: row, col: col) }

    /// Ordered cell positions this clue's answer occupies.
    var positions: [GridPos] {
        (0..<answer.count).map { i in
            switch direction {
            case .across: return GridPos(row: row, col: col + i)
            case .down:   return GridPos(row: row + i, col: col)
            }
        }
    }
}

// MARK: - Runtime cell

struct CellState: Hashable {
    let pos: GridPos
    let isBlock: Bool
    let solution: Character?
    let number: Int?
    var entry: Character?
    var isRevealed: Bool = false
    /// A cell filled by the new-player starter gift rather than by a hint the
    /// player asked for. Gift cells lock exactly like a reveal, so `isRevealed`
    /// alone can't tell the two apart — and a shared result that paints the
    /// gift as help-taken misreports the one cohort whose shares matter most.
    var isGift: Bool = false
    /// A provisional (pencil) letter. Pencil entries never count toward word
    /// or puzzle completion — only committed pen letters do.
    var isPencil: Bool = false
    /// Marked wrong by a one-shot check; cleared the moment the cell is edited.
    var isCheckedWrong: Bool = false

    /// Counts toward word and puzzle completion: a pen letter that is right.
    var isCorrect: Bool {
        guard let solution, let entry, !isPencil else { return false }
        return entry == solution
    }

    /// Whether the letter is right, pen or pencil — what judging a letter
    /// (auto-check, the stall nudge, VoiceOver's "incorrect") asks. Judging
    /// by `isCorrect` painted every right pencil letter red under auto-check.
    var matchesSolution: Bool {
        guard let solution, let entry else { return false }
        return entry == solution
    }
}

// MARK: - Slot (a placed word + its clue)

struct Slot: Identifiable, Hashable {
    let number: Int
    let direction: ClueDirection
    let clue: String
    let answer: String
    let positions: [GridPos]
    /// Carried through from `ClueData` so the clue list can name the passage
    /// once the word is solved. Nil for clues that aren't drawn from one.
    let reference: String?

    var id: String { "\(number)-\(direction.rawValue)" }
    var length: Int { positions.count }
}

extension Puzzle {
    /// "Psalm 23:1 · Easy", "Acts 9:15 · Mini": where it's from and how much of
    /// a puzzle it is, what a player chooses a crossword by. "15×15" and "7×7"
    /// said it in the crossword trade's terms until 2026-12-29.
    var detailLine: String {
        "\(reference) · \(isMini ? "Mini" : difficulty.label)"
    }

    /// "Easy · About 2 min", "Easy · 18 clues": what playing it is like, in the
    /// words Today uses. For the puzzle about to be played, where "7×7" told a
    /// new player nothing (2026-12-22).
    var effortLine: String {
        "\(difficulty.label) · " + (isMini ? "About 2 min" : "\(clueCount) clues")
    }

    /// The line under this puzzle in a list of `siblings`: the reference alone
    /// when they all share a size and difficulty (a Journey of seven easy
    /// Minis would say "Mini" seven times), else the full `detailLine`.
    func detailLine(among siblings: [Puzzle]) -> String {
        let uniform = siblings.allSatisfy { $0.size == size && $0.difficulty == difficulty }
        return uniform ? reference : detailLine
    }
}
