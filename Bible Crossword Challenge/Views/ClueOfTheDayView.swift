//
//  ClueOfTheDayView.swift
//  Bible Crossword Challenge
//
//  The Clue of the Day screen and its row on Today. One answer, up to four
//  clues, hardest first; the row of squares is checked the moment it is full,
//  as a grid checks a finished word. Rules live in `ClueOfTheDay.swift`.
//
//  Progress is saved in settings, not SwiftData: it is one small value that
//  only matters today, and it must not ride CloudKit into a merge.
//

import SwiftData
import SwiftUI

/// Pushes `ClueOfTheDayView` on Today's stack.
struct ClueOfTheDayRoute: Hashable {}

/// A puzzle opened from a finished round, so its start reads as source
/// `clue_of_day`: the measure of whether the clue leads into the grid.
struct CluePuzzleRoute: Hashable {
    let puzzle: Puzzle
}

/// Where the day's progress and the running tally are kept.
enum ClueOfTheDayStorage {
    static let progressKey = "clueOfTheDay.progress"
    static let solvedCountKey = "clueOfTheDay.solvedCount"

    static func decode(_ data: Data) -> ClueProgress? {
        data.isEmpty ? nil : try? JSONDecoder().decode(ClueProgress.self, from: data)
    }

    static func encode(_ progress: ClueProgress) -> Data {
        (try? JSONEncoder().encode(progress)) ?? Data()
    }
}

// MARK: - Row

/// Its row on More Games. Renders nothing when there is no round to play.
struct ClueOfTheDayRow: View {
    @Environment(\.today) private var today
    @AppStorage(ClueOfTheDayStorage.progressKey) private var saved = Data()

    var body: some View {
        if let round = ClueOfTheDay.round(on: today) {
            let progress = ClueOfTheDayStorage.decode(saved).flatMap { $0.belongs(to: round, on: today) ? $0 : nil }
            let subtitle = progress?.summary(clueCount: round.clues.count) ?? "One answer, \(round.clues.count) clues"
            NavigationLink(value: ClueOfTheDayRoute()) {
                GameRow(title: "Clue of the Day", detail: subtitle, board: BoardTile.clueOfTheDay,
                        trailing: trailing(progress))
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Clue of the Day. \(subtitle)")
            .accessibilityIdentifier("clueOfTheDayRow")
        }
    }

    private func trailing(_ progress: ClueProgress?) -> GameRow.Trailing {
        guard let progress else { return .play("Play") }
        return switch progress.outcome {
        case .solved: .done(nil)
        // Nothing left to play: the row still opens the answer.
        case .missed: .page
        case nil: .play("Continue")
        }
    }
}

// MARK: - Screen

struct ClueOfTheDayView: View {
    @Environment(\.today) private var today
    @Environment(\.analytics) private var analytics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage(ClueOfTheDayStorage.progressKey) private var saved = Data()
    @AppStorage(ClueOfTheDayStorage.solvedCountKey) private var solvedCount = 0
    @Environment(StoreService.self) private var store
    @Query private var records: [PuzzleRecord]

    /// Built in `onAppear`, not `State(initialValue:)`: that argument is
    /// evaluated on every parent redraw.
    @State private var game: ClueGame?
    /// `onAppear` runs again on every return to the screen; the impression
    /// is once per visit.
    @State private var didLogOpen = false
    @State private var shake = 0
    @FocusState private var keysFocused: Bool

    var body: some View {
        Group {
            if let game {
                content(game)
            } else {
                Theme.background
            }
        }
        .background(Theme.background)
        .navigationTitle("Clue of the Day")
        .navigationBarTitleDisplayMode(.inline)
        // A place to play, like the grid: the tabs come back on the way out.
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: setUpIfNeeded)
        // Left open over midnight: the day's round changes under it.
        .onChange(of: today) {
            game = nil
            setUpIfNeeded()
        }
    }

