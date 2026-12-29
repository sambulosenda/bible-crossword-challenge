//
//  EngineTests.swift
//  Bible Crossword ChallengeTests
//
//  Exercises the crossword engine on a tiny, hand-built puzzle.
//

import Testing
import Foundation
@testable import Bible_Crossword_Challenge

private func makePuzzle(reference: String? = nil) -> Puzzle {
    // 3x3:  C A T  /  O . .  /  D . .
    // Across 1 = CAT, Down 1 = COD, sharing the C at (0,0).
    Puzzle(
        id: "test-1",
        title: "Tiny",
        difficulty: .easy,
        verse: "Test verse",
        reference: "Test 1:1",
        publishDate: "2026-07-01",
        size: 3,
        grid: ["CAT", "O..", "D.."],
        clues: [
            ClueData(number: 1, direction: .across, row: 0, col: 0, text: "Feline", answer: "CAT", reference: reference),
            ClueData(number: 1, direction: .down, row: 0, col: 0, text: "A fish", answer: "COD", reference: reference),
        ]
    )
}

struct EngineTests {

    @Test func initialSelectionIsTheShortestAnswer() {
        // 4x4: LAMB across the top, AX down from its A — AX (2) beats LAMB (4),
        // so the session opens on the easiest foothold, not 1 Across.
        let vm = GameViewModel(puzzle: Puzzle(
            id: "test-easiest",
            title: "Tiny",
            difficulty: .easy,
            verse: "Test verse",
            reference: "Test 1:1",
            publishDate: "2026-07-01",
            size: 4,
            grid: ["LAMB", ".X..", "....", "...."],
            clues: [
                ClueData(number: 1, direction: .across, row: 0, col: 0, text: "Passover animal", answer: "LAMB"),
                ClueData(number: 2, direction: .down, row: 0, col: 1, text: "Chopping tool", answer: "AX"),
            ]
        ))
        #expect(vm.activeSlot?.answer == "AX")
        #expect(vm.selected == GridPos(row: 0, col: 1))
    }

    @Test func initialSelectionTiesGoAcross() {
        // CAT across vs COD down, both 3 letters — the tie keeps the
        // conventional 1-Across start.
        let vm = GameViewModel(puzzle: makePuzzle())
        #expect(vm.activeSlot?.answer == "CAT")
        #expect(vm.direction == .across)
    }

