//
//  PrintablePDFTests.swift
//  Bible Crossword ChallengeTests
//
//  Verifies offline PDF generation for individual puzzles and pack/Journey
//  booklets: page structure, paper sizes, Large Print pagination, answer-key
//  grouping (and omission when disabled), and clean filename slugging.
//

import Foundation
import PDFKit
import Testing
@testable import Bible_Crossword_Challenge

struct PrintablePDFTests {

    private func samplePuzzle(id: String = "daily-test", title: String = "The Shepherd's Psalm") -> Puzzle {
        Puzzle(
            id: id,
            title: title,
            difficulty: .easy,
            verse: "The LORD is my shepherd; I shall not want.",
            reference: "Psalm 23:1",
            publishDate: "2026-11-26",
            size: 5,
            grid: [
                ".ARK.",
                "G.A..",
                "O.M..",
                "D....",
                ".....",
            ],
            clues: [
                ClueData(number: 1, direction: .across, row: 0, col: 1,
                         text: "Noah's vessel", answer: "ARK", reference: "Genesis 6:14"),
                ClueData(number: 2, direction: .down, row: 0, col: 2,
                         text: "Sacrificial animal caught in a thicket", answer: "RAM", reference: "Genesis 22:13"),
                ClueData(number: 3, direction: .down, row: 1, col: 0,
                         text: "Creator of heaven and earth", answer: "GOD", reference: "Genesis 1:1"),
            ],
            kind: .mini
        )
    }

    @Test("single puzzle renders 3 pages with answer key and 2 without")
    func singlePuzzlePageCountAndContent() {
        let doc = PrintablePDF.Document(puzzle: samplePuzzle())

        let withKeyData = PrintablePDF.render(doc, options: .init(pageSize: .letter, includeAnswerKey: true))
        let withKeyPDF = PDFDocument(data: withKeyData)
        #expect(withKeyPDF != nil)
        #expect(withKeyPDF?.pageCount == 3)

        let page1Text = withKeyPDF?.page(at: 0)?.string ?? ""
        let page2Text = withKeyPDF?.page(at: 1)?.string ?? ""
        let page3Text = withKeyPDF?.page(at: 2)?.string ?? ""

        #expect(page1Text.contains("The Shepherd's Psalm"))
        #expect(page1Text.contains("Psalm 23:1"))
        #expect(page2Text.contains("Across"))
        #expect(page2Text.contains("Down"))
        #expect(page2Text.contains("Noah's vessel (3)"))
        #expect(page3Text.contains("Answer Key"))
        #expect(page3Text.contains("1A. ARK — Genesis 6:14"))

        let withoutKeyData = PrintablePDF.render(doc, options: .init(pageSize: .letter, includeAnswerKey: false))
        let withoutKeyPDF = PDFDocument(data: withoutKeyData)
        #expect(withoutKeyPDF?.pageCount == 2)
        let fullTextWithoutKey = (0..<(withoutKeyPDF?.pageCount ?? 0))
            .compactMap { withoutKeyPDF?.page(at: $0)?.string }
            .joined(separator: "\n")
        #expect(!fullTextWithoutKey.contains("Answer Key"))
        #expect(!fullTextWithoutKey.contains("1A. ARK"))
    }

    @Test("page size option sets exact US Letter and A4 media boxes")
    func pageDimensionsMatchSelectedPaperSize() {
        let doc = PrintablePDF.Document(puzzle: samplePuzzle())

        let letterPDF = PDFDocument(data: PrintablePDF.render(doc, options: .init(pageSize: .letter)))
        let letterBounds = letterPDF?.page(at: 0)?.bounds(for: .mediaBox)
        #expect(letterBounds?.width == 612)
        #expect(letterBounds?.height == 792)

        let a4PDF = PDFDocument(data: PrintablePDF.render(doc, options: .init(pageSize: .a4)))
        let a4Bounds = a4PDF?.page(at: 0)?.bounds(for: .mediaBox)
        #expect(a4Bounds?.width == 595)
        #expect(a4Bounds?.height == 842)
    }

