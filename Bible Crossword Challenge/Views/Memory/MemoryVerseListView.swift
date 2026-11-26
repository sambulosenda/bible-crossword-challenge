//
//  MemoryVerseListView.swift
//  Bible Crossword Challenge
//
//  The memory-verse shelf: what's due for review, what's still being learned,
//  what's mastered, and the verses met in solved puzzles that could be next.
//  "Seen" is derived on demand from completed records — the BibleJourney
//  pattern, no stored history.
//

import SwiftUI
import SwiftData

/// Navigation value pushing the verse list from Today.
struct MemoryRoute: Hashable {
    /// `memory_list_opened.source`. One destination serves every door now the
    /// Verses screen is pushed on Today's stack rather than owning a tab.
    var source: String = "home_card"
}

struct MemoryVerseListView: View {
    /// Which surface pushed it — `home_card` from Today, `read_tab` from Read.
    var source: String = "home_card"

    @Environment(\.memoryVerses) private var memoryVerses
    @Environment(\.puzzleProvider) private var puzzleProvider
    @Environment(\.analytics) private var analytics
    @Environment(\.scripture) private var scripture
    @Environment(\.scriptureAudio) private var audio
    @Environment(StoreService.self) private var store
    @Query private var records: [PuzzleRecord]
    @State private var recallPause = true
    @State private var didLogOpen = false

    /// Well-known verses offered when the player's puzzles haven't given them
    /// any yet. Read from the bundled Bible once it has loaded, so the text
    /// matches the reader's word for word.
    @State private var starters: [MemoryVerseStore.Candidate] = []

    /// Short, widely memorized, and each within `MemoryCloze`'s length limit
    /// — anything that fails it is dropped rather than shown. Not Psalm 23:1:
    /// this translation opens it with the heading "A Psalm of David."
    private static let starterReferences = [
        "John 3:16", "Matthew 11:28", "Philippians 4:13", "Proverbs 3:5",
        "Joshua 1:9", "Psalm 119:105", "Romans 8:28", "Isaiah 40:31",
    ]

    /// A just-started candidate, pushed via a local destination because the
    /// start is gated — a plain `NavigationLink` couldn't check the shelf first.
    @State private var startedKey: String?

    private var candidates: [MemoryVerseStore.Candidate] {
        let completed = Set(records.filter(\.isCompleted).map(\.puzzleID))
        return memoryVerses.candidates(completedPuzzleIDs: completed, puzzles: puzzleProvider.allPuzzles)
    }

    private var due: [MemoryVerseStore.Entry] { memoryVerses.entries.filter { memoryVerses.isDue($0) } }
    private var learning: [MemoryVerseStore.Entry] {
        memoryVerses.entries.filter { !memoryVerses.isDue($0) && !$0.isMastered }
    }
    private var mastered: [MemoryVerseStore.Entry] {
        memoryVerses.entries.filter { !memoryVerses.isDue($0) && $0.isMastered }
    }

    private static let playlistSessionID = "playlist:memory"

    /// Due verses first when any are waiting for review; otherwise every held
    /// verse in canonical order so a player can still review hands-free anytime.
    private var playableVerses: [ScriptureAudio.PlaylistVerse] {
        let ordered: [MemoryVerseStore.Entry] = due.isEmpty
            ? (learning + mastered).sorted { canonSort($0.reference, $1.reference) }
            : due.sorted { dueSort($0, $1) }
        return ordered.map { ScriptureAudio.PlaylistVerse(reference: $0.reference, text: $0.verseText) }
    }

    private func togglePlaylist() {
        if audio.isActive(sessionID: Self.playlistSessionID) {
            audio.stop()
            return
        }
        startPlaylist()
    }

    private func startPlaylist() {
        let verses = playableVerses
        guard !verses.isEmpty else { return }
        audio.speakPlaylist(sessionID: Self.playlistSessionID, verses: verses, recallPause: recallPause)
        analytics.log(.audioPlayed(
            source: "memory_list",
            mode: recallPause ? "playlist_recall" : "playlist_read",
            count: verses.count
        ))
    }

    private var handsFreePlayerBar: some View {
        VStack(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(audio.currentLabel ?? "Memory Verses")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(audio.currentItemIndex + 1) of \(max(audio.totalItems, 1)) · \(recallPause ? "Recall pause" : "Read aloud")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: Theme.Spacing.s)
                Button {
                    recallPause.toggle()
                    startPlaylist()
                } label: {
                    Text(recallPause ? "Recall" : "Read")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.accent.opacity(0.14), in: .capsule)
                        .foregroundStyle(Theme.accent)
                }
                .accessibilityLabel(recallPause ? "Recall pause mode" : "Read aloud mode")
                .accessibilityHint("Switches between pausing before each verse and reading straight through")

