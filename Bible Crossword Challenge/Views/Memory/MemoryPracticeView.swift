//
//  MemoryPracticeView.swift
//  Bible Crossword Challenge
//
//  The memory-verse practice session: the verse-shaped grid with this level's
//  words blanked, played through the unchanged crossword engine and components.
//
//  Deliberately a light host, not `CrosswordGameView` — no PuzzleRecord, no
//  timer, no streaks, no achievements. A session is one to three minutes;
//  abandoning it just discards the grid, and mastery lives in
//  `MemoryVerseStore` alone.
//

import SwiftUI
import TipKit

/// Navigation value pushing a practice session for a held verse.
struct MemoryPracticeRoute: Hashable {
    let referenceKey: String
    /// Which surface pushed the session — `memory_verse_started.source`.
    var source: String = "list"
}

struct MemoryPracticeView: View {
    let referenceKey: String
    /// Which surface opened the session — `memory_verse_started.source`.
    var source: String = "list"

    @Environment(\.memoryVerses) private var memoryVerses
    @Environment(\.analytics) private var analytics
    @Environment(\.scriptureAudio) private var audio
    @Environment(\.dismiss) private var dismiss
    @AppStorage("autoCheckErrors") private var autoCheckErrors = false

    @State private var vm: GameViewModel?
    @State private var built: MemoryCloze.Built?
    @State private var showPeek = false
    @State private var outcome: MemoryVerseStore.CompletionOutcome?
    @State private var didLogStart = false

    /// Keeps the screen focused so a hardware keyboard can type into the grid.
    @FocusState private var gridFocused: Bool

    private var entry: MemoryVerseStore.Entry? { memoryVerses.entry(for: referenceKey) }

    var body: some View {
        Group {
            if let vm, let built, let entry {
                session(vm: vm, built: built, entry: entry)
            } else {
                // Only reachable if the stored verse text stopped fitting the
                // layout — which build-time bounds make effectively impossible.
                ContentUnavailableView(
                    "This verse can't be practiced",
                    systemImage: "text.book.closed",
                    description: Text("Choose another verse from your list.")
                )
            }
        }
        .navigationTitle(entry?.reference ?? "Memory Verse")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .background(Theme.background)
        .onAppear { setUpIfNeeded() }
        .onDisappear {
            audio.stopIfActive(sessionID: recallSessionID)
            audio.stopIfActive(sessionID: peekSessionID)
        }
        .sheet(isPresented: $showPeek, onDismiss: {
            audio.stopIfActive(sessionID: peekSessionID)
        }) { peekSheet }
        .sheet(item: $outcome) { completionSheet($0) }
    }

    private func setUpIfNeeded() {
        guard vm == nil, let entry,
              let built = MemoryCloze.build(
                reference: entry.reference,
                verseText: entry.verseText,
                level: entry.playLevel
              ) else { return }
        let model = GameViewModel(puzzle: built.puzzle)
        model.autoCheck = autoCheckErrors
        model.restore(built.prefill)
        // Land on the first blanked word, not cell (0,0) of a revealed one.
        if let firstBlank = model.acrossSlots.first(where: { built.blankedWordIndices.contains($0.number - 1) }) {
            model.select(slot: firstBlank)
        }
        // Weak: the model keeps this closure, so a strong capture kept every
        // practice session's model (and grid) alive after it closed.
        model.onComplete = { [weak model] _ in
            guard let model else { return }
            finishSession(model: model, entry: entry)
        }
        self.built = built
        self.vm = model

        if !didLogStart {
            didLogStart = true
            analytics.log(.memoryVerseStarted(reference: entry.reference, level: entry.playLevel, source: source))
        }

        #if DEBUG
        // The game screen's `-uiAutoSolve`, for the Daily Bread UI test. After
        // the start is logged, so the event order matches a real round.
        // A beat late: the completion sheet can't present mid-push.
        if ProcessInfo.processInfo.arguments.contains("-uiAutoSolve") {
            Task { [weak model] in
                try? await Task.sleep(for: .seconds(1))
                model?.autoSolve()
            }
        }
        #endif
    }

