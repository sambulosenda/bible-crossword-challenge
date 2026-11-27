//
//  ScriptureAudio.swift
//  Bible Crossword Challenge
//
//  Offline Scripture and memory-verse read-aloud built on AVSpeechSynthesizer.
//  Picks the highest-quality English voice already installed on the device
//  (Premium > Enhanced > Default), speaks natural Scripture references
//  ("John chapter 3, verse 16"), and supports:
//    - Single verse read-aloud (completion card, verse peek)
//    - Chapter read-aloud with live verse tracking (ChapterReaderView)
//    - Listen & Recall with silent pauses over blanked words (MemoryPracticeView)
//    - Hands-free Memory Verse playlist for commutes (MemoryVerseListView)
//
//  Delegate callbacks from AVFoundation arrive off the main actor; the bridge
//  marks them `nonisolated` and hops to `@MainActor` with a generation token so
//  cancelled utterances can never clobber a newly started session.
//

import AVFoundation
import Foundation
import Observation

@Observable
final class ScriptureAudio {
    static let shared = ScriptureAudio()

    // MARK: - Types

    enum Speed: String, CaseIterable, Identifiable, Sendable {
        case slower
        case normal
        case faster

        var id: String { rawValue }

        var label: String {
            switch self {
            case .slower: return "0.8×"
            case .normal: return "1×"
            case .faster: return "1.2×"
            }
        }

        /// AVSpeechUtterance rate tuned for calm, clear Scripture reading.
        var rate: Float {
            switch self {
            case .slower: return 0.43
            case .normal: return 0.49
            case .faster: return 0.56
            }
        }

        var next: Speed {
            switch self {
            case .slower: return .normal
            case .normal: return .faster
            case .faster: return .slower
            }
        }
    }

    /// One spoken step in a queue. Kept pure and `Sendable` so segment builders
    /// can be unit-tested without invoking AVSpeechSynthesizer.
    struct Segment: Equatable, Sendable {
        /// Text passed to `AVSpeechUtterance`.
        let text: String
        /// Optional pause after this segment finishes (e.g. breath between
        /// verses, or a silent recall gap where the player recites a blank).
        let postDelay: TimeInterval
        /// Verse number in a chapter, for live highlighting in `ChapterReaderView`.
        let verseNumber: Int?
        /// Logical item index in a multi-verse playlist (0-based).
        let itemIndex: Int
        /// Human-readable label shown on the mini-player (e.g. "Psalm 23:1").
        let label: String?
    }

    struct PlaylistVerse: Equatable, Sendable {
        let reference: String
        let text: String
    }

    // MARK: - Observable State

    /// Identifies which surface owns the active playback (e.g. "chapter:John:3",
    /// "verse:john-3:16", "recall:john-3:16", "playlist:memory").
    private(set) var activeSessionID: String?
    private(set) var isPlaying = false
    private(set) var isPaused = false
    private(set) var currentVerseNumber: Int?
    private(set) var currentItemIndex = 0
    private(set) var totalItems = 0
    private(set) var currentLabel: String?

    var speed: Speed {
        didSet {
            UserDefaults.standard.set(speed.rawValue, forKey: Self.speedKey)
            // Apply the new speed from the next segment seamlessly; if currently
            // mid-playlist or chapter and actively speaking, restart current item
            // so the user hears the speed change immediately.
            if isPlaying && !isPaused, let session = activeSessionID, !queue.isEmpty {
                restartFromCurrentItem(sessionID: session)
            }
        }
    }

    // MARK: - Private