                Button {
                    audio.speed = audio.speed.next
                } label: {
                    Text(audio.speed.label)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.08), in: .capsule)
                        .foregroundStyle(.primary)
                }
                .accessibilityLabel("Reading speed \(audio.speed.label)")

                Button {
                    audio.stop()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Stop listening")
            }

            HStack(spacing: Theme.Spacing.xl) {
                Button {
                    audio.skipItem(by: -1)
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.body)
                        .frame(width: 36, height: 32)
                }
                .disabled(audio.currentItemIndex == 0)
                .accessibilityLabel("Previous verse")

                Button {
                    audio.togglePause()
                } label: {
                    Image(systemName: audio.isPaused ? "play.fill" : "pause.fill")
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 32)
                }
                .accessibilityLabel(audio.isPaused ? "Resume" : "Pause")

                Button {
                    audio.skipItem(by: 1)
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.body)
                        .frame(width: 36, height: 32)
                }
                .disabled(audio.currentItemIndex >= max(audio.totalItems - 1, 0))
                .accessibilityLabel("Next verse")
            }
            .foregroundStyle(.primary)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s + 2)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.s)
        .frame(maxWidth: 560)
    }

    /// A free player holding `freeVerseLimit` unmastered verses. The cap stays;
    /// what it opened changed. It used to open the paywall — 70 times from 10
    /// players in the 30 days to 2026-10-03, with no taps — so now the list
    /// says how to make room instead, before anyone taps.
    private var shelfFull: Bool { !memoryVerses.canStartNewVerse(isPremium: store.isPremium) }

    var body: some View {
        Group {
            // Empty only until the starters load: "Choose a verse" on the
            // Verses tab used to land a player with no solved puzzles on a
            // screen with nothing to choose.
            if memoryVerses.entries.isEmpty && candidates.isEmpty && unheldStarters.isEmpty {
                emptyState
            } else {
                verseList
            }
        }
        .navigationTitle("Memory Verses")
        .navigationBarTitleDisplayMode(.large)
        .background(Theme.background)
        .toolbar {
            if !playableVerses.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    let listening = audio.isActive(sessionID: Self.playlistSessionID)
                    Button {
                        togglePlaylist()
                    } label: {
                        Label(
                            listening ? "Stop listening" : (due.isEmpty ? "Listen to verses" : "Listen to due verses"),
                            systemImage: listening ? "speaker.wave.2.fill" : "headphones"
                        )
                    }
                    .tint(listening ? Theme.accent : nil)
                    .accessibilityHint(listening
                        ? "Stops hands-free playback"
                        : "Plays your verses hands-free with recall pauses")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if audio.isActive(sessionID: Self.playlistSessionID) {
                handsFreePlayerBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: audio.isActive(sessionID: Self.playlistSessionID))
        .onAppear {
            guard !didLogOpen else { return }
            didLogOpen = true
            analytics.log(.memoryListOpened(source: source))
        }
        .onDisappear {
            audio.stopIfActive(sessionID: Self.playlistSessionID)
        }
        .task {
            await scripture.preload()
            starters = Self.starterReferences.compactMap { reference in
                guard let ref = ScriptureRef(reference), let verse = ref.verse,
                      let text = scripture.chapter(ref)?.chapter.verses.first(where: { $0.number == verse })?.text,
                      MemoryCloze.isEligible(verseText: text) else { return nil }
                return MemoryVerseStore.Candidate(reference: reference, verseText: text)
            }
        }
        .navigationDestination(isPresented: Binding(
            get: { startedKey != nil },
            set: { if !$0 { startedKey = nil } }
        )) {
            if let startedKey {
                MemoryPracticeView(referenceKey: startedKey, source: "list")
            }
        }
    }

    private var verseList: some View {
        List {
            if !due.isEmpty {
                Section("Due for review") {
                    ForEach(due.sorted { dueSort($0, $1) }) { entryRow($0, isDue: true) }
                }
            }
            if !learning.isEmpty {
                Section("Learning") {
                    ForEach(learning.sorted { canonSort($0.reference, $1.reference) }) { entryRow($0, isDue: false) }
                }
            }
            if !mastered.isEmpty {
                Section("Mastered") {
                    ForEach(mastered.sorted { canonSort($0.reference, $1.reference) }) { entryRow($0, isDue: false) }
                }
            }
            if !candidates.isEmpty {
                Section {
                    // First in the section, not the footer: the footer sits
                    // under every candidate, and a list this long hides it
                    // below the rows it explains.
                    if shelfFull { shelfFullNote }
                    ForEach(candidates.sorted { canonSort($0.reference, $1.reference) }) { candidateRow($0) }
                } header: {
                    Text("From your solved puzzles")
                } footer: {
                    Text("Every puzzle you solve adds its verse here.")
                }
            }
            // Only while the puzzles have offered nothing to start: once they
            // have, those verses are the point of the list.
            if candidates.isEmpty && !unheldStarters.isEmpty {
                Section {
                    if shelfFull { shelfFullNote }
                    ForEach(unheldStarters) { candidateRow($0, source: "starter") }
                } header: {
                    Text("Verses to start with")
                } footer: {
                    Text("Every puzzle you solve adds its verse here too.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        // Readable column on iPad, matching LibraryView's lists.
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Rows

    private func entryRow(_ entry: MemoryVerseStore.Entry, isDue: Bool) -> some View {
        NavigationLink(value: MemoryPracticeRoute(referenceKey: entry.referenceKey)) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.s) {
                    Text(entry.reference)
                        .font(.headline)
                    if isDue {
                        // Ink on grey like the level-up chip: a status. The
                        // row itself is the action.
                        Text("Review")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, Theme.Spacing.s)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.08), in: .capsule)
                            .foregroundStyle(.primary)
                    } else if entry.isMastered {
                        Image(systemName: "medal.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    } else if let at = memoryVerses.levelUpAvailableAt(entry) {
                        // The anti-grind wait, said out loud: a flawless round
                        // inside it practices but doesn't level.
                        Text("Level up in \(TimeFormat.countdown(at.timeIntervalSinceNow))")
                            .font(.caption2.weight(.bold))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, Theme.Spacing.s)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.08), in: .capsule)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    MasteryDots(level: entry.level)
                }
                Text(entry.verseText)
                    .font(.scripture(.subheadline))
                    .foregroundStyle(.secondary)
                    // Two lines, as Mail and Messages preview: at one, iPhone
                    // Duo closed showed about 20 characters of the verse.
                    .lineLimit(2)
            }
            .padding(.vertical, Theme.Spacing.xs)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                memoryVerses.remove(referenceKey: entry.referenceKey)
            } label: {
                Label("Remove", systemImage: "trash")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entryAccessibilityLabel(entry, isDue: isDue))
    }

    private func candidateRow(_ candidate: MemoryVerseStore.Candidate, source: String = "list") -> some View {
        Button {
            startCandidate(candidate, source: source)
        } label: {
            HStack(spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(candidate.reference)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(candidate.verseText)
                        .font(.scripture(.subheadline))
                        .foregroundStyle(.secondary)
                        // Two lines: beside the Start pill on iPhone Duo
                        // closed, one held "For God so loved the world th…".
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                // The App Store's "Get": blue on a grey capsule. Five solid
                // black pills down the list were the heaviest marks on the
                // screen (2026-11-04); a repeated row action should be quiet.
                Text("Start")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(shelfFull ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Theme.accent))
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, 6)
                    .background(Color(.tertiarySystemFill), in: .capsule)
            }
            .padding(.vertical, Theme.Spacing.xs)
        }
        // Plain, or the row's .primary/.secondary hierarchy resolves against
        // the button tint and the whole row reads accent-blue.
        .buttonStyle(.plain)
        .disabled(shelfFull)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Start memorizing \(candidate.reference). \(candidate.verseText)")
    }

    private var shelfFullNote: some View {
        Label(
            "You can learn \(MemoryVerseStore.freeVerseLimit) verses at a time. Master one to make room for the next.",
            systemImage: "brain"
        )
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.vertical, Theme.Spacing.xs)
    }

    /// Starters the player hasn't already begun.
    private var unheldStarters: [MemoryVerseStore.Candidate] {
        starters.filter { memoryVerses.entry(for: $0.id) == nil }
    }

    private func startCandidate(_ candidate: MemoryVerseStore.Candidate, source: String = "list") {
        guard !shelfFull else { return }
        let entry = memoryVerses.start(reference: candidate.reference, verseText: candidate.verseText)
        analytics.log(.memoryVerseAdded(reference: candidate.reference, source: source))
        startedKey = entry.referenceKey
    }

    // MARK: - Empty state

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No verses yet", systemImage: "text.book.closed")
        } description: {
            Text("Verses you meet in puzzles collect here. Solve today's puzzle to add its verse.")
        }
    }

    // MARK: - Ordering

    /// Due section: most overdue first.
    private func dueSort(_ a: MemoryVerseStore.Entry, _ b: MemoryVerseStore.Entry) -> Bool {
        let aDue = memoryVerses.dueDate(a) ?? .distantPast
        let bDue = memoryVerses.dueDate(b) ?? .distantPast
        return aDue < bDue
    }

    /// Everything else reads in canon order, like the Journey map.
    private func canonSort(_ a: String, _ b: String) -> Bool {
        let aPos = canonPosition(a)
        let bPos = canonPosition(b)
        if aPos != bPos { return aPos < bPos }
        return a < b
    }

    private func canonPosition(_ reference: String) -> Int {
        guard let ref = ScriptureRef(reference) else { return Int.max }
        return BibleCanon.position(of: ref.book)
    }

    private func entryAccessibilityLabel(_ entry: MemoryVerseStore.Entry, isDue: Bool) -> String {
        var parts = [entry.reference]
        if entry.isMastered {
            parts.append("Mastered")
        } else {
            parts.append("Level \(entry.level) of \(MemoryVerseStore.masteredLevel)")
        }
        if isDue { parts.append("Due for review") }
        if let at = memoryVerses.levelUpAvailableAt(entry) {
            parts.append("Next level-up in \(TimeFormat.countdown(at.timeIntervalSinceNow))")
        }
        return parts.joined(separator: ". ")
    }
}