    private func finishSession(model: GameViewModel, entry: MemoryVerseStore.Entry) {
        let result = memoryVerses.recordCompletion(
            referenceKey: entry.referenceKey,
            hintFree: model.hintsUsed == 0
        )
        analytics.log(.memoryVerseCompleted(
            reference: entry.reference,
            level: entry.playLevel,
            leveledUp: result.leveledUp,
            hintsUsed: model.hintsUsed,
            source: source
        ))
        if result.mastered {
            analytics.log(.memoryVerseMastered(reference: entry.reference))
        }
        outcome = result
    }

    // MARK: - Session

    /// The width of the verse, clue and keypad column in the wide layout —
    /// the same keypad width the game screen gives its side column.
    private static let sideColumnWidth: CGFloat = 400

    private func session(vm: GameViewModel, built: MemoryCloze.Built, entry: MemoryVerseStore.Entry) -> some View {
        GeometryReader { proxy in
            // Wide and roomy — iPhone Duo open, iPad in landscape — the grid
            // takes the full height beside a column of verse, clue and keys.
            // Stacked there, the keypad took the bottom third and the grid
            // shrank to ~27pt cells in a corner of an empty page, with the
            // clue's two arrows 900pt apart.
            let wide = proxy.size.width > proxy.size.height
                && proxy.size.width >= Self.sideColumnWidth * 1.75
            if wide {
                HStack(spacing: 0) {
                    CrosswordGridView(vm: vm)
                        .padding(Theme.Spacing.m)
                        .frame(maxHeight: .infinity)
                    VStack(spacing: 0) {
                        MemoryVersePanel(vm: vm, built: built)
                            .padding(Theme.Spacing.l)
                        Spacer(minLength: 0)
                        // Not the clue bar: its clue ("John 3:16 — word 4 of
                        // 27") said again what the verse above already shows,
                        // with the arrows at its two ends. Here the arrows sit
                        // either side of the one fact the verse doesn't give.
                        WordStepper(vm: vm)
                        LetterKeyboardView(
                            onLetter: { vm.enter($0) },
                            onDelete: { vm.delete() }
                        )
                    }
                    .frame(width: Self.sideColumnWidth)
                    .entryPanel(beside: true)
                }
            } else {
                VStack(spacing: 0) {
                    CrosswordGridView(vm: vm)
                        .padding(Theme.Spacing.m)
                        .frame(maxHeight: .infinity)

                    // The puzzle screen's own layout: the board on its grey,
                    // what's asked and the keys on the panel (2026-12-29).
                    VStack(spacing: 0) {
                        VersePrompt(vm: vm, built: built)
                        LetterKeyboardView(
                            onLetter: { vm.enter($0) },
                            onDelete: { vm.delete() }
                        )
                    }
                    .entryPanel()
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($gridFocused)
        .onKeyPress(characters: .letters, phases: .down) { press in
            guard let letter = press.characters.first else { return .ignored }
            vm.enter(letter)
            return .handled
        }
        .onKeyPress(.delete, phases: .down) { _ in
            vm.delete()
            return .handled
        }
        .onAppear { gridFocused = true }
        .background(Theme.boardGround.ignoresSafeArea())
        .toolbar {
            // Over the board as the clock and title are on a puzzle. It was a
            // line of its own under the bar, with the level a second time as
            // dots.
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(entry.reference)
                        .font(.headline)
                    Text(headerText(built: built, entry: entry))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .topBarTrailing) {
                let listening = audio.isActive(sessionID: recallSessionID)
                Button {
                    if !listening {
                        analytics.log(.audioPlayed(source: "memory_practice", mode: "recall", count: 1))
                    }
                    audio.speakRecall(
                        sessionID: recallSessionID,
                        reference: entry.reference,
                        verseText: entry.verseText,
                        blankedWordIndices: remainingBlankIndices(vm: vm, built: built)
                    )
                } label: {
                    Label(
                        listening ? "Stop recall audio" : "Listen & Recall",
                        systemImage: listening ? "stop.circle.fill" : "speaker.wave.2"
                    )
                }
                .tint(listening ? Theme.accent : nil)
                .accessibilityHint(listening
                    ? "Stops reading the verse"
                    : "Reads visible words aloud and pauses on hidden blanks")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        vm.revealLetter()
                    } label: {
                        Label("Reveal a Letter", systemImage: "lightbulb")
                    }
                    Button {
                        vm.noteVerseHint()
                        showPeek = true
                    } label: {
                        Label("Peek at the Verse", systemImage: "book")
                    }
                } label: {
                    Label("Hints", systemImage: "lightbulb")
                }
            }
        }
    }

