//
//  VerseHintSheet.swift
//  Bible Crossword Challenge
//
//  The verse hint's sheet: the verse the clue comes from, with the verse on
//  either side for sense, and the chapter one tap away.
//
//  It used to open the whole chapter with the verse flashed. In the 30 days
//  to 2026-09-03 that was 1,490 of the reader's 1,630 opens — 58 players
//  opening it 26 times each — and every one of them was mid-grid looking for
//  an answer, not sitting down to read. Verse first is what that moment
//  asks for; `reader_closed.expanded` says how often the chapter is wanted.
//

import SwiftUI
import TipKit

struct VerseHintSheet: View {
    let target: ReaderRouter.Target
    /// The clue being worked on, shown over the verse with its letters so far:
    /// the sheet covers the board, so without it the player read the verse
    /// from memory of what they were looking for.
    var clue: HintSheet.Clue? = nil

    @Environment(\.scripture) private var scripture
    @Environment(\.analytics) private var analytics
    @Environment(\.scriptureAudio) private var audio
    @Environment(\.dismiss) private var dismiss

    @State private var window: [BibleVerse]?
    @State private var expanded = false
    @State private var detent: PresentationDetent = Self.verseHeight
    @State private var openedAt = Date()

    var body: some View {
        NavigationStack {
            Group {
                if let window {
                    passage(window)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.background)
            .navigationTitle(reference)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if let window, !window.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        let listening = audio.isActive(sessionID: audioSessionID)
                        Button {
                            togglePassageAudio(verses: window)
                        } label: {
                            Label(
                                listening ? "Stop listening" : "Listen",
                                systemImage: listening ? "stop.circle.fill" : "speaker.wave.2"
                            )
                        }
                        .tint(listening ? Theme.accent : nil)
                    }
                }
            }
            .navigationDestination(isPresented: $expanded) {
                // No `source`: this sheet reports the visit, chapter included.
                ChapterReaderView(
                    startBook: target.book,
                    startChapter: target.chapter,
                    highlightVerse: target.verse,
                    // Opened from a clue: the player is mid-solve.
                    showsPuzzleLink: false
                )
            }
        }
        .presentationDetents([Self.verseHeight, .large], selection: $detent)
        .task {
            await scripture.preload()
            window = Self.window(around: target, in: scripture)
        }
        // The chapter wants the room; the verse alone doesn't.
        .onChange(of: expanded) { if expanded { detent = .large } }
        // On the stack, not its root: the root disappears under the pushed
        // chapter too, and this must fire once, when the sheet goes.
        .onDisappear {
            audio.stopIfActive(sessionID: audioSessionID)
            analytics.log(.readerClosed(
                source: target.source,
                seconds: Int(Date().timeIntervalSince(openedAt).rounded()),
                chaptersPaged: 0,
                scrolledPastVerse: false,
                expanded: expanded
            ))
        }
    }

    /// The clue, the verse whole and its neighbours, without a scroll. Half
    /// the screen cut the verse once the clue stood over it.
    private static let verseHeight = PresentationDetent.fraction(0.68)

    private var reference: String { Self.reference(for: target) }
    private var audioSessionID: String { "hint:\(target.id)" }

    private func togglePassageAudio(verses: [BibleVerse]) {
        if !audio.isActive(sessionID: audioSessionID) {
            analytics.log(.audioPlayed(source: "hint_sheet", mode: "verse", count: verses.count))
        }
        let spoken = verses.map(\.text).joined(separator: " ")
        audio.speakVerse(sessionID: audioSessionID, reference: reference, text: spoken)
    }

    static func reference(for target: ReaderRouter.Target) -> String {
        if let verse = target.verse {
            return "\(target.book) \(target.chapter):\(verse)"
        }
        return "\(target.book) \(target.chapter)"
    }

    private func passage(_ verses: [BibleVerse]) -> some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.m) {
                if let clue { clueHeader(clue) }
                VersePassage(target: target, verses: verses, liftsTarget: true)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.bottom, Theme.Spacing.m)
        }
        // Always in reach: under the verses they sat past the sheet's edge.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VerseHintActions(target: target, verses: verses) { expanded = true }
                .frame(maxWidth: 560)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.s)
                .frame(maxWidth: .infinity)
                .background(Theme.background)
        }
    }

    private func clueHeader(_ clue: HintSheet.Clue) -> some View {
        VStack(spacing: 12) {
            Text("\(Text(clue.label).foregroundStyle(.secondary))  \(clue.text)")
                .font(.headline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            AnswerSquares(letters: clue.letters, focus: clue.focus, side: 30)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    /// The deep-linked verse with one on each side; the chapter's first two
    /// verses for a chapter-only reference. Empty if the passage can't be
    /// found, which the caller has already guarded against.
    static func window(around target: ReaderRouter.Target, in scripture: ScriptureProvider) -> [BibleVerse] {
        guard let chapter = scripture.chapter(ScriptureRef(book: target.book, chapter: target.chapter))?.chapter
        else { return [] }
        let verses = chapter.verses
        guard let verse = target.verse,
              let index = verses.firstIndex(where: { $0.number == verse })
        else { return Array(verses.prefix(2)) }
        let lower = max(0, index - 1)
        let upper = min(verses.count - 1, index + 1)
        return Array(verses[lower...upper])
    }
}

/// The passage a verse hint shows, then what can be done with it: the panel
/// that stands beside the board on a wide window. The sheet sets the two apart.
struct VersePassageContent: View {
    let target: ReaderRouter.Target
    let verses: [BibleVerse]
    let onReadChapter: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            VersePassage(target: target, verses: verses)
            VerseHintActions(target: target, verses: verses, onReadChapter: onReadChapter)
        }
    }
}

