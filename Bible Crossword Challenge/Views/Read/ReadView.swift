//
//  ReadView.swift
//  Bible Crossword Challenge
//
//  The Verses screen (the Read tab until 2026-10, a tab of its own until
//  2026-10-13, now pushed from Profile's "Your Bible" row): the verses the player is
//  making their own — memory verses due today first, then the verses their
//  solved puzzles gave them — and below that the reader: resume, search, the
//  book map and the whole Bible.
//
//  Refocused on 2026-10-03. As "Read" it was a reader's front door that about
//  10 of 461 actives used in 30 days, while memory verses were the habit most
//  tied to coming back (half of early users who touched them returned at day
//  7). The reader stays — it's one tap from any verse here — but it is no
//  longer the headline. The type and file keep the old name, and analytics
//  sources keep `read_*`, so the history reads straight through the rename.
//
//  Until 2.8 none of this had a front door. The reader opened only from a
//  verse link, memory verses sat at the foot of Today, the journey map inside
//  Profile, and a flat list of fourteen achievements held the tab slot. In the
//  30 days to 2026-09-03, 22% of actives still reached the reader by verse
//  link alone; memory verses reached 4% and the journey 5%. Scripture is what
//  separates this app from every other crossword, so it gets the tab.
//

import SwiftUI
import SwiftData

/// Pushes the Verses screen from Profile's "Your Bible" row.
struct VersesRoute: Hashable {}