    /// What this session asks: the one line that frames the grid as practice
    /// rather than a puzzle.
    private func headerText(built: MemoryCloze.Built, entry: MemoryVerseStore.Entry) -> String {
        if built.blankedWordIndices.count == built.wordCount {
            return "Every word from memory"
        }
        let hidden = built.blankedWordIndices.count
        return "Level \(entry.level) · \(hidden) \(hidden == 1 ? "word" : "words") hidden"
    }

    // MARK: - Peek

    /// The whole verse, readable, then back to the grid. Free, but it forfeits
    /// the level-up — recall the player didn't do isn't recall.
    private var peekSheet: some View {
        FittedSheet {
            if let entry {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text(entry.verseText)
                        .font(.scripture(.title3))
                        .lineSpacing(5)
                    Text(entry.reference)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.m)
                .elevatedCard()
                .accessibilityElement(children: .combine)

                let listening = audio.isActive(sessionID: peekSessionID)
                Button {
                    if !listening {
                        analytics.log(.audioPlayed(source: "memory_practice", mode: "verse", count: 1))
                    }
                    audio.speakVerse(
                        sessionID: peekSessionID,
                        reference: entry.reference,
                        text: entry.verseText
                    )
                } label: {
                    Label(
                        listening ? "Stop listening" : "Listen to verse",
                        systemImage: listening ? "stop.circle.fill" : "speaker.wave.2"
                    )
                }
                .buttonStyle(.pillTonal)
                .popoverTip(NaturalVoiceTip())
            }
            Text("Peeking keeps this round from raising your level.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Completion

    /// The verse whole again, on the blue card every finished round gets.
    private func completionSheet(_ result: MemoryVerseStore.CompletionOutcome) -> some View {
        FittedSheet {
            VStack(spacing: Theme.Spacing.m) {
                Label(completionTitle(result), systemImage: "checkmark.circle.fill")
                    .font(.headline)
                if let entry {
                    Text(entry.verseText)
                        .font(.scripture(.title2, weight: .semibold))
                        .lineSpacing(4)
                    Text(entry.reference)
                        .font(.subheadline.weight(.semibold))
                }
                MasteryDots(level: result.newLevel, animateTo: result.leveledUp, isOnColor: true)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.xl)
            .heroCard()

            Text(completionDetail(result))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.Spacing.s)

            Button("Done") {
                outcome = nil
                dismiss()
            }
            .buttonStyle(.pillAccent)
        }
        .interactiveDismissDisabled()
    }

    private func completionTitle(_ result: MemoryVerseStore.CompletionOutcome) -> String {
        if result.mastered { return "You know this verse by heart" }
        if result.leveledUp { return "Level \(result.newLevel) reached" }
        return "Verse complete"
    }

    private func completionDetail(_ result: MemoryVerseStore.CompletionOutcome) -> String {
        if result.mastered {
            return "Mastered. It stays in your list for an occasional full-recall review."
        }
        if result.leveledUp {
            return "Next time, more of the verse is up to you. It'll be due for review in \(reviewDaysText)."
        }
        if let vm, vm.hintsUsed > 0 {
            return "Practiced with hints — finish a round without them to raise your level."
        }
        // The spacing held the level. Say how long, or a flawless round that
        // "didn't count" reads as a bug and the next attempt is a re-run now.
        if let entry, let at = memoryVerses.levelUpAvailableAt(entry) {
            let wait = TimeFormat.countdown(at.timeIntervalSinceNow)
            return "Flawless. Level-ups need a break between rounds — the next one counts in \(wait)."
        }
        return "Practiced. Come back after a break to raise your level."
    }

    private var reviewDaysText: String {
        guard let entry, let due = memoryVerses.dueDate(entry), let last = entry.lastPracticedAt else {
            return "a day"
        }
        let days = max(1, Calendar.current.dateComponents([.day], from: last, to: due).day ?? 1)
        return days == 1 ? "a day" : "\(days) days"
    }

    // MARK: - Audio

    private var recallSessionID: String { "recall:\(referenceKey)" }
    private var peekSessionID: String { "peek:\(referenceKey)" }

    /// Blanked words the player hasn't solved yet, so Listen & Recall speaks
    /// every word already recalled and pauses only on the blanks still open.
    private func remainingBlankIndices(vm: GameViewModel, built: MemoryCloze.Built) -> Set<Int> {
        let slots = vm.allSlots.sorted { $0.number < $1.number }
        var remaining: Set<Int> = []
        for idx in built.blankedWordIndices {
            guard slots.indices.contains(idx) else { continue }
            let solved = slots[idx].positions.allSatisfy { vm.grid[$0.row][$0.col].isCorrect }
            if !solved { remaining.insert(idx) }
        }
        return remaining
    }
}

/// A sheet as tall as what's in it; the system caps it at the screen, where it
/// scrolls.
private struct FittedSheet<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.m) { content }
                .padding(Theme.Spacing.m)
                .padding(.top, Theme.Spacing.s)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.background)
        .onScrollGeometryChange(for: CGFloat.self) { @Sendable geometry in
            // The bottom safe area is the system's to add.
            geometry.contentSize.height + geometry.contentInsets.top
        } action: { _, new in
            height = new
        }
        .presentationDetents([.height(max(height, 240))])
    }
}

