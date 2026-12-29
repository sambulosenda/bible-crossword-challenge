//
//  Bible_Crossword_ChallengeUITests.swift
//  Bible Crossword ChallengeUITests
//
//  Analytics-sequence tests. The event bugs that have shipped all lived in
//  view lifecycles — a rotation rebuilding the game screen, a screen closing
//  before a delayed ask, a pop back re-running a `.task` — which unit tests
//  can't drive. The app (DEBUG) appends each event name to the file named in
//  `UI_ANALYTICS_LOG` (see `AnalyticsRecorder`); each test reads it back.
//
//  Run on an iPhone simulator: rotation is driven with `XCUIDevice`.
//

import XCTest

final class Bible_Crossword_ChallengeUITests: XCTestCase {

    private var logURL: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("analytics-\(UUID().uuidString).log")
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
        try? FileManager.default.removeItem(at: logURL)
    }

    // MARK: - Tests

    /// Rotating mid-puzzle used to rebuild the whole game screen: a false
    /// `puzzle_abandoned` and a second `daily_puzzle_started` each time.
    @MainActor
    func testRotatingMidPuzzleKeepsTheSession() throws {
        let app = launch()
        openTodaysPuzzle(app)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 5))

        let events = loggedEvents()
        XCTAssertEqual(events.count(of: "daily_puzzle_started"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "puzzle_abandoned"), 0, "\(events)")
    }

    /// Swiping home mid-puzzle closes no screen, so it logged nothing: about
    /// half of first-puzzle quitters left no `puzzle_abandoned`. Coming back
    /// is a `puzzle_reattached`, and a later real exit still logs.
    @MainActor
    func testBackgroundingMidPuzzleLogsAnAbandonAndReturningReopensIt() throws {
        let app = launch()
        openTodaysPuzzle(app)

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
        // The process reaches the background before SwiftUI hands the view
        // its `.background` scene phase, which is what logs the abandon:
        // read at once, the log had only the start (2026-11-16).
        var events = loggedEvents(waitingFor: "puzzle_abandoned")
        XCTAssertEqual(events.count(of: "puzzle_abandoned"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "puzzle_reattached"), 0, "\(events)")

        app.activate()
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 10))
        events = loggedEvents()
        XCTAssertEqual(events.count(of: "puzzle_reattached"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "daily_puzzle_started"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "puzzle_abandoned"), 1, "\(events)")

        // A real exit after coming back still logs. The hero's label isn't
        // waited on: an untouched grid reads "Start Puzzle" again.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Q"].waitForNonExistence(timeout: 10))
        events = loggedEvents()
        XCTAssertEqual(events.count(of: "puzzle_abandoned"), 2, "\(events)")
    }

    /// The calendar's impression is once per visit: `.task` runs again on
    /// the pop back from a day's puzzle. A day opened from it is attributed
    /// to the calendar, not the Library.
    @MainActor
    func testPastPuzzlesLogsOncePerVisitAndAttributesItsPuzzles() throws {
        let app = launch()
        let tab = app.tabBars.buttons["Puzzles"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        tab.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Past Puzzles'")).firstMatch
        let today = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today,'")).firstMatch
        tap(row, until: today, in: app)

        today.tap()
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 10), "The keypad never appeared")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(today.waitForExistence(timeout: 10))

        let events = loggedEvents()
        XCTAssertEqual(events.count(of: "past_puzzles_opened"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "daily_puzzle_started", source: "past_puzzles"), 1, "\(events)")
    }

    /// Clue of the Day's impression is once per visit: a rotation must not
    /// log it again, and each easier clue logs once.
    @MainActor
    func testClueOfTheDayLogsOncePerVisit() throws {
        let app = launch(extra: ["-uiShowClueOfDay"])
        let row = app.buttons["clueOfTheDayRow"]
        openMoreGames(in: app, until: row)
        let easier = app.buttons["clueOfTheDayEasier"]
        tap(row, until: easier, in: app)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(easier.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(easier.waitForExistence(timeout: 5))
        easier.tap()
        XCTAssertTrue(app.staticTexts["Clue 2 of 4"].waitForExistence(timeout: 5))

        var events = loggedEvents()
        XCTAssertEqual(events.count(of: "clue_of_day_opened"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "clue_of_day_clue_revealed"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "clue_of_day_finished"), 0, "\(events)")

        // Back a screen, the row carries the progress, and a second visit is
        // a second impression.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("Clue 2 of 4"), row.label)
        tap(row, until: easier, in: app)
        events = loggedEvents()
        XCTAssertEqual(events.count(of: "clue_of_day_opened"), 2, "\(events)")
    }

    /// Piece by Piece's impression is once per visit: a rotation moves the
    /// board and the tray, and must not log it again. A piece put down is
    /// still down after leaving and coming back.
    @MainActor
    func testPieceByPieceLogsOncePerVisitAndKeepsItsPieces() throws {
        let app = launch(extra: ["-uiShowPieceByPiece"])
        let row = app.buttons["pieceByPieceRow"]
        openMoreGames(in: app, until: row)
        let trayPiece = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'in the tray'")).firstMatch
        tap(row, until: trayPiece, in: app)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(trayPiece.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(trayPiece.waitForExistence(timeout: 5))

        // Pick a piece up, then try squares until one takes it: where it
        // fits depends on the day's cut.
        let placed = app.buttons.matching(NSPredicate(format: "label CONTAINS ', at row '")).firstMatch
        trayPiece.tap()
        let squares = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Empty square'"))
        for index in 0..<squares.count where !placed.exists {
            squares.element(boundBy: index).tap()
        }
        XCTAssertTrue(placed.waitForExistence(timeout: 5), "No square took the piece")

        var events = loggedEvents()
        XCTAssertEqual(events.count(of: "piece_by_piece_opened"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "piece_by_piece_finished"), 0, "\(events)")

        // Back a screen, the row carries the progress, and a second visit is
        // a second impression with the piece where it was left.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("1 of "), row.label)
        tap(row, until: placed, in: app)
        events = loggedEvents()
        XCTAssertEqual(events.count(of: "piece_by_piece_opened"), 2, "\(events)")
    }

    /// The solving move logs `piece_by_piece_finished` once, and coming back
    /// to the solved round doesn't log it again. The ending's two doors each
    /// carry the game as their source: the verse into Memory verses and the
    /// day's crossword. A fixed Monday, so there is no decoy in the tray.
    @MainActor
    func testPieceByPieceFinishLogsOnceAndItsDoorsCarryTheSource() throws {
        let app = launch(extra: ["-uiShowPieceByPiece", "-uiPiecesAllButOne", "-uiToday", "2026-11-23"])
        let row = app.buttons["pieceByPieceRow"]
        openMoreGames(in: app, until: row)
        let trayPiece = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'in the tray'")).firstMatch
        tap(row, until: trayPiece, in: app)
        XCTAssertEqual(loggedEvents().count(of: "piece_by_piece_finished"), 0)

        // The last piece: pick it up and try the open squares until it lands.
        let play = app.buttons["pieceByPiecePlay"]
        let squares = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Empty square'"))
        trayPiece.tap()
        for index in 0..<squares.count where !play.exists && squares.element(boundBy: index).exists {
            squares.element(boundBy: index).tap()
        }
        XCTAssertTrue(play.waitForExistence(timeout: 5), "The round never finished\n\(app.debugDescription)")
        var events = loggedEvents()
        XCTAssertEqual(events.count(of: "piece_by_piece_finished"), 1, "\(events)")

        // The verse goes on the shelf in place, and says so.
        let learn = app.buttons["pieceByPieceMemory"]
        XCTAssertTrue(learn.waitForExistence(timeout: 5), "No Learn it by heart link")
        learn.tap()
        XCTAssertTrue(learn.waitForNonExistence(timeout: 5), "The link stayed after the verse was added")
        events = loggedEvents()
        XCTAssertEqual(events.count(of: "memory_verse_added", source: "piece_by_piece"), 1, "\(events)")

        // Out and back in: solved stays solved, and is not finished twice.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("Solved in"), row.label)
        tap(row, until: play, in: app)
        events = loggedEvents()
        XCTAssertEqual(events.count(of: "piece_by_piece_opened"), 2, "\(events)")
        XCTAssertEqual(events.count(of: "piece_by_piece_finished"), 1, "\(events)")

        // On to the grid, as this game's start.
        tap(play, until: app.buttons["Q"], in: app)
        events = loggedEvents()
        XCTAssertEqual(events.count(of: "daily_puzzle_started", source: "piece_by_piece"), 1, "\(events)")
    }

    /// The return-day reminder sheet waits 1.5s for the celebration. Closing
    /// the results screen first used to log `reminder_ask_shown` for a sheet
    /// that never appeared.
    @MainActor
    func testClosingResultsBeforeTheReminderSheetLogsNoImpression() throws {
        // A 20s delay, so the close below always lands inside it.
        let app = launch(extra: ["-uiAutoSolve", "-uiForceReminderPrompt", "-uiAskDelay", "20"])
        openTodaysPuzzle(app)

        let close = app.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        // Let a cancelled ask finish unwinding before reading the log.
        sleep(2)

        let events = loggedEvents()
        XCTAssertEqual(events.count(of: "reminder_ask_shown", source: "prompt"), 0, "\(events)")
    }

    /// The scorecard's invite row: its impression is the denominator of the
    /// invite's tap rate, so it logs once, when the row is on screen, and its
    /// ✕ takes the row away without a second impression.
    @MainActor
    func testInviteAskLogsOnceWhenSeenAndDismisses() throws {
        let app = launch(extra: ["-uiAutoSolve", "-uiForceInviteAsk", "-uiNoReview"])
        openTodaysPuzzle(app)

        let send = app.buttons["inviteAskSend"]
        XCTAssertTrue(send.waitForExistence(timeout: 10), "No invite row on the scorecard")
        let seen = NSPredicate { _, _ in self.loggedEvents().count(of: "invite_ask_shown") == 1 }
        expectation(for: seen, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
        app.swipeUp()
        app.swipeDown()
        XCTAssertEqual(loggedEvents().count(of: "invite_ask_shown"), 1)

        app.buttons["inviteAskDismiss"].tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 5), "The row stayed after its close button")
        let events = loggedEvents(waitingFor: "invite_ask_dismissed")
        XCTAssertEqual(events.count(of: "invite_ask_dismissed"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "invite_ask_shown"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "challenge_tapped"), 0, "\(events)")
    }

    /// The row's button goes straight to the share sheet: the tap is logged
    /// with its source, and no name prompt stands in front of a first send.
    @MainActor
    func testInviteAskTapOpensTheShareWithoutANamePrompt() throws {
        let app = launch(extra: ["-uiAutoSolve", "-uiForceInviteAsk", "-uiNoReview"])
        openTodaysPuzzle(app)

        let send = app.buttons["inviteAskSend"]
        XCTAssertTrue(send.waitForExistence(timeout: 10), "No invite row on the scorecard")
        send.tap()
        let events = loggedEvents(waitingFor: "challenge_tapped")
        XCTAssertEqual(events.count(of: "challenge_tapped", source: "invite_row"), 1, "\(events)")
        XCTAssertFalse(app.alerts["What should we call you?"].waitForExistence(timeout: 2))
    }

    /// The family board row under the verse: its impression is the
    /// denominator of the row's tap rate, so it logs once, when the row has
    /// been scrolled to, and the tap logs before the name prompt a first
    /// board asks for.
    @MainActor
    func testFamilyBoardOfferLogsOnceWhenSeenAndTaps() throws {
        let app = launch(extra: ["-uiAutoSolve", "-uiForceBoardOffer", "-uiNoReview"])
        openTodaysPuzzle(app)

        let offer = app.buttons["familyBoardOffer"]
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 15), "No completion screen")
        // Hittable isn't seen: at rest the row can sit under the bottom bar,
        // where XCUITest calls it hittable (no button over its middle) but
        // the page rightly doesn't count it. The page's end brings
        // everything under the verse clear of the bar.
        app.swipeUp()
        XCTAssertTrue(offer.exists && offer.isHittable, "No family board row\n\(app.debugDescription)")
        var events = loggedEvents(waitingFor: "family_board_offer_shown")
        XCTAssertEqual(events.count(of: "family_board_offer_shown"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "family_board_offer_tapped"), 0, "\(events)")

        offer.tap()
        XCTAssertTrue(app.alerts["What should we call you?"].waitForExistence(timeout: 5))
        events = loggedEvents(waitingFor: "family_board_offer_tapped")
        XCTAssertEqual(events.count(of: "family_board_offer_tapped"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "family_board_offer_shown"), 1, "\(events)")
    }

    /// Profile's "Books explored" number opens the map of books it counts,
    /// and the open is logged once with its source.
    @MainActor
    func testProfileBooksExploredOpensTheMap() throws {
        let app = launch(extra: ["-uiSeedShowcase", "-uiNoReview"])
        let profileTab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 20))
        profileTab.tap()
        let books = app.buttons["profileBooksExplored"]
        XCTAssertTrue(books.waitForExistence(timeout: 10), app.debugDescription)
        books.tap()
        XCTAssertTrue(app.navigationBars["Books explored"].waitForExistence(timeout: 10))
        let events = loggedEvents(waitingFor: "journey_opened")
        XCTAssertEqual(events.count(of: "journey_opened", source: "profile"), 1, "\(events)")
    }

    /// The button on the same card goes on to the next book, not to the map.
    @MainActor
    func testProfileNextBookOpensThatBook() throws {
        let app = launch(extra: ["-uiSeedShowcase", "-uiNoReview"])
        let profileTab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 20))
        profileTab.tap()
        let next = app.buttons["profileNextBook"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), app.debugDescription)
        let book = next.label.replacingOccurrences(of: "Explore ", with: "")
        next.tap()
        XCTAssertTrue(app.navigationBars[book].waitForExistence(timeout: 10), app.debugDescription)
    }

    /// The link over the memory verse opens every verse. Once one is being
    /// learned, the card goes straight to practice, so this is Profile's way
    /// there; before then the card itself opens the list. The verse arrives as
    /// a launch argument, read as `UserDefaults` data.
    @MainActor
    func testProfileVersesLearnedOpensTheList() throws {
        let verse = #"[{"referenceKey":"psalm 23:1","reference":"Psalm 23:1","verseText":"The LORD is my shepherd; I shall not want.","level":2,"timesCompleted":1,"startedAt":0}]"#
        let hex = verse.utf8.map { String(format: "%02x", $0) }.joined()
        let app = launch(extra: ["-uiSeedShowcase", "-uiNoReview", "-memoryVerses.v1", "<\(hex)>"])
        let profileTab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 20))
        profileTab.tap()
        let verses = app.buttons["profileVersesLearned"]
        XCTAssertTrue(verses.waitForExistence(timeout: 10), app.debugDescription)
        verses.tap()
        XCTAssertTrue(app.navigationBars["Memory Verses"].waitForExistence(timeout: 10))
        let events = loggedEvents(waitingFor: "memory_list_opened")
        XCTAssertEqual(events.count(of: "memory_list_opened", source: "profile_stat"), 1, "\(events)")
    }

    /// A new player's Profile opens the small first puzzle Today leads with,
    /// not the full-size daily.
    @MainActor
    func testProfileOpensTheSameFirstPuzzleAsToday() throws {
        let app = launch(extra: ["-uiFree", "-uiNoReview"])
        XCTAssertTrue(app.buttons["beginnerPathPlay"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Profile"].tap()
        let play = app.buttons["profileFirstPuzzle"]
        XCTAssertTrue(play.waitForExistence(timeout: 10), app.debugDescription)
        play.tap()
        XCTAssertTrue(app.staticTexts["Good News at Night"].waitForExistence(timeout: 10), app.debugDescription)
    }

    /// "Your Bible" left Today for Profile on 2026-12-22, and this row is now
    /// the only door to reading plans and Bible search.
    @MainActor
    func testProfileOpensTheBible() throws {
        let app = launch(extra: ["-uiSeedShowcase", "-uiNoReview"])
        let profileTab = app.tabBars.buttons["Profile"]
        XCTAssertTrue(profileTab.waitForExistence(timeout: 20))
        profileTab.tap()
        let bible = app.buttons["profileBible"]
        XCTAssertTrue(bible.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<4 where !bible.isHittable { app.swipeUp() }
        bible.tap()
        XCTAssertTrue(app.navigationBars["Bible"].waitForExistence(timeout: 10), app.debugDescription)
    }

    /// `pack_opened` is the denominator of pack conversion. It used to fire
    /// again on every pop back from a puzzle, so one visit counted twice.
    @MainActor
    func testPackOpenLogsOncePerVisit() throws {
        let app = launch()
        let packsTab = app.tabBars.buttons["Puzzles"]
        XCTAssertTrue(packsTab.waitForExistence(timeout: 20))
        packsTab.tap()

        // First Steps sits on the Old Testament shelf, below the fold, and
        // the tab's shelves are lazy: the cover isn't in the tree until it's
        // scrolled to.
        let pack = app.buttons.matching(NSPredicate(format: "label CONTAINS 'First Steps'")).firstMatch
        for _ in 0..<6 where !(pack.exists && pack.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(pack.waitForExistence(timeout: 10))
        pack.tap()

        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start' OR label BEGINSWITH 'Continue'")).firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.tap()
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 10), "The keypad never appeared")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(play.waitForExistence(timeout: 10), "Didn't return to the pack")

        let events = loggedEvents()
        XCTAssertEqual(events.count(of: "pack_opened"), 1, "\(events)")
    }

    /// Skipping the clue opens the first puzzle with nothing in between, and
    /// the start logs under the hand-off's own source. Leaving it unsolved
    /// brings the Premium page once, over Today, and no reminder ask.
    @MainActor
    func testLeavingTheFirstPuzzleUnsolvedShowsTheOfferOnce() throws {
        let app = launch(onboarded: false)

        let skip = app.buttons["Skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 20), "Onboarding's solve page never appeared")
        skip.tap()

        let back = app.navigationBars.buttons.matching(
            NSPredicate(format: "label IN {'Today', 'Back'}")
        ).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10), "The first puzzle never appeared")
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 10))
        // The title card over the push clears by itself.
        let intro = app.descendants(matching: .any)["firstPuzzleIntro"]
        XCTAssertTrue(intro.waitForNonExistence(timeout: 5), "The title card stayed up")
        var events = loggedEvents()
        XCTAssertEqual(events.count(of: "daily_puzzle_started", source: "onboarding_handoff"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "onboarding_completed"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "paywall_opened"), 0, "Asked before the puzzle: \(events)")

        back.tap()
        let close = app.buttons["Close and keep playing free"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "The offer never appeared\n\(app.debugDescription)")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))

        // Back into a puzzle and out again: not owed any more.
        let start = app.buttons["beginnerPathPlay"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 10))
        back.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertFalse(close.waitForExistence(timeout: 3), "The offer came back")

        events = loggedEvents()
        XCTAssertEqual(events.count(of: "paywall_opened", source: "onboarding"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "paywall_dismissed", source: "onboarding"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "reminder_ask_shown"), 0, "\(events)")
    }

    /// The whole first run: a wrong guess is helped, the given letter typed
    /// again isn't a second wrong guess, the button opens the first puzzle,
    /// and its results lead to the reminder, the offer, then Today.
    @MainActor
    func testFirstPuzzleSolvedLeadsToTheReminderThenTheOffer() throws {
        let app = launch(onboarded: false, extra: ["-uiAutoSolve"])
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 20), "Onboarding's solve page never appeared")
        app.buttons["Q"].tap()
        app.buttons["Z"].tap()
        // The R is given: typing it again is ignored, and K solves it.
        app.buttons["R"].tap()
        app.buttons["K"].tap()

        let play = app.buttons["Play your first puzzle"]
        XCTAssertTrue(play.waitForExistence(timeout: 10), "One letter didn't finish the helped clue")
        play.tap()

        let next = app.buttons["completionContinue"]
        XCTAssertTrue(next.waitForExistence(timeout: 20), "No results for the first puzzle\n\(app.debugDescription)")
        var events = loggedEvents()
        XCTAssertEqual(events.count(of: "daily_puzzle_started", source: "onboarding_handoff"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "reminder_ask_shown"), 0, "Asked over the celebration: \(events)")
        XCTAssertEqual(events.count(of: "paywall_opened"), 0, "\(events)")
        next.tap()

        let morning = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Morning'")).firstMatch
        XCTAssertTrue(morning.waitForExistence(timeout: 10), "The reminder page never appeared")
        morning.tap()
        XCTAssertTrue(morning.isSelected)
        let time = morning.label.replacingOccurrences(of: "Morning, ", with: "")
        XCTAssertTrue(app.buttons["Remind me at \(time)"].waitForExistence(timeout: 5), "\(app.debugDescription)")
        app.buttons["Not now"].tap()

        let close = app.buttons["Close and keep playing free"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "The offer page never appeared")
        close.tap()
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 10), "Didn't land on Today")
        XCTAssertFalse(close.waitForExistence(timeout: 3), "The offer came back over Today")

        events = loggedEvents()
        XCTAssertEqual(events.count(of: "onboarding_first_solve"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "reminder_ask_shown"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "reminder_ask_shown", source: "onboarding"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "paywall_opened", source: "onboarding"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "paywall_dismissed", source: "onboarding"), 1, "\(events)")
    }

    /// A player who closed the app before the asks meets the offer on the
    /// next launch, once.
    @MainActor
    func testOfferStillOwedAtLaunchShowsOnce() throws {
        let app = launch(extra: ["-firstRunAsksPending", "YES"])
        let close = app.buttons["Close and keep playing free"]
        XCTAssertTrue(close.waitForExistence(timeout: 20), "The offer never appeared at launch")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
        XCTAssertFalse(close.waitForExistence(timeout: 3), "The offer came back")
        let events = loggedEvents()
        XCTAssertEqual(events.count(of: "paywall_opened", source: "onboarding"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "reminder_ask_shown"), 0, "\(events)")
    }

    @MainActor
    func testBeginnerPathCompletesSevenStepsAndLeavesToday() throws {
        let app = launch(extra: ["-uiAutoSolve"])
        let start = app.buttons["beginnerPathPlay"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        for step in 1...7 {
            let close = app.buttons["Close"]
            XCTAssertTrue(close.waitForExistence(timeout: 15), "No completion for step \(step)")
            if step < 7 {
                let next = app.buttons["completionNextPuzzle"]
                XCTAssertTrue(next.waitForExistence(timeout: 10))
                next.tap()
                // Wait for the next solve event, not a stale completion button.
                let expected = step + 1
                let predicate = NSPredicate { _, _ in
                    self.loggedEvents().count(of: "quest_step_completed") >= expected
                }
                expectation(for: predicate, evaluatedWith: nil)
                waitForExpectations(timeout: 20)
            } else {
                XCTAssertFalse(app.buttons["completionNextPuzzle"].exists)
                close.tap()
            }
        }
        XCTAssertFalse(app.buttons["beginnerPathPlay"].exists)
        let events = loggedEvents()
        XCTAssertEqual(events.count(of: "quest_step_completed"), 7)
        XCTAssertEqual(events.count(of: "quest_completed"), 1)
        XCTAssertEqual(events.count(of: "completion_chain_tapped"), 6)
    }

    @MainActor
    func testBeginnerPathCanBeLeftAndResumedWithoutCompletingAStep() throws {
        let app = launch()
        let start = app.buttons["beginnerPathPlay"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 10))
        app.buttons["Q"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(start.label.contains("Continue"))
        start.tap()
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertEqual(loggedEvents().count(of: "daily_puzzle_started"), 2)
        XCTAssertEqual(loggedEvents().count(of: "quest_step_completed"), 0)
    }

    /// The Journey's own page agrees with Today: a puzzle left half done says
    /// Continue there too, and the page is counted as opened once however
    /// often the player comes back to it.
    @MainActor
    func testJourneyPageRemembersAPuzzleLeftHalfDone() throws {
        let app = launch()
        let tab = app.tabBars.buttons["Puzzles"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        tab.tap()
        let cover = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Your First Seven")).firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 10))
        let play = app.buttons["journeyPlay"]
        tap(cover, until: play, in: app)
        XCTAssertEqual(play.label, "Start")
        XCTAssertFalse(app.buttons["Print Journey"].exists)
        tap(play, until: app.buttons["Q"], in: app)
        app.buttons["Q"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        let resumed = NSPredicate(format: "label == %@", "Continue")
        expectation(for: resumed, evaluatedWith: play)
        waitForExpectations(timeout: 5)
        XCTAssertEqual(loggedEvents().count(of: "quest_opened"), 1)
        XCTAssertEqual(loggedEvents().count(of: "quest_step_completed"), 0)
    }

    /// Finishing Your First Seven offers the next Premium Journey under the
    /// finished card. The impression logs once, only once the row is on
    /// screen, and survives scrolling away and back without a second count.
    @MainActor
    func testGraduationOfferLogsOnceWhenSeen() throws {
        let app = launch(extra: ["-uiFree", "-uiSeedJourney", "first-week", "6", "-uiAutoSolve", "-uiNoReview"])
        let start = app.buttons["beginnerPathPlay"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        tap(start, until: app.buttons["Close"], in: app)
        let offer = app.buttons["graduationOffer"]
        XCTAssertTrue(offer.waitForExistence(timeout: 10), "No graduation offer on the last step")
        // Clear of the pinned bar, not just hittable: half under it the row can
        // be tapped but isn't seen, and rightly logs nothing.
        let barTop = app.buttons["Challenge a Friend"].frame.minY
        XCTAssertGreaterThan(barTop, 0)
        for _ in 0..<3 where offer.frame.maxY > barTop { app.swipeUp() }
        let seen = NSPredicate { _, _ in
            self.loggedEvents().count(of: "upsell_shown", source: "path_graduation") == 1
        }
        expectation(for: seen, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
        app.swipeDown()
        app.swipeUp()
        XCTAssertEqual(loggedEvents().count(of: "upsell_shown", source: "path_graduation"), 1)
        offer.tap()
        let opened = NSPredicate { _, _ in
            self.loggedEvents().count(of: "paywall_opened", source: "path_graduation") == 1
        }
        expectation(for: opened, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
    }

    /// The named next puzzle under the verse: its impression logs once, when
    /// the card is on screen, and its tap opens the paywall under its own
    /// label. Both survive the paywall coming and going.
    @MainActor
    func testCompletionOfferLogsOnceWhenSeenAndOpensThePaywall() throws {
        let app = launch(extra: ["-uiFree", "-uiAutoSolve", "-uiForceCompletionOffer", "-uiNoReview"])
        openTodaysPuzzle(app)

        let offer = app.buttons["completionOffer"]
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 15), "No completion screen")
        app.swipeUp()
        XCTAssertTrue(offer.waitForExistence(timeout: 5), "No next-puzzle offer\n\(app.debugDescription)")
        var events = loggedEvents(waitingFor: "upsell_shown")
        XCTAssertEqual(events.count(of: "upsell_shown", source: "completion_offer"), 1, "\(events)")

        // "Next puzzle, Green Pastures, The Shepherd's Psalm, …" → the title.
        let title = offer.label.components(separatedBy: ", ")[1]
        offer.tap()
        let opened = NSPredicate { _, _ in
            self.loggedEvents().count(of: "paywall_opened", source: "completion_offer") == 1
        }
        expectation(for: opened, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
        // The paywall shows the puzzle it was opened for.
        let named = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ AND NOT label BEGINSWITH 'Next puzzle'", title)
        ).firstMatch
        XCTAssertTrue(named.waitForExistence(timeout: 5), "\(title) isn't on the paywall")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(offer.waitForExistence(timeout: 10))
        app.swipeDown()
        app.swipeUp()
        events = loggedEvents()
        XCTAssertEqual(events.count(of: "upsell_shown", source: "completion_offer"), 1, "\(events)")
    }

    /// Once the day's puzzles are solved, the hero points at the next Journey
    /// instead of Play again, and Keep going doesn't list that Journey twice.
    @MainActor
    func testSolvedHeroOffersTheNextJourney() throws {
        let app = launch(extra: ["-uiSeedShowcase", "-uiAutoSolve", "-uiNoReview"])
        for _ in 0..<2 {
            // Auto-solve finishes on open, so no keypad to wait for.
            let hero = app.buttons["Start Puzzle"]
            XCTAssertTrue(hero.waitForExistence(timeout: 20))
            let close = app.buttons["Close"]
            tap(hero, until: close, in: app)
            close.tap()
        }
        let next = app.buttons["heroNextJourney"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["Play again"].exists)
        let journey = next.label.replacingOccurrences(of: "Next: ", with: "")
        let shelfRows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Journey. \(journey)"))
        XCTAssertEqual(shelfRows.count, 0, "Keep going repeats the hero's Journey")
    }

    /// The zoom out of Today's card brings a pull-down that closes the
    /// puzzle. A thumb sliding down the board mustn't: it ended the session
    /// and logged an abandon. The back button still leaves, once.
    @MainActor
    func testSwipingDownTheBoardKeepsThePuzzleOpen() throws {
        let app = launch(extra: ["-uiSeedShowcase", "-uiSeedNothingToday", "-uiFree", "-uiNoReview"])
        let hero = app.buttons["Start Puzzle"]
        XCTAssertTrue(hero.waitForExistence(timeout: 20))
        hero.tap()
        XCTAssertTrue(hero.waitForNonExistence(timeout: 10), "The puzzle never opened")
        for start in [0.3, 0.7] {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
                .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        }
        XCTAssertFalse(app.tabBars.firstMatch.waitForExistence(timeout: 2), "A swipe down closed the puzzle")
        XCTAssertEqual(loggedEvents().count(of: "puzzle_abandoned"), 0)

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10))
        let events = loggedEvents(waitingFor: "puzzle_abandoned")
        XCTAssertEqual(events.count(of: "puzzle_abandoned"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "daily_puzzle_started"), 1, "\(events)")
    }

    /// The Daily hands on to the Mini while it waits, and the Mini, last of
    /// the two, to nothing: the bar is the invite again.
    @MainActor
    func testDailyResultsOfferTheMini() throws {
        let app = launch(extra: ["-uiSeedShowcase", "-uiSeedNothingToday", "-uiAutoSolve", "-uiNoReview"])
        let hero = app.buttons["Start Puzzle"]
        XCTAssertTrue(hero.waitForExistence(timeout: 20))
        let next = app.buttons["completionNextPuzzle"]
        tap(hero, until: next, in: app)
        XCTAssertEqual(next.label, "Play the Mini")
        next.tap()
        XCTAssertTrue(next.waitForNonExistence(timeout: 10), "The Daily's results stayed up")
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 15), "The Mini never opened")
        XCTAssertFalse(app.buttons["completionNextPuzzle"].exists, "The Mini hands on to a solved Daily")
        let events = loggedEvents()
        XCTAssertEqual(events.count(of: "completion_chain_tapped"), 1, "\(events)")
    }

    /// The extra games are one row on Today, and open on a page of their own.
    @MainActor
    func testExtraGamesOpenOnTheirOwnPage() throws {
        let app = launch(extra: ["-uiSeedShowcase", "-uiSeedNothingToday", "-uiFree", "-uiNoReview"])
        let more = app.buttons["moreGamesRow"]
        XCTAssertTrue(more.waitForExistence(timeout: 20), app.debugDescription)
        let clue = app.buttons["clueOfTheDayRow"]
        XCTAssertFalse(clue.exists, "Clue of the Day on Today")
        XCTAssertFalse(dayProgress(in: app).exists, "Progress at nothing done")
        openMoreGames(in: app, until: clue)
        XCTAssertTrue(app.buttons["pieceByPieceRow"].exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Weekly puzzle'")).firstMatch.exists)

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        XCTAssertFalse(clue.exists)
    }

    /// The memory verse waits for a solve: its verse comes from one, so before it
    /// a regular's Today is the puzzles, and nothing logs as shown.
    @MainActor
    func testMemoryVerseWaitsForTodaysFirstSolve() throws {
        let app = launch(extra: ["-uiSeedShowcase", "-uiSeedNothingToday", "-uiNoReview"])
        let packs = app.staticTexts["Packs"]
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 20))
        // Down past where the card would sit, so its absence means something.
        for _ in 0..<6 where !(packs.exists && packs.isHittable) {
            XCTAssertFalse(app.buttons["ritualReview"].exists, "Memory verse before a solve")
            app.swipeUp()
        }
        XCTAssertTrue(packs.exists, app.debugDescription)
        XCTAssertFalse(app.buttons["ritualReview"].exists, "Memory verse before a solve")
        XCTAssertEqual(loggedEvents().count(of: "daily_ritual_shown"), 0)
    }

    /// The day's memory verse on Today is one row. The impression logs once
    /// however often Today reappears (here: after a pushed memory grid), and
    /// practicing the verse completes it, once.
    @MainActor
    func testMemoryVerseRowLogsOnceAndSaysDone() throws {
        // The showcase seeds a solve dated today (daily-001, Isaiah 11:6), so
        // its verse is waiting.
        let app = launch(extra: ["-uiSeedShowcase", "-uiAutoSolve", "-uiNoReview"])
        let row = app.buttons["ritualReview"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(row.label.hasPrefix("Learn Isaiah 11:6 by heart"), row.label)
        // Clear of the tab bar, where hittable isn't seen.
        let bar = app.tabBars.firstMatch
        for _ in 0..<4 where !row.isHittable || row.frame.maxY > bar.frame.minY {
            app.swipeUp(velocity: .slow)
        }
        let seen = NSPredicate { _, _ in self.loggedEvents().count(of: "daily_ritual_shown") == 1 }
        expectation(for: seen, evaluatedWith: nil)
        waitForExpectations(timeout: 10)

        // The verse's first grid. Auto-solve finishes it; the completion
        // sheet's Done pops back to Today.
        row.tap()
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15), "No completion sheet\n\(app.debugDescription)")
        done.tap()
        let ticked = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'Memory verse practiced. Done for today'")
        ).firstMatch
        XCTAssertTrue(ticked.waitForExistence(timeout: 10), "The row never said done\n\(app.debugDescription)")

        let completed = NSPredicate { _, _ in self.loggedEvents().count(of: "daily_ritual_completed") == 1 }
        expectation(for: completed, evaluatedWith: nil)
        waitForExpectations(timeout: 10)

        let events = loggedEvents()
        XCTAssertEqual(events.count(of: "daily_ritual_shown"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "daily_ritual_beat_tapped"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "memory_verse_added", source: "daily_ritual"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "memory_verse_started", source: "daily_ritual"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "memory_verse_completed", source: "daily_ritual"), 1, "\(events)")
    }

    /// Solving leaves Today calm: a solved Daily's row goes, and the extra
    /// games stay behind their one row, after the first solve and after both.
    @MainActor
    func testTodayStaysCalmAfterSolving() throws {
        let app = launch(extra: [
            "-uiSeedShowcase", "-uiSeedNothingToday", "-uiAutoSolve", "-uiFree", "-uiNoReview",
        ])
        let more = app.buttons["moreGamesRow"]
        let clue = app.buttons["clueOfTheDayRow"]
        let close = app.buttons["Close"]
        let hero = app.buttons["Start Puzzle"]
        XCTAssertTrue(hero.waitForExistence(timeout: 20))
        tap(hero, until: close, in: app)
        close.tap()

        XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(clue.exists, "The extra games opened on Today")
        let solved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Daily puzzle.'"))
        XCTAssertEqual(solved.count, 0, "The solved Daily still has a row")
        XCTAssertTrue(dayProgress(in: app).label.hasSuffix("Daily and Mini: 1 of 2 done today."), app.debugDescription)

        tap(hero, until: close, in: app)
        close.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(clue.exists, "The extra games opened on Today after both")
    }

    /// Today's Premium row logs its impression once, only once it's scrolled
    /// into view — not on layout at the foot of the page — and not again on
    /// scrolling away and back or on returning to the tab.
    @MainActor
    func testTodayPremiumRowLogsOnceWhenSeen() throws {
        let app = launch(extra: ["-uiFree"])
        let row = app.buttons["upgradeRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), "No Premium row on Today")
        XCTAssertEqual(loggedEvents().count(of: "upsell_shown", source: "home_card"), 0,
                       "Logged before the row was scrolled to")
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        let seen = NSPredicate { _, _ in
            self.loggedEvents().count(of: "upsell_shown", source: "home_card") == 1
        }
        expectation(for: seen, evaluatedWith: nil)
        waitForExpectations(timeout: 10)

        // Away and back: a scroll, then a tab switch, which re-runs Today's
        // onAppear the way a pop back does.
        app.swipeDown()
        app.swipeDown()
        app.tabBars.buttons["Puzzles"].tap()
        app.tabBars.buttons["Today"].tap()
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable)
        XCTAssertEqual(loggedEvents().count(of: "upsell_shown", source: "home_card"), 1, "\(loggedEvents())")

        row.tap()
        let opened = NSPredicate { _, _ in
            self.loggedEvents().count(of: "paywall_opened", source: "home_card") == 1
        }
        expectation(for: opened, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
    }

    /// A new player past their free Dailies (`DailyLimit`): the Mini leads,
    /// the Daily is a locked row whose impression logs once, and it opens the
    /// paywall under its own source.
    @MainActor
    func testLockedDailyLogsOnceAndSellsAsDailyLimit() throws {
        let app = launch(extra: ["-uiSeedShowcase", "-uiFree", "-uiNoReview", "-uiDailyLimit"])
        let row = app.buttons["dailyLimitRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), "The Daily isn't locked\n\(app.debugDescription)")
        let seen = NSPredicate { _, _ in
            self.loggedEvents().count(of: "upsell_shown", source: "daily_limit") == 1
        }
        expectation(for: seen, evaluatedWith: nil)
        waitForExpectations(timeout: 10)

        app.tabBars.buttons["Puzzles"].tap()
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertEqual(loggedEvents().count(of: "upsell_shown", source: "daily_limit"), 1, "\(loggedEvents())")

        row.tap()
        let opened = NSPredicate { _, _ in
            self.loggedEvents().count(of: "paywall_opened", source: "daily_limit") == 1
        }
        expectation(for: opened, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(loggedEvents().count(of: "daily_limit_reached"), 0, "Only the seventh solve logs that")
    }

    /// The last free Daily: the results say so, `daily_limit_reached` logs
    /// once, and Today offers no locked Daily for one already solved. The
    /// seeded player has solved nine that count.
    @MainActor
    func testTheLastFreeDailySaysSoAndLogsOnce() throws {
        let app = launch(extra: [
            "-uiSeedShowcase", "-uiFree", "-uiNoReview", "-uiAutoSolve",
            "-uiDailyLimit", "-uiFreeDailies", "10",
        ])
        openTodaysPuzzle(app)
        let close = app.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["That was your last free Daily"].waitForExistence(timeout: 5),
                      "The results don't say it was the last\n\(app.debugDescription)")
        XCTAssertEqual(loggedEvents().count(of: "daily_limit_reached"), 1, "\(loggedEvents())")
        close.tap()
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["dailyLimitRow"].exists)
        XCTAssertFalse(app.buttons["dailyLimitOffer"].exists)
    }

    /// Today's "New This Week" row (2026-11-29) logs its impression once a
    /// set, only once it's on screen, and not again on a return to the tab;
    /// the set's offer opens the paywall as `weekly_drop`, not `pack_locked`.
    @MainActor
    func testWeeklySetRowLogsOnceAndSellsAsWeeklyDrop() throws {
        // The first set opens on Wednesday 2027-01-06. `-uiShowPieceByPiece`
        // shows the day's games card a clean-slate player wouldn't get yet.
        let app = launch(extra: [
            "-uiFree", "-uiShowPieceByPiece",
            "-uiToday", "2027-01-06", "-uiSeasonDate", "2027-01-06",
        ])
        let row = app.buttons["weeklySetRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), "No weekly row on Today")
        // Hittable isn't seen: the row can rest half under the tab bar, where
        // the page rightly doesn't count it.
        let bar = app.tabBars.firstMatch
        for _ in 0..<8 where !row.isHittable || row.frame.maxY > bar.frame.minY {
            app.swipeUp(velocity: .slow)
        }
        let seen = NSPredicate { _, _ in
            self.loggedEvents().count(of: "upsell_shown", source: "weekly_drop") == 1
        }
        expectation(for: seen, evaluatedWith: nil)
        waitForExpectations(timeout: 10)

        app.swipeDown()
        app.tabBars.buttons["Puzzles"].tap()
        app.tabBars.buttons["Today"].tap()
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable)
        XCTAssertEqual(loggedEvents().count(of: "upsell_shown", source: "weekly_drop"), 1, "\(loggedEvents())")

        row.tap()
        let offer = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Try ' OR label == 'See plans'")
        ).firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 10), "No offer on the set's page")
        offer.tap()
        let opened = NSPredicate { _, _ in
            self.loggedEvents().count(of: "paywall_opened", source: "weekly_drop") == 1
        }
        expectation(for: opened, evaluatedWith: nil)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(loggedEvents().count(of: "pack_opened", source: "weekly"), 1, "\(loggedEvents())")
    }

    /// With `premium-row-up` on, the row leads the column, above Packs,
    /// and keeps its source.
    @MainActor
    func testPromotedPremiumRowLeadsTheColumn() throws {
        let app = launch(extra: ["-uiFree", "-uiForcePremiumRowUp"])
        let row = app.buttons["upgradeRow"]
        let packs = app.staticTexts["Packs"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), "No Premium row on Today")
        XCTAssertTrue(packs.waitForExistence(timeout: 10))
        XCTAssertLessThan(row.frame.minY, packs.frame.minY, "The row didn't move up")
        XCTAssertEqual(app.buttons.matching(identifier: "upgradeRow").count, 1, "The row shows twice")
    }

    /// A process suspended across a missed day used to come back without the
    /// streak pass, so the next solve reset the streak to 1 and the freeze
    /// went unspent. The resume pass spends it, once: a second return to the
    /// foreground finds the streak current and spends nothing.
    @MainActor
    func testResumingAfterAMissedDaySpendsTheFreezeOnce() throws {
        let app = launch(extra: ["-uiSeedMissedDayOnResume"])
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 20))
        XCTAssertEqual(loggedEvents().count(of: "streak_freeze_used"), 0)

        for _ in 0..<2 {
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
            app.activate()
            XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 10))
        }
        let events = loggedEvents(waitingFor: "streak_freeze_used")
        XCTAssertEqual(events.count(of: "streak_freeze_used"), 1, "\(events)")
        XCTAssertEqual(events.count(of: "streak_broken"), 0, "\(events)")
    }

    // MARK: - Helpers

    @MainActor
    private func launch(onboarded: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // Straight to the tabs: the `hasOnboarded` default, via the
        // argument domain `@AppStorage` reads. `onboarded: false` runs the
        // first-launch flow instead, and passes nothing: an argument would
        // outrank the write that ends onboarding, and it would never end.
        // `-uiCleanSlate`: in-memory store and no saved settings, so tests
        // can't see each other's solves.
        app.launchArguments = ["-uiCleanSlate"] + (onboarded ? ["-hasOnboarded", "YES"] : []) + extra
        app.launchEnvironment["UI_ANALYTICS_LOG"] = logURL.path
        app.launch()
        return app
    }

    /// The lead card's spoken words, once they count the day's two puzzles.
    @MainActor
    private func dayProgress(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'done today.'")).firstMatch
    }

    /// Today's one row for the extra games, then the page behind it.
    @MainActor
    private func openMoreGames(in app: XCUIApplication, until row: XCUIElement) {
        let more = app.buttons["moreGamesRow"]
        XCTAssertTrue(more.waitForExistence(timeout: 20), "No row for the extra games\n\(app.debugDescription)")
        tap(more, until: row, in: app)
    }

    /// Taps until `target` shows. `-uiCleanSlate` skips Game Center sign-in,
    /// but a sheet from a non-test launch could still be up; clear it first.
    @MainActor
    private func tap(_ button: XCUIElement, until target: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<3 {
            let gameCenter = app.buttons["UIA.GameCenter.SignIn.cancelButton"]
            if gameCenter.exists { gameCenter.tap() }
            if button.exists { button.tap() }
            if target.waitForExistence(timeout: 10) { return }
        }
        XCTFail("\(target) never appeared\n\(app.debugDescription)", file: #filePath, line: #line)
    }

    /// Starts (or continues) the hero puzzle on Today and waits for the keypad.
    @MainActor
    private func openTodaysPuzzle(_ app: XCUIApplication) {
        let hero = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Start Puzzle' OR label BEGINSWITH 'Continue'")
        ).firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 20), "Today's hero button never appeared")
        hero.tap()
        XCTAssertTrue(app.buttons["Q"].waitForExistence(timeout: 10), "The keypad never appeared")
    }

    private func loggedEvents() -> [String] {
        let text = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    /// The log once `name` is in it, or as it stands after `timeout`: for an
    /// event the app logs on its own time rather than in step with the UI.
    private func loggedEvents(waitingFor name: String, timeout: TimeInterval = 5) -> [String] {
        let deadline = Date().addingTimeInterval(timeout)
        var events = loggedEvents()
        while events.count(of: name) == 0, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            events = loggedEvents()
        }
        return events
    }
}

/// Lines are `name` or `name:source` — see `AnalyticsRecorder`.
private extension Array where Element == String {
    func count(of name: String) -> Int {
        count { $0 == name || $0.hasPrefix(name + ":") }
    }

    func count(of name: String, source: String) -> Int {
        count { $0 == "\(name):\(source)" }
    }
}
