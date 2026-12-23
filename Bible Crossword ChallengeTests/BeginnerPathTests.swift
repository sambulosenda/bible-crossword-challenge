import Testing
import Foundation
@testable import Bible_Crossword_Challenge

struct BeginnerPathTests {
    @Test func pathIsSevenDistinctEasyMinisWithScriptureHelp() throws {
        let provider = PuzzleProvider.shared
        let quest = try #require(provider.quest(id: BeginnerPath.questID))
        #expect(!quest.isPremium)
        #expect(Set(quest.puzzleIDs).count == 7)
        let puzzles = provider.puzzles(in: quest)
        #expect(puzzles.count == 7)
        for puzzle in puzzles {
            #expect(puzzle.isMini)
            #expect(puzzle.size == 7)
            #expect(puzzle.clues.allSatisfy { $0.reference != nil })
        }
    }

    @Test func pathResumesFirstUnfinishedAndFinishesWithoutRestarting() throws {
        let provider = PuzzleProvider.shared
        let quest = try #require(provider.quest(id: BeginnerPath.questID))
        var records: [String: PuzzleRecord] = [:]
        for id in quest.puzzleIDs {
            #expect(BeginnerPath.next(provider: provider, recordsByID: records)?.id == id)
            let record = PuzzleRecord(puzzleID: id)
            records[id] = record
            #expect(BeginnerPath.next(provider: provider, recordsByID: records)?.id == id)
            record.isCompleted = true
        }
        #expect(BeginnerPath.next(provider: provider, recordsByID: records) == nil)
        let progress = QuestProgress(quest: quest, recordsByID: records)
        #expect(!BeginnerPath.shouldFeature(totalCompleted: 7, progress: progress))
    }

    /// The readout tells onboarding's hand-off from a tap on Today's card,
    /// and a route that differs only by where it came from is a different
    /// push.
    @Test func handOffLogsUnderItsOwnSource() throws {
        let provider = PuzzleProvider.shared
        let step = try #require(BeginnerPath.next(provider: provider, recordsByID: [:]))
        let fromCard = BeginnerPuzzleRoute(puzzle: step)
        let handOff = BeginnerPuzzleRoute(puzzle: step, fromOnboarding: true)
        #expect(fromCard.entrySource == "beginner_path")
        #expect(handOff.entrySource == BeginnerPuzzleRoute.onboardingSource)
        #expect(handOff.entrySource == "onboarding_handoff")
        #expect(fromCard != handOff)
    }

    @Test func experiencedPlayersAreNotEnrolledUnlessTheyHaveStarted() throws {
        let provider = PuzzleProvider.shared
        let quest = try #require(provider.quest(id: BeginnerPath.questID))
        let empty = QuestProgress(quest: quest, recordsByID: [:])
        #expect(BeginnerPath.shouldFeature(totalCompleted: 0, progress: empty))
        #expect(!BeginnerPath.shouldFeature(totalCompleted: 40, progress: empty))
        let id = try #require(quest.puzzleIDs.last)
        let record = PuzzleRecord(puzzleID: id)
        record.isCompleted = true
        let started = QuestProgress(quest: quest, recordsByID: [id: record])
        #expect(BeginnerPath.shouldFeature(totalCompleted: 40, progress: started))
        #expect(BeginnerPath.next(provider: provider, recordsByID: [id: record])?.id == quest.puzzleIDs.first)
    }

    /// One "start here" at a time on Today: the starter pack and the first
    /// Journey wait for the path, but never hide a solve already in them.
    @Test func otherStartersWaitForThePathUnlessBegun() throws {
        let provider = PuzzleProvider.shared
        #expect(provider.packs.contains { $0.id == BeginnerPath.starterPackID })

        let newPlayer = BeginnerPath.leadsToday(provider: provider, recordsByID: [:], totalCompleted: 0)
        #expect(newPlayer)
        #expect(BeginnerPath.holdsBack(solved: 0, whilePathLeads: newPlayer))
        #expect(!BeginnerPath.holdsBack(solved: 1, whilePathLeads: newPlayer))

        let regular = BeginnerPath.leadsToday(provider: provider, recordsByID: [:], totalCompleted: 40)
        #expect(!regular)
        #expect(!BeginnerPath.holdsBack(solved: 0, whilePathLeads: regular))
    }