/// The verse at reading size between its quieter neighbours.
struct VersePassage: View {
    let target: ReaderRouter.Target
    let verses: [BibleVerse]
    /// The verse on a white card and its neighbours on the page around it.
    /// Off in the panel, which is a white card already.
    var liftsTarget = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ForEach(verses) { verse in
                let isTarget = verse.number == (target.verse ?? verses.first?.number)
                if liftsTarget, isTarget {
                    verseRow(verse, isTarget: true)
                        .padding(Theme.Spacing.m)
                        .elevatedCard()
                } else {
                    verseRow(verse, isTarget: isTarget)
                        .padding(.horizontal, liftsTarget ? Theme.Spacing.m : 0)
                }
            }
        }
    }

    /// The verse the clue came from at reading size; its neighbours smaller
    /// and quieter, there for the sense of the line rather than as more to
    /// read.
    private func verseRow(_ verse: BibleVerse, isTarget: Bool) -> some View {
        // Secondary, as the reader sets them: blue means tappable, and a
        // verse number isn't.
        let number = Text("\(verse.number) ")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
        let body = Text(verse.text)
            .font(.scripture(isTarget ? .title3 : .subheadline))
        return (number + body)
            .lineSpacing(isTarget ? 5 : 3)
            .foregroundStyle(isTarget ? .primary : .secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("\(isTarget ? "Verse" : "Nearby verse") \(verse.number). \(verse.text)")
    }
}

/// The chapter, and the memory door, as two equal tiles.
struct VerseHintActions: View {
    let target: ReaderRouter.Target
    let verses: [BibleVerse]
    let onReadChapter: () -> Void

    @Environment(\.analytics) private var analytics
    @Environment(\.memoryVerses) private var memoryVerses
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(StoreService.self) private var store

    private var reference: String { VerseHintSheet.reference(for: target) }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        layout {
            Button(action: onReadChapter) {
                Label("Read the chapter", systemImage: "book")
            }
            .buttonStyle(.actionTile)
            memorizeButton
        }
    }

    /// The verse the clue came from, into memory verses in one tap. This
    /// sheet is where players actually meet the verse (92% of reader opens
    /// in the 30 days to 2026-09-03) and it offered nothing to do with it —
    /// the chapter long-press that does was found by one player in a month.
    /// Adds without leaving the grid; practice waits on Today's card. Absent
    /// when the free shelf is full: a door onto a paywall isn't worth showing
    /// (38 opens, 0 buys in the 30 days to 2026-09-10).
    @ViewBuilder
    private var memorizeButton: some View {
        if let number = target.verse,
           let verse = verses.first(where: { $0.number == number }),
           MemoryCloze.isEligible(verseText: verse.text) {
            if memoryVerses.entry(for: MemoryCloze.referenceKey(reference)) != nil {
                Label("In Memory Verses", systemImage: "checkmark")
                    .modifier(ActionTile())
                    .accessibilityLabel("\(reference) is in your memory verses")
            } else if memoryVerses.canStartNewVerse(isPremium: store.isPremium) {
                Button {
                    memoryVerses.start(reference: reference, verseText: verse.text)
                    analytics.log(.memoryVerseAdded(reference: reference, source: "hint_sheet"))
                } label: {
                    Label("Learn it by heart", systemImage: "brain")
                }
                .buttonStyle(.actionTile)
                .accessibilityHint("Adds the verse to your memory verses")
            }
        }
    }
}

/// The verse hint standing in the keypad's column on a wide window (iPhone
/// Duo unfolded, or folded like a laptop), where the clue list stands: the
/// board stays in view and the keys stay under the thumb, so the player
/// reads the verse beside the word it answers. A sheet covered the board.
///
/// "Read the chapter" opens the whole chapter here too, the verse marked,
/// while the panel has the height to read in: the chapter came up as a
/// sheet over the board (on the Duo folded like a book, over the whole left
/// page) and the keys went dim under it, so reading and solving took turns.
/// Short, as under the Duo folded like a laptop, the panel is a few lines
/// tall and the sheet still carries the chapter.
struct VerseHintPanel: View {
    let target: ReaderRouter.Target
    /// "15 Across · Prophetess who held court under a palm tree": the clue
    /// the list showed in this spot, which the verse now stands in for.
    let clueLine: String?
    /// The whole chapter rather than the verse and its neighbours. Held by
    /// the game: the panel lives in a layout a fold rebuilds.
    let showsChapter: Bool
    let onClose: () -> Void
    /// Opens the chapter here.
    let onReadChapter: () -> Void
    /// Opens the chapter in the full reader, over the board.
    let onOpenReader: () -> Void