struct ReadView: View {
    @Environment(\.scripture) private var scripture
    @Environment(\.memoryVerses) private var memoryVerses
    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.readerRouter) private var readerRouter
    @Query(filter: #Predicate<PuzzleRecord> { $0.isCompleted })
    private var solvedRecords: [PuzzleRecord]
    @Environment(\.bookmarks) private var bookmarks
    @Environment(\.readingPlans) private var plans
    @Environment(\.analytics) private var analytics
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Written by `ChapterReaderView` as the reader is paged, so the card below
    // resumes from the last chapter open whether it was reached from here or
    // from a puzzle's verse link.
    @AppStorage("read.lastBook") private var lastBook = ""
    @AppStorage("read.lastChapter") private var lastChapter = 0

    /// Everything the screen reads out of the Bible, taken in one pass after
    /// the decode. `body` never touches `scripture` itself: the first read
    /// decodes 4.6 MB of JSON, and doing that inside `body` put it on the
    /// main thread the first time the tab was drawn.
    @State private var snapshot: Snapshot?
    /// Each book and how much of it their puzzles have covered.
    @State private var books: [BibleJourney.BookProgress] = []
    @State private var showReader = false
    @State private var showPlanReader = false

    /// Search: a reference, a book, or words in the text — see
    /// `ScriptureSearch`. Reaching a chapter was three taps with no other way
    /// in until 2.9.
    @State private var query = ""
    @State private var results = ScriptureSearch.Results()
    /// Puzzles whose title matches the query — the app's own content, which
    /// search used to skip for the Bible's.
    @State private var puzzleHits: [Puzzle] = []
    /// See `featuredReferences`. Built once on the first search: the bundle
    /// doesn't change while the app runs.
    @State private var featuredCache: Set<String>?
    /// The query the current results answer. "Nothing found" waits for it to
    /// catch up with the box — it flashed for every query while the scan ran.
    @State private var searchedQuery = ""
    @State private var searchTarget: SearchTarget?
    @State private var searchBook: BibleBook?
    @AppStorage(RecentChapters.key) private var recentRaw = ""
    @State private var recentTarget: RecentChapters.Entry?

    /// A chapter (and maybe verse) a search result opens.
    private struct SearchTarget: Hashable {
        let book: String
        let chapter: Int
        let verse: Int?
    }

    /// Pushed on Today's stack, not a tab of its own (since 2026-10-13), so it
    /// has no `NavigationStack`, and its memory routes use Today's
    /// destinations — `MemoryRoute.source` keeps them logging `read_tab`.
    var body: some View {
        SearchAware { searching in
            if searching {
                ScrollView {
                    searchResults
                        .padding(Theme.Spacing.m)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                }
            } else {
                // The habit and the bookmark on the left of a wide
                // window, the shelves on the right.
                CardColumns {
                    // One thing to read, on the blue card every page leads
                    // with (2026-12-29): the plan's chapter, the bookmark, or
                    // the passage behind the last puzzle solved. It never
                    // opens on Genesis 1, the least likely thing anyone came
                    // for (6 players in 30 days to 2026-10-03).
                    leadCard
                    recentRow
                    solvedVersesSection
                } more: {
                    browseSection
                    keptSection
                }
            }
        }
        .background(Theme.background)
        // "Bible", the name of the row on Today that opens it.
        .navigationTitle("Bible")
        // Always showing: the fastest way to "John 3:16" was hidden until
        // the page was pulled down.
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Verse, chapter or words"
        )
        .onSubmit(of: .search) {
            analytics.log(.readSearch(kind: results.kind, results: results.count))
        }
        .task(id: query) {
            // Debounced, then off the main thread: a word scans 31,000
            // verses, which is tens of milliseconds the keyboard shouldn't
            // wait for.
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { results = ScriptureSearch.Results(); puzzleHits = []; searchedQuery = ""; return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await scripture.preload()
            let bible = scripture.books
            let featured = featuredCache ?? featuredReferences
            if featuredCache == nil { featuredCache = featured }
            let found = await Task.detached(priority: .userInitiated) {
                ScriptureSearch.search(trimmed, in: bible, featured: featured)
            }.value
            guard !Task.isCancelled else { return }
            results = found
            puzzleHits = matchingPuzzles(trimmed)
            searchedQuery = trimmed
        }
        .navigationDestination(item: $searchTarget) { target in
            ChapterReaderView(
                startBook: target.book,
                startChapter: target.chapter,
                highlightVerse: target.verse,
                source: "read_search"
            )
        }
        .navigationDestination(item: $searchBook) { book in
            ChapterPickerView(book: book)
        }
        .navigationDestination(item: $recentTarget) { entry in
            ChapterReaderView(startBook: entry.book, startChapter: entry.chapter, source: "read_recent")
        }
        // Re-taken whenever the reader moves the bookmark, so coming back
        // from a chapter shows that chapter on the card.
        .task(id: "\(lastBook)#\(lastChapter)#\(plans.nextDay ?? 0)") {
            await scripture.preload()
            snapshot = Snapshot(
                scripture: scripture,
                lastBook: lastBook,
                lastChapter: lastChapter,
                plan: plans.activePlan.flatMap { plan in plans.nextDay.map { (plan.book, $0) } }
            )
        }
        // The books their puzzles have reached. Off `body`: it parses every
        // reference in the bundle.
        .task(id: solvedRecords.count) {
            books = BibleJourney.progress(
                completedPuzzleIDs: Set(solvedRecords.map(\.puzzleID)),
                puzzles: puzzleProvider.allPuzzles
            )
        }
        .navigationDestination(isPresented: $showReader) {
            let point = snapshot ?? .placeholder
            ChapterReaderView(
                startBook: point.book,
                startChapter: point.chapter,
                source: point.isFresh ? "read_start" : "read_continue"
            )
        }
        .navigationDestination(isPresented: $showPlanReader) {
            if let plan = plans.activePlan, let day = plans.nextDay {
                ChapterReaderView(
                    startBook: plan.book,
                    startChapter: day,
                    source: "read_plan",
                    planChapter: PlanChapter(book: plan.book, chapter: day),
                    onPlanChapterRead: { markPlanRead(plan, day: day) }
                )
            }
        }
    }

    // MARK: - Search

    /// Reads `isSearching`, which only exists below the `.searchable` view.
    private struct SearchAware<Content: View>: View {
        @Environment(\.isSearching) private var isSearching
        @ViewBuilder let content: (Bool) -> Content
        var body: some View { content(isSearching) }
    }

    @ViewBuilder
    private var searchResults: some View {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            if !puzzleHits.isEmpty {
                Text("Puzzles").sectionHeader()
                    .padding(.horizontal, Theme.Spacing.xs)
                SearchPuzzleRows(puzzles: puzzleHits)
            }
            if let ref = results.reference {
                searchRow(
                    title: ref.verse.map { "\(ref.book) \(ref.chapter):\($0)" } ?? "\(ref.book) \(ref.chapter)",
                    detail: "Open chapter",
                    symbol: "book"
                ) {
                    open(reference: ref)
                }
            }
            if let book = results.book {
                searchRow(title: book.name, detail: "\(book.chapterCount) chapters", symbol: "books.vertical") {
                    analytics.log(.scriptureOpened(reference: book.name, source: "read_search"))
                    searchBook = book
                }
            }
            if !results.verses.isEmpty {
                // Ranked, so "top" is honest now; "First 50" described canon
                // order, which is what buried Psalm 23.
                Text(results.totalVerses > results.verses.count
                     ? "Top \(results.verses.count) of \(results.totalVerses) verses"
                     : "\(results.verses.count) \(results.verses.count == 1 ? "verse" : "verses")")
                    .sectionHeader()
                    .padding(.horizontal, Theme.Spacing.xs)
                    .padding(.top, puzzleHits.isEmpty ? 0 : Theme.Spacing.m)
                ForEach(results.verses) { hit in
                    Button {
                        open(reference: ScriptureRef(book: hit.book, chapter: hit.chapter, verse: hit.verse))
                    } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            // Ink, not accent: the whole card is the control.
                            Text(hit.reference)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(highlighted(hit.text, matching: trimmed))
                                .font(.scripture(.body))
                                .foregroundStyle(.primary)
                                .lineSpacing(3)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(Theme.Spacing.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .elevatedCard()
                    }
                    .buttonStyle(PressableCardStyle())
                    .accessibilityLabel("\(hit.reference). \(hit.text)")
                }
            }
            if results.isEmpty && puzzleHits.isEmpty && trimmed.count >= ScriptureSearch.minWordLength && searchedQuery == trimmed {
                Text("Nothing found for “\(trimmed)”")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Theme.Spacing.xl)
            } else if results.isEmpty && puzzleHits.isEmpty && trimmed.count < ScriptureSearch.minWordLength {
                Text("Try “John 3:16”, “Ruth”, or “small voice”")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Theme.Spacing.xl)
            }
        }
    }

    /// The verse with the searched words set in ink and the rest in
    /// secondary, so the eye lands on why each verse matched.
    private func highlighted(_ text: String, matching query: String) -> AttributedString {
        // Three lines hold about 120 characters; a match past that was cut
        // off mid-word ("pouch of his s…"). Start the excerpt a few words
        // before it instead.
        var shown = text
        if let match = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]),
           text.distance(from: text.startIndex, to: match.lowerBound) > 90 {
            let back = text.index(match.lowerBound, offsetBy: -50)
            let wordStart = text[back...].firstIndex(of: " ").map { text.index(after: $0) } ?? back
            shown = "…" + text[wordStart...]
        }
        var out = AttributedString(shown)
        out.foregroundColor = .secondary
        var searchStart = out.startIndex
        while let range = out[searchStart...].range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            out[range].foregroundColor = .primary
            out[range].font = .scripture(.body, weight: .semibold)
            searchStart = range.upperBound
        }
        return out
    }

    /// Every reference the puzzles are built on — their verses and their
    /// clues' — which search ranks first.
    private var featuredReferences: Set<String> {
        var refs: Set<String> = []
        for puzzle in puzzleProvider.allPuzzles {
            refs.insert(puzzle.reference)
            for clue in puzzle.clues { if let r = clue.reference { refs.insert(r) } }
        }
        return refs
    }

    /// Up to three puzzles whose title contains the query, one per title:
    /// the bundle reuses a title across formats. Three, not more: five tall
    /// cards pushed every verse below the keyboard.
    private func matchingPuzzles(_ query: String) -> [Puzzle] {
        guard query.count >= ScriptureSearch.minWordLength else { return [] }
        var seen: Set<String> = []
        return puzzleProvider.allPuzzles
            .filter { $0.title.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .filter { seen.insert($0.title).inserted }
            .prefix(3)
            .map { $0 }
    }

    private func searchRow(title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            pageRow(symbol, title, detail)
        }
        .buttonStyle(PressableCardStyle())
    }

    private func open(reference ref: ScriptureRef) {
        let text = ref.verse.map { "\(ref.book) \(ref.chapter):\($0)" } ?? "\(ref.book) \(ref.chapter)"
        analytics.log(.scriptureOpened(reference: text, source: "read_search"))
        searchTarget = SearchTarget(book: ref.book, chapter: ref.chapter, verse: ref.verse)
    }

    // MARK: - Recent

    /// The last few chapters opened, minus the one the resume card already
    /// shows. Hidden until there are any.
    @ViewBuilder
    private var recentRow: some View {
        let point = snapshot ?? .placeholder
        // Minus the book being resumed: "Ruth 1" beside "Continue · Ruth 2"
        // is the same reading twice. What's left is somewhere else.
        let entries = RecentChapters.entries(from: recentRaw)
            .filter { !hasReadBefore || $0.book != point.book }
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Recent")
                    .sectionHeader()
                    .padding(.horizontal, Theme.Spacing.xs)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.s) {
                        ForEach(entries) { entry in
                            Button {
                                analytics.log(.scriptureOpened(reference: entry.reference, source: "read_recent"))
                                recentTarget = entry
                            } label: {
                                Label(entry.reference, systemImage: "clock")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, Theme.Spacing.m)
                                    .padding(.vertical, Theme.Spacing.s + 2)
                                    .background(Theme.surface, in: .capsule)
                                    .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens \(entry.reference)")
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
    }

    // MARK: - Reading plan

    private func openPlanChapter() {
        guard let plan = plans.activePlan, let day = plans.nextDay else { return }
        analytics.log(.scriptureOpened(reference: "\(plan.book) \(day)", source: "read_plan"))
        showPlanReader = true
    }

    private func markPlanRead(_ plan: ReadingPlan, day: Int) {
        guard plans.markRead(day: day) else { return }
        analytics.log(.planChapterRead(plan: plan.id, day: day))
        if plans.isComplete {
            analytics.log(.planCompleted(plan: plan.id, days: day))
        }
    }

    /// A chapter has been opened before, known without decoding the Bible.
    private var hasReadBefore: Bool { !lastBook.isEmpty && lastChapter > 0 }

    // MARK: - Lead card

    /// What the page's one button opens.
    private enum Lead {
        case plan(ReadingPlan, day: Int)
        case resume(book: String, chapter: Int)
        case solved(Puzzle)
        case first
    }

    private var lead: Lead {
        if let plan = plans.activePlan, let day = plans.nextDay, !plans.readToday { return .plan(plan, day: day) }
        if hasReadBefore { return .resume(book: lastBook, chapter: lastChapter) }
        if let puzzle = solvedVerses.first { return .solved(puzzle) }
        return .first
    }

    @ViewBuilder
    private var leadCard: some View {
        switch lead {
        case .plan(let plan, let day):
            let total = plans.progress?.chapterCount ?? day
            poster(kicker: "\(plan.title) · Day \(day) of \(total)", title: "\(plan.book) \(day)",
                   text: snapshot?.planOpening) {
                CountSquares(filled: (0..<total).map { $0 < day - 1 }, ink: .white, empty: .white.opacity(0.34))
            } action: {
                Button("Read today's chapter", action: openPlanChapter)
            }
        case .resume(let book, let chapter):
            let reference = "\(book) \(chapter)"
            poster(kicker: "Continue reading", title: reference, text: snapshot?.opening) {
                Button("Continue") {
                    analytics.log(.scriptureOpened(reference: reference, source: "read_continue"))
                    showReader = true
                }
                .disabled(snapshot == nil)
                .accessibilityLabel("Continue reading \(reference)")
            }
        case .solved(let puzzle):
            poster(kicker: "From \(puzzle.title)", title: puzzle.reference, text: puzzle.verse) {
                Button("Read the chapter") { openPassage(puzzle) }
            }
        case .first:
            // The best-known verse in the book, until a puzzle has given them
            // one of their own.
            poster(kicker: "Start here", title: "John 3:16",
                   text: "For God so loved the world that He gave His one and only Son…") {
                Button("Read the chapter") {
                    analytics.log(.scriptureOpened(reference: "John 3:16", source: "read_start"))
                    readerRouter.open(reference: "John 3:16", source: "read_start")
                }
            }
        }
    }

    private func poster(
        kicker: String, title: String, text: String?,
        @ViewBuilder picture: () -> some View = { EmptyView() },
        @ViewBuilder action: () -> some View
    ) -> some View {
        VStack(spacing: Theme.Spacing.l) {
            VStack(spacing: Theme.Spacing.s) {
                Text(kicker)
                    .font(.footnote.weight(.semibold))
                Text(title)
                    .font(.scripture(.title, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                if let text {
                    Text(text)
                        .font(.scripture(.body))
                        .lineSpacing(3)
                        .lineLimit(4)
                }
                picture()
                    .padding(.top, Theme.Spacing.s)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.top, Theme.Spacing.s)
            action()
                .buttonStyle(.pillOnColor)
        }
        .padding(Theme.Spacing.m)
        .heroCard()
    }

    private func openPassage(_ puzzle: Puzzle) {
        analytics.log(.scriptureOpened(reference: puzzle.reference, source: "verses_solved"))
        readerRouter.open(reference: puzzle.reference, source: "verses_solved")
    }

    // MARK: - Kept

    /// What the player has kept and covered, each a door of its own.
    private var keptSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Yours").sectionHeader()
                .padding(.horizontal, Theme.Spacing.xs)
            CardStack {
                NavigationLink(value: MemoryRoute(source: "read_tab")) {
                    pageRow("brain", "Memory verses", memorySummary)
                }
                if !bookmarks.entries.isEmpty {
                    NavigationLink {
                        BookmarksView()
                    } label: {
                        pageRow("bookmark", "Bookmarks", bookmarksSummary)
                    }
                    .accessibilityHint("Opens your bookmarked verses")
                }
                NavigationLink {
                    JourneyView(source: "read_tab")
                } label: {
                    pageRow("map", "Books explored", exploredSummary)
                }
                .accessibilityHint("Opens the map of books you've explored")
            }
            .buttonStyle(PressableCardStyle())
        }
    }

    private var memorySummary: String {
        let entries = memoryVerses.entries
        let due = entries.count { memoryVerses.isDue($0) }
        if due > 0 { return due == 1 ? "1 verse to review" : "\(due) verses to review" }
        let mastered = entries.count(where: \.isMastered)
        let learning = entries.count - mastered
        var parts: [String] = []
        if learning > 0 { parts.append("\(learning) learning") }
        if mastered > 0 { parts.append("\(mastered) known by heart") }
        return parts.isEmpty ? "Learn one by heart" : parts.joined(separator: " · ")
    }

    /// Counted against the books that have puzzles, as the map it opens is.
    private var exploredSummary: String {
        "\(books.count { $0.solved > 0 }) of \(books.count { $0.available > 0 }) books with puzzles"
    }

    // MARK: - From your puzzles

    /// The verses behind the puzzles most recently finished — the scripture a
    /// player has actually met here, which is the reason this tab exists.
    private var solvedVerses: [Puzzle] {
        let byID = Dictionary(
            puzzleProvider.allPuzzles.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var seen: Set<String> = []
        return solvedRecords
            .sorted { ($0.completedDate ?? .distantPast) > ($1.completedDate ?? .distantPast) }
            .compactMap { byID[$0.puzzleID] }
            .filter { seen.insert($0.reference).inserted }
            .prefix(3)
            .map { $0 }
    }

    @ViewBuilder
    private var solvedVersesSection: some View {
        // Not the one the card above already opens.
        let verses = if case .solved(let lead) = lead { solvedVerses.filter { $0.id != lead.id } } else { solvedVerses }
        if !verses.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("From your puzzles").sectionHeader()
                    .padding(.horizontal, Theme.Spacing.xs)
                CardStack {
                    ForEach(verses) { puzzle in
                        Button { openPassage(puzzle) } label: { solvedRow(puzzle) }
                            .buttonStyle(PressableCardStyle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityLabel("\(puzzle.reference). \(puzzle.verse). From \(puzzle.title)")
                            .accessibilityHint("Opens the passage")
                    }
                }
            }
        }
    }

    /// The verse beside the board it came from.
    private func solvedRow(_ puzzle: Puzzle) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            if !dynamicTypeSize.isAccessibilitySize {
                BoardTile(board: puzzle.grid)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(puzzle.reference)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(puzzle.verse)
                    .font(.scripture(.subheadline))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
        .cardRowPadding()
        .elevatedCard()
        .contentShape(.rect)
    }

    // MARK: - Bookmarks

    private var bookmarksSummary: String {
        let count = bookmarks.entries.count
        let kept = "\(count) \(count == 1 ? "verse" : "verses") kept"
        guard let latest = bookmarks.entries.first?.reference else { return kept }
        return "\(kept) · latest \(latest)"
    }

    // MARK: - Snapshot

    private struct Snapshot {
        let book: String
        let chapter: Int
        /// True until any chapter has been read: the card says "start", not
        /// "continue", and opens the first page of the canon.
        let isFresh: Bool
        let oldTestament: [BibleBook]
        let newTestament: [BibleBook]
        /// How that chapter begins, and the plan's next one.
        var opening: String? = nil
        var planOpening: String? = nil

        /// Stands in while the decode runs, drawn redacted. Canon counts are
        /// fixed, so the browse rows can show their real numbers meanwhile.
        static let placeholder = Snapshot(
            book: "Genesis", chapter: 1, isFresh: true,
            oldTestament: [], newTestament: []
        )

        init(book: String, chapter: Int, isFresh: Bool,
             oldTestament: [BibleBook], newTestament: [BibleBook]) {
            self.book = book
            self.chapter = chapter
            self.isFresh = isFresh
            self.oldTestament = oldTestament
            self.newTestament = newTestament
        }

        init(scripture: ScriptureProvider, lastBook: String, lastChapter: Int, plan: (book: String, day: Int)?) {
            let books = scripture.books
            let resumed = !lastBook.isEmpty && lastChapter > 0 && scripture.book(named: lastBook) != nil
            let book = resumed ? lastBook : (books.first?.name ?? "Genesis")
            let chapter = resumed ? lastChapter : 1
            self.init(
                book: book,
                chapter: chapter,
                isFresh: !resumed,
                oldTestament: books.filter { $0.testament == .old },
                newTestament: books.filter { $0.testament == .new }
            )
            func firstVerse(_ book: String, _ chapter: Int) -> String? {
                scripture.chapter(ScriptureRef(book: book, chapter: chapter, verse: nil))?.chapter.verses.first?.text
            }
            opening = firstVerse(book, chapter)
            planOpening = plan.flatMap { firstVerse($0.book, $0.day) }
        }

        func books(in testament: Testament) -> [BibleBook] {
            testament == .old ? oldTestament : newTestament
        }
    }

    // MARK: - Rows

    /// A door on a card of its own: the row every page ends with.
    private func pageRow(_ symbol: String, _ title: String, _ subtitle: String) -> some View {
        CoverRow(symbol: symbol, tint: .secondary, title: title, subtitle: subtitle)
            .cardRowPadding()
            .elevatedCard()
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title). \(subtitle)")
    }

    // MARK: - Browse

    /// Fixed by the canon, so the rows can say so before the decode lands.
    private static let bookCounts: [Testament: Int] = [.old: 39, .new: 27]

    /// The two halves side by side, each drawn as its books, the ones their
    /// puzzles have reached filled in.
    private var browseSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("The Bible")
                .sectionHeader()
                .padding(.horizontal, Theme.Spacing.xs)
            VStack(spacing: 12) {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    ForEach(Testament.allCases, id: \.self) { testament in
                        NavigationLink {
                            BookListView(
                                title: testament.label,
                                books: (snapshot ?? .placeholder).books(in: testament),
                                explored: Set(books.filter { $0.solved > 0 }.map(\.name))
                            )
                        } label: {
                            PuzzleDoor(title: testament.label, detail: "\(Self.bookCounts[testament, default: 0]) books") {
                                TestamentSquares(filled: squares(testament))
                            }
                        }
                        .disabled(snapshot == nil)
                        .accessibilityLabel("\(testament.label), \(Self.bookCounts[testament, default: 0]) books")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                // 4 players started a plan in the 30 days to 2026-10-03: a
                // row, not a card that sells it.
                NavigationLink {
                    ReadingPlansView()
                } label: {
                    pageRow("calendar", "Reading plans", planSummary)
                }
            }
            .buttonStyle(PressableCardStyle())
        }
    }

    private func squares(_ testament: Testament) -> [Bool] {
        let rows = books.filter { $0.testament == testament }
        guard !rows.isEmpty else { return Array(repeating: false, count: Self.bookCounts[testament, default: 0]) }
        return rows.map { $0.solved > 0 }
    }

    private var planSummary: String {
        guard let plan = plans.activePlan, let progress = plans.progress else { return "A chapter a day through one book" }
        if plans.isComplete { return "You read all of \(plan.book)" }
        let day = min(progress.readDays.count + 1, progress.chapterCount)
        return plans.readToday ? "\(plan.title) · Read today" : "\(plan.title) · Day \(day) of \(progress.chapterCount)"
    }
}