/// `sheet(item:)` needs identity; the outcome of one completion is one moment.
extension MemoryVerseStore.CompletionOutcome: Identifiable {
    var id: String { "\(newLevel)-\(leveledUp)" }
}

// MARK: - Mastery dots

/// Five dots, one per mastery level — the mode's progress glyph, shared by the
/// practice header, the completion sheet, and the verse list rows.
struct MasteryDots: View {
    let level: Int
    /// Pop the newest dot in — the completion sheet's level-up beat.
    var animateTo: Bool = false
    /// White, for the blue card.
    var isOnColor = false

    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...MemoryVerseStore.masteredLevel, id: \.self) { dot in
                Circle()
                    // Ink, not blue (2026-11-04): a level is a status, and
                    // blue means "tap this".
                    .fill(isOnColor
                        ? Color.white.opacity(dot <= level ? 1 : 0.34)
                        : dot <= level ? Theme.ink : Color(.tertiarySystemFill))
                    .frame(width: 8, height: 8)
                    .scaleEffect(pops && dot == level && !shown ? 0.1 : 1)
            }
        }
        .onAppear {
            guard pops else { return }
            withAnimation(.spring(duration: 0.5, bounce: 0.5).delay(0.3)) { shown = true }
        }
        .accessibilityElement()
        .accessibilityLabel("Mastery level \(level) of \(MemoryVerseStore.masteredLevel)")
    }

    /// The pop is decoration on top of the dot the level-up already fills in,
    /// so Reduce Motion drops it and the dot is simply there.
    private var pops: Bool { animateTo && !reduceMotion }
}

// MARK: - Verse panel

/// The verse as it's being recalled, beside the grid in the wide layout: words
/// still hidden show as blanks, the one being typed is marked, and each fills
/// in as it's solved. On a phone there's no room for it, and the grid alone
/// has always carried the verse.
private struct MemoryVersePanel: View {
    let vm: GameViewModel
    let built: MemoryCloze.Built

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(built.puzzle.reference).kicker()
            Text(RecalledVerse(vm: vm, built: built).text())
                .font(.scripture(.title3))
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(built.puzzle.reference). \(built.blankedWordIndices.count) words to recall")
    }
}

/// The verse with its open words as blanks, filling in letter by letter.
private struct RecalledVerse {
    let vm: GameViewModel
    let built: MemoryCloze.Built

    var slots: [Slot] { vm.allSlots.sorted { $0.number < $1.number } }