// MARK: - Home card

/// The Today-screen doorway into the mode. Quietly informational, one line —
/// this sits below the achievement card and must not out-shout the daily.
struct MemoryVerseCard: View {
    let dueCount: Int
    let activeCount: Int
    /// How many of `activeCount` are mastered.
    var masteredCount = 0
    /// The soonest review not yet due, for the all-caught-up line.
    var nextReview: Date? = nil
    /// A verse on the shelf that has never been practised — playable now,
    /// though no review is "due" on it.
    var hasUnpracticed = false
    /// Off on Today, where the "Keep going" header above names the group.
    var showsKicker = true

    var body: some View {
        NavigationLink(value: MemoryRoute()) {
            // A cover row like the Journey and badge rows it sits with. No
            // bar since 2026-11-04: it was the only one on Today, and the
            // subtitle already says where the verses stand.
            CoverRow(
                symbol: "brain.fill",
                tint: FeatureTint.memory,
                title: headline,
                subtitle: subtitle
            )
            .cardRowPadding()
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Memory verses. \(headline). \(subtitle)")
    }

    private var headline: String {
        if dueCount > 0 { return dueCount == 1 ? "1 verse due for review" : "\(dueCount) verses due for review" }
        // Without the kicker the headline has to say what the card is — a
        // name, like its neighbours on Today ("Beginnings", "Bible
        // Beginner"), not an instruction; the subtitle says what to do.
        if activeCount > 0 { return showsKicker ? "Keep your verses fresh" : "Memory verses" }
        return showsKicker ? "Learn a verse by heart" : "Memory verses"
    }

    /// Where the player's verses stand — "2 learning · 1 mastered · next
    /// review tomorrow" — rather than how the mode works. "Blanks grow as you
    /// master each verse" told someone with verses on the shelf the same thing
    /// every day; the row is a status line for a habit, like the streak.
    private var subtitle: String {
        guard activeCount > 0 else { return "Pick one from a puzzle you solved" }
        let learning = activeCount - masteredCount
        var parts: [String] = []
        if learning > 0 { parts.append("\(learning) learning") }
        if masteredCount > 0 { parts.append("\(masteredCount) mastered") }
        if dueCount == 0 {
            if hasUnpracticed {
                parts.append("ready to practice")
            } else if let nextReview {
                parts.append("next review \(Self.relativeDay(nextReview))")
            }
        }
        return parts.joined(separator: " · ")
    }

    static func relativeDay(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "later today" }
        if calendar.isDateInTomorrow(date) { return "tomorrow" }
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
        ).day ?? 0
        if days < 7 { return "on \(date.formatted(.dateTime.weekday(.wide)))" }
        return "on \(date.formatted(.dateTime.month(.abbreviated).day()))"
    }
}