/// A testament's books as squares, the size of a door's picture.
private struct TestamentSquares: View {
    let filled: [Bool]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        CountSquares(
            filled: filled, columns: 9, side: 10.8,
            ink: Theme.heroDaily,
            empty: CoverTint(Theme.heroDaily, dark: colorScheme == .dark).ground
        )
    }
}

// MARK: - Books of a testament

/// A window wide enough for two pages side by side, by the reader's rule
/// (`ChapterPage.isSpread`): iPhone Duo open or folded like a book, an iPad
/// on its side.
private func showsTwoPages(_ sizeClass: UserInterfaceSizeClass?, _ size: CGSize) -> Bool {
    sizeClass == .regular && size.width >= 760 && size.width > size.height
}

/// A chapter a browse page opens.
private struct ChapterTarget: Hashable {
    let book: String
    let chapter: Int
}

struct BookListView: View {
    let title: String
    /// Already filtered to one testament by the parent's snapshot — nothing
    /// here re-reads the provider or filters inside `body`.
    let books: [BibleBook]
    /// The ones their puzzles have reached, by name.
    var explored: Set<String> = []

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var openChapter: ChapterTarget?
    /// The book picked on the left page, kept out here so a fold and back
    /// returns to it.
    @State private var picked: String?
    @State private var openBook: BibleBook?

