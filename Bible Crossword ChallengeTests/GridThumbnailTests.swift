//
//  GridThumbnailTests.swift
//  Bible Crossword ChallengeTests
//
//  Entries are keyed on the authored grid ("row,column"), and Today's card
//  draws a cropped one. If the two drift, the wrong squares fill in.
//

import Testing
@testable import Bible_Crossword_Challenge

@MainActor
struct GridThumbnailTests {

    @Test func boundsSkipBlankEdges() throws {
        let bounds = try #require(GridThumbnail.contentBounds([".....", "..AB.", "..C..", "....."]))
        #expect(bounds.rows == 1...2)
        #expect(bounds.columns == 2...3)
    }

    @Test func croppedGridStartsAtTheBounds() {
        #expect(GridThumbnail.cropped([".....", "..AB.", "..C..", "....."]) == ["AB", "C."])
    }

    @Test func anEmptyGridHasNoBoundsAndIsLeftAlone() {
        #expect(GridThumbnail.contentBounds(["..", ".."]) == nil)
        #expect(GridThumbnail.cropped(["..", ".."]) == ["..", ".."])
    }
}
