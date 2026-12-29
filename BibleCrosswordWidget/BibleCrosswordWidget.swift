//
//  BibleCrosswordWidget.swift
//  BibleCrosswordWidget
//
//  Home and Lock Screen widgets showing whether today's puzzle is still
//  waiting, plus the interactive Clue of the Day (see
//  ClueWidget.swift). Reads the snapshot the app writes into the shared
//  app-group defaults (see WidgetBridge in the app target) — it never opens
//  the SwiftData store. Timeline entries land at each midnight so the
//  "solved" state resets without the app launching.
//

import WidgetKit
import SwiftUI

// MARK: - Shared snapshot (keys mirror WidgetBridge in the app)

struct WidgetSnapshot {
    static let appGroupID = "group.com.sambulosendas1.Bible-Crossword-Challenge"

    /// Which of today's two puzzles are done, and the day those flags were
    /// written for. The tap target depends on which is still open.
    var flagsDay: Date?
    var dailyCompletedToday: Bool = false
    var miniCompletedToday: Bool = false
    /// The verse of the day by start-of-day — see `WidgetBridge.Key.verses`.
    var verses: [(day: Date, text: String, reference: String)] = []
    /// The day's two puzzles by start-of-day — see `WidgetBridge.Key.boards`.
    /// `dailyLocked`: the Daily needs Premium, so the Mini is the day's puzzle.
    var boards: [(day: Date, daily: WidgetPuzzle?, mini: WidgetPuzzle?, dailyLocked: Bool)] = []

    static func load() -> WidgetSnapshot {
        guard let d = UserDefaults(suiteName: appGroupID) else { return WidgetSnapshot() }
        var s = WidgetSnapshot()
        let flagsInterval = d.double(forKey: "widget.flagsDay")
        s.flagsDay = flagsInterval > 0 ? Date(timeIntervalSinceReferenceDate: flagsInterval) : nil
        s.dailyCompletedToday = d.bool(forKey: "widget.dailyCompletedToday")
        s.miniCompletedToday = d.bool(forKey: "widget.miniCompletedToday")
        let rawVerses = d.array(forKey: "widget.verses") as? [[String: Any]] ?? []
        s.verses = rawVerses.compactMap { item in
            guard let day = item["day"] as? Double,
                  let text = item["text"] as? String,
                  let reference = item["reference"] as? String else { return nil }
            return (Date(timeIntervalSinceReferenceDate: day), text, reference)
        }
        let rawBoards = d.array(forKey: "widget.boards") as? [[String: Any]] ?? []
        s.boards = rawBoards.compactMap { item in
            guard let day = item["day"] as? Double else { return nil }
            func puzzle(_ kind: String) -> WidgetPuzzle? {
                guard let title = item["\(kind)Title"] as? String,
                      let rows = item["\(kind)Rows"] as? [String] else { return nil }
                return WidgetPuzzle(title: title, rows: rows)
            }
            return (Date(timeIntervalSinceReferenceDate: day), puzzle("daily"), puzzle("mini"),
                    item["dailyLocked"] as? Bool ?? false)
        }
        return s
    }

    /// The per-pool flags, but only if they were computed for `day` — a
    /// snapshot written yesterday must read as "nothing done" after midnight.
    func flags(on day: Date, calendar: Calendar = .current) -> (daily: Bool, mini: Bool) {
        guard let flagsDay, calendar.isDate(flagsDay, inSameDayAs: day) else {
            return (false, false)
        }
        return (dailyCompletedToday, miniCompletedToday)
    }
}

/// A puzzle's name and the shape of its board.
struct WidgetPuzzle {
    let title: String
    let rows: [String]
}

// MARK: - Entry

struct PuzzleEntry: TimelineEntry {
    /// Where a tap should land: the most useful next action, not always the
    /// daily. Decided from the per-pool flags, so a day whose full puzzle is
    /// done still hands the player the Mini instead of a solved grid.
    enum Target {
        case daily, mini, home
    }

    let date: Date
    var target: Target = .daily
    /// The day's verse, when the app has published one for this day.
    var verse: (text: String, reference: String)? = nil
    /// The puzzle a tap opens; the day's full one once both are done.
    var board: WidgetPuzzle? = nil