    private func setUpIfNeeded() {
        guard game == nil, let round = ClueOfTheDay.round(on: today) else { return }
        let built = ClueGame(round: round, day: today, saved: ClueOfTheDayStorage.decode(saved))
        game = built
        if !didLogOpen {
            didLogOpen = true
            analytics.log(.clueOfDayOpened(roundID: round.id, state: Self.state(of: built)))
        }
    }

    private static func state(of game: ClueGame) -> String {
        switch game.progress.outcome {
        case .solved: "solved"
        case .missed: "missed"
        case nil: game.progress.cluesShown > 1 || game.progress.wrongGuesses > 0 ? "in_progress" : "new"
        }
    }

    // MARK: Layout

    /// Laid out as the puzzle screen is (2026-12-29): the squares on the
    /// board's grey, the clue and the keys on the panel under them. It was a
    /// settings-like card at the top, a row of squares under it and a third of
    /// the screen empty.
    private func content(_ game: ClueGame) -> some View {
        Group {
            if game.isFinished {
                ScrollView {
                    result(game)
                        .padding(Theme.Spacing.m)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                }
            } else {
                board(game)
            }
        }
        .focusable(!game.isFinished)
        .focusEffectDisabled()
        .focused($keysFocused)
        .onKeyPress(characters: .letters, phases: .down) { press in
            guard let letter = press.characters.first else { return .ignored }
            enter(letter)
            return .handled
        }
        .onKeyPress(.delete, phases: .down) { _ in
            delete()
            return .handled
        }
        .onAppear { keysFocused = true }
        .sensoryFeedback(.success, trigger: game.progress.outcome == .solved) { _, solved in solved }
        .sensoryFeedback(.error, trigger: game.progress.wrongGuesses)
    }

    private func board(_ game: ClueGame) -> some View {
        // Beside each other where there isn't the height: a phone on its side.
        let layout = verticalSizeClass == .compact
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            ScrollView {
                VStack(spacing: Theme.Spacing.l) {
                    tiles(game)
                    earlierClues(game)
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.l)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
            panel(game)
                .frame(maxWidth: verticalSizeClass == .compact ? 420 : .infinity)
        }
        .background(Theme.boardGround.ignoresSafeArea())
    }

    /// The clues already used, under the squares, so the panel holds only the
    /// one being worked on.
    @ViewBuilder
    private func earlierClues(_ game: ClueGame) -> some View {
        let earlier = Array(game.visibleClues.dropLast())
        if !earlier.isEmpty {
            VStack(spacing: Theme.Spacing.s) {
                ForEach(Array(earlier.enumerated()), id: \.offset) { index, clue in
                    Text(clue)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Clue \(index + 1). \(clue)")
                }
            }
            .frame(maxWidth: .infinity)
            .transition(.opacity)
        }
    }