    /// `limit` keeps only the words around the one being typed, about that
    /// many characters of them.
    @MainActor
    func text(limit: Int? = nil) -> AttributedString {
        let slots = slots
        let shown = displayWords(slots)
        let active = slots.firstIndex { $0.number == vm.activeSlot?.number }
        let words: [String] = slots.enumerated().map { i, slot in
            guard built.blankedWordIndices.contains(i), !isSolved(slot) else { return shown[i] }
            return vm.letters(in: slot).map { $0.map(String.init) ?? "_" }.joined()
        }
        let range = window(words, around: active ?? 0, limit: limit)
        var text = AttributedString(range.lowerBound > 0 ? "… " : "")
        for i in range {
            if i > range.lowerBound { text += AttributedString(" ") }
            var word = AttributedString(words[i])
            if i == active {
                word.foregroundColor = Theme.accent
                word.underlineStyle = .single
            } else if built.blankedWordIndices.contains(i), !isSolved(slots[i]) {
                word.foregroundColor = .secondary
            }
            text += word
        }
        if range.upperBound < words.count { text += AttributedString(" …") }
        return text
    }

    /// Grown a word at a time on each side, so the open word sits mid-line
    /// with what leads into it and what follows.
    private func window(_ words: [String], around center: Int, limit: Int?) -> Range<Int> {
        guard let limit, words.indices.contains(center) else { return words.indices }
        var low = center, high = center + 1
        var length = words[center].count
        while low > 0 || high < words.count {
            let before = low > 0 ? words[low - 1].count + 1 : nil
            let after = high < words.count ? words[high].count + 1 : nil
            // The shorter side first, so neither runs away with the line.
            let takesBefore = before != nil && (after == nil || center - low <= high - 1 - center)
            let next = (takesBefore ? before : after) ?? 0
            guard length + next <= limit else { break }
            length += next
            if takesBefore { low -= 1 } else { high += 1 }
        }
        return low..<high
    }

    /// The verse's own words, punctuation and case kept, when they line up one
    /// to one with the grid's; the grid's answers otherwise.
    private func displayWords(_ slots: [Slot]) -> [String] {
        let words = built.puzzle.verse.split(separator: " ").map(String.init)
        if words.count == slots.count, words.allSatisfy({ !MemoryCloze.tokenize($0).isEmpty }) { return words }
        return slots.map { $0.answer.capitalized }
    }

    @MainActor
    private func isSolved(_ slot: Slot) -> Bool {
        slot.positions.allSatisfy { vm.grid[$0.row][$0.col].isCorrect }
    }
}

// MARK: - Verse prompt

/// The line of the verse being recalled, over the keys on a phone, with the
/// words either side of it. The clue bar stood here saying "Psalm 23:1 — word
/// 4 of 9", which gave a player nothing to recall from (2026-12-29).
private struct VersePrompt: View {
    let vm: GameViewModel
    let built: MemoryCloze.Built

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let verse = RecalledVerse(vm: vm, built: built)
        let slots = verse.slots
        let index = vm.activeSlot.flatMap { active in slots.firstIndex { $0.id == active.id } }
        HStack(spacing: 0) {
            step("chevron.backward", label: "Previous word", by: -1)
            VStack(spacing: Theme.Spacing.xs) {
                Text(index.map { "Word \($0 + 1) of \(slots.count) · \(slots[$0].length) letters" } ?? " ")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(verse.text(limit: typeSize.isAccessibilitySize ? 28 : 54))
                    .font(.scripture(.title3))
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            step("chevron.forward", label: "Next word", by: 1)
        }
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.top, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.s)
    }

    /// The puzzle screen's clue arrows: a white disc in a full target.
    private func step(_ symbol: String, label: String, by offset: Int) -> some View {
        Button { vm.advanceClue(by: offset) } label: {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 34, height: 34)
                .background(Theme.padKey, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityLabel(label)
    }
}

// MARK: - Word stepper

/// Previous / "Word 4 of 27" / next, centred — the wide layout's stand-in for
/// the clue bar.
private struct WordStepper: View {
    let vm: GameViewModel

    var body: some View {
        let slots = vm.allSlots.sorted { $0.number < $1.number }
        let index = vm.activeSlot.flatMap { active in slots.firstIndex { $0.id == active.id } }
        HStack(spacing: Theme.Spacing.m) {
            Button { vm.advanceClue(by: -1) } label: {
                Image(systemName: "chevron.backward")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Previous word")
            Text(index.map { "Word \($0 + 1) of \(slots.count)" } ?? "Select a word")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(minWidth: 120)
            Button { vm.advanceClue(by: 1) } label: {
                Image(systemName: "chevron.forward")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Next word")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.s)
    }
}