    /// Keep going lists a Journey only once it's begun, and drops it when
    /// it's walked. Never this path, which has its own card.
    @Test func keepGoingListsOnlyABegunJourney() throws {
        let provider = PuzzleProvider.shared
        #expect(BeginnerPath.startedJourney(provider: provider, recordsByID: [:], isPremium: true) == nil)

        let journey = try #require(BeginnerPath.firstUnfinishedJourney(provider: provider, recordsByID: [:]))
        var records: [String: PuzzleRecord] = [:]
        func solve(_ id: String) {
            let record = PuzzleRecord(puzzleID: id)
            record.isCompleted = true
            records[id] = record
        }
        // A later step met as a daily doesn't begin it.
        solve(try #require(journey.puzzleIDs.last))
        #expect(BeginnerPath.startedJourney(provider: provider, recordsByID: records, isPremium: true)?.id != journey.id)
        solve(try #require(journey.puzzleIDs.first))
        #expect(BeginnerPath.startedJourney(provider: provider, recordsByID: records, isPremium: true)?.id == journey.id)
        journey.puzzleIDs.forEach(solve)
        #expect(BeginnerPath.startedJourney(provider: provider, recordsByID: records, isPremium: true)?.id != journey.id)
    }

    /// A free player who met a Premium Journey's first step as a daily hasn't
    /// begun it.
    @Test func keepGoingSkipsAPremiumJourneyForAFreePlayer() throws {
        let provider = PuzzleProvider.shared
        let locked = try #require(provider.quests.first { $0.isPremium && $0.id != BeginnerPath.questID })
        let record = PuzzleRecord(puzzleID: try #require(locked.puzzleIDs.first))
        record.isCompleted = true
        let records = [record.puzzleID: record]
        #expect(BeginnerPath.startedJourney(provider: provider, recordsByID: records, isPremium: true)?.isPremium == true)
        #expect(BeginnerPath.startedJourney(provider: provider, recordsByID: records, isPremium: false)?.isPremium != true)
    }

    /// Profile names the Journey Today shows. It took the first unfinished
    /// one, this path, so a regular three steps into Beginnings was told to
    /// "Start a Journey".
    @Test func currentJourneyIsTheOneTodayShows() throws {
        let provider = PuzzleProvider.shared
        let path = try #require(provider.quest(id: BeginnerPath.questID))
        let next = try #require(BeginnerPath.firstUnfinishedJourney(provider: provider, recordsByID: [:]))
        #expect(next.id != BeginnerPath.questID)

        // A new player: the path, which leads Today.
        #expect(BeginnerPath.currentJourney(provider: provider, recordsByID: [:], totalCompleted: 0)?.id == path.id)

        // A regular who never began the path, partway through the next one.
        let stepID = try #require(next.puzzleIDs.first { !path.puzzleIDs.contains($0) })
        let step = PuzzleRecord(puzzleID: stepID)
        step.isCompleted = true
        #expect(BeginnerPath.currentJourney(
            provider: provider, recordsByID: [stepID: step], totalCompleted: 40
        )?.id == next.id)

        // A regular who has begun the path: the path, as Today's lead card.
        let pathStep = PuzzleRecord(puzzleID: try #require(path.puzzleIDs.first))
        pathStep.isCompleted = true
        #expect(BeginnerPath.currentJourney(
            provider: provider, recordsByID: [stepID: step, pathStep.puzzleID: pathStep], totalCompleted: 40
        )?.id == path.id)
    }

    @Test func everyStepStaysFreeOutsideRotationWindow() throws {
        let provider = PuzzleProvider.shared
        let quest = try #require(provider.quest(id: BeginnerPath.questID))
        let access = PuzzleAccess(provider: provider, windowLength: 0)
        for puzzle in provider.puzzles(in: quest) {
            #expect(!access.isInWindow(puzzle))
            #expect(access.canPlay(puzzle, isPremium: false, hasProgress: false))
        }
    }
    @Test func stalledBeginnerGetsTheRelevantVerseBeforePaidHints() throws {
        let provider = PuzzleProvider.shared
        let puzzle = try #require(BeginnerPath.next(provider: provider, recordsByID: [:]))
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let vm = GameViewModel(puzzle: puzzle, learning: true, now: start, prefersVerseHelp: true)
        // The clock only runs on screen; without this every tick is dropped
        // and the nudge never comes (as EngineTests sets it).
        vm.isAttachedToWindow = true
        vm.tick(now: start)
        for second in 1...(vm.earlyNudgeSeconds + 1) {
            vm.tick(now: start.addingTimeInterval(Double(second)))
        }
        #expect(vm.isStallNudgeActive)
        #expect(vm.stallNudgeKind == .readVerse)
        #expect(vm.hintsUsed == 0)
    }

}