    @Environment(\.scripture) private var scripture
    @Environment(\.scriptureAudio) private var audio
    @Environment(\.analytics) private var analytics
    @State private var verses: [BibleVerse]?
    @State private var chapterVerses: [BibleVerse]?
    @State private var height: CGFloat = 0
    /// The passage's edges with more text past them, faded as the board's
    /// are (`EdgeFade`). Cut flat, a line scrolled under the clue line sat
    /// half-sliced against it.
    @State private var overflowing: Edge.Set = []

    /// The least height worth reading a chapter in: about eight lines.
    private static let chapterRoom: CGFloat = 240

    private var title: String {
        showsChapter ? "\(target.book) \(target.chapter)" : VerseHintSheet.reference(for: target)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    if let clueLine {
                        Text(clueLine)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: Theme.Spacing.s)
                if let activeVerses = (showsChapter ? chapterVerses : verses), !activeVerses.isEmpty {
                    let listening = audio.isActive(sessionID: panelAudioSessionID)
                    Button {
                        if !listening {
                            analytics.log(.audioPlayed(source: "hint_panel", mode: "verse", count: activeVerses.count))
                        }
                        let spoken = activeVerses.map(\.text).joined(separator: " ")
                        audio.speakVerse(sessionID: panelAudioSessionID, reference: title, text: spoken)
                    } label: {
                        Image(systemName: listening ? "stop.circle.fill" : "speaker.wave.2")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(listening ? Theme.accent : .secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(listening ? "Stop listening" : "Listen to passage")
                    .popoverTip(NaturalVoiceTip())
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close the verse")
            }
            .padding(.leading, Theme.Spacing.m)
            .padding(.top, Theme.Spacing.xs)

            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        if showsChapter, let chapterVerses {
                            chapter(chapterVerses)
                        } else if let verses {
                            VersePassageContent(target: target, verses: verses) {
                                if height >= Self.chapterRoom { onReadChapter() } else { onOpenReader() }
                            }
                        } else {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.bottom, Theme.Spacing.m)
                }
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: Edge.Set.self) { @Sendable geometry in
                    EdgeFade.overflowingEdges(geometry)
                } action: { _, edges in
                    overflowing = edges
                }
                .mask { EdgeFade(edges: overflowing, depth: 20) }
                // The clue's verse at the top of the column, once the chapter
                // has laid out: asked straight away, the scroll landed short
                // with the verse at the foot of the panel.
                .task(id: showsChapter && chapterVerses != nil) {
                    guard showsChapter, chapterVerses != nil, let verse = target.verse else { return }
                    try? await Task.sleep(for: .milliseconds(80))
                    guard !Task.isCancelled else { return }
                    withAnimation(.snappy) { proxy.scrollTo(verse, anchor: .top) }
                }
            }
        }
        .background(Theme.surface, in: .rect(cornerRadius: 16, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            self.height = height
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .task(id: target.id) {
            await scripture.preload()
            verses = VerseHintSheet.window(around: target, in: scripture)
            chapterVerses = scripture.chapter(ScriptureRef(book: target.book, chapter: target.chapter))?.chapter.verses
        }
        .onDisappear {
            audio.stopIfActive(sessionID: panelAudioSessionID)
        }
    }

    private var panelAudioSessionID: String { "hint_panel:\(target.id)" }

    /// The chapter as running text at reading size, the clue's verse marked
    /// for as long as it stands, then the way on to the full reader.
    private func chapter(_ verses: [BibleVerse]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(verses) { verse in
                chapterRow(verse, isTarget: verse.number == target.verse)
                    .id(verse.number)
            }
            Button(action: onOpenReader) {
                Label("Open in the reader", systemImage: "book")
            }
            .buttonStyle(.pillTonal)
            .padding(.top, Theme.Spacing.l)
            .accessibilityHint("Opens the chapter full size, over the puzzle")
        }
    }

    private func chapterRow(_ verse: BibleVerse, isTarget: Bool) -> some View {
        let number = Text("\(verse.number) ")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
        let body = Text(verse.text)
            .font(.scripture(.body))
        return (number + body)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 2)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isTarget ? Theme.accent.opacity(0.12) : .clear,
                in: .rect(cornerRadius: 8, style: .continuous)
            )
            .accessibilityLabel("\(isTarget ? "The clue's verse, " : "")verse \(verse.number). \(verse.text)")
    }
}