    /// The clue, the way to an easier one, and the keys.
    private func panel(_ game: ClueGame) -> some View {
        let shown = game.visibleClues.count
        return VStack(spacing: 0) {
            VStack(spacing: Theme.Spacing.m) {
                VStack(spacing: Theme.Spacing.s) {
                    clueCount(shown, of: game.round.clues.count)
                    Text(game.visibleClues.last ?? "")
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Clue \(shown). \(game.visibleClues.last ?? "")")
                }
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) {
                        game.hasEasierClue ? revealClue() : showAnswer()
                    }
                } label: {
                    Text(game.hasEasierClue ? "Show an easier clue" : "Show the answer")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accentText)
                        .padding(.horizontal, Theme.Spacing.m)
                        .frame(minHeight: 36)
                        .background(Color(.tertiarySystemFill), in: .capsule)
                        .padding(.vertical, Theme.Spacing.xs)
                        .contentShape(.rect)
                }
                .buttonStyle(PressableCardStyle())
                .accessibilityIdentifier("clueOfTheDayEasier")
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.top, Theme.Spacing.l)
            .padding(.bottom, Theme.Spacing.s)
            .frame(maxWidth: .infinity)

            LetterKeyboardView(onLetter: enter, onDelete: delete)
        }
        .entryPanel(beside: verticalSizeClass == .compact)
    }

    /// "Clue 2 of 4", with a bar for each: how many are used, how many are
    /// left to ask for.
    private func clueCount(_ shown: Int, of total: Int) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Text("Clue \(shown) of \(total)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            HStack(spacing: 3) {
                ForEach(0..<total, id: \.self) { index in
                    Capsule()
                        .fill(index < shown ? Color.primary : Color(.systemFill))
                        .frame(width: 14, height: 4)
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func tiles(_ game: ClueGame) -> some View {
        let letters = Array(game.entry)
        return HStack(spacing: 5) {
            ForEach(0..<game.round.answer.count, id: \.self) { index in
                let isNext = index == letters.count && !game.isWrong
                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                shape
                    .fill(CellPalette.empty)
                    .overlay {
                        if game.isWrong {
                            shape.fill(CellPalette.errorWash)
                        } else if isNext {
                            shape.fill(CellPalette.fill(isSelected: true, isInWord: false, isCorrect: false))
                        }
                    }
                    .overlay { if isNext { shape.strokeBorder(Theme.accent, lineWidth: 2.5) } }
                    .background { shape.fill(Theme.gridEdge).offset(y: 1.5) }
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 58)
                    .overlay {
                        if index < letters.count {
                            Text(String(letters[index]))
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(game.isWrong ? CellPalette.error : CellPalette.textColor())
                                .minimumScaleFactor(0.6)
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .modifier(Shake(travel: reduceMotion ? 0 : 8, shakes: CGFloat(shake)))
        .animation(reduceMotion ? nil : .default, value: shake)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tilesLabel(game))
    }

    private func tilesLabel(_ game: ClueGame) -> String {
        let count = game.round.answer.count
        if game.isWrong { return "\(game.entry), not the answer" }
        return game.entry.isEmpty ? "\(count) letters" : "\(game.entry), \(game.entry.count) of \(count) letters"
    }

    // MARK: Result

    private func result(_ game: ClueGame) -> some View {
        let solved = game.progress.outcome == .solved
        let used = game.progress.cluesShown
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(spacing: Theme.Spacing.m) {
                AnswerTilesOnColor(answer: game.round.answer)
                    .padding(.top, Theme.Spacing.s)
                VStack(spacing: Theme.Spacing.xs) {
                    if solved {
                        Label("Solved", systemImage: "checkmark.circle.fill")
                            .font(.footnote.weight(.semibold))
                    }
                    Text(solved ? (used == 1 ? "In 1 clue" : "In \(used) clues") : "The answer was \(game.round.answer.capitalized)")
                        .font(.scripture(.title, weight: .bold))
                    Text(solved && solvedCount > 1 ? "\(solvedCount) solved so far. A new clue tomorrow." : "A new clue tomorrow.")
                        .font(.subheadline)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }
            .padding(Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            .heroCard()
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(game.round.verse)
                    .font(.scripture(.title3))
                    .fixedSize(horizontal: false, vertical: true)
                Text(game.round.reference)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.m)
            .elevatedCard()
            .accessibilityElement(children: .combine)

            // The screen's one blue button: on to the grid. Sharing steps
            // back to the quiet weight beside it.
            if let next = nextPuzzle() {
                NavigationLink(value: CluePuzzleRoute(puzzle: next.puzzle)) {
                    Label(next.title, systemImage: "play.fill")
                }
                .buttonStyle(.pillAccent)
                .accessibilityIdentifier("clueOfTheDayPlay")
            }
            if solved {
                ShareLink(item: shareText(used: used, of: game.round.clues.count)) {
                    Label("Share result", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.pillTonal)
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("The clues").sectionHeader()
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    ForEach(Array(game.visibleClues.enumerated()), id: \.offset) { index, clue in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
                            Text("\(index + 1)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Text(clue)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Clue \(index + 1). \(clue)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.m)
                .elevatedCard()
            }
            .padding(.top, Theme.Spacing.s)
        }
    }

    /// Today's crossword, or the Mini once that is done, with the words for
    /// where the player stands in it. Nil when both are finished today.
    private func nextPuzzle() -> (puzzle: Puzzle, title: String)? {
        NextPuzzleLink.make(on: today, records: records, isPremium: store.isPremium)
    }

    /// The result without the answer: a friend can still play today's. The
    /// link is the site's install hop, so these installs read as campaign
    /// `clue` in App Store Connect.
    private func shareText(used: Int, of total: Int) -> String {
        "Clue of the Day: solved in \(used) of \(total) clues.\nBible Crossword Challenge https://biblecrosswordchallenge.com/go/?s=clue"
    }

    // MARK: Play

    private func enter(_ letter: Character) {
        guard var current = game else { return }
        let result = current.type(letter)
        game = current
        switch result {
        case .solved:
            solvedCount += 1
            finish(current)
        case .wrong:
            shake += 1
            save(current)
        case nil:
            break
        }
    }

    private func delete() {
        game?.delete()
    }

    private func revealClue() {
        guard var current = game, current.revealClue() else { return }
        game = current
        save(current)
        analytics.log(.clueOfDayClueRevealed(roundID: current.round.id, clueNumber: current.progress.cluesShown))
    }

    private func showAnswer() {
        guard var current = game, current.showAnswer() else { return }
        game = current
        finish(current)
    }

    private func finish(_ game: ClueGame) {
        save(game)
        analytics.log(.clueOfDayFinished(
            roundID: game.round.id,
            outcome: game.progress.outcome?.rawValue ?? "",
            cluesUsed: game.progress.cluesShown,
            wrongGuesses: game.progress.wrongGuesses
        ))
    }

    private func save(_ game: ClueGame) {
        saved = ClueOfTheDayStorage.encode(game.progress)
    }
}

/// A finished answer in white squares on the blue card, its letters cut out of
/// the colour, as `HeroGrid` draws a solved board.
private struct AnswerTilesOnColor: View {
    let answer: String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(answer.enumerated()), id: \.offset) { _, letter in
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 48)
                    .overlay {
                        Text(String(letter))
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Theme.heroDaily)
                            .minimumScaleFactor(0.5)
                            .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The answer: \(answer)")
    }
}

/// Where a finished short game points: today's crossword, or the Mini once
/// that is done, with the words for where the player stands in it. Shared
/// by Clue of the Day and Piece by Piece.
enum NextPuzzleLink {
    /// Nil when both are finished today.
    static func make(
        on today: Date, records: [PuzzleRecord], isPremium: Bool, calendar: Calendar = .current
    ) -> (puzzle: Puzzle, title: String)? {
        let byID = records.byPuzzleID
        let limit = DailyLimit.current(provider: .shared, recordsByID: byID)
        let next = ClueOfTheDay.nextPuzzle(on: today, isLocked: {
            limit.locks($0, hasProgress: byID[$0.id] != nil, isPremium: isPremium || StoreService.lastKnownPremium)
        }) { puzzle in
            guard let record = byID[puzzle.id], record.isCompleted, let done = record.completedDate else { return false }
            return calendar.isDate(done, inSameDayAs: today)
        }
        guard let next else { return nil }
        let kind = next.id.hasPrefix("mini-") ? "Mini" : "crossword"
        let started = byID[next.id]?.hasPlayerEntries == true && byID[next.id]?.isCompleted != true
        return (next, "\(started ? "Continue" : "Play") today's \(kind)")
    }
}

/// A sideways shake for a wrong spelling. `shakes` counts wrong guesses, so
/// each one animates a whole number of swings and lands back at rest.
private nonisolated struct Shake: GeometryEffect {
    var travel: CGFloat
    var shakes: CGFloat

    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: travel * sin(shakes * .pi * 4), y: 0))
    }
}
