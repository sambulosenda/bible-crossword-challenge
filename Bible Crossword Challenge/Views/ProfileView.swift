//
//  ProfileView.swift
//  Bible Crossword Challenge
//
//  The player: who they are, the verse they're carrying, how far into
//  Scripture they've come, and what they're walking through. No
//  authentication in v1 — everything is on device (and in their iCloud).
//
//  Rebuilt to the design canvas on 2026-10-24: cards on the paper, like
//  Today, in place of an inset-grouped List. Scripture leads — the verse
//  being learned, books explored, verses learned — and the game's records
//  follow.
//
//  The lead card is the Bible as a crossword that fills in, since 2026-12-29:
//  the page was a list of grey symbols beside two tabs drawn with real boards.
//  On day one the same card is empty, and its button starts filling it.
//
//  Settings live behind the gear in the toolbar (`SettingsView`), not at the
//  foot of this screen. This tab is visited for the progress and settings
//  rarely, and making the one longer for the other served neither.
//

import SwiftUI
import SwiftData

struct ProfileView: View {
    @Bindable var profile: PlayerProfile
    /// Presents Settings. RootView owns the sheet so ⌘, can open it from any
    /// tab, not only this one.
    let openSettings: () -> Void

    @Environment(StoreService.self) private var store
    @Environment(\.gameCenter) private var gameCenter
    @Environment(\.challengeHistory) private var challengeHistory
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.memoryVerses) private var memoryVerses
    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.modelContext) private var modelContext
    @Environment(\.analytics) private var analytics
    @Environment(\.openURL) private var openURL
    @Environment(\.challengeService) private var challengeService
    /// Where every book stands, the one to open next, and the Journey to show,
    /// worked out when the tab appears. A one-off fetch rather than a standing
    /// `@Query`: the numbers only move when a puzzle is solved elsewhere, and
    /// a live query over every record on a tab that's built at launch was one
    /// more observer on the synced store for nothing.
    @State private var books: [BibleJourney.BookProgress] = []
    @State private var nextBook: BibleCanon.Book?
    @State private var journey: QuestLine?
    @State private var journeyProgress: QuestProgress?
    /// The puzzle day one's card opens: Today's lead for a new player.
    @State private var firstPuzzle: Puzzle?
    /// Whether the verse list opens on verses from their own solves. Until
    /// there is one it offers well-known verses instead.
    @State private var hasOwnVerses = false
    @State private var showRename = false
    @State private var draftName = ""
    @State private var showChallengeHistory = false

    private var unlockedCount: Int {
        Achievements.all.filter { $0.isUnlocked(by: profile) }.count
    }

    /// Before the first solve, when every number on this tab is a zero.
    private var isDayOne: Bool { profile.totalPuzzlesCompleted == 0 }

    var body: some View {
        NavigationStack {
            // You on the left of a wide window, what you've done on the
            // right: Today's columns. One 640pt column here sat off on its
            // own beside every other tab (iPhone Duo open, 2026-11-16).
            CardColumns(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 20) {
                    identityRow
                    booksPoster
                }
                memoryVerseSection
            } more: {
                badgesSection
                challengesSection
                moreSection
            }
            .background(Theme.background)
            .navigationTitle("Profile")
            .toolbarTitleDisplayMode(.inlineLarge)
            .onAppear(perform: refreshProgress)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape", action: openSettings)
                }
            }
            .navigationDestination(isPresented: $showChallengeHistory) {
                ChallengeHistoryView(profile: profile)
            }
            .navigationDestination(for: MemoryRoute.self) { route in
                MemoryVerseListView(source: route.source)
            }
            .navigationDestination(for: MemoryPracticeRoute.self) { route in
                MemoryPracticeView(referenceKey: route.referenceKey, source: route.source)
            }
            .navigationDestination(for: VersesRoute.self) { _ in
                ReadView()
            }
            .navigationDestination(for: QuestRoute.self) { route in
                QuestDetailView(quest: route.quest, profile: profile, source: route.source)
            }
            .navigationDestination(for: JourneyPuzzleRoute.self) { route in
                CrosswordGameView(puzzle: route.puzzle, profile: profile, entrySource: "journey")
            }
            .navigationDestination(for: Puzzle.self) { puzzle in
                CrosswordGameView(puzzle: puzzle, profile: profile, entrySource: "profile")
            }
            .alert(chosenName == nil ? "Add your name" : "Your name", isPresented: $showRename) {
                TextField("Your name", text: $draftName)
                    .textInputAutocapitalization(.words)
                    .textContentType(.nickname) // masked in session replay
                Button("Cancel", role: .cancel) {}
                Button("Save") { commitRename() }
            } message: {
                // Not "only stored on your device": the profile syncs through
                // iCloud, and the name rides in every challenge link.
                Text("Friends see it on the challenges you send.")
            }
        }
    }

    // MARK: - Identity

    /// The initial on an ink disc, the name, and what they've solved, on the
    /// paper as the page's heading rather than a row in a card. A tap edits
    /// the name; the button that says so waits for the first solve, since on
    /// day one it read as a chore.
    private var identityRow: some View {
        Button {
            // Starts empty for a player who never chose one, so they type a
            // name rather than delete the placeholder first.
            draftName = chosenName ?? ""
            showRename = true
        } label: {
            // The button under the words at accessibility sizes, where a row
            // can't hold both.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
                : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
            layout {
                if !dynamicTypeSize.isAccessibilitySize {
                    Avatar(name: chosenName ?? "")
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(identity.title)
                        .font(chosenName == nil ? .headline : .title2.weight(.bold))
                        .foregroundStyle(.primary)
                    if let detail = identity.detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if chosenName == nil, !isDayOne {
                    PlayCapsule("Add name")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([identity.title, identity.detail].compactMap(\.self).joined(separator: ". "))
        .accessibilityHint(chosenName == nil ? "Adds your name" : "Edits your name")
        .accessibilityAddTraits(.isButton)
    }

    /// The name with what they've done under it. Without one, what they've
    /// done leads: a date was the largest thing the page said about them.
    private var identity: (title: String, detail: String?) {
        let month = profile.createdAt.formatted(.dateTime.month(.abbreviated).year())
        let count = profile.totalPuzzlesCompleted
        let solved = "\(count) puzzle\(count == 1 ? "" : "s") solved"
        // "Joined today" on the first day, where a month and year read like a
        // long time.
        let joined = Calendar.current.isDateInToday(profile.createdAt) ? "Joined today" : "Joined \(month)"
        if let chosenName {
            let line = isDayOne ? joined : solved
            return (chosenName, store.isPremium ? "Premium · \(line)" : line)
        }
        if isDayOne { return (joined, store.isPremium ? "Premium" : nil) }
        return (solved, store.isPremium ? "Premium" : "Since \(month)")
    }

    // MARK: - Books

    /// One button either way, white on the page's one solid card: the puzzle
    /// Today leads with until the first solve, then the next book.
    private var booksPoster: some View {
        BooksPoster(rows: books) {
            if isDayOne, let firstPuzzle {
                NavigationLink(value: firstPuzzle) {
                    Label("Play your first puzzle", systemImage: "play.fill")
                }
                .buttonStyle(.pillOnColor)
                .accessibilityIdentifier("profileFirstPuzzle")
            } else if let nextBook {
                NavigationLink("Explore \(nextBook.displayName)") {
                    JourneyBookView(book: nextBook)
                }
                .buttonStyle(.pillOnColor)
                .accessibilityIdentifier("profileNextBook")
            }
        }
    }

    // MARK: - Memory verse

    /// The verse to practise: one that's due first, else the one practised
    /// most recently, among those not yet mastered.
    private var learningNow: MemoryVerseStore.Entry? {
        memoryVerses.entries
            .filter { !$0.isMastered }
            .max { lhs, rhs in
                let lhsDue = memoryVerses.isDue(lhs), rhsDue = memoryVerses.isDue(rhs)
                if lhsDue != rhsDue { return !lhsDue }
                return (lhs.lastPracticedAt ?? lhs.startedAt) < (rhs.lastPracticedAt ?? rhs.startedAt)
            }
    }

    private var versesLearned: Int { memoryVerses.entries.count(where: \.isMastered) }

    private var memoryVerseSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Memory verse") {
                // Every verse, learned and learning: the card goes straight to
                // practising one. Before there are any, the card opens the
                // same list, and one way in is enough.
                if !memoryVerses.entries.isEmpty {
                    NavigationLink(value: MemoryRoute(source: "profile_stat")) {
                        sectionLink(versesLearned > 0 ? "\(versesLearned) learned" : "See all")
                    }
                    .accessibilityLabel(versesLearned > 0 ? "\(versesLearned) verses learned" : "All memory verses")
                    .accessibilityIdentifier("profileVersesLearned")
                }
            }
            memoryVerseCard
        }
    }

    /// The verse being learned, in serif on its own card, with the way to
    /// practise it, or with none chosen yet the invitation.
    @ViewBuilder
    private var memoryVerseCard: some View {
        if let entry = learningNow {
            NavigationLink(value: MemoryPracticeRoute(referenceKey: entry.referenceKey, source: "profile")) {
                verseCardBody(quote: entry.verseText, action: "Practice") {
                    Text(entry.reference)
                        .font(.subheadline.weight(.semibold))
                    MasteryDots(level: entry.level)
                }
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityHint("Practises this verse")
        } else {
            NavigationLink(value: MemoryRoute(source: "profile")) {
                verseCardBody(quote: "Choose a verse to carry with you this week.", action: "Choose") {
                    Text(hasOwnVerses ? "From the puzzles you've solved" : "Start with a well-known verse")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(PressableCardStyle())
        }
    }

    private func verseCardBody<Words: View>(
        quote: String, action: String, @ViewBuilder words: () -> Words
    ) -> some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let foot = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(quote)
                .font(.scripture(.title2))
                .tracking(-0.2)
                .lineLimit(isLarge ? nil : 4)
                .fixedSize(horizontal: false, vertical: true)
            foot {
                VStack(alignment: .leading, spacing: 6) { words() }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PlayCapsule(action)
            }
        }
        .foregroundStyle(.primary)
        .multilineTextAlignment(.leading)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .elevatedCard(cornerRadius: Theme.featureCornerRadius)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Badges

    private var badgesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Badges") {
                Text("\(unlockedCount) of \(Achievements.all.count)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    // The card says it, with the rest.
                    .accessibilityHidden(true)
            }
            NavigationLink {
                AchievementsView(profile: profile, source: "profile")
            } label: {
                BadgeStrip(profile: profile)
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityHint("Opens every badge and its progress")
            .accessibilityIdentifier("profileBadges")
        }
    }

    // MARK: - Section titles

    private func sectionTitle<Trailing: View>(
        _ title: String, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Text(title).sectionHeader()
            Spacer(minLength: 0)
            trailing()
        }
    }

    /// A section's own link, tall enough for a thumb without pushing its
    /// title and card apart.
    private func sectionLink(_ title: String) -> some View {
        Text(title)
            .font(.body)
            .foregroundStyle(Theme.accentText)
            .padding(.vertical, 12)
            .contentShape(.rect)
            .padding(.vertical, -12)
    }

    // MARK: - More

    /// The other places to go, each its own button.
    private var moreSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("More").sectionHeader()
            CardStack {
                journeyRow
                bibleRow
                leaderboardRow
                reviewRow
            }
        }
    }

    /// The Journey the player is on, or the first to begin, the same one
    /// Today shows (`BeginnerPath.currentJourney`), with the board of the step
    /// they're at.
    @ViewBuilder
    private var journeyRow: some View {
        if let journey, let progress = journeyProgress {
            let steps = puzzleProvider.puzzles(in: journey)
            let index = progress.currentIndex ?? 0
            NavigationLink(value: QuestRoute(quest: journey, source: .profile)) {
                GameRow(
                    title: progress.solved == 0 ? "Start a Journey" : journey.title,
                    detail: progress.solved == 0
                        ? "\(journey.title) · \(progress.total) steps" : QuestProgress.countLine(progress),
                    board: steps.indices.contains(index) ? steps[index].grid : BoardTile.pieceByPiece,
                    accent: journey.accent,
                    trailing: .page
                )
            }
            .buttonStyle(PressableCardStyle())
        }
    }

    /// The Bible: search, reading, plans and the books map. The last row of
    /// Today's "Keep going" until 2026-12-22.
    private var bibleRow: some View {
        NavigationLink(value: VersesRoute()) {
            moreRow("book", "Your Bible", "Read, search and reading plans")
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityHint("Opens search, reading and reading plans")
        .accessibilityIdentifier("profileBible")
    }

    /// The standing way back to this week's Mini leaderboard: the only other
    /// entry point is the post-solve completion screen. Hidden when the player
    /// isn't signed in to Game Center.
    @ViewBuilder
    private var leaderboardRow: some View {
        if gameCenter.isAuthenticated {
            Button {
                gameCenter.showWeeklyMiniLeaderboard()
            } label: {
                moreRow("list.number", "Weekly leaderboard", "This week's fastest Mini times")
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityHint("Opens Game Center")
        }
    }

    /// A standing "Write a review" link, for players who have solved at
    /// least one puzzle. The system prompt after a solve only collects
    /// stars — 49 ratings, 0 written reviews as of 2026-11-22 — and the only
    /// other way to the write page was a row in Settings. A link the player
    /// chooses, never a prompt of our own (Guideline 5.6.1).
    @ViewBuilder
    private var reviewRow: some View {
        if !isDayOne {
            Button {
                analytics.log(.reviewLinkTapped(source: "profile"))
                openURL(AppLinks.review)
            } label: {
                moreRow("square.and.pencil", "Write a review", "Help others find the app")
            }
            .buttonStyle(PressableCardStyle())
            .accessibilityHint("Opens the App Store")
        }
    }

    /// `GameRow`'s own padding, so the two kinds of row share their edges.
    private func moreRow(_ symbol: String, _ title: String, _ detail: String) -> some View {
        CoverRow(symbol: symbol, tint: .secondary, title: title, subtitle: detail)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, 12)
            .elevatedCard()
    }

    // MARK: - Challenges

    /// The friend-challenge ledger, previewed. Hidden until there is something
    /// to show: a "Challenges" heading over an empty card advertises a feature
    /// by its absence, and the completion screen is where the invitation to
    /// send one actually belongs.
    @ViewBuilder
    private var challengesSection: some View {
        let recent = Array(challengeHistory.entries.prefix(3))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Challenges") {
                    Button {
                        showChallengeHistory = true
                    } label: {
                        sectionLink("See all")
                    }
                    .buttonStyle(.plain)
                }
                CardStack {
                    // Every row leads to the same place — the full list is
                    // where replay and rematch live.
                    ForEach(recent) { entry in
                        Button {
                            showChallengeHistory = true
                        } label: {
                            ChallengeHistoryRow(entry: entry)
                                .elevatedCard()
                        }
                        .buttonStyle(PressableCardStyle())
                    }
                }
            }
        }
    }

    // MARK: - Data

    /// Every book, the next one, and the Journey to show: the first not walked.
    private func refreshProgress() {
        let records = (try? modelContext.fetch(FetchDescriptor<PuzzleRecord>())) ?? []
        let solved = Set(records.filter(\.isCompleted).map(\.puzzleID))
        let recordsByID = records.byPuzzleID
        books = BibleJourney.progress(completedPuzzleIDs: solved, puzzles: puzzleProvider.allPuzzles)
        nextBook = BibleJourney.next(in: books, toPlay: BibleJourney.booksToPlay(
            provider: puzzleProvider, recordsByID: recordsByID,
            access: PuzzleAccess(
                provider: puzzleProvider, challengedIDs: challengeService.pendingPuzzleIDs,
                dailyLimit: .current(provider: puzzleProvider, recordsByID: recordsByID)
            ),
            isPremium: store.isPremium
        ))
        journey = BeginnerPath.currentJourney(
            provider: puzzleProvider, recordsByID: recordsByID,
            totalCompleted: profile.totalPuzzlesCompleted
        )
        journeyProgress = journey.map { QuestProgress(quest: $0, recordsByID: recordsByID) }
        firstPuzzle = BeginnerPath.leadsToday(
            provider: puzzleProvider, recordsByID: recordsByID,
            totalCompleted: profile.totalPuzzlesCompleted
        ) ? BeginnerPath.next(provider: puzzleProvider, recordsByID: recordsByID)
          : puzzleProvider.dailyPuzzle()
        hasOwnVerses = !memoryVerses.candidates(
            completedPuzzleIDs: solved, puzzles: puzzleProvider.allPuzzles
        ).isEmpty
    }

    /// The name the player chose, or nil while it is still the placeholder
    /// onboarding and the challenge prompt fall back to.
    private var chosenName: String? {
        let trimmed = profile.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != ChallengeService.placeholderName else { return nil }
        return trimmed
    }

    private func commitRename() {
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // The challenge prompt's cap: the name rides in challenge links and on
        // family boards, and only this door let a longer one through.
        profile.username = String(trimmed.prefix(20))
    }
}

// MARK: - Avatar

/// The player's initial in serif on an ink disc, as the canvas draws it;
/// without a name, a neutral disc with the person glyph.
private struct Avatar: View {
    let name: String

    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 64

    private var initial: String? {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .first
            .map { String($0).uppercased() }
    }

    var body: some View {
        ZStack {
            if let initial {
                Circle().fill(Theme.ink)
                Text(initial)
                    .font(.scripture(.title, weight: .semibold))
                    .foregroundStyle(Theme.onInk)
            } else {
                Circle().fill(Color.primary.opacity(0.06))
                Image(systemName: "person.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
