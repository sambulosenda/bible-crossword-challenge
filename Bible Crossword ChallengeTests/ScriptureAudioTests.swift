//
//  ScriptureAudioTests.swift
//  Bible Crossword ChallengeTests
//
//  Verifies offline speech plan generation: natural reference pronunciation,
//  chapter verse queuing, Listen & Recall pauses over blanked words without
//  spoiling answers, and hands-free memory-verse playlist timing.
//

import AVFoundation
import Foundation
import Testing
@testable import Bible_Crossword_Challenge

struct ScriptureAudioTests {

    @Test("spokenReference converts colons, ranges, and leading book ordinals into natural speech")
    func spokenReferenceFormatsNaturally() {
        #expect(ScriptureAudio.spokenReference("John 3:16") == "John, chapter 3, verse 16")
        #expect(ScriptureAudio.spokenReference("1 John 4:19") == "First John, chapter 4, verse 19")
        #expect(ScriptureAudio.spokenReference("2 Timothy 3:16–17") == "Second Timothy, chapter 3, verses 16 to 17")
        #expect(ScriptureAudio.spokenReference("3 John 1:4") == "Third John, chapter 1, verse 4")
        #expect(ScriptureAudio.spokenReference("Psalm 23:1") == "Psalm 23, verse 1")
    }

    @Test("verseSegments reads the verse first and follows with its spoken reference")
    func verseSegmentsStructure() {
        let segments = ScriptureAudio.verseSegments(
            reference: "Psalm 23:1",
            text: "The LORD is my shepherd; I shall not want."
        )
        #expect(segments.count == 2)
        #expect(segments[0].text == "The LORD is my shepherd; I shall not want.")
        #expect(segments[0].postDelay > 0)
        #expect(segments[1].text == "Psalm 23, verse 1")
    }

    @Test("chapterSegments includes heading from start and slices cleanly when starting mid-chapter")
    func chapterSegmentsFromStartAndMidChapter() {
        let chapter = BibleChapter(number: 23, verses: [
            BibleVerse(number: 1, text: "The LORD is my shepherd; I shall not want."),
            BibleVerse(number: 2, text: "He makes me lie down in green pastures."),
            BibleVerse(number: 3, text: "He restores my soul."),
        ])

        let full = ScriptureAudio.chapterSegments(book: "Psalm", chapter: chapter)
        #expect(full.count == 4)
        #expect(full[0].text == "Psalm 23.")
        #expect(full[1].verseNumber == 1)
        #expect(full[3].verseNumber == 3)

        let fromTwo = ScriptureAudio.chapterSegments(book: "Psalm", chapter: chapter, startingAt: 2)
        #expect(fromTwo.count == 2)
        #expect(fromTwo[0].verseNumber == 2)
        #expect(fromTwo[1].verseNumber == 3)
    }

    @Test("recallSegments pauses over blanked words and never speaks hidden answers")
    func recallSegmentsNeverRevealBlankedWords() {
        let verse = "The LORD is my shepherd I shall not want"
        // Blank "shepherd" (index 4) and "want" (index 8).
        let segments = ScriptureAudio.recallSegments(
            reference: "Psalm 23:1",
            verseText: verse,
            blankedWordIndices: [4, 8]
        )

        let spokenText = segments.map(\.text).joined(separator: " ").lowercased()
        #expect(!spokenText.contains("shepherd"))
        #expect(!spokenText.contains("want"))
        #expect(spokenText.contains("the lord is my"))
        #expect(spokenText.contains("i shall not"))

        // The segment right before "shepherd" must carry a recall pause.
        let beforeShepherd = segments.first { $0.text.lowercased().contains("the lord is my") }
        #expect((beforeShepherd?.postDelay ?? 0) >= 1.5)
    }

    @Test("recallSegments handles opening blanks and full-recall level without leaking words")
    func recallSegmentsEdgeCases() {
        let verse = "Jesus wept"
        let openingBlank = ScriptureAudio.recallSegments(
            reference: "John 11:35",
            verseText: verse,
            blankedWordIndices: [0]
        )
        let openingText = openingBlank.map(\.text).joined(separator: " ").lowercased()
        #expect(!openingText.contains("jesus"))
        #expect(openingText.contains("wept"))
        #expect(openingBlank[0].postDelay >= 1.5)

        let fullRecall = ScriptureAudio.recallSegments(
            reference: "John 11:35",
            verseText: verse,
            blankedWordIndices: [0, 1]
        )
        let fullText = fullRecall.map(\.text).joined(separator: " ").lowercased()
        #expect(!fullText.contains("jesus"))
        #expect(!fullText.contains("wept"))
        #expect(fullText.contains("recite from memory"))
    }

    @Test("playlistSegments inserts longer recall pause before each verse in recall mode")
    func playlistSegmentsRecallVsRead() {
        let verses = [
            ScriptureAudio.PlaylistVerse(reference: "John 3:16", text: "For God so loved the world."),
            ScriptureAudio.PlaylistVerse(reference: "Psalm 23:1", text: "The LORD is my shepherd."),
        ]

        let recall = ScriptureAudio.playlistSegments(verses: verses, recallPause: true)
        let read = ScriptureAudio.playlistSegments(verses: verses, recallPause: false)

        #expect(recall.count == 4)
        #expect(read.count == 4)
        #expect(recall[0].postDelay > read[0].postDelay)
        #expect(recall[0].itemIndex == 0)
        #expect(recall[2].itemIndex == 1)
        #expect(recall[2].label == "Psalm 23:1")
    }

    @Test("Only Apple's basic voices, or no voice at all, count as basic for the natural-voice tip")
    func basicVoiceDetection() {
        #expect(ScriptureAudio.isBasic(.default))
        #expect(ScriptureAudio.isBasic(nil))
        #expect(!ScriptureAudio.isBasic(.enhanced))
        #expect(!ScriptureAudio.isBasic(.premium))
    }

    @Test("audio_played reports the voice quality as basic, enhanced or premium")
    func voiceQualityLabels() {
        #expect(ScriptureAudio.voiceQualityLabel(.default) == "basic")
        #expect(ScriptureAudio.voiceQualityLabel(nil) == "basic")
        #expect(ScriptureAudio.voiceQualityLabel(.enhanced) == "enhanced")
        #expect(ScriptureAudio.voiceQualityLabel(.premium) == "premium")
    }
}