    private static let speedKey = "audio.speechSpeed"

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let bridge = SpeechDelegateBridge()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var queue: [Segment] = []
    @ObservationIgnored private var segmentIndex = 0
    @ObservationIgnored private var utteranceToSegment: [ObjectIdentifier: (generation: Int, index: Int)] = [:]
    /// Whether the session now playing speaks in one of Apple's basic voices;
    /// nil when nothing has played since the last stop. Read on stop to offer
    /// `NaturalVoiceTip`.
    @ObservationIgnored private var sessionUsedBasicVoice: Bool?

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.speedKey),
           let saved = Speed(rawValue: raw) {
            self.speed = saved
        } else {
            self.speed = .normal
        }
        bridge.onStart = { [weak self] key in
            self?.handleStart(key: key)
        }
        bridge.onFinish = { [weak self] key in
            self?.handleFinish(key: key)
        }
        bridge.onCancel = { [weak self] key in
            self?.handleCancel(key: key)
        }
        bridge.onPause = { [weak self] in
            self?.handlePause()
        }
        bridge.onContinue = { [weak self] in
            self?.handleContinue()
        }
        synthesizer.delegate = bridge
    }

    // MARK: - Session Queries

    func isActive(sessionID: String) -> Bool {
        activeSessionID == sessionID && (isPlaying || isPaused)
    }

    // MARK: - Playback Entry Points

    func speakVerse(sessionID: String, reference: String, text: String) {
        if isActive(sessionID: sessionID) {
            stop()
            return
        }
        let segments = Self.verseSegments(reference: reference, text: text)
        start(sessionID: sessionID, segments: segments, totalItems: 1)
    }

    func speakChapter(
        sessionID: String,
        book: String,
        chapter: BibleChapter,
        startingAt verseNumber: Int? = nil
    ) {
        let segments = Self.chapterSegments(book: book, chapter: chapter, startingAt: verseNumber)
        start(sessionID: sessionID, segments: segments, totalItems: chapter.verses.count)
    }

    /// Reads the visible words of a memory verse aloud, inserting silent pauses
    /// wherever words are blanked so the player can recite them from memory
    /// without spoiling the answers.
    func speakRecall(
        sessionID: String,
        reference: String,
        verseText: String,
        blankedWordIndices: Set<Int>
    ) {
        if isActive(sessionID: sessionID) {
            stop()
            return
        }
        let segments = Self.recallSegments(
            reference: reference,
            verseText: verseText,
            blankedWordIndices: blankedWordIndices
        )
        start(sessionID: sessionID, segments: segments, totalItems: 1)
    }

    /// Plays a hands-free list of memory verses (for a morning commute or quiet
    /// review). In `recallPause` mode each verse announces its reference, pauses
    /// so the listener can recite it from memory, then speaks the full verse.
    func speakPlaylist(
        sessionID: String,
        verses: [PlaylistVerse],
        recallPause: Bool
    ) {
        let segments = Self.playlistSegments(verses: verses, recallPause: recallPause)
        start(sessionID: sessionID, segments: segments, totalItems: verses.count)
    }

    func togglePause() {
        guard activeSessionID != nil else { return }
        if isPaused {
            synthesizer.continueSpeaking()
            isPaused = false
            isPlaying = true
        } else if isPlaying {
            synthesizer.pauseSpeaking(at: .word)
            isPaused = true
            isPlaying = false
        }
    }

    /// Jumps forward or backward by `delta` items in a multi-item playlist.
    func skipItem(by delta: Int) {
        guard let session = activeSessionID, totalItems > 1, !queue.isEmpty else { return }
        let targetItem = min(max(0, currentItemIndex + delta), totalItems - 1)
        guard let nextSeg = queue.firstIndex(where: { $0.itemIndex == targetItem }) else { return }
        enqueueFrom(segmentIndex: nextSeg, sessionID: session)
    }

    func stop() {
        generation += 1
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        clearState()
        deactivateAudioSession()
    }

    func stopIfActive(sessionID: String) {
        guard activeSessionID == sessionID else { return }
        stop()
    }

    // MARK: - Queue Engine

    private func start(sessionID: String, segments: [Segment], totalItems: Int) {
        guard !segments.isEmpty else {
            stop()
            return
        }
        self.queue = segments
        self.totalItems = totalItems
        activateAudioSession()
        enqueueFrom(segmentIndex: 0, sessionID: sessionID)
    }

    private func restartFromCurrentItem(sessionID: String) {
        let startIdx = queue.firstIndex(where: { $0.itemIndex == currentItemIndex }) ?? segmentIndex
        enqueueFrom(segmentIndex: startIdx, sessionID: sessionID)
    }

    private func enqueueFrom(segmentIndex startIdx: Int, sessionID: String) {
        generation += 1
        let gen = generation

        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        utteranceToSegment.removeAll()

        let voice = Self.bestEnglishVoice()
        sessionUsedBasicVoice = Self.isBasic(voice?.quality)
        activeSessionID = sessionID
        isPlaying = true
        isPaused = false
        segmentIndex = startIdx
        if queue.indices.contains(startIdx) {
            currentVerseNumber = queue[startIdx].verseNumber
            currentItemIndex = queue[startIdx].itemIndex
            currentLabel = queue[startIdx].label
        }

        for idx in startIdx..<queue.count {
            let seg = queue[idx]
            let utterance = AVSpeechUtterance(string: seg.text)
            utterance.voice = voice
            utterance.rate = speed.rate
            utterance.pitchMultiplier = 1.0
            utterance.postUtteranceDelay = seg.postDelay
            utteranceToSegment[ObjectIdentifier(utterance)] = (gen, idx)
            synthesizer.speak(utterance)
        }
    }

    private func handleStart(key: ObjectIdentifier) {
        guard let entry = utteranceToSegment[key],
              entry.generation == generation,
              queue.indices.contains(entry.index) else {
            return
        }
        segmentIndex = entry.index
        let seg = queue[entry.index]
        currentVerseNumber = seg.verseNumber
        currentItemIndex = seg.itemIndex
        currentLabel = seg.label
        isPlaying = true
        isPaused = false
    }

    private func handleFinish(key: ObjectIdentifier) {
        guard let entry = utteranceToSegment.removeValue(forKey: key),
              entry.generation == generation else {
            return
        }
        if entry.index >= queue.count - 1 {
            clearState()
            deactivateAudioSession()
        }
    }

    private func handleCancel(key: ObjectIdentifier) {
        utteranceToSegment.removeValue(forKey: key)
    }

    private func handlePause() {
        guard activeSessionID != nil else { return }
        isPaused = true
        isPlaying = false
    }

    private func handleContinue() {
        guard activeSessionID != nil else { return }
        isPaused = false
        isPlaying = true
    }

    private func clearState() {
        if let usedBasic = sessionUsedBasicVoice {
            sessionUsedBasicVoice = nil
            NaturalVoiceTip.readAloudEnded(usedBasicVoice: usedBasic)
        }
        activeSessionID = nil
        isPlaying = false
        isPaused = false
        currentVerseNumber = nil
        currentItemIndex = 0
        totalItems = 0
        currentLabel = nil
        queue = []
        segmentIndex = 0
        utteranceToSegment.removeAll()
    }

    // MARK: - Audio Session & Voice Selection

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
    }

    private func deactivateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        // Hand the category back to ambient so `SoundEffects` keeps respecting
        // the ring/silent switch after read-aloud ends.
        try? session.setCategory(.ambient, mode: .default)
    }

    /// Picks the highest-quality English voice already installed on this device
    /// (Premium > Enhanced > Default), preferring the user's locale region.
    static func bestEnglishVoice(
        voices: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices(),
        preferredLanguage: String = Locale.current.identifier.replacingOccurrences(of: "_", with: "-")
    ) -> AVSpeechSynthesisVoice? {
        let english = voices.filter { $0.language.lowercased().hasPrefix("en") }
        guard !english.isEmpty else {
            return AVSpeechSynthesisVoice(language: "en-US")
        }
        let targetLang = preferredLanguage.lowercased().hasPrefix("en")
            ? preferredLanguage.lowercased()
            : "en-us"

        return english.max { lhs, rhs in
            let lScore = voiceScore(lhs, targetLang: targetLang)
            let rScore = voiceScore(rhs, targetLang: targetLang)
            if lScore != rScore { return lScore < rScore }
            return lhs.name > rhs.name
        }
    }

    /// Apple's basic voices (quality `.default`) are the robotic-sounding ones
    /// every phone ships with. No voice at all falls back to one of them.
    static func isBasic(_ quality: AVSpeechSynthesisVoiceQuality?) -> Bool {
        (quality ?? .default) == .default
    }

    /// The read-aloud voice's quality for analytics: "basic", "enhanced" or
    /// "premium". Shows whether players download a better voice after
    /// `NaturalVoiceTip`.
    static func voiceQualityLabel(_ quality: AVSpeechSynthesisVoiceQuality?) -> String {
        switch quality {
        case .premium: return "premium"
        case .enhanced: return "enhanced"
        default: return "basic"
        }
    }

    /// `voiceQualityLabel` for the voice read-aloud would use right now.
    static func currentVoiceQualityLabel() -> String {
        voiceQualityLabel(bestEnglishVoice()?.quality)
    }

    private static func voiceScore(_ voice: AVSpeechSynthesisVoice, targetLang: String) -> Int {
        let qualityRank: Int
        switch voice.quality {
        case .premium: qualityRank = 300
        case .enhanced: qualityRank = 200
        default: qualityRank = 100
        }
        let lang = voice.language.lowercased()
        let localeBonus = (lang == targetLang) ? 20 : (lang == "en-us" ? 10 : 0)
        return qualityRank + localeBonus
    }

    // MARK: - Pure Speech Plan Builders (Unit-Testable)

    /// Formats a Scripture reference so TTS speaks it naturally rather than
    /// reading punctuation literally ("1 John 4:19" → "First John, chapter 4, verse 19").
    static func spokenReference(_ reference: String) -> String {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        var spoken = trimmed
        // Leading book ordinals: "1 John" → "First John", "2 Kings" → "Second Kings".
        if spoken.hasPrefix("1 ") {
            spoken = "First " + spoken.dropFirst(2)
        } else if spoken.hasPrefix("2 ") {
            spoken = "Second " + spoken.dropFirst(2)
        } else if spoken.hasPrefix("3 ") {
            spoken = "Third " + spoken.dropFirst(2)
        }

        // Convert "Book 3:16-17" or "Psalm 23:1" into natural prose.
        if let colon = spoken.lastIndex(of: ":") {
            let beforeColon = String(spoken[..<colon]).trimmingCharacters(in: .whitespaces)
            let afterColon = String(spoken[spoken.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            let isRange = afterColon.contains("-") || afterColon.contains("–") || afterColon.contains("—")
            let normalizedVerses = afterColon
                .replacingOccurrences(of: "–", with: " to ")
                .replacingOccurrences(of: "—", with: " to ")
                .replacingOccurrences(of: "-", with: " to ")
            let verseWord = isRange ? "verses" : "verse"

            // Split the trailing chapter number from the book name.
            if let space = beforeColon.lastIndex(of: " ") {
                let book = String(beforeColon[..<space])
                let chapter = String(beforeColon[beforeColon.index(after: space)...])
                let isPsalm = book.lowercased() == "psalm" || book.lowercased() == "psalms"
                if isPsalm {
                    return "\(book) \(chapter), \(verseWord) \(normalizedVerses)"
                }
                return "\(book), chapter \(chapter), \(verseWord) \(normalizedVerses)"
            }
            return "\(beforeColon), \(verseWord) \(normalizedVerses)"
        }

        return spoken
    }

    static func verseSegments(reference: String, text: String) -> [Segment] {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else { return [] }
        var segments = [
            Segment(text: cleanText, postDelay: 0.45, verseNumber: nil, itemIndex: 0, label: reference)
        ]
        let ref = spokenReference(reference)
        if !ref.isEmpty {
            segments.append(
                Segment(text: ref, postDelay: 0, verseNumber: nil, itemIndex: 0, label: reference)
            )
        }
        return segments
    }

    static func chapterSegments(
        book: String,
        chapter: BibleChapter,
        startingAt verseNumber: Int? = nil
    ) -> [Segment] {
        let verses: [BibleVerse]
        if let verseNumber, let idx = chapter.verses.firstIndex(where: { $0.number >= verseNumber }) {
            verses = Array(chapter.verses[idx...])
        } else {
            verses = chapter.verses
        }
        guard !verses.isEmpty else { return [] }

        var segments: [Segment] = []
        // Only speak the chapter heading when reading from the beginning.
        if verseNumber == nil || verseNumber == chapter.verses.first?.number {
            let headingBook = spokenReference(book)
            let isPsalm = book.lowercased() == "psalm" || book.lowercased() == "psalms"
            let heading = isPsalm
                ? "Psalm \(chapter.number)."
                : "\(headingBook), chapter \(chapter.number)."
            segments.append(
                Segment(
                    text: heading,
                    postDelay: 0.55,
                    verseNumber: verses.first?.number,
                    itemIndex: 0,
                    label: "\(book) \(chapter.number)"
                )
            )
        }

        for (offset, verse) in verses.enumerated() {
            let clean = verse.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            segments.append(
                Segment(
                    text: clean,
                    postDelay: 0.35,
                    verseNumber: verse.number,
                    itemIndex: offset,
                    label: "\(book) \(chapter.number):\(verse.number)"
                )
            )
        }
        return segments
    }

    /// Builds Listen & Recall segments for a memory verse: speaks contiguous
    /// visible words and pauses silently over each blanked span so the player
    /// can speak the hidden words aloud without hearing the answers.
    static func recallSegments(
        reference: String,
        verseText: String,
        blankedWordIndices: Set<Int>
    ) -> [Segment] {
        let rawWords = verseText.split(separator: " ").map(String.init)
        let tokens = MemoryCloze.tokenize(verseText)
        let words: [String] = (rawWords.count == tokens.count && rawWords.allSatisfy { !MemoryCloze.tokenize($0).isEmpty })
            ? rawWords
            : tokens.map { $0.lowercased() }
        guard !words.isEmpty else { return [] }

        var segments: [Segment] = []
        let spokenRef = spokenReference(reference)
        if !spokenRef.isEmpty {
            segments.append(
                Segment(text: spokenRef, postDelay: 0.6, verseNumber: nil, itemIndex: 0, label: reference)
            )
        }

        // Full recall (every word blanked): speak the reference and give a quiet
        // prompt pause without revealing any word.
        if blankedWordIndices.count >= words.count {
            segments.append(
                Segment(text: "Recite from memory.", postDelay: 0, verseNumber: nil, itemIndex: 0, label: reference)
            )
            return segments
        }

        var buffer: [String] = []
        var i = 0
        while i < words.count {
            if blankedWordIndices.contains(i) {
                var blankSpan = 0
                while i < words.count && blankedWordIndices.contains(i) {
                    blankSpan += 1
                    i += 1
                }
                let pause = min(3.0, 1.1 + Double(blankSpan) * 0.55)
                if !buffer.isEmpty {
                    segments.append(
                        Segment(
                            text: buffer.joined(separator: " "),
                            postDelay: pause,
                            verseNumber: nil,
                            itemIndex: 0,
                            label: reference
                        )
                    )
                    buffer.removeAll()
                } else {
                    // Verse opens on a blanked word: hold a pause after the
                    // reference before speaking the next visible phrase.
                    if let last = segments.popLast() {
                        segments.append(
                            Segment(
                                text: last.text,
                                postDelay: last.postDelay + pause,
                                verseNumber: last.verseNumber,
                                itemIndex: last.itemIndex,
                                label: last.label
                            )
                        )
                    }
                }
            } else {
                buffer.append(words[i])
                i += 1
            }
        }

        if !buffer.isEmpty {
            segments.append(
                Segment(
                    text: buffer.joined(separator: " "),
                    postDelay: 0,
                    verseNumber: nil,
                    itemIndex: 0,
                    label: reference
                )
            )
        }

        return segments
    }

    /// Builds a hands-free playlist across multiple memory verses.
    static func playlistSegments(
        verses: [PlaylistVerse],
        recallPause: Bool
    ) -> [Segment] {
        var segments: [Segment] = []
        for (idx, verse) in verses.enumerated() {
            let clean = verse.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let spokenRef = spokenReference(verse.reference)
            if !spokenRef.isEmpty {
                segments.append(
                    Segment(
                        text: spokenRef,
                        postDelay: recallPause ? 3.5 : 0.65,
                        verseNumber: nil,
                        itemIndex: idx,
                        label: verse.reference
                    )
                )
            }
            segments.append(
                Segment(
                    text: clean,
                    postDelay: idx == verses.count - 1 ? 0 : 1.4,
                    verseNumber: nil,
                    itemIndex: idx,
                    label: verse.reference
                )
            )
        }
        return segments
    }
}

// MARK: - Nonisolated AVSpeechSynthesizerDelegate Bridge

/// Receives AVFoundation speech callbacks off the main actor (`CLAUDE.md`
/// Concurrency rule) and forwards only Sendable tokens back to `@MainActor`.
private final class SpeechDelegateBridge: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    var onStart: (@MainActor (ObjectIdentifier) -> Void)?
    var onFinish: (@MainActor (ObjectIdentifier) -> Void)?
    var onCancel: (@MainActor (ObjectIdentifier) -> Void)?
    var onPause: (@MainActor () -> Void)?
    var onContinue: (@MainActor () -> Void)?

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didStart utterance: AVSpeechUtterance
    ) {
        let key = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.onStart?(key)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let key = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.onFinish?(key)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let key = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.onCancel?(key)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didPause utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in
            self?.onPause?()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didContinue utterance: AVSpeechUtterance
    ) {
        Task { @MainActor [weak self] in
            self?.onContinue?()
        }
    }
}
