//
//  PastPuzzlesView.swift
//  Bible Crossword Challenge
//
//  A calendar of the days behind today: tap a day, play its puzzle.
//
//  The Library is a list to search; this is the same puzzles as the days
//  they were served, which is the shape a daily player remembers them in —
//  and the one that shows a gap. It reaches back one trip round the pool and
//  stops (see `PastPuzzles`), so no day here is ever a repeat of another.
//
//  Free players see every day and can open the ones `PuzzleAccess` allows:
//  the rolling window and anything they've started. The rest open the
//  paywall. Drawn quieter, not hidden — a calendar with its past cut off
//  would have nothing to want in it.
//
//  Drawn as a board since 2026-12-29: a square a day, solid blue once solved,
//  pale while it's free to play, faint behind Premium. The month fills in as
//  a crossword does. Over it, the last day missed, one tap from being played.
//

import SwiftUI
import SwiftData

/// Pushes the calendar onto the Puzzles tab's stack.
struct PastPuzzlesRoute: Hashable {}

/// A puzzle opened from the calendar. Its own type so the tab's stack logs
/// `entrySource: "past_puzzles"` for it — see `LibraryPuzzleRoute`.
struct PastPuzzleRoute: Hashable {
    let puzzle: Puzzle
}

struct PastPuzzlesView: View {
    let profile: PlayerProfile
    /// The Puzzles tab's stack, which this screen is pushed onto.
    @Binding var path: NavigationPath

    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.analytics) private var analytics
    @Environment(\.challengeService) private var challengeService
    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(StoreService.self) private var store
    @Query private var records: [PuzzleRecord]

    @State private var kind: PastPuzzleKind = .daily
    @State private var showPaywall = false
    /// `.task` re-runs on every pop back from a puzzle.
    @State private var didLogOpen = false

    private enum DayState {
        case solved, inProgress, open, locked
    }

    /// Everything a body pass needs, worked out once.
    private struct Page {
        let months: [PastPuzzleMonth]
        let states: [Date: DayState]
        let total: Int
        let solved: Int
        let locked: Int
        /// Days this player can open and hasn't solved.
        let openToPlay: Int
        /// The latest day before today they can open and haven't solved.
        /// Today's own puzzle leads the Today tab.
        let missed: PastPuzzleDay?
        let missedIsBegun: Bool
        let dailyLimit: DailyLimit
    }

    private func makePage(for kind: PastPuzzleKind) -> Page {
        let days = PastPuzzles.days(kind, provider: puzzleProvider, today: today, calendar: calendar)
        let recordsByID = records.byPuzzleID
        let limit = DailyLimit.current(provider: puzzleProvider, recordsByID: recordsByID)
        let gate = PuzzleAccess(
            provider: puzzleProvider, date: today, calendar: calendar,
            challengedIDs: challengeService.pendingPuzzleIDs, dailyLimit: limit
        )
        var states: [Date: DayState] = [:]
        for day in days {
            let record = recordsByID[day.puzzle.id]
            switch PuzzleStatus(record: record) {
            case .completed:
                states[day.date] = .solved
            case .inProgress:
                states[day.date] = .inProgress
            case .start:
                let playable = gate.canPlay(day.puzzle, isPremium: store.isPremium, hasProgress: record != nil)
                states[day.date] = playable ? .open : .locked
            }
        }
        let missed = days.first {
            !calendar.isDate($0.date, inSameDayAs: today)
                && (states[$0.date] == .open || states[$0.date] == .inProgress)
        }
        return Page(
            months: PastPuzzles.months(days, calendar: calendar),
            states: states,
            total: days.count,
            solved: states.values.count { $0 == .solved },
            locked: states.values.count { $0 == .locked },
            openToPlay: states.values.count { $0 == .open || $0 == .inProgress },
            missed: missed,
            missedIsBegun: missed.map { states[$0.date] == .inProgress } ?? false,
            dailyLimit: limit
        )
    }

    var body: some View {
        let page = makePage(for: kind)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if let missed = page.missed {
                    missedCard(missed, isBegun: page.missedIsBegun)
                }
                summary(page)
                ForEach(page.months) { month in
                    monthCard(month, states: page.states)
                }
                if page.locked > 0 {
                    PremiumOfferCard(
                        title: "Play any day",
                        detail: "\(page.locked) more days to open here, plus hints whenever you need them."
                    ) { showPaywall = true }
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.l)
            // A calendar stretched across an iPad puts a week's ends a
            // forearm apart; the Library's readable column, a little tighter.
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        // The other pool is another calendar: start it at this month, not
        // wherever the last one was scrolled to. Inside the sheet and the
        // task, whose identity must not move with it.
        .id(kind)
        .background(Theme.background)
        .safeAreaInset(edge: .top, spacing: 0) { kindPicker }
        .navigationTitle("Past Puzzles")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPaywall) {
            PaywallView(source: .pastPuzzles)
        }
        .task {
            guard !didLogOpen else { return }
            didLogOpen = true
            analytics.log(.pastPuzzlesOpened(kind: kind.rawValue, solved: page.solved, locked: page.locked))
        }
    }

    // MARK: - Header

    /// Daily or Mini, pinned: they are different sittings, and the choice is
    /// the first one made here — as on the Library.
    private var kindPicker: some View {
        Picker("Puzzle type", selection: $kind) {
            ForEach(PastPuzzleKind.allCases) { kind in
                Text(kind.label).tag(kind)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }

    /// The last day missed, ready to play: finding it was a hunt through the
    /// calendar for an unfilled square.
    private func missedCard(_ day: PastPuzzleDay, isBegun: Bool) -> some View {
        let isYesterday = calendar.date(byAdding: .day, value: 1, to: day.date)
            .map { calendar.isDate($0, inSameDayAs: today) } ?? false
        return NavigationLink(value: PastPuzzleRoute(puzzle: day.puzzle)) {
            GameRow(
                title: isYesterday ? "Yesterday" : day.date.formatted(.dateTime.weekday(.wide).day().month(.wide)),
                detail: day.puzzle.title,
                board: day.puzzle.grid,
                trailing: .play(isBegun ? "Continue" : "Play")
            )
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityIdentifier("pastPuzzlesMissedDay")
    }

    /// How much of the calendar is filled in, as the Library states it.
    ///
    /// With days locked, what's open to play rather than a bar: "2 of 121
    /// days solved" over a sliver of bar scored a free player against days
    /// they couldn't open (2026-12-05). A key says what the squares mean, so a
    /// tap on a locked one isn't a surprise.
    private func summary(_ page: Page) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            if page.locked > 0 {
                Text(page.openToPlay > 0
                     ? "^[\(page.openToPlay) day](inflect: true) free to play · \(page.solved) solved"
                     : "\(page.solved) solved")
                    .font(.subheadline.weight(.semibold))
                // The rule, once, in the player's terms.
                Text(freeRule(page.dailyLimit))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                legend(showsFree: kind == .mini || !page.dailyLimit.isReached)
                    .padding(.top, Theme.Spacing.xs)
            } else {
                Text("\(page.solved) of ^[\(page.total) day](inflect: true) solved")
                    .font(.subheadline.weight(.semibold))
                ProgressView(value: Double(page.solved), total: Double(max(page.total, 1)))
                    .tint(Theme.progressBar)
            }
        }
        .padding(.horizontal, Theme.Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    /// What's free, for the calendar showing: a new player's Dailies are
    /// counted, their Minis never are.
    private func freeRule(_ limit: DailyLimit) -> String {
        guard kind == .daily, limit.applies else {
            return "The last week is free, and anything you start stays yours."
        }
        guard !limit.isReached else { return "You've played your \(DailyLimit.freeDailies) free Dailies. The Mini stays free." }
        return "\(limit.left == 1 ? "1 free Daily" : "\(limit.left) free Dailies") left, and anything you start stays yours."
    }

    /// Solved, free, Premium: the three looks a day can have, drawn as the
    /// calendar draws them.
    private func legend(showsFree: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
        return layout {
            legendItem("Solved") { square(.solved) }
            if showsFree { legendItem("Free") { square(.open) } }
            legendItem("Premium") {
                Image(systemName: "lock.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private func legendItem<Mark: View>(_ title: String, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(spacing: 6) {
            mark().frame(width: 13, height: 13).clipShape(.rect(cornerRadius: 4, style: .continuous))
            Text(title)
        }
    }

    // MARK: - Month

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    private func monthCard(_ month: PastPuzzleMonth, states: [Date: DayState]) -> some View {
        let dayStates = month.days.map { states[$0.date] ?? .locked }
        let solved = dayStates.count { $0 == .solved }
        return VStack(alignment: .leading, spacing: Theme.Spacing.s + Theme.Spacing.xs) {
            HStack(spacing: 6) {
                Text(month.start.formatted(.dateTime.month(.wide).year()))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                // Said once for the month, where it was a padlock on each of
                // its thirty days.
                if dayStates.allSatisfy({ $0 == .locked }) {
                    Label("Premium", systemImage: "lock.fill").imageScale(.small)
                } else if solved > 0 {
                    Text("\(solved) solved")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            LazyVGrid(columns: Self.columns, spacing: 4) {
                ForEach(Array(PastPuzzles.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
                ForEach(month.cells) { cell in
                    switch cell {
                    case .blank:
                        Color.clear.frame(height: Self.cellSide)
                    case .outside(let date):
                        // A day the calendar doesn't reach. Shown, so the
                        // month keeps its shape; said to nobody.
                        dayNumber(date)
                            .foregroundStyle(.quaternary)
                            .frame(maxWidth: .infinity, minHeight: Self.cellSide)
                            .accessibilityHidden(true)
                    case .day(let day):
                        dayCell(day, state: states[day.date] ?? .locked)
                    }
                }
            }
        }
        .padding(Theme.Spacing.m)
        .elevatedCard()
    }

    /// The tap target's side: the 44pt floor.
    private static let cellSide: CGFloat = 44

    /// A day's square. Solid, pale or faint: the look of a solved, an unsolved
    /// and an unavailable board everywhere else.
    @ViewBuilder
    private func square(_ state: DayState) -> some View {
        switch state {
        case .solved: Theme.heroDaily
        case .inProgress, .open: CoverTint(Theme.heroDaily, dark: colorScheme == .dark).ground
        case .locked: Color.primary.opacity(0.03)
        }
    }

    /// The numerals stop growing at a size seven columns can still hold; the
    /// rest of the screen keeps scaling.
    private func dayNumber(_ date: Date) -> some View {
        Text("\(calendar.component(.day, from: date))")
            .font(.callout)
            .monospacedDigit()
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func dayCell(_ day: PastPuzzleDay, state: DayState) -> some View {
        let isToday = calendar.isDate(day.date, inSameDayAs: today)
        return Button {
            if state == .locked {
                showPaywall = true
            } else {
                path.append(PastPuzzleRoute(puzzle: day.puzzle))
            }
        } label: {
            dayNumber(day.date)
                .fontWeight(state == .solved || isToday ? .semibold : .regular)
                .foregroundStyle(numberStyle(state))
                .frame(maxWidth: .infinity, minHeight: Self.cellSide)
                .background { square(state) }
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
                .overlay {
                    if isToday {
                        // Blue is for the thing to do: today's is the day to play.
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Theme.accent, lineWidth: 2)
                    }
                }
                .overlay(alignment: .bottom) {
                    if state == .inProgress {
                        Circle()
                            .fill(.orange)
                            .frame(width: 5, height: 5)
                            .padding(.bottom, 5)
                    }
                }
            .contentShape(.rect)
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityLabel(accessibilityLabel(day, state: state, isToday: isToday))
        .accessibilityHint(state == .locked ? "Opens Premium plans" : "Opens the puzzle")
    }

    private func numberStyle(_ state: DayState) -> Color {
        switch state {
        case .solved: .white
        case .inProgress, .open: .primary
        case .locked: .secondary
        }
    }

    private func accessibilityLabel(_ day: PastPuzzleDay, state: DayState, isToday: Bool) -> String {
        let date = isToday
            ? "Today"
            : day.date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let status = switch state {
        case .solved: "solved"
        case .inProgress: "in progress"
        case .open: "not started"
        case .locked: "locked"
        }
        return "\(date), \(day.puzzle.title), \(status)"
    }
}