    static func make(from snapshot: WidgetSnapshot, at date: Date, calendar: Calendar = .current) -> PuzzleEntry {
        let today = calendar.startOfDay(for: date)
        let flags = snapshot.flags(on: today, calendar: calendar)
        let boards = snapshot.boards.first { calendar.isDate($0.day, inSameDayAs: today) }
        let dailyLocked = boards?.dailyLocked ?? false
        let target: Target = !flags.daily && !dailyLocked ? .daily : (!flags.mini ? .mini : .home)
        return PuzzleEntry(
            date: date,
            target: target,
            verse: snapshot.verses
                .first { calendar.isDate($0.day, inSameDayAs: today) }
                .map { ($0.text, $0.reference) },
            board: target == .mini || dailyLocked ? boards?.mini : boards?.daily
        )
    }
}

// MARK: - Provider

struct PuzzleEntryProvider: TimelineProvider {
    func placeholder(in context: Context) -> PuzzleEntry {
        PuzzleEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (PuzzleEntry) -> Void) {
        if context.isPreview {
            completion(PuzzleEntry(
                date: Date(),
                verse: ("I can do all things through Christ who gives me strength.", "Philippians 4:13")
            ))
        } else {
            completion(PuzzleEntry.make(from: WidgetSnapshot.load(), at: Date()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PuzzleEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load()
        let calendar = Calendar.current
        let now = Date()
        // One entry now, then one at each of the next two midnights so the
        // solved/waiting state flips even if the app isn't opened.
        var entries = [PuzzleEntry.make(from: snapshot, at: now)]
        var day = calendar.startOfDay(for: now)
        for _ in 0..<2 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
            entries.append(PuzzleEntry.make(from: snapshot, at: next))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Shared bits

extension PuzzleEntry {
    var symbol: String { dayIsFinished ? "checkmark.circle.fill" : "square.grid.3x3.fill" }

    var headline: String {
        switch target {
        case .daily: "Today's puzzle is ready"
        case .mini: "Today's Mini is ready"
        case .home: "Done for today"
        }
    }

    var subline: String {
        switch target {
        case .daily: "A fresh Bible crossword"
        case .mini: "A small one, about two minutes"
        case .home: "New puzzles tomorrow"
        }
    }

    /// True when there's nothing left to offer today.
    var dayIsFinished: Bool { target == .home }

    /// Tap target: straight into whichever puzzle is still open, Home once
    /// both are done. `src=widget` attributes the open in analytics — the
    /// same hosts are reachable from notifications. `w` names the widget
    /// (`streak` is today's puzzle, `verse`, `clue`) so each one's opens read on their own.
    /// Handled by RootView's `onOpenURL`.
    func deepLinkURL(widget: String) -> URL {
        let host = switch target {
        case .daily: "play-daily"
        case .mini: "play-mini"
        case .home: "today"
        }
        return URL(string: "biblecrossword://\(host)?src=widget&w=\(widget)")!
    }
}

// MARK: - Home Screen views

extension PuzzleEntry {
    /// Which of the day's puzzles this is, over its name.
    var kicker: String {
        switch target {
        case .daily: "Today's puzzle"
        case .mini: "Today's Mini"
        case .home: "Done for today"
        }
    }

    /// The puzzle by name, as Today calls it; the plain line for a day the
    /// app hasn't published.
    var title: String {
        dayIsFinished ? "New puzzles tomorrow" : board?.title ?? subline
    }
}

struct SmallPuzzleView: View {
    let entry: PuzzleEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 8) {
                WidgetBoard(rows: entry.board?.rows ?? [], isSolved: entry.dayIsFinished)
                    .frame(maxWidth: 78, maxHeight: 62, alignment: .topLeading)
                Spacer(minLength: 0)
                Image(systemName: entry.dayIsFinished ? "checkmark.circle.fill" : "play.circle.fill")
                    .font(.system(size: 30))
                    .widgetAccentable()
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 4)
            Text(entry.kicker)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Text(entry.title)
                .font(.system(.headline, design: .serif, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct MediumPuzzleView: View {
    let entry: PuzzleEntry

    var body: some View {
        HStack(spacing: 18) {
            WidgetBoard(rows: entry.board?.rows ?? [], isSolved: entry.dayIsFinished)
                .frame(maxWidth: 124, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.kicker)
                    .font(.caption.weight(.semibold))
                Text(entry.title)
                    .font(.system(.title3, design: .serif, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if !entry.dayIsFinished {
                    WidgetPill(title: "Play", symbol: "play.fill")
                        .padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Lock Screen views

struct CircularPuzzleView: View {
    let entry: PuzzleEntry

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: entry.dayIsFinished ? "checkmark" : "square.grid.3x3.fill")
                .font(.title2.weight(.semibold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.headline)
    }
}

struct RectangularPuzzleView: View {
    let entry: PuzzleEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("Bible Crossword", systemImage: entry.symbol)
                .font(.headline)
            Text(entry.headline)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InlinePuzzleView: View {
    let entry: PuzzleEntry

    var body: some View {
        Label(entry.headline, systemImage: entry.symbol)
    }
}

// MARK: - Widget

struct PuzzleWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PuzzleEntry

    var body: some View {
        switch family {
        case .accessoryCircular: CircularPuzzleView(entry: entry)
        case .accessoryRectangular: RectangularPuzzleView(entry: entry)
        case .accessoryInline: InlinePuzzleView(entry: entry)
        case .systemMedium: MediumPuzzleView(entry: entry)
        default: SmallPuzzleView(entry: entry)
        }
    }
}

/// Today's puzzle at a glance. It was the Daily Streak widget until 2026-12-29;
/// `kind` keeps the old name because changing it would blank the widget for
/// everyone who already has it on their Home Screen.
struct BibleCrosswordPuzzleWidget: Widget {
    let kind = "BibleCrosswordStreakWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PuzzleEntryProvider()) { entry in
            PuzzleWidgetEntryView(entry: entry)
                .widgetGround()
                .widgetURL(entry.deepLinkURL(widget: "streak"))
        }
        .configurationDisplayName("Today's Puzzle")
        .description("See whether today's puzzle is waiting, and tap to play.")
        .supportedFamilies([
            .systemSmall, .systemMedium,
            .accessoryCircular, .accessoryRectangular, .accessoryInline,
        ])
    }
}

// MARK: - Verse of the Day

/// The day's verse in serif: a reason to look
/// at the Home Screen that isn't a chore (2026-10-25). The puzzle widget asks
/// for a solve; this one gives something first, and a tap still lands on
/// today's open puzzle. The verse is never the day's daily puzzle's own, so
/// it can't spoil the answers.
struct VerseView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PuzzleEntry

    var body: some View {
        switch family {
        case .accessoryRectangular: rectangular
        case .systemSmall: small
        default: medium
        }
    }

    private var verseText: String { entry.verse?.text.quotedVerse ?? "A fresh Bible crossword is waiting." }
    private var reference: String { entry.verse?.reference ?? "Bible Crossword" }

    private var medium: some View {
        VStack(spacing: 8) {
            Text(verseText)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .lineLimit(4)
                .minimumScaleFactor(0.7)
            Text(reference)
                .font(.footnote.weight(.semibold))
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verseText)
                .font(.system(.subheadline, design: .serif, weight: .semibold))
                .lineLimit(6)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Text(reference)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verseText)
                .font(.caption)
                .lineLimit(2)
            Text(reference)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BibleCrosswordVerseWidget: Widget {
    let kind = "BibleCrosswordVerseWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PuzzleEntryProvider()) { entry in
            VerseView(entry: entry)
                .widgetGround()
                .widgetURL(entry.deepLinkURL(widget: "verse"))
        }
        .configurationDisplayName("Verse of the Day")
        .description("Today's verse. Tap to play today's puzzle.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

@main
struct BibleCrosswordWidgetBundle: WidgetBundle {
    var body: some Widget {
        BibleCrosswordClueWidget()
        BibleCrosswordVerseWidget()
        BibleCrosswordPuzzleWidget()
    }
}

// MARK: - Previews

#Preview("Small", as: .systemSmall) {
    BibleCrosswordPuzzleWidget()
} timeline: {
    PuzzleEntry(date: .now, board: WidgetPuzzle(title: "The Garden of Eden", rows: WidgetBoard.standIn))
    PuzzleEntry(date: .now, target: .mini)
    PuzzleEntry(date: .now, target: .home)
}

#Preview("Verse · medium", as: .systemMedium) {
    BibleCrosswordVerseWidget()
} timeline: {
    PuzzleEntry(date: .now, verse: ("I can do all things through Christ who gives me strength.", "Philippians 4:13"))
}

#Preview("Medium", as: .systemMedium) {
    BibleCrosswordPuzzleWidget()
} timeline: {
    PuzzleEntry(date: .now)
    PuzzleEntry(date: .now, target: .home)
}