    var body: some View {
        // Where the page goes lives out here, on the part that doesn't
        // change with the width: inside the switch, a fold would take the
        // destination away and pop the chapter it had opened.
        GeometryReader { proxy in
            if showsTwoPages(horizontalSizeClass, proxy.size) {
                BibleBrowser(books: books, initialBook: nil, picked: $picked) { openChapter = $0 }
            } else {
                list
            }
        }
        .background(Theme.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        // By item, not by value: this page is itself pushed by a view
        // link, and a value appended to Today's path from here opened
        // nothing.
        .navigationDestination(item: $openBook) { book in
            ChapterPickerView(book: book)
        }
        .navigationDestination(item: $openChapter) { target in
            ChapterReaderView(startBook: target.book, startChapter: target.chapter, source: "read_browse")
        }
    }

    /// Two abreast, each with its square from the map of books: solid once a
    /// puzzle has reached it. It was a list of names and numbers.
    private var list: some View {
        ScrollView {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2),
                spacing: 12
            ) {
                ForEach(books) { book in
                    Button {
                        openBook = book
                    } label: {
                        BookTile(book: book, isExplored: explored.contains(book.name))
                    }
                    .buttonStyle(PressableCardStyle())
                }
            }
            .padding(Theme.Spacing.m)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct BookTile: View {
    let book: BibleBook
    let isExplored: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let canon = BibleCanon.Book(book.name, book.testament)
        let pale = CoverTint(Theme.heroDaily, dark: colorScheme == .dark)
        HStack(spacing: Theme.Spacing.s + 2) {
            Text(canon.abbreviation)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(isExplored ? .white : pale.grid)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 40, height: 40)
                .background(isExplored ? Theme.heroDaily : pale.ground, in: .rect(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(canon.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(book.chapterCount == 1 ? "1 chapter" : "\(book.chapterCount) chapters")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .elevatedCard()
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(canon.displayName), \(book.chapterCount) chapters\(isExplored ? ", explored" : "")")
    }
}

// MARK: - Chapters of a book

struct ChapterPickerView: View {
    let book: BibleBook
    @Environment(\.scripture) private var scripture
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var openChapter: ChapterTarget?
    @State private var pageSize: CGSize = .zero
    /// Another book picked on the left page. The single column shows it
    /// too, so folding keeps the book on screen rather than going back to
    /// the one this page was opened for.
    @State private var picked: String?

    private var twoPages: Bool { showsTwoPages(horizontalSizeClass, pageSize) }

    private var shown: BibleBook {
        picked.flatMap { scripture.book(named: $0) } ?? book
    }

    var body: some View {
        GeometryReader { proxy in
            if showsTwoPages(horizontalSizeClass, proxy.size) {
                // Reached from a search or Books explored, the book opens
                // among its testament's, as if picked from the list.
                BibleBrowser(
                    books: scripture.books.filter { $0.testament == book.testament },
                    initialBook: book.name,
                    picked: $picked
                ) { openChapter = $0 }
            } else {
                ScrollView {
                    ChapterGrid(book: shown) { openChapter = ChapterTarget(book: shown.name, chapter: $0) }
                        .padding(Theme.Spacing.m)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            pageSize = size
        }
        .background(Theme.background)
        // The testament over two pages: the book is the right page's
        // heading, and the left page can pick another.
        .navigationTitle(twoPages ? book.testament.label : shown.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openChapter) { target in
            ChapterReaderView(startBook: target.book, startChapter: target.chapter, source: "read_browse")
        }
    }
}

/// A testament's books on the left page and the chosen book's chapters on
/// the right, on a window wide enough for both. A list of 39 names ran a
/// 640pt column down the middle of the Duo with its fold through every row,
/// and picking a book took a page of its own, a grid split by the fold.
private struct BibleBrowser: View {
    let books: [BibleBook]
    /// The book a search or Books explored came for.
    let initialBook: String?
    @Binding var picked: String?
    let onOpen: (ChapterTarget) -> Void

    @AppStorage("read.lastBook") private var lastBook = ""

    /// The reader's pick, else the book this page was opened for, else where
    /// reading left off when it's in this testament, else the first.
    private var current: BibleBook? {
        let names = [picked, initialBook, lastBook].compactMap { $0 }
        for name in names {
            if let book = books.first(where: { $0.name == name }) { return book }
        }
        return books.first
    }

    var body: some View {
        if let current {
            if #available(iOS 27.1, *) {
                // The system's split seats the seam on the hinge when the
                // Duo is folded like a book.
                ArrangementView {
                    bookPage(current)
                } secondary: {
                    chapterPage(current)
                }
                .arrangementViewStyle(.split.axes(.horizontal))
            } else {
                HStack(spacing: 0) {
                    bookPage(current)
                    chapterPage(current)
                }
            }
        }
    }

    /// The testament as one card of rows, padded as the facing page is so
    /// the two start level. A system list here set its card against the
    /// fold with no margin, and its first row sat a header's height lower
    /// than the book's name across the gutter.
    private func bookPage(_ current: BibleBook) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(books) { book in
                        bookRow(book, isCurrent: book.name == current.name)
                            .id(book.name)
                    }
                }
                .clipShape(.rect(cornerRadius: Theme.cornerRadius, style: .continuous))
                .elevatedCard()
                .padding(Theme.Spacing.m)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            // A book deep in the testament, opened from a search, starts in
            // view rather than thirty rows down.
            .onAppear { proxy.scrollTo(current.name, anchor: .center) }
        }
    }

    private func bookRow(_ book: BibleBook, isCurrent: Bool) -> some View {
        Button {
            picked = book.name
        } label: {
            HStack {
                Text(book.name)
                    .fontWeight(isCurrent ? .semibold : .regular)
                Spacer(minLength: Theme.Spacing.s)
                Text("\(book.chapterCount)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Grey, not the accent: the choice is state, and blue here
            // means a control.
            .background(isCurrent ? Color(.tertiarySystemFill) : .clear)
            .contentShape(.rect)
            .foregroundStyle(.primary)
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(book.name), \(book.chapterCount) chapters")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func chapterPage(_ book: BibleBook) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.name)
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("\(book.chapterCount) chapters")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, Theme.Spacing.xs)
                ChapterGrid(book: book) { onOpen(ChapterTarget(book: book.name, chapter: $0)) }
            }
            .padding(Theme.Spacing.m)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Each book starts at its first chapter.
        .id(book.name)
    }
}

/// A book's chapters as tiles, the ones its puzzles draw on dotted and the
/// one reading left off at ringed.
private struct ChapterGrid: View {
    let book: BibleBook
    let onOpen: (Int) -> Void
    @Environment(\.analytics) private var analytics
    @Environment(\.puzzleProvider) private var puzzleProvider
    @AppStorage("read.lastBook") private var lastBook = ""
    @AppStorage("read.lastChapter") private var lastChapter = 0

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)

    /// Chapters a puzzle's verse or clue is drawn from — the reader's way
    /// back into the game, marked on the grid. Computed once per book: it
    /// parses every reference in the bundle, ~3,800 strings.
    @State private var marked: Set<Int> = []

    private func puzzleChapters() -> Set<Int> {
        var chapters: Set<Int> = []
        for puzzle in puzzleProvider.allPuzzles {
            let refs = [puzzle.reference] + puzzle.clues.compactMap(\.reference)
            for raw in refs {
                if let ref = ScriptureRef(raw), ref.book == book.name { chapters.insert(ref.chapter) }
            }
        }
        return chapters
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if !marked.isEmpty {
                Label("Puzzles draw on the chapters marked with a dot.", systemImage: "circle.fill")
                    .labelStyle(DotLabelStyle())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Theme.Spacing.xs)
            }
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(book.chapters) { chapter in
                    let hasPuzzle = marked.contains(chapter.number)
                    let isLast = lastBook == book.name && lastChapter == chapter.number
                    Button {
                        analytics.log(.scriptureOpened(
                            reference: "\(book.name) \(chapter.number)",
                            source: "read_browse"
                        ))
                        onOpen(chapter.number)
                    } label: {
                        VStack(spacing: 3) {
                            Text("\(chapter.number)")
                                .font(.body.weight(.medium))
                                .monospacedDigit()
                            Circle()
                                .fill(Theme.accent)
                                .frame(width: 5, height: 5)
                                .opacity(hasPuzzle ? 1 : 0)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Theme.surface, in: .rect(cornerRadius: 12, style: .continuous))
                        .overlay {
                            // Where reading left off, by a ring — the same
                            // mark the game uses for "you are here".
                            if isLast {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Theme.accent, lineWidth: 2)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                    // The card style, not the default: fifty accent-blue
                    // numerals read as fifty links, and the tile is the
                    // control here.
                    .buttonStyle(PressableCardStyle())
                    .accessibilityLabel(accessibilityLabel(chapter.number, hasPuzzle: hasPuzzle, isLast: isLast))
                }
            }
        }
        .task(id: book.name) { marked = puzzleChapters() }
    }

    private func accessibilityLabel(_ number: Int, hasPuzzle: Bool, isLast: Bool) -> String {
        var parts = ["Chapter \(number)"]
        if isLast { parts.append("where you left off") }
        if hasPuzzle { parts.append("has puzzles") }
        return parts.joined(separator: ", ")
    }
}

/// A 5pt accent dot in place of the label's icon, matching the grid's mark.
private struct DotLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Circle().fill(Theme.accent).frame(width: 5, height: 5)
            configuration.title
        }
    }
}

// MARK: - Search puzzle rows

/// The puzzles a search matched. Its own view so the record query lives here:
/// on `ReadView` every saved record redrew the whole Verses tab, for rows
/// that only exist mid-search.
private struct SearchPuzzleRows: View {
    let puzzles: [Puzzle]
    /// Every record, not just solved ones: a puzzle with progress counts as
    /// playable even unsolved.
    @Query private var records: [PuzzleRecord]
    @Environment(\.puzzleProvider) private var puzzleProvider

    var body: some View {
        let byID = records.byPuzzleID
        let limit = DailyLimit.current(provider: puzzleProvider, recordsByID: byID)
        ForEach(puzzles) { puzzle in
            // The archive's wall: search reaches the catalogue the way the
            // Library does, not through a book.
            PuzzleLinkRow(puzzle: puzzle, record: byID[puzzle.id], paywallSource: .archive, dailyLimit: limit)
        }
    }
}