    @Test("booklet adds cover and groups all answer keys at the back")
    func bookletStructureAndBackGroupedKeys() {
        let p1 = samplePuzzle(id: "p1", title: "In the Beginning")
        let p2 = samplePuzzle(id: "p2", title: "Noah's Ark")
        let pack = PuzzlePack(
            id: "test-pack",
            title: "First Steps",
            blurb: "Two classic stories for your group.",
            coverSymbol: "book",
            accentHex: "#007AFF",
            isPremium: true,
            puzzleIDs: ["p1", "p2"],
            season: nil,
            addedOn: nil,
            freePuzzleIDs: nil
        )
        let doc = PrintablePDF.Document(pack: pack, puzzles: [p1, p2])

        let withKeyPDF = PDFDocument(data: PrintablePDF.render(doc, options: .init(pageSize: .letter, includeAnswerKey: true)))
        // 1 cover + 2×(grid + clues) + 2 answer keys = 7 pages
        #expect(withKeyPDF?.pageCount == 7)
        let coverText = withKeyPDF?.page(at: 0)?.string ?? ""
        #expect(coverText.contains("First Steps"))
        #expect(coverText.contains("In the Beginning"))
        #expect(coverText.contains("Noah's Ark"))
        // Answer keys sit strictly at the back (pages 6 and 7, 0-indexed 5 and 6).
        let key1Text = withKeyPDF?.page(at: 5)?.string ?? ""
        let key2Text = withKeyPDF?.page(at: 6)?.string ?? ""
        #expect(key1Text.contains("Answer Key — In the Beginning"))
        #expect(key2Text.contains("Answer Key — Noah's Ark"))

        let noKeyPDF = PDFDocument(data: PrintablePDF.render(doc, options: .init(pageSize: .letter, includeAnswerKey: false)))
        // 1 cover + 2×(grid + clues) = 5 pages
        #expect(noKeyPDF?.pageCount == 5)
    }

    @Test("large print paginates dense Sunday Special puzzles without clipping")
    func largePrintPaginatesSundaySpecial() throws {
        let sunday = try #require(PuzzleProvider.shared.sundays.first)
        let doc = PrintablePDF.Document(puzzle: sunday)

        let normalPDF = PDFDocument(data: PrintablePDF.render(doc, options: .init(pageSize: .letter, includeAnswerKey: true, largePrint: false)))
        let largePDF = PDFDocument(data: PrintablePDF.render(doc, options: .init(pageSize: .letter, includeAnswerKey: true, largePrint: true)))

        #expect(normalPDF != nil)
        #expect(largePDF != nil)
        #expect((largePDF?.pageCount ?? 0) >= (normalPDF?.pageCount ?? 0))

        // Every clue in the Sunday puzzle appears somewhere in the rendered PDF.
        let allText = (0..<(largePDF?.pageCount ?? 0))
            .compactMap { largePDF?.page(at: $0)?.string }
            .joined(separator: "\n")
        for clue in sunday.clues {
            #expect(allText.contains("\(clue.number)."), "Missing clue #\(clue.number) in large print PDF")
        }
    }

    @Test("suggestedFilename produces a clean ASCII .pdf slug and writes to disk")
    func filenameAndTemporaryExport() throws {
        let doc = PrintablePDF.Document(puzzle: samplePuzzle(title: "David & Goliath: King's Victory!"))
        #expect(doc.suggestedFilename == "david-and-goliath-kings-victory.pdf")

        let data = PrintablePDF.render(doc)
        let url = try PrintablePDF.writeTemporaryFile(data: data, filename: doc.suggestedFilename)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(url.lastPathComponent == "david-and-goliath-kings-victory.pdf")
        let readBack = try Data(contentsOf: url)
        #expect(readBack == data)
    }
}