    @Test func buildsGridAndSlots() {
        let vm = GameViewModel(puzzle: makePuzzle())
        #expect(vm.acrossSlots.count == 1)
        #expect(vm.downSlots.count == 1)
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).solution == "C")
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).number == 1)
        #expect(vm.cell(at: GridPos(row: 1, col: 1)).isBlock)
        #expect(!vm.cell(at: GridPos(row: 2, col: 0)).isBlock)
    }

    @Test func initialSelectionIsFirstAcross() {
        let vm = GameViewModel(puzzle: makePuzzle())
        #expect(vm.selected == GridPos(row: 0, col: 0))
        #expect(vm.direction == .across)
        #expect(vm.activeSlot?.answer == "CAT")
    }

    @Test func entryAutoAdvancesToNextEmptyCell() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C")
        #expect(vm.selected == GridPos(row: 0, col: 1))
        vm.enter("A")
        #expect(vm.selected == GridPos(row: 0, col: 2))
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
    }

    @Test func tappingSelectedCellTogglesDirection() {
        let vm = GameViewModel(puzzle: makePuzzle())
        #expect(vm.direction == .across)
        vm.select(GridPos(row: 0, col: 0)) // same cell → toggle
        #expect(vm.direction == .down)
        #expect(vm.activeSlot?.answer == "COD")
    }

    @Test func deleteClearsThenStepsBack() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C") // (0,0)=C, selected→(0,1)
        vm.enter("A") // (0,1)=A, selected→(0,2)
        vm.delete()   // (0,2) empty → step back and clear (0,1)
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == nil)
        #expect(vm.selected == GridPos(row: 0, col: 1))
    }

    @Test func completingAllCellsFiresCompletion() {
        let vm = GameViewModel(puzzle: makePuzzle())
        var completedSeconds: Int? = nil
        vm.onComplete = { completedSeconds = $0 }

        vm.enter("C"); vm.enter("A"); vm.enter("T")     // CAT
        #expect(vm.isComplete == false)
        vm.select(GridPos(row: 1, col: 0))              // down COD
        #expect(vm.direction == .down)
        vm.enter("O"); vm.enter("D")                    // O,D (C shared)

        #expect(vm.isComplete == true)
        #expect(completedSeconds != nil)
    }

    @Test func completingAWordFiresWordCompletedOnce() {
        let vm = GameViewModel(puzzle: makePuzzle())
        var completed: [[GridPos]] = []
        vm.onWordCompleted = { completed.append($0.positions) }

        vm.enter("C"); vm.enter("A")     // CAT not finished yet
        #expect(completed.isEmpty)
        vm.enter("T")                    // CAT now complete → fires once
        #expect(completed.count == 1)
        #expect(Set(completed[0]) == Set([
            GridPos(row: 0, col: 0), GridPos(row: 0, col: 1), GridPos(row: 0, col: 2),
        ]))
    }

    @Test func wrongWordDoesNotFireWordCompleted() {
        let vm = GameViewModel(puzzle: makePuzzle())
        var fired = false
        vm.onWordCompleted = { _ in fired = true }
        vm.enter("C"); vm.enter("A"); vm.enter("X")  // CAX is wrong
        #expect(fired == false)
        // The full word auto-advanced selection to the next slot — come back
        // to CAT before judging it.
        vm.select(GridPos(row: 0, col: 2))
        #expect(vm.check(.word) == 1)                // the X is checkably wrong
    }

    @Test func finalWordDoesNotDoubleFireWithCompletion() {
        let vm = GameViewModel(puzzle: makePuzzle())
        var wordEvents = 0
        vm.onWordCompleted = { _ in wordEvents += 1 }
        vm.enter("C"); vm.enter("A"); vm.enter("T")  // CAT completes → 1 event
        vm.select(GridPos(row: 1, col: 0))
        vm.enter("O"); vm.enter("D")                 // COD completes the puzzle
        // The puzzle-completing word defers to onComplete, not a word flash.
        #expect(wordEvents == 1)
        #expect(vm.isComplete)
    }

    @Test func restoredWordsDoNotFlashOnNextKeystroke() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.restore(["0,0": "C", "0,1": "A", "0,2": "T"])  // CAT already solved
        var count = 0
        vm.onWordCompleted = { _ in count += 1 }
        vm.select(GridPos(row: 1, col: 0))  // down COD: C filled, O/D empty
        vm.enter("O"); vm.enter("D")        // finishes COD; CAT was seeded silently

        // This fixture only has two words, so COD is also the last one: it
        // defers to onComplete rather than firing a word flash, which
        // `finalWordDoesNotDoubleFireWithCompletion` pins down. `isComplete`
        // is what proves the keystrokes landed at all.
        #expect(vm.isComplete)
        #expect(count == 0)

        // The real subject of this test. Retyping a letter that is already
        // correct touches both CAT and COD; if `restore` hadn't seeded CAT as
        // solved, it would be announced here as though it had just been solved.
        vm.select(GridPos(row: 0, col: 0))
        vm.enter("C")
        #expect(count == 0)
    }

    @Test func wrongEntryIsNotCorrect() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("X") // wrong at (0,0)
        let cell = vm.cell(at: GridPos(row: 0, col: 0))
        #expect(cell.entry == "X")
        #expect(cell.isCorrect == false)
    }

    @Test func revealWordFillsActiveSlotCorrectly() {
        let vm = GameViewModel(puzzle: makePuzzle())
        let ok = vm.revealWord()
        #expect(ok)
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).entry == "C")
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
        #expect(vm.cell(at: GridPos(row: 0, col: 2)).entry == "T")
        #expect(vm.hintsUsed == 1)
    }

    @Test func revealLetterFillsSelectedCell() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.select(GridPos(row: 2, col: 0))
        let ok = vm.revealLetter()
        #expect(ok)
        #expect(vm.cell(at: GridPos(row: 2, col: 0)).entry == "D")
    }

    @Test func snapshotAndRestoreRoundTrips() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C"); vm.enter("A")
        let snap = vm.snapshot()
        #expect(snap["0,0"] == "C")
        #expect(snap["0,1"] == "A")

        let vm2 = GameViewModel(puzzle: makePuzzle())
        vm2.restore(snap)
        #expect(vm2.cell(at: GridPos(row: 0, col: 0)).entry == "C")
        #expect(vm2.cell(at: GridPos(row: 0, col: 1)).entry == "A")
    }

    @Test func verseHintBumpsSessionCounter() {
        let vm = GameViewModel(puzzle: makePuzzle())
        // Free rung, no per-clue dedupe: every open counts toward the
        // session counter that feeds abandonment analytics.
        vm.noteVerseHint()
        vm.noteVerseHint()
        #expect(vm.hintsUsed == 2)
    }

    @Test func hintTypeCosts() {
        #expect(HintType.verse.cost == 0)
        #expect(HintType.letter.cost == 1)
        #expect(HintType.word.cost == 2)
    }

    @Test func suppressedTimerAccruesNothing() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        vm.tick(now: t0)
        vm.tick(now: t0.addingTimeInterval(1))
        #expect(vm.elapsed() == 1)

        // Reader sheet up: ticks keep arriving (the grid stays attached under
        // a sheet) but none of the covered time may count.
        vm.isTimerSuppressed = true
        vm.tick(now: t0.addingTimeInterval(2))
        vm.tick(now: t0.addingTimeInterval(30))
        #expect(vm.elapsed() == 1)

        // Sheet dismissed: the first tick only re-baselines, so the covered
        // gap still counts for nothing; the next one resumes the clock.
        vm.isTimerSuppressed = false
        vm.tick(now: t0.addingTimeInterval(31))
        vm.tick(now: t0.addingTimeInterval(32))
        #expect(vm.elapsed() == 2)
    }

    @Test func advanceClueWrapsBetweenSlots() {
        let vm = GameViewModel(puzzle: makePuzzle())
        #expect(vm.activeSlot?.answer == "CAT")
        vm.advanceClue(by: 1)
        #expect(vm.activeSlot?.answer == "COD")
        vm.advanceClue(by: 1) // wrap back
        #expect(vm.activeSlot?.answer == "CAT")
    }

    // MARK: - Pencil mode

    @Test func pencilEntryNeverCompletesAnything() {
        let vm = GameViewModel(puzzle: makePuzzle())
        var completedWords = 0
        vm.onWordCompleted = { _ in completedWords += 1 }

        vm.isPencilMode = true
        // Fill the entire grid correctly — but all in pencil.
        vm.enter("C"); vm.enter("A"); vm.enter("T")
        vm.select(GridPos(row: 1, col: 0)); vm.enter("O")
        vm.select(GridPos(row: 2, col: 0)); vm.enter("D")

        #expect(vm.cell(at: GridPos(row: 0, col: 0)).isPencil)
        #expect(!vm.isComplete)
        #expect(completedWords == 0)
        #expect(vm.remainingClueCount == 2)
    }

    @Test func penOverwriteCommitsAPencilledLetter() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isPencilMode = true
        vm.enter("C")
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).isPencil)

        vm.isPencilMode = false
        vm.select(GridPos(row: 0, col: 0))
        vm.enter("C")
        let cell = vm.cell(at: GridPos(row: 0, col: 0))
        #expect(!cell.isPencil)
        #expect(cell.isCorrect)
    }

    /// Auto-check and the stall nudge judge the letter, not the pen: a right
    /// pencil letter is not an error, though it still completes nothing.
    @Test func aRightPencilLetterIsNotJudgedWrong() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isPencilMode = true
        vm.enter("C"); vm.enter("A")
        let cell = vm.cell(at: GridPos(row: 0, col: 0))
        #expect(cell.matchesSolution)
        #expect(!cell.isCorrect)
        #expect(vm.unmarkedWrongEntryCount == 0)

        vm.select(GridPos(row: 1, col: 0)); vm.enter("X")
        #expect(!vm.cell(at: GridPos(row: 1, col: 0)).matchesSolution)
        #expect(vm.unmarkedWrongEntryCount == 1)
    }

    /// "ß" upper-cases to "SS": it used to trap in `Character(_:)`.
    @Test func aLetterWithATwoLetterCapitalIsDropped() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("ß")
        vm.enter("ﬁ")
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).entry == nil)
        vm.enter("c")
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).entry == "C")
    }

    @Test func penningTheLastPencilCompletesThePuzzle() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isPencilMode = true
        vm.enter("C"); vm.enter("A"); vm.enter("T")
        vm.select(GridPos(row: 1, col: 0)); vm.enter("O")
        vm.select(GridPos(row: 2, col: 0)); vm.enter("D")
        #expect(!vm.isComplete)

        // Commit each pencilled letter in pen.
        vm.isPencilMode = false
        for pos in [GridPos(row: 0, col: 0), GridPos(row: 0, col: 1), GridPos(row: 0, col: 2),
                    GridPos(row: 1, col: 0), GridPos(row: 2, col: 0)] {
            vm.select(pos)
            vm.enter(vm.cell(at: pos).entry!)
        }
        #expect(vm.isComplete)
    }

    @Test func revealConvertsPencilToLockedPen() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isPencilMode = true
        vm.enter("C") // correct letter, but pencilled
        vm.select(GridPos(row: 0, col: 0))

        vm.isPencilMode = false
        #expect(vm.revealLetter())
        let cell = vm.cell(at: GridPos(row: 0, col: 0))
        #expect(!cell.isPencil)
        #expect(cell.isRevealed)
        #expect(cell.entry == "C")
    }

    @Test func snapshotSeparatesPenFromPencil() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C")                       // pen
        vm.isPencilMode = true
        vm.enter("X")                       // pencil at (0,1)
        #expect(vm.snapshot() == ["0,0": "C"])
        #expect(vm.pencilSnapshot() == ["0,1": "X"])

        let vm2 = GameViewModel(puzzle: makePuzzle())
        vm2.restore(vm.snapshot(), pencil: vm.pencilSnapshot())
        #expect(vm2.cell(at: GridPos(row: 0, col: 0)).entry == "C")
        #expect(!vm2.cell(at: GridPos(row: 0, col: 0)).isPencil)
        #expect(vm2.cell(at: GridPos(row: 0, col: 1)).entry == "X")
        #expect(vm2.cell(at: GridPos(row: 0, col: 1)).isPencil)
    }

    /// Pins the entries encoding: lowercase means hint-revealed (locked).
    /// The case of the stored value is load-bearing — see `snapshot()`.
    @Test func lowercaseSnapshotValueMarksRevealedCell() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C")
        #expect(vm.revealLetter()) // reveals A at (0,1)
        let snap = vm.snapshot()
        #expect(snap["0,0"] == "C")
        #expect(snap["0,1"] == "a")

        let vm2 = GameViewModel(puzzle: makePuzzle())
        vm2.restore(snap)
        #expect(!vm2.cell(at: GridPos(row: 0, col: 0)).isRevealed)
        #expect(vm2.cell(at: GridPos(row: 0, col: 1)).isRevealed)
    }

    // MARK: - Granular check

    @Test func checkWordMarksOnlyInScopeWrongCells() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C"); vm.enter("X")                     // CAT: C right, X wrong
        vm.select(GridPos(row: 1, col: 0)); vm.enter("Z") // COD: Z wrong, other word
        vm.select(GridPos(row: 0, col: 0))
        vm.direction = .across

        var reported: (correct: Int, wrong: Int)?
        vm.onCheckResult = { correct, wrong in reported = (correct.count, wrong) }
        #expect(vm.check(.word) == 1)

        #expect(vm.cell(at: GridPos(row: 0, col: 1)).isCheckedWrong)
        #expect(!vm.cell(at: GridPos(row: 0, col: 0)).isCheckedWrong)
        // The wrong letter in the other word is out of scope.
        #expect(!vm.cell(at: GridPos(row: 1, col: 0)).isCheckedWrong)
        #expect(reported?.correct == 1)
        #expect(reported?.wrong == 1)
    }

    @Test func editingAMarkedCellClearsTheMark() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("X")
        vm.select(GridPos(row: 0, col: 0))
        _ = vm.check(.letter)
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).isCheckedWrong)

        vm.enter("C")
        #expect(!vm.cell(at: GridPos(row: 0, col: 0)).isCheckedWrong)
    }

    @Test func checkNeverTouchesTheHintEconomy() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("X"); vm.enter("A")
        _ = vm.check(.puzzle)
        #expect(vm.hintsUsed == 0)
        // Nothing revealed, nothing filled in.
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).entry == "X")
        #expect(!vm.cell(at: GridPos(row: 0, col: 0)).isRevealed)
    }

    @Test func checkWithNothingFilledReturnsNil() {
        let vm = GameViewModel(puzzle: makePuzzle())
        #expect(vm.check(.puzzle) == nil)
        #expect(vm.check(.letter) == nil)
    }

    // MARK: - Reveal puzzle

    @Test func revealPuzzleCompletesAndLocks() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C")          // player's own correct pen letter
        vm.isPencilMode = true
        vm.enter("X")          // wrong pencil at (0,1)

        #expect(vm.revealPuzzle())
        #expect(vm.isComplete)
        #expect(vm.hintsUsed == 1)
        // The player's own correct letter stays unlocked; everything the
        // reveal touched (including the pencil cell) is locked pen.
        #expect(!vm.cell(at: GridPos(row: 0, col: 0)).isRevealed)
        let fixed = vm.cell(at: GridPos(row: 0, col: 1))
        #expect(fixed.entry == "A")
        #expect(fixed.isRevealed)
        #expect(!fixed.isPencil)
    }

    @Test func revealPuzzleRefusesWhenAlreadySolved() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C"); vm.enter("A"); vm.enter("T")
        vm.select(GridPos(row: 1, col: 0)); vm.enter("O")
        vm.select(GridPos(row: 2, col: 0)); vm.enter("D")
        #expect(vm.isComplete)
        #expect(!vm.revealPuzzle())
        #expect(vm.hintsUsed == 0)
    }

    // MARK: - Stall nudge
    //
    // The tiered rescue on the active clock: at ≥ 40% fill, `stallNudgeSeconds`
    // idle fires the mid-solve tier, whose offer is read off the grid and which
    // re-arms after input up to `maxMidSolveNudges`; under 40%, the shorter
    // `earlyNudgeSeconds` idle fires the free-letter tier once.
    // The fixture has 5 playable cells, so 4 filled = 80% and 1 filled = 20%.

    /// The fixture with a passage on the across clue, for the verse offer.
    private func makeReferencedPuzzle() -> Puzzle {
        Puzzle(
            id: "test-ref",
            title: "Tiny",
            difficulty: .easy,
            verse: "Test verse",
            reference: "Test 1:1",
            publishDate: "2026-07-01",
            size: 3,
            grid: ["CAT", "O..", "D.."],
            clues: [
                ClueData(number: 1, direction: .across, row: 0, col: 0, text: "Feline", answer: "CAT", reference: "Genesis 1:24"),
                ClueData(number: 1, direction: .down, row: 0, col: 0, text: "A fish", answer: "COD"),
            ]
        )
    }

    /// Advance the active clock by `seconds` of rendered ticks.
    private func idle(_ vm: GameViewModel, seconds: Int, from start: Int = 0) {
        let t0 = Date(timeIntervalSinceReferenceDate: Double(start))
        vm.tick(now: t0)
        for s in 1...seconds {
            vm.tick(now: t0.addingTimeInterval(Double(s)))
        }
    }

    private func fillFourOfFive(_ vm: GameViewModel) {
        vm.enter("C"); vm.enter("A"); vm.enter("T")
        vm.select(GridPos(row: 1, col: 0)); vm.enter("X")   // wrong on purpose
    }

    /// The holdout: a control-group device (flag off) never nudges, however long
    /// the stall — its metrics are the experiment's baseline.
    @Test func stallNudgeHoldoutNeverFires() {
        let vm = GameViewModel(puzzle: makePuzzle(), stallNudgeEnabled: false)
        vm.isAttachedToWindow = true
        fillFourOfFive(vm)
        idle(vm, seconds: vm.stallNudgeSeconds * 3)
        #expect(vm.stallNudgeTick == 0)
        #expect(!vm.isStallNudgeActive)
    }

    /// Both tiers sit inside the holdout. A control group that still got the
    /// early hints nudge would be answering a different question from the one
    /// the flag asks.
    @Test func stallNudgeHoldoutSuppressesTheEarlyTier() {
        let vm = GameViewModel(puzzle: makePuzzle(), stallNudgeEnabled: false)
        vm.isAttachedToWindow = true
        vm.enter("C")   // 1 of 5 playable = 20%, the early tier's band
        idle(vm, seconds: vm.earlyNudgeSeconds * 3)
        #expect(vm.stallNudgeTick == 0)
        #expect(!vm.isStallNudgeActive)
    }

    /// And the shipped default still nudges — the gate defaults to on, so an
    /// unflagged build behaves exactly as released.
    @Test func stallNudgeDefaultsToEnabled() {
        let vm = GameViewModel(puzzle: makePuzzle())
        #expect(vm.stallNudgeEnabled)
    }

    @Test func stallNudgeDoesNotRefireWhileTheLineIsUp() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        fillFourOfFive(vm)
        #expect(!vm.isComplete)

        idle(vm, seconds: vm.stallNudgeSeconds + 1)
        #expect(vm.stallNudgeTick == 1)
        #expect(vm.stallNudgeKind == .checkAnswers)
        #expect(vm.isStallNudgeActive)

        // Keep idling with the line still up: nothing to add, no second nag.
        idle(vm, seconds: vm.stallNudgeSeconds + 1, from: 1000)
        #expect(vm.stallNudgeTick == 1)
    }

    @Test func midSolveNudgeRearmsAfterInputUpToTheCap() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        fillFourOfFive(vm)

        var from = 0
        for expected in 1...GameViewModel.maxMidSolveNudges {
            idle(vm, seconds: vm.stallNudgeSeconds + 1, from: from)
            #expect(vm.stallNudgeTick == expected)
            #expect(vm.isStallNudgeActive)
            vm.select(GridPos(row: 2, col: 0))              // input takes it down
            #expect(!vm.isStallNudgeActive)
            from += 1000
        }
        // The cap: a fourth idle stretch offers nothing.
        idle(vm, seconds: vm.stallNudgeSeconds + 1, from: from)
        #expect(vm.stallNudgeTick == GameViewModel.maxMidSolveNudges)
        #expect(!vm.isStallNudgeActive)
    }

    @Test func midSolveOfferIsTheCheckWhenALetterIsWrong() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C"); vm.enter("A")                        // 40%, all correct
        vm.select(GridPos(row: 1, col: 0)); vm.enter("X")   // one wrong
        #expect(vm.midSolveRescueKind == .checkAnswers)
    }

    @Test func midSolveOfferIsTheVerseWhenNothingIsWrongAndTheClueHasOne() {
        let vm = GameViewModel(puzzle: makeReferencedPuzzle())
        vm.enter("C"); vm.enter("A")                        // across is active
        #expect(vm.activeSlot?.reference != nil)
        #expect(vm.midSolveRescueKind == .readVerse)
    }

    @Test func midSolveOfferIsTheHintsWithNothingWrongAndNoVerse() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C"); vm.enter("A")
        #expect(vm.midSolveRescueKind == .hints)
    }

    @Test func alreadyMarkedWrongLettersDoNotEarnACheckOffer() {
        // A letter the player can already see is wrong is not a reason to
        // tell them to check; the offer moves on to the next rung.
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C"); vm.enter("A")
        vm.select(GridPos(row: 1, col: 0)); vm.enter("X")
        vm.check(.puzzle)                                   // marks the X
        #expect(vm.unmarkedWrongEntryCount == 0)
        #expect(vm.midSolveRescueKind == .hints)
    }

    @Test func lowFillIdleFiresTheHintsTier() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        vm.enter("C")                                       // 1 of 5 = 20%
        idle(vm, seconds: vm.earlyNudgeSeconds + 1)
        #expect(vm.stallNudgeTick == 1)
        #expect(vm.stallNudgeKind == .hints)
        #expect(vm.isStallNudgeActive)

        // Once per session for this tier too.
        idle(vm, seconds: vm.earlyNudgeSeconds + 1, from: 1000)
        #expect(vm.stallNudgeTick == 1)
    }

    @Test func earlyTierWaitsItsOwnThreshold() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        // Empty grid — even zero fill is eligible, but not before the idle.
        idle(vm, seconds: vm.earlyNudgeSeconds - 5)
        #expect(vm.stallNudgeTick == 0)
        idle(vm, seconds: 6, from: 1000)
        #expect(vm.stallNudgeTick == 1)
        #expect(vm.stallNudgeKind == .hints)
    }

    @Test func learningWindowShortensBothTiers() {
        // Under three completions the thresholds drop (20s / 12s): day-0
        // non-finishers left inside the standard 30s/45s waits, so the
        // standard tiers fired for 5 of 35 of them.
        let learning = GameViewModel(puzzle: makePuzzle(), learning: true)
        let standard = GameViewModel(puzzle: makePuzzle())
        #expect(learning.stallNudgeSeconds == GameViewModel.learningStallNudgeSeconds)
        #expect(learning.earlyNudgeSeconds == GameViewModel.learningEarlyNudgeSeconds)
        #expect(standard.stallNudgeSeconds == GameViewModel.standardStallNudgeSeconds)
        #expect(standard.earlyNudgeSeconds == GameViewModel.earlyNudgeCap)
        #expect(learning.stallNudgeSeconds < standard.stallNudgeSeconds)
        #expect(learning.earlyNudgeSeconds < standard.earlyNudgeSeconds)
        // The early tier never waits longer than the mid tier, in either mode.
        #expect(learning.earlyNudgeSeconds <= learning.stallNudgeSeconds)
    }

    @Test func learningWindowEarlyTierFiresInsideTwelveSeconds() {
        let vm = GameViewModel(puzzle: makePuzzle(), learning: true)
        vm.isAttachedToWindow = true
        vm.enter("C")                                       // 20%, early tier
        idle(vm, seconds: GameViewModel.learningEarlyNudgeSeconds - 1)
        #expect(vm.stallNudgeTick == 0)
        idle(vm, seconds: 2, from: 1000)
        #expect(vm.stallNudgeTick == 1)
        #expect(vm.stallNudgeKind == .hints)
    }

    @Test func learningWindowMidTierFiresInsideTwentySeconds() {
        let vm = GameViewModel(puzzle: makePuzzle(), learning: true)
        vm.isAttachedToWindow = true
        fillFourOfFive(vm)                                  // 80%, mid tier
        idle(vm, seconds: GameViewModel.learningStallNudgeSeconds - 1)
        #expect(vm.stallNudgeTick == 0)
        idle(vm, seconds: 2, from: 1000)
        #expect(vm.stallNudgeTick == 1)
        #expect(vm.stallNudgeKind == .checkAnswers)
    }

    @Test func eachTierFiresIndependently() {
        // Early tier at low fill, then the check tier after crossing 40% —
        // one session can be rescued twice, once per shape of stuck.
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        idle(vm, seconds: vm.earlyNudgeSeconds + 1)
        #expect(vm.stallNudgeTick == 1)

        fillFourOfFive(vm)                                  // 80%, clears the line
        #expect(!vm.isStallNudgeActive)
        idle(vm, seconds: vm.stallNudgeSeconds + 1, from: 1000)
        #expect(vm.stallNudgeTick == 2)
        #expect(vm.stallNudgeKind == .checkAnswers)
    }

    @Test func stallNudgeFiresAtThresholdFill() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        vm.enter("C"); vm.enter("A")                        // 2 of 5 = 40%, the gate
        idle(vm, seconds: vm.stallNudgeSeconds + 5)
        #expect(vm.stallNudgeTick == 1)
        // Both letters are right and the fixture's clues carry no passage, so
        // the mid tier's offer falls through to the hints.
        #expect(vm.stallNudgeKind == .hints)
    }

    @Test func inputResetsTheStallClock() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        fillFourOfFive(vm)

        let half = vm.stallNudgeSeconds / 2
        idle(vm, seconds: half)
        vm.select(GridPos(row: 2, col: 0))                  // any deliberate action
        idle(vm, seconds: half + 5, from: 500)
        // Only ~half the threshold has passed since the selection.
        #expect(vm.stallNudgeTick == 0)
    }

    @Test func inputDismissesAnActiveNudge() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        fillFourOfFive(vm)
        idle(vm, seconds: vm.stallNudgeSeconds + 1)
        #expect(vm.isStallNudgeActive)

        vm.delete()
        #expect(!vm.isStallNudgeActive)
        #expect(vm.stallNudgeTick == 1)
    }

    @Test func resumingSeededTimeIsNotIdling() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.isAttachedToWindow = true
        fillFourOfFive(vm)
        vm.seedElapsed(3600)
        // A couple of rendered ticks after resume must not read the carried
        // hour as a stall.
        idle(vm, seconds: 3, from: 5000)
        #expect(vm.stallNudgeTick == 0)
    }

    // MARK: - Starter word gift (first-session guaranteed win)

    @Test func giftFillsTheStarterWordWithoutSpendingAHint() {
        let vm = GameViewModel(puzzle: makePuzzle())
        let gifted = vm.giftStarterWord()
        // Initial selection is CAT (ties go across), so that's the gift.
        #expect(gifted?.answer == "CAT")
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).entry == "C")
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
        #expect(vm.cell(at: GridPos(row: 0, col: 2)).entry == "T")
        #expect(vm.hintsUsed == 0)
        #expect(!vm.isComplete)
    }

    @Test func giftLocksItsCellsLikeAReveal() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.giftStarterWord()
        // Locked: typing over a gifted cell skips it, deleting leaves it.
        vm.select(GridPos(row: 0, col: 1))
        vm.enter("X")
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
        vm.select(GridPos(row: 0, col: 1))
        vm.delete()
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
        // And it persists as a reveal (lowercase in the snapshot), so a
        // relaunch restores the gift still locked — with the marker that keeps
        // it separable from a hint the player asked for.
        #expect(vm.snapshot()["0,1"] == "a" + GameViewModel.giftMarker)
    }

    // MARK: - Typing a whole word over letters it already shows

    /// The first real puzzle's grid (mini-093): ANGEL and MANGER down and
    /// across through a given INN, with ROOM and NEWS off MANGER.
    private func makeFirstPuzzle() -> Puzzle {
        Puzzle(
            id: "test-first",
            title: "Good News at Night",
            difficulty: .easy,
            verse: "Test verse",
            reference: "Luke 2:11",
            publishDate: "2026-07-01",
            size: 7,
            grid: ["R...A..", "O..INN.", "O...G..", "MANGER.", "..E.L..", "..W....", "..S...."],
            clues: [
                ClueData(number: 1, direction: .down, row: 0, col: 0, text: "No ___", answer: "ROOM"),
                ClueData(number: 2, direction: .down, row: 0, col: 4, text: "Messenger", answer: "ANGEL"),
                ClueData(number: 3, direction: .across, row: 1, col: 3, text: "Lodging", answer: "INN"),
                ClueData(number: 4, direction: .across, row: 3, col: 0, text: "Trough", answer: "MANGER"),
                ClueData(number: 5, direction: .down, row: 3, col: 2, text: "Good ___", answer: "NEWS"),
            ]
        )
    }

    /// One word across on its own row, some of it shown already, and an
    /// unconnected word below for the cursor to move on to.
    private func makeWord(_ word: String, showing shown: [Int], then next: String = "ZIP") -> GameViewModel {
        let size = max(word.count, next.count, 3)
        func row(_ s: String) -> String { s + String(repeating: ".", count: size - s.count) }
        let blank = String(repeating: ".", count: size)
        let vm = GameViewModel(puzzle: Puzzle(
            id: "test-word", title: "Word", difficulty: .easy, verse: "Test verse",
            reference: "Test 1:1", publishDate: "2026-07-01", size: size,
            grid: [row(word), blank, row(next)] + Array(repeating: blank, count: size - 3),
            clues: [
                ClueData(number: 1, direction: .across, row: 0, col: 0, text: "Word", answer: word),
                ClueData(number: 2, direction: .across, row: 2, col: 0, text: "Next", answer: next),
            ]
        ))
        let letters = Array(word)
        for col in shown {
            vm.select(GridPos(row: 0, col: col))
            vm.enter(letters[col])
        }
        vm.select(slot: vm.acrossSlots[0])
        return vm
    }

    private func type(_ word: String, into vm: GameViewModel) {
        for letter in word { vm.enter(letter) }
    }

    private func shown(_ vm: GameViewModel, row: Int, _ count: Int) -> String {
        (0..<count).map { vm.cell(at: GridPos(row: row, col: $0)).entry.map(String.init) ?? "_" }.joined()
    }

    private func wrongLetters(_ vm: GameViewModel) -> Int {
        vm.grid.joined().count { !$0.isBlock && $0.entry != nil && $0.entry != $0.solution }
    }

    @Test func typingTheWholeWordStepsOverTheGivenLetter() {
        // ANGEL typed in full over INN's N put N, G and E one square late.
        let vm = GameViewModel(puzzle: makeFirstPuzzle())
        vm.giftStarterWord()
        #expect(vm.activeSlot?.answer == "ANGEL")
        type("ANGEL", into: vm)
        #expect(wrongLetters(vm) == 0)
        #expect((0..<5).allSatisfy { vm.cell(at: GridPos(row: $0, col: 4)).isCorrect })
        // Then MANGER, over the E the player typed themselves.
        #expect(vm.activeSlot?.answer == "MANGER")
        type("MANGER", into: vm)
        #expect(shown(vm, row: 3, 6) == "MANGER")
        #expect(wrongLetters(vm) == 0)
    }

    @Test func typingOnlyTheMissingLettersStillWorks() {
        let vm = GameViewModel(puzzle: makeFirstPuzzle())
        vm.giftStarterWord()
        type("AGEL", into: vm)
        type("MANGR", into: vm)
        #expect(wrongLetters(vm) == 0)
        #expect(shown(vm, row: 3, 6) == "MANGER")
    }

    @Test func aWordTypedFromItsShownFirstLetterStartsThere() {
        // As after the free first letter: the cursor waits past the A.
        let vm = makeWord("ANGEL", showing: [0, 1])
        type("ANGEL", into: vm)
        #expect(shown(vm, row: 0, 5) == "ANGEL")
        #expect(shown(vm, row: 2, 3) == "___")
    }

    @Test(arguments: [
        ("INN", [1]), ("INN", [0, 1]), ("APPLE", [1, 3]), ("APPLE", [2]), ("AARON", [0]),
        ("MANNA", [2]), ("MANNA", [1, 2, 3]), ("STEELE", [2, 3]), ("ANGEL", []),
    ])
    func doubleLettersLandEitherWay(word: String, given: [Int]) {
        let whole = makeWord(word, showing: given)
        type(word, into: whole)
        #expect(shown(whole, row: 0, word.count) == word)
        #expect(shown(whole, row: 2, 3) == "___", "the last letter spilled into the next word")

        let missing = makeWord(word, showing: given)
        for (col, letter) in word.enumerated() where !given.contains(col) { missing.enter(letter) }
        #expect(shown(missing, row: 0, word.count) == word)
        #expect(shown(missing, row: 2, 3) == "___")
    }

    @Test func aRepeatedLetterStillStartsTheNextWord() {
        // Only the missing letters typed, INN's second N then NET's first.
        let vm = makeWord("INN", showing: [1], then: "NET")
        type("IN", into: vm)
        type("NET", into: vm)
        #expect(shown(vm, row: 0, 3) == "INN")
        #expect(shown(vm, row: 2, 3) == "NET")
    }

    @Test func aWrongGuessMatchingTheLastShownLetterTakesASecondPress() {
        let vm = makeWord("ANGEL", showing: [1])
        type("ANN", into: vm)
        #expect(shown(vm, row: 0, 5) == "ANN__")
    }

    @Test func aFilledSquareTappedOnPurposeIsOverwritten() {
        let vm = makeWord("ANGEL", showing: [0, 1])
        vm.enter("X")
        vm.select(GridPos(row: 0, col: 2))
        vm.enter("A")
        #expect(shown(vm, row: 0, 5) == "ANA__")
    }

    // MARK: - Next-word selection after a solve

    @Test func finishedWordAdvancesToItsCrossingWord() {
        // CAT across crossed by COW down, plus BEE across far below. The old
        // across-then-down wrap picked BEE (next across in order); the
        // crossing word — which already holds the C the player just typed —
        // is the natural foothold.
        let vm = GameViewModel(puzzle: Puzzle(
            id: "test-crossing",
            title: "Tiny",
            difficulty: .easy,
            verse: "Test verse",
            reference: "Test 1:1",
            publishDate: "2026-07-01",
            size: 5,
            grid: ["CAT..", "O....", "W....", ".....", "BEE.."],
            clues: [
                ClueData(number: 1, direction: .across, row: 0, col: 0, text: "Feline", answer: "CAT"),
                ClueData(number: 1, direction: .down, row: 0, col: 0, text: "Bovine", answer: "COW"),
                ClueData(number: 5, direction: .across, row: 4, col: 0, text: "Buzzer", answer: "BEE"),
            ]
        ))
        #expect(vm.activeSlot?.answer == "CAT")
        vm.enter("C"); vm.enter("A"); vm.enter("T")
        #expect(vm.activeSlot?.answer == "COW")
        #expect(vm.cell(at: vm.selected).entry == nil)
    }

    @Test func withNoCrossingWordTheNearestIncompleteWins() {
        // AX at the top-left touches nothing. BY sits three cells away, ZOO
        // five — the old wrap order (across before down) picked ZOO and
        // teleported the cursor across the grid.
        let vm = GameViewModel(puzzle: Puzzle(
            id: "test-nearest",
            title: "Tiny",
            difficulty: .easy,
            verse: "Test verse",
            reference: "Test 1:1",
            publishDate: "2026-07-01",
            size: 5,
            grid: ["AX..B", "....Y", ".....", ".....", "..ZOO"],
            clues: [
                ClueData(number: 1, direction: .across, row: 0, col: 0, text: "Tool", answer: "AX"),
                ClueData(number: 2, direction: .down, row: 0, col: 4, text: "Beside", answer: "BY"),
                ClueData(number: 3, direction: .across, row: 4, col: 2, text: "Animals", answer: "ZOO"),
            ]
        ))
        #expect(vm.activeSlot?.answer == "AX")
        vm.enter("A"); vm.enter("X")
        #expect(vm.activeSlot?.answer == "BY")
    }

    // MARK: - Locked-cell feedback

    @Test func typingOnALockedCellAnnouncesTheSkip() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.giftStarterWord()                                // locks CAT
        vm.select(GridPos(row: 0, col: 1))
        vm.enter("X")
        #expect(vm.lockedEntryTick == 1)
        #expect(vm.lockedEntryPos == GridPos(row: 0, col: 1))
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
    }

    @Test func normalTypingNeverTicksLockedFeedback() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C"); vm.enter("A")
        vm.delete()
        #expect(vm.lockedEntryTick == 0)
    }

    @Test func giftMovesSelectionToACrossingWord() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.giftStarterWord()
        // The player should land on a word that still needs letters, not sit
        // on the solved gift.
        #expect(vm.activeSlot?.answer == "COD")
        #expect(vm.cell(at: vm.selected).entry == nil)
    }

    @Test func restoreSkipsAFilledOpeningSelection() {
        // Solve the opening word (CAT), save, and resume: the restored session
        // must not park the player on the done word — the gifted starter word
        // makes this the common first-resume shape.
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.giftStarterWord()
        let snap = vm.snapshot()

        let vm2 = GameViewModel(puzzle: makePuzzle())
        vm2.restore(snap)
        #expect(vm2.activeSlot?.answer == "COD")
        #expect(vm2.cell(at: vm2.selected).entry == nil)
    }

    @Test func restoreKeepsAnUnfinishedOpeningSelection() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C")
        let snap = vm.snapshot()

        // CAT still has empty cells, so the opening selection stands.
        let vm2 = GameViewModel(puzzle: makePuzzle())
        vm2.restore(snap)
        #expect(vm2.activeSlot?.answer == "CAT")
    }

    // MARK: - Paced starter reveal

    @Test func pacedGiftLandsTheSameWordAsTheInstantGift() async {
        let vm = GameViewModel(puzzle: makePuzzle())
        let gifted = await vm.giftStarterWordPaced(letterInterval: .zero)
        #expect(gifted?.answer == "CAT")
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).entry == "C")
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
        #expect(vm.cell(at: GridPos(row: 0, col: 2)).entry == "T")
        #expect(vm.hintsUsed == 0)
        #expect(!vm.isComplete)
        // Same landing spot as the instant path: a crossing word, not the gift.
        #expect(vm.activeSlot?.answer == "COD")
        // The reveal is over, so nothing is left half-open.
        #expect(!vm.isRevealingStarterWord)
    }

    @Test func pacedGiftLocksItsCellsLikeTheInstantGift() async {
        let vm = GameViewModel(puzzle: makePuzzle())
        await vm.giftStarterWordPaced(letterInterval: .zero)
        vm.select(GridPos(row: 0, col: 1))
        vm.enter("X")
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
        // Lowercase still carries the lock. The marker rides on top of it so a
        // gift stays distinguishable from a hint the player actually asked for.
        #expect(vm.snapshot()["0,1"] == "a" + GameViewModel.giftMarker)
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).isGift)
    }

    /// The gift marker has to survive a relaunch. A player who solves across two
    /// sittings otherwise shares a grid reporting the free starter word as help
    /// they asked for — and that is the learning-window cohort, the one whose
    /// shares the result block exists to earn.
    @Test func giftAndHintStaySeparateAcrossASnapshotRoundTrip() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.giftStarterWord()          // CAT across the top
        _ = vm.revealLetter()         // a real hint, in the crossing COD
        #expect(vm.hintsUsed == 1)    // the gift itself stayed free

        let resumed = GameViewModel(puzzle: makePuzzle())
        resumed.restore(vm.snapshot())

        let gifted = resumed.cell(at: GridPos(row: 0, col: 1))
        #expect(gifted.isGift)
        #expect(gifted.isRevealed)

        let hinted = resumed.cell(at: GridPos(row: 1, col: 0))
        #expect(hinted.isRevealed)
        #expect(!hinted.isGift)
    }

    /// Starts a paced gift and returns once it is provably mid-reveal.
    ///
    /// The letter interval is deliberately enormous: the reveal parks on the
    /// first sleep and stays there, so "still revealing" cannot expire while
    /// the test works. Polling for the start (rather than sleeping a guessed
    /// amount) removes the other side of the same race — a loaded machine may
    /// not have run the task's first letter yet. An earlier version slept 60ms
    /// against a 50ms interval and flaked exactly as you would expect.
    ///
    /// Cancel the returned task when done: the flush leaves nothing to place,
    /// and cancelling collapses the outstanding sleep so the test doesn't pay
    /// the full interval.
    private func startPacedReveal(_ vm: GameViewModel) async -> Task<Slot?, Never> {
        let reveal = Task { await vm.giftStarterWordPaced(letterInterval: .seconds(30)) }
        while !vm.isRevealingStarterWord {
            await Task.yield()
        }
        return reveal
    }

    @Test func typingDuringTheRevealLandsTheWholeGiftFirst() async {
        // The hazard the flush exists for: a player who types while the word
        // is still assembling must never see a half-gifted grid, and must
        // never be able to type into one of the gift's own squares.
        let vm = GameViewModel(puzzle: makePuzzle())
        let reveal = await startPacedReveal(vm)
        vm.enter("Z")
        // Every gifted letter is present and correct despite the interruption.
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).entry == "C")
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
        #expect(vm.cell(at: GridPos(row: 0, col: 2)).entry == "T")
        #expect(!vm.isRevealingStarterWord)
        reveal.cancel()
        await reveal.value
        // Still whole after the reveal task unwinds — no double commit, and
        // the gift's cells were never overwritten by the typed letter.
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == "A")
        #expect(vm.hintsUsed == 0)
    }

    @Test func aTapDuringTheRevealLandsTheWholeGift() async {
        let vm = GameViewModel(puzzle: makePuzzle())
        let reveal = await startPacedReveal(vm)
        vm.tapCell(GridPos(row: 0, col: 2))
        #expect(!vm.isRevealingStarterWord)
        #expect(vm.cell(at: GridPos(row: 0, col: 2)).entry == "T")
        reveal.cancel()
        await reveal.value
        #expect(vm.cell(at: GridPos(row: 0, col: 0)).entry == "C")
    }

    @Test func pacedGiftRefusesASecondGiftWhileRevealing() async {
        let vm = GameViewModel(puzzle: makePuzzle())
        let reveal = await startPacedReveal(vm)
        // A re-entrant caller must not interleave a second word into the grid.
        #expect(vm.giftStarterWord() == nil)
        // Cancelled mid-reveal with no flush: the remaining letters still land
        // and commit, which is the cancellation guarantee the view relies on
        // when its screen is dismissed part-way through.
        reveal.cancel()
        await reveal.value
        #expect(vm.cell(at: GridPos(row: 0, col: 2)).entry == "T")
        #expect(!vm.isRevealingStarterWord)
    }

    @Test func pacedGiftRefusesWhenTheGridHasAnyProgress() async {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C")
        let gifted = await vm.giftStarterWordPaced(letterInterval: .zero)
        #expect(gifted == nil)
        #expect(!vm.isRevealingStarterWord)
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == nil)
    }

    @Test func giftRefusesWhenTheGridHasAnyProgress() {
        let vm = GameViewModel(puzzle: makePuzzle())
        vm.enter("C")
        #expect(vm.giftStarterWord() == nil)
        // The typed letter (and everything else) is untouched.
        #expect(vm.cell(at: GridPos(row: 0, col: 1)).entry == nil)
    }

    // MARK: - First word guidance

    @Test func theFirstTurnStartsWhenTheStarterWordLandsAndEndsAtTheFirstKey() {
        let vm = GameViewModel(puzzle: makePuzzle(), learning: true)
        vm.guidesFirstWord = true
        // Nothing has landed: there is no turn to announce yet.
        #expect(!vm.showsFirstTurnCue)
        vm.giftStarterWord()
        #expect(vm.showsFirstTurnCue)
        // Moving between clues is reading, not starting.
        vm.advanceClue(by: 1)
        #expect(vm.showsFirstTurnCue)
        vm.enter("O")
        #expect(!vm.showsFirstTurnCue)
    }

    @Test func withoutGuidanceThereIsNoCueAndNoFreeLetter() {
        // Every puzzle after the first: the gift still lands, nothing else does.
        let vm = GameViewModel(puzzle: makePuzzle(), learning: true)
        vm.isAttachedToWindow = true
        vm.giftStarterWord()
        idle(vm, seconds: 30)
        #expect(!vm.showsFirstTurnCue)
        #expect(vm.firstLetterHelpTick == 0)
        #expect(vm.cell(at: GridPos(row: 1, col: 0)).entry == nil)
    }

    @Test func oneLetterLandsAfterEightSecondsOfNothingTyped() {
        let vm = GameViewModel(puzzle: makePuzzle(), learning: true)
        vm.isAttachedToWindow = true
        vm.guidesFirstWord = true
        vm.giftStarterWord()   // CAT lands; the cursor moves to COD's O
        idle(vm, seconds: GameViewModel.firstLetterHelpSeconds - 1)
        #expect(vm.firstLetterHelpTick == 0)
        #expect(vm.cell(at: GridPos(row: 1, col: 0)).entry == nil)

        idle(vm, seconds: 1, from: GameViewModel.firstLetterHelpSeconds - 1)
        let helped = vm.cell(at: GridPos(row: 1, col: 0))
        #expect(helped.entry == "O")
        // Placed and locked like the starter word, and just as free.
        #expect(helped.isRevealed && helped.isGift)
        #expect(vm.hintsUsed == 0)
        #expect(vm.firstLetterHelpTick == 1)
        // The cursor moves on to the next empty square, and it is still the
        // player's turn: they have not typed.
        #expect(vm.selected == GridPos(row: 2, col: 0))
        #expect(vm.showsFirstTurnCue)
        // Help just arrived, so the stall clock starts over.
        #expect(vm.secondsSinceLastInput == 0)

        // Once a sitting, however long they go on waiting.
        idle(vm, seconds: 30, from: GameViewModel.firstLetterHelpSeconds)
        #expect(vm.firstLetterHelpTick == 1)
        #expect(vm.cell(at: GridPos(row: 2, col: 0)).entry == nil)
    }

    @Test func theFirstTurnLineNamesTheFreeLetterOnItsOwnWordOnly() {
        let vm = GameViewModel(puzzle: makePuzzle(), learning: true)
        vm.isAttachedToWindow = true
        vm.guidesFirstWord = true
        #expect(vm.firstTurnLine == nil)
        vm.giftStarterWord()
        #expect(vm.firstTurnLine == .tapALetter)
        idle(vm, seconds: GameViewModel.firstLetterHelpSeconds)
        #expect(vm.firstTurnLine == .letterAdded)
        vm.advanceClue(by: 1)   // CAT, which the O isn't part of
        #expect(vm.firstTurnLine == .tapALetter)
        vm.enter("X")
        #expect(vm.firstTurnLine == nil)
    }

    @Test func theFirstTurnLineStandsDownWhileVerseIsLit() {
        let vm = GameViewModel(puzzle: makePuzzle(reference: "Jonah 1:17"), learning: true)
        vm.isAttachedToWindow = true
        vm.guidesFirstWord = true
        vm.giftStarterWord()
        // Past the free letter and the stall wait after it: Verse lights.
        idle(vm, seconds: 60)
        #expect(vm.isStallNudgeActive && vm.stallNudgeKind == .readVerse)
        #expect(vm.showsFirstTurnCue)
        #expect(vm.firstTurnLine == nil)
        // Any input puts the nudge out, and the line comes back.
        vm.advanceClue(by: 1)
        #expect(!vm.isStallNudgeActive)
        #expect(vm.firstTurnLine == .tapALetter)
    }

    @Test func theFirstTurnLineStaysThroughTheHintsBounce() {
        // No clue here has a verse, so the nudge is the hints button's bounce.
        let vm = GameViewModel(puzzle: makePuzzle(), learning: true)
        vm.isAttachedToWindow = true
        vm.guidesFirstWord = true
        vm.giftStarterWord()
        idle(vm, seconds: 60)
        #expect(vm.isStallNudgeActive && vm.stallNudgeKind == .hints)
        #expect(vm.firstTurnLine == .letterAdded)
    }

    @Test func aKeyBeforeTheWaitIsUpMeansNoFreeLetter() {
        let vm = GameViewModel(puzzle: makePuzzle(), learning: true)
        vm.isAttachedToWindow = true
        vm.guidesFirstWord = true
        vm.giftStarterWord()
        idle(vm, seconds: 5)
        vm.enter("O")
        idle(vm, seconds: 30, from: 5)
        #expect(vm.firstLetterHelpTick == 0)
        #expect(vm.cell(at: GridPos(row: 2, col: 0)).entry == nil)
    }

    @Test func aReopenedPuzzleWithNothingTypedIsStillAFirstTurn() {
        let first = GameViewModel(puzzle: makePuzzle(), learning: true)
        first.giftStarterWord()

        // Reopened holding only the gifted word: still the player's first turn.
        let reopened = GameViewModel(puzzle: makePuzzle(), learning: true)
        reopened.restore(first.snapshot())
        #expect(reopened.isUntouchedByPlayer)
        reopened.guidesFirstWord = true
        reopened.beginFirstTurn()
        #expect(reopened.showsFirstTurnCue)

        // One letter of their own and it no longer is.
        first.enter("O")
        let played = GameViewModel(puzzle: makePuzzle(), learning: true)
        played.restore(first.snapshot())
        #expect(!played.isUntouchedByPlayer)
    }
}
