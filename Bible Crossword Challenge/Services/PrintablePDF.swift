//
//  PrintablePDF.swift
//  Bible Crossword Challenge
//
//  Offline, pure-CoreGraphics PDF renderer for printing a single crossword or
//  an entire themed pack / Journey booklet (grid, numbered clues, and optional
//  answer keys grouped at the back for small-group and family leaders).
//
//  The whole rendering path is `nonisolated` and `Sendable` so `PrintPreviewSheet`
//  can regenerate the PDF off the main thread whenever the player toggles
//  Answer Key, Large Print, or paper size.
//

import Foundation
import UIKit

/// Renders print-ready PDFs for individual puzzles, packs, and Journeys.
nonisolated enum PrintablePDF {

    // MARK: - Options

    enum PageSize: String, CaseIterable, Identifiable, Hashable, Sendable {
        case letter
        case a4

        var id: String { rawValue }

        var label: String {
            switch self {
            case .letter: return "Letter"
            case .a4: return "A4"
            }
        }

        /// Page dimensions in PDF points (72 pt = 1 inch).
        var size: CGSize {
            switch self {
            case .letter: return CGSize(width: 612, height: 792)   // 8.5 × 11 in
            case .a4:     return CGSize(width: 595, height: 842)   // 210 × 297 mm
            }
        }

        /// US Letter in the United States, A4 everywhere else.
        static var systemDefault: PageSize {
            Locale.current.measurementSystem == .us ? .letter : .a4
        }
    }

    struct Options: Equatable, Hashable, Sendable {
        var pageSize: PageSize = .systemDefault
        var includeAnswerKey: Bool = true
        var largePrint: Bool = false
    }

    // MARK: - Sendable Snapshot

    enum Kind: String, Hashable, Sendable {
        case puzzle
        case pack
        case journey
    }

    struct ClueItem: Hashable, Sendable {
        let number: Int
        let direction: String   // "across" or "down"
        let row: Int
        let col: Int
        let text: String
        let answer: String
        let reference: String?
    }

    struct PuzzleItem: Hashable, Sendable {
        let id: String
        let title: String
        let difficultyLabel: String
        let verse: String
        let reference: String
        let size: Int
        let grid: [String]
        let clues: [ClueItem]

        var acrossClues: [ClueItem] {
            clues.filter { $0.direction == "across" }.sorted { $0.number < $1.number }
        }

        var downClues: [ClueItem] {
            clues.filter { $0.direction == "down" }.sorted { $0.number < $1.number }
        }

        var hasReferences: Bool {
            clues.contains { ($0.reference?.isEmpty == false) }
        }
    }

    struct Document: Identifiable, Hashable, Sendable {
        let id: String
        let kind: Kind
        let title: String
        let subtitle: String?
        let puzzles: [PuzzleItem]

        var isBooklet: Bool { puzzles.count > 1 }

        /// Clean ASCII filename for Share Sheet / Files / Mail exports.
        var suggestedFilename: String {
            let slug = title
                .lowercased()
                .replacingOccurrences(of: "&", with: "and")
                .replacingOccurrences(of: "'", with: "")
                .replacingOccurrences(of: "\u{2019}", with: "")
                .unicodeScalars
                .map { CharacterSet.alphanumerics.contains($0) ? String($0) : "-" }
                .joined()
                .split(separator: "-")
                .joined(separator: "-")
            let base = slug.isEmpty ? "bible-crossword" : slug
            return "\(base).pdf"
        }
    }

    // MARK: - Palette & Fonts

    private enum Style {
        static let margin: CGFloat = 50
        static let ink = UIColor(white: 0.10, alpha: 1)
        static let secondary = UIColor(white: 0.42, alpha: 1)
        static let rule = UIColor(white: 0.80, alpha: 1)
        static let blockFill = UIColor(white: 0.12, alpha: 1)
        static let gridBorder = UIColor(white: 0.15, alpha: 1)

        static func serifBold(_ size: CGFloat) -> UIFont {
            UIFont(name: "Georgia-Bold", size: size) ?? .boldSystemFont(ofSize: size)
        }

        static func serifItalic(_ size: CGFloat) -> UIFont {
            UIFont(name: "Georgia-Italic", size: size) ?? .italicSystemFont(ofSize: size)
        }

        static func serif(_ size: CGFloat) -> UIFont {
            UIFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
        }

        static func sans(_ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
            .systemFont(ofSize: size, weight: weight)
        }
    }

    // MARK: - Render

    /// Generates the complete PDF binary for `document` using `options`.
    static func render(_ document: Document, options: Options = Options()) -> Data {
        let bounds = CGRect(origin: .zero, size: options.pageSize.size)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "\(document.title) — Bible Crossword Challenge",
            kCGPDFContextAuthor as String: "Bible Crossword Challenge",
            kCGPDFContextCreator as String: "Bible Crossword Challenge",
        ]

        let renderer = UIGraphicsPDFRenderer(bounds: bounds, format: format)
        return renderer.pdfData { ctx in
            var pageNumber = 0
            func beginPage() {
                ctx.beginPage()
                pageNumber += 1
            }

            if document.isBooklet {
                beginPage()
                drawCover(
                    in: bounds,
                    document: document,
                    options: options
                )
            }

            for (index, puzzle) in document.puzzles.enumerated() {
                let stepLabel = document.isBooklet
                    ? "Puzzle \(index + 1) of \(document.puzzles.count)"
                    : nil

                // Grid page
                beginPage()
                drawPuzzleGridPage(
                    in: bounds,
                    puzzle: puzzle,
                    stepLabel: stepLabel,
                    pageNumber: document.isBooklet ? pageNumber : nil,
                    context: ctx.cgContext
                )

                // Clue page(s) — auto-paginates cleanly for 21×21 or Large Print
                drawCluePages(
                    in: bounds,
                    puzzle: puzzle,
                    stepLabel: stepLabel,
                    options: options,
                    isBooklet: document.isBooklet,
                    beginPage: {
                        beginPage()
                        return pageNumber
                    }
                )
            }

            // Group all answer keys at the back so a group leader can print
            // just the puzzle pages for participants and keep the keys separate.
            if options.includeAnswerKey {
                for (index, puzzle) in document.puzzles.enumerated() {
                    let stepLabel = document.isBooklet
                        ? "Puzzle \(index + 1) of \(document.puzzles.count)"
                        : nil
                    drawAnswerKeyPages(
                        in: bounds,
                        puzzle: puzzle,
                        stepLabel: stepLabel,
                        options: options,
                        isBooklet: document.isBooklet,
                        context: ctx.cgContext,
                        beginPage: {
                            beginPage()
                            return pageNumber
                        }
                    )
                }
            }
        }
    }

    /// Writes `data` to a clean, named temporary file for Share Sheet / Files export.
    static func writeTemporaryFile(data: Data, filename: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("printables", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - Cover (Booklets)

    private static func drawCover(
        in bounds: CGRect,
        document: Document,
        options: Options
    ) {
        let m = Style.margin
        let contentW = bounds.width - m * 2
        let footerTop = bounds.height - m - 34

        var y: CGFloat = 110

        // Kicker
        let kicker = document.kind == .journey
            ? "BIBLE CROSSWORD JOURNEY"
            : "BIBLE CROSSWORD COLLECTION"
        y += drawCentered(
            kicker,
            font: Style.sans(9.5, weight: .semibold),
            color: Style.secondary,
            in: CGRect(x: m, y: y, width: contentW, height: 24),
            kern: 1.4
        ) + 12

        // Title
        y += drawCentered(
            document.title,
            font: Style.serifBold(30),
            color: Style.ink,
            in: CGRect(x: m, y: y, width: contentW, height: 110)
        ) + 10

        // Metadata line
        let countText = "\(document.puzzles.count) printable crossword\(document.puzzles.count == 1 ? "" : "s")"
        let meta = options.includeAnswerKey
            ? "\(countText)  ·  answer keys at the back"
            : countText
        y += drawCentered(
            meta,
            font: Style.sans(11),
            color: Style.secondary,
            in: CGRect(x: m, y: y, width: contentW, height: 24)
        ) + 14

        // Optional blurb
        if let subtitle = document.subtitle, !subtitle.isEmpty {
            y += drawCentered(
                subtitle,
                font: Style.serifItalic(11.5),
                color: Style.ink,
                in: CGRect(x: m + 24, y: y, width: contentW - 48, height: 80)
            ) + 22
        } else {
            y += 18
        }

        // Divider
        drawRule(x: m + 40, y: y, width: contentW - 80)
        y += 22

        // Table of contents
        let tocX = m + 36
        let tocW = contentW - 72
        let rowFont = Style.serif(11.5)
        let metaFont = Style.sans(9.5)
        for (idx, puzzle) in document.puzzles.enumerated() {
            guard y + 26 < footerTop - 44 else { break }
            let leftText = "\(idx + 1).  \(puzzle.title)"
            let rightText = "\(puzzle.reference)  ·  \(puzzle.size)×\(puzzle.size)"
            let rightSize = (rightText as NSString).size(withAttributes: [.font: metaFont])
            let leftW = max(120, tocW - rightSize.width - 14)

            let leftH = drawLeft(
                leftText,
                font: rowFont,
                color: Style.ink,
                in: CGRect(x: tocX, y: y, width: leftW, height: 34)
            )
            drawRight(
                rightText,
                font: metaFont,
                color: Style.secondary,
                in: CGRect(x: tocX + tocW - rightSize.width - 2, y: y + 2, width: rightSize.width + 2, height: 20)
            )
            y += max(leftH, 18) + 8
        }

        // Leader note
        if options.includeAnswerKey {
            let note = "Tip for group leaders: all answer keys are grouped at the end of this booklet, so you can print just the puzzle pages for your group."
            drawCentered(
                note,
                font: Style.sans(9.5),
                color: Style.secondary,
                in: CGRect(x: m + 20, y: footerTop - 42, width: contentW - 40, height: 36)
            )
        }

        drawFooter(in: bounds, pageNumber: nil)
    }

    // MARK: - Page 1: Grid

    private static func drawPuzzleGridPage(
        in bounds: CGRect,
        puzzle: PuzzleItem,
        stepLabel: String?,
        pageNumber: Int?,
        context: CGContext
    ) {
        let m = Style.margin
        let contentW = bounds.width - m * 2
        let footerTop = bounds.height - m - 34

        let headerBottom = drawHeader(
            in: bounds,
            title: puzzle.title,
            subtitle: puzzleSubtitle(puzzle, stepLabel: stepLabel)
        )

        // Reserve space for the verse quote at the bottom so the grid never collides with it.
        let verseFont = Style.serifItalic(11)
        let verseString = formattedVerse(puzzle)
        let verseW = contentW - 36
        let verseHeight = verseString.isEmpty
            ? 0
            : measureText(verseString, font: verseFont, width: verseW, lineSpacing: 3, alignment: .center)
        let verseGap: CGFloat = verseString.isEmpty ? 0 : 20
        let gridTop = headerBottom + 18
        let maxGridH = max(180, footerTop - 16 - verseHeight - verseGap - gridTop)

        let crop = playableBounds(of: puzzle)
        let maxDim = max(crop.rows.count, crop.cols.count)
        // Cap individual cells so small 5×5 / 7×7 Minis look balanced on US Letter / A4.
        let maxCellSize: CGFloat = 46
        let availableSide = min(contentW * 0.90, maxGridH, CGFloat(maxDim) * maxCellSize)
        let cell = floor(availableSide / CGFloat(max(maxDim, 1)))
        let gridW = cell * CGFloat(crop.cols.count)
        let gridH = cell * CGFloat(crop.rows.count)
        let gx = (bounds.width - gridW) / 2
        // Center vertically in the band above the verse.
        let bandH = maxGridH
        let gy = gridTop + max(0, (bandH - gridH) / 2)

        drawGrid(
            puzzle: puzzle,
            crop: crop,
            origin: CGPoint(x: gx, y: gy),
            cell: cell,
            showAnswers: false,
            context: context
        )

        if !verseString.isEmpty {
            let verseY = min(gy + gridH + verseGap, footerTop - 12 - verseHeight)
            drawCentered(
                verseString,
                font: verseFont,
                color: Style.ink,
                in: CGRect(x: m + 18, y: verseY, width: verseW, height: verseHeight + 6),
                lineSpacing: 3
            )
        }

        drawFooter(in: bounds, pageNumber: pageNumber)
    }

    // MARK: - Page 2+: Clues (Auto-paginated)

    private static func drawCluePages(
        in bounds: CGRect,
        puzzle: PuzzleItem,
        stepLabel: String?,
        options: Options,
        isBooklet: Bool,
        beginPage: () -> Int
    ) {
        let m = Style.margin
        let contentW = bounds.width - m * 2
        let colGap: CGFloat = 26
        let colW = (contentW - colGap) / 2
        let footerTop = bounds.height - m - 34

        let clueFont = Style.sans(options.largePrint ? 12.0 : 9.5)
        let headingFont = Style.serifBold(options.largePrint ? 14.5 : 12.5)
        let clueSpacing: CGFloat = options.largePrint ? 7.0 : 5.0
        let lineSpacing: CGFloat = options.largePrint ? 2.5 : 1.5

        var remainingAcross = puzzle.acrossClues
        var remainingDown = puzzle.downClues
        var continuation = false

        repeat {
            let pageNum = beginPage()
            let pageTitle = continuation ? "\(puzzle.title) (continued)" : puzzle.title
            let headerBottom = drawHeader(
                in: bounds,
                title: pageTitle,
                subtitle: puzzleSubtitle(puzzle, stepLabel: stepLabel)
            )
            let startY = headerBottom + 18
            let maxY = footerTop - 34

            if !remainingAcross.isEmpty {
                remainingAcross = drawClueColumn(
                    heading: continuation ? "Across (cont.)" : "Across",
                    clues: remainingAcross,
                    x: m,
                    yStart: startY,
                    width: colW,
                    maxY: maxY,
                    headingFont: headingFont,
                    clueFont: clueFont,
                    clueSpacing: clueSpacing,
                    lineSpacing: lineSpacing
                )
            }

            if !remainingDown.isEmpty {
                remainingDown = drawClueColumn(
                    heading: continuation ? "Down (cont.)" : "Down",
                    clues: remainingDown,
                    x: m + colW + colGap,
                    yStart: startY,
                    width: colW,
                    maxY: maxY,
                    headingFont: headingFont,
                    clueFont: clueFont,
                    clueSpacing: clueSpacing,
                    lineSpacing: lineSpacing
                )
            }

            let isLastCluePage = remainingAcross.isEmpty && remainingDown.isEmpty
            if isLastCluePage {
                let note: String
                if options.includeAnswerKey {
                    note = puzzle.hasReferences
                        ? "Every answer comes from Scripture — verse references and solutions are in the answer key."
                        : "Every answer comes from Scripture — the full answer key is at the back."
                } else {
                    note = "Every answer comes from Scripture."
                }
                drawLeft(
                    note,
                    font: Style.sans(8.5),
                    color: Style.secondary,
                    in: CGRect(x: m, y: footerTop - 24, width: contentW, height: 18)
                )
            }

            drawFooter(in: bounds, pageNumber: isBooklet ? pageNum : nil)
            continuation = true
        } while !remainingAcross.isEmpty || !remainingDown.isEmpty
    }

    /// Draws as many clues as fit above `maxY`, returning any clues left over for the next page.
    private static func drawClueColumn(
        heading: String,
        clues: [ClueItem],
        x: CGFloat,
        yStart: CGFloat,
        width: CGFloat,
        maxY: CGFloat,
        headingFont: UIFont,
        clueFont: UIFont,
        clueSpacing: CGFloat,
        lineSpacing: CGFloat
    ) -> [ClueItem] {
        var y = yStart
        let headingH = drawLeft(
            heading,
            font: headingFont,
            color: Style.ink,
            in: CGRect(x: x, y: y, width: width, height: 24)
        )
        y += headingH + 8

        var index = 0
        while index < clues.count {
            let clue = clues[index]
            let line = "\(clue.number). \(clue.text) (\(clue.answer.count))"
            let h = measureText(line, font: clueFont, width: width, lineSpacing: lineSpacing, alignment: .left)
            // Always place at least one clue per column to guarantee termination.
            if y + h > maxY && index > 0 {
                break
            }
            _ = drawLeft(
                line,
                font: clueFont,
                color: Style.ink,
                in: CGRect(x: x, y: y, width: width, height: h + 2),
                lineSpacing: lineSpacing
            )
            y += h + clueSpacing
            index += 1
        }
        return Array(clues[index...])
    }

    // MARK: - Answer Key Page(s)

    private static func drawAnswerKeyPages(
        in bounds: CGRect,
        puzzle: PuzzleItem,
        stepLabel: String?,
        options: Options,
        isBooklet: Bool,
        context: CGContext,
        beginPage: () -> Int
    ) {
        let m = Style.margin
        let contentW = bounds.width - m * 2
        let footerTop = bounds.height - m - 34

        let firstPageNum = beginPage()
        let keySubtitle = stepLabel.map { "\($0)  ·  \(puzzle.reference)" } ?? puzzle.reference
        let headerBottom = drawHeader(
            in: bounds,
            title: "Answer Key — \(puzzle.title)",
            subtitle: keySubtitle
        )

        let crop = playableBounds(of: puzzle)
        let maxDim = max(crop.rows.count, crop.cols.count)
        let maxKeyGrid: CGFloat = min(270, contentW * 0.65, CGFloat(maxDim) * 32)
        let cell = floor(maxKeyGrid / CGFloat(max(maxDim, 1)))
        let gridW = cell * CGFloat(crop.cols.count)
        let gridH = cell * CGFloat(crop.rows.count)
        let gx = (bounds.width - gridW) / 2
        let gy = headerBottom + 14

        drawGrid(
            puzzle: puzzle,
            crop: crop,
            origin: CGPoint(x: gx, y: gy),
            cell: cell,
            showAnswers: true,
            context: context
        )

        let entries: [String] = puzzle.acrossClues.map {
            let ref = $0.reference.map { " — \($0)" } ?? ""
            return "\($0.number)A. \($0.answer)\(ref)"
        } + puzzle.downClues.map {
            let ref = $0.reference.map { " — \($0)" } ?? ""
            return "\($0.number)D. \($0.answer)\(ref)"
        }

        let columns = options.largePrint ? 2 : 3
        let colGap: CGFloat = 14
        let colW = (contentW - colGap * CGFloat(columns - 1)) / CGFloat(columns)
        let font = Style.sans(options.largePrint ? 9.5 : 8.0)
        let rowH: CGFloat = options.largePrint ? 14.5 : 12.0

        var cursor = 0
        var listTop = gy + gridH + 20
        var currentPageNum = firstPageNum

        while cursor < entries.count {
            let availableH = max(rowH, footerTop - 12 - listTop)
            let rowsPerCol = max(1, Int(floor(availableH / rowH)))
            let capacity = rowsPerCol * columns
            let end = min(entries.count, cursor + capacity)
            let slice = Array(entries[cursor..<end])
            let balancedRows = max(1, Int(ceil(Double(slice.count) / Double(columns))))

            for (offset, line) in slice.enumerated() {
                let col = offset / balancedRows
                let row = offset % balancedRows
                let x = m + CGFloat(col) * (colW + colGap)
                let y = listTop + CGFloat(row) * rowH
                drawSingleLineTruncated(
                    line,
                    font: font,
                    color: Style.ink,
                    in: CGRect(x: x, y: y, width: colW, height: rowH)
                )
            }

            drawFooter(in: bounds, pageNumber: isBooklet ? currentPageNum : nil)
            cursor = end

            if cursor < entries.count {
                currentPageNum = beginPage()
                let contHeaderBottom = drawHeader(
                    in: bounds,
                    title: "Answer Key — \(puzzle.title) (cont.)",
                    subtitle: keySubtitle
                )
                listTop = contHeaderBottom + 16
            }
        }

        // Handle edge case where a puzzle somehow had zero clues.
        if entries.isEmpty {
            drawFooter(in: bounds, pageNumber: isBooklet ? firstPageNum : nil)
        }
    }

    // MARK: - Grid Drawing

    private struct GridBounds {
        let rows: ClosedRange<Int>
        let cols: ClosedRange<Int>
    }

    /// Trims outer all-block border rows/columns so smaller puzzles sit crisply
    /// on paper without thick black margins.
    private static func playableBounds(of puzzle: PuzzleItem) -> GridBounds {
        var minR = puzzle.size
        var maxR = -1
        var minC = puzzle.size
        var maxC = -1
        for (r, rowStr) in puzzle.grid.enumerated() where r < puzzle.size {
            for (c, ch) in rowStr.enumerated() where c < puzzle.size && ch != "." {
                minR = min(minR, r); maxR = max(maxR, r)
                minC = min(minC, c); maxC = max(maxC, c)
            }
        }
        guard maxR >= minR, maxC >= minC else {
            let last = max(0, puzzle.size - 1)
            return GridBounds(rows: 0...last, cols: 0...last)
        }
        return GridBounds(rows: minR...maxR, cols: minC...maxC)
    }

    private static func drawGrid(
        puzzle: PuzzleItem,
        crop: GridBounds,
        origin: CGPoint,
        cell: CGFloat,
        showAnswers: Bool,
        context: CGContext
    ) {
        var numbers: [String: Int] = [:]
        for clue in puzzle.clues {
            numbers["\(clue.row),\(clue.col)"] = clue.number
        }

        let numberFont = Style.sans(max(5.2, cell * 0.25), weight: .medium)
        let letterFont = Style.sans(max(7.5, cell * 0.54), weight: .bold)

        context.saveGState()
        for r in crop.rows {
            let rowChars = r < puzzle.grid.count ? Array(puzzle.grid[r]) : []
            for c in crop.cols {
                let ch: Character = c < rowChars.count ? rowChars[c] : "."
                let rect = CGRect(
                    x: origin.x + CGFloat(c - crop.cols.lowerBound) * cell,
                    y: origin.y + CGFloat(r - crop.rows.lowerBound) * cell,
                    width: cell,
                    height: cell
                )

                if ch == "." {
                    context.setFillColor(Style.blockFill.cgColor)
                    context.fill(rect)
                } else {
                    context.setFillColor(UIColor.white.cgColor)
                    context.fill(rect)
                    context.setStrokeColor(Style.gridBorder.cgColor)
                    context.setLineWidth(0.6)
                    context.stroke(rect)

                    if let number = numbers["\(r),\(c)"] {
                        let numInset = max(1.2, cell * 0.06)
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: numberFont,
                            .foregroundColor: Style.ink,
                        ]
                        ("\(number)" as NSString).draw(
                            at: CGPoint(x: rect.minX + numInset, y: rect.minY + numInset * 0.6),
                            withAttributes: attrs
                        )
                    }

                    if showAnswers {
                        let style = NSMutableParagraphStyle()
                        style.alignment = .center
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: letterFont,
                            .foregroundColor: Style.ink,
                            .paragraphStyle: style,
                        ]
                        let letter = String(ch).uppercased()
                        let size = (letter as NSString).size(withAttributes: attrs)
                        // Shift down slightly when the cell also carries a clue number.
                        let hasNum = numbers["\(r),\(c)"] != nil
                        let yOffset = hasNum
                            ? (rect.height - size.height) * 0.64
                            : (rect.height - size.height) * 0.50
                        (letter as NSString).draw(
                            in: CGRect(x: rect.minX, y: rect.minY + yOffset, width: rect.width, height: size.height),
                            withAttributes: attrs
                        )
                    }
                }
            }
        }

        // Crisp outer frame around the whole grid.
        let outer = CGRect(
            x: origin.x,
            y: origin.y,
            width: cell * CGFloat(crop.cols.count),
            height: cell * CGFloat(crop.rows.count)
        )
        context.setStrokeColor(Style.gridBorder.cgColor)
        context.setLineWidth(1.25)
        context.stroke(outer)
        context.restoreGState()
    }

    // MARK: - Header & Footer

    private static func puzzleSubtitle(_ puzzle: PuzzleItem, stepLabel: String?) -> String {
        var parts: [String] = []
        if let stepLabel { parts.append(stepLabel) }
        if !puzzle.reference.isEmpty { parts.append(puzzle.reference) }
        parts.append("\(puzzle.size)×\(puzzle.size)")
        parts.append(puzzle.difficultyLabel)
        parts.append("Bible Crossword Challenge")
        return parts.joined(separator: "  ·  ")
    }

    private static func formattedVerse(_ puzzle: PuzzleItem) -> String {
        let trimmed = puzzle.verse
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"\u{201C}\u{201D}"))
        guard !trimmed.isEmpty else { return "" }
        if puzzle.reference.isEmpty {
            return "\u{201C}\(trimmed)\u{201D}"
        }
        return "\u{201C}\(trimmed)\u{201D}  — \(puzzle.reference)"
    }

    private static func drawHeader(in bounds: CGRect, title: String, subtitle: String) -> CGFloat {
        let m = Style.margin
        let contentW = bounds.width - m * 2
        var y = m - 6

        let titleH = drawCentered(
            title,
            font: Style.serifBold(20),
            color: Style.ink,
            in: CGRect(x: m, y: y, width: contentW, height: 60)
        )
        y += titleH + 4

        let subH = drawCentered(
            subtitle,
            font: Style.sans(9.5),
            color: Style.secondary,
            in: CGRect(x: m, y: y, width: contentW, height: 22)
        )
        return y + subH
    }

    private static func drawFooter(in bounds: CGRect, pageNumber: Int?) {
        let m = Style.margin
        let contentW = bounds.width - m * 2
        let y = bounds.height - m - 24

        drawRule(x: m, y: y - 8, width: contentW)
        _ = drawLeft(
            "Free to print for church, small groups, and family use.",
            font: Style.sans(8.0),
            color: Style.secondary,
            in: CGRect(x: m, y: y, width: contentW * 0.72, height: 14)
        )
        _ = drawLeft(
            "Bible Crossword Challenge  ·  biblecrosswordchallenge.com",
            font: Style.sans(8.0, weight: .semibold),
            color: Style.ink,
            in: CGRect(x: m, y: y + 11, width: contentW * 0.72, height: 14)
        )

        if let pageNumber {
            drawRight(
                "Page \(pageNumber)",
                font: Style.sans(8.5),
                color: Style.secondary,
                in: CGRect(x: m + contentW * 0.72, y: y + 5, width: contentW * 0.28, height: 16)
            )
        }
    }

    private static func drawRule(x: CGFloat, y: CGFloat, width: CGFloat) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: y))
        path.addLine(to: CGPoint(x: x + width, y: y))
        Style.rule.setStroke()
        path.lineWidth = 0.6
        path.stroke()
    }

    // MARK: - Text Drawing Helpers

    private static func measureText(
        _ text: String,
        font: UIFont,
        width: CGFloat,
        lineSpacing: CGFloat,
        alignment: NSTextAlignment
    ) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineSpacing = lineSpacing
        style.lineBreakMode = .byWordWrapping
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: style,
        ]
        let rect = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs,
            context: nil
        )
        return ceil(rect.height)
    }

    @discardableResult
    private static func drawCentered(
        _ text: String,
        font: UIFont,
        color: UIColor,
        in rect: CGRect,
        lineSpacing: CGFloat = 2,
        kern: CGFloat = 0
    ) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = lineSpacing
        style.lineBreakMode = .byWordWrapping
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
        if kern != 0 { attrs[.kern] = kern }
        let measured = (text as NSString).boundingRect(
            with: CGSize(width: rect.width, height: rect.height),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs,
            context: nil
        )
        (text as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs,
            context: nil
        )
        return ceil(measured.height)
    }

    @discardableResult
    private static func drawLeft(
        _ text: String,
        font: UIFont,
        color: UIColor,
        in rect: CGRect,
        lineSpacing: CGFloat = 1.5
    ) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.alignment = .left
        style.lineSpacing = lineSpacing
        style.lineBreakMode = .byWordWrapping
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
        let measured = (text as NSString).boundingRect(
            with: CGSize(width: rect.width, height: rect.height),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs,
            context: nil
        )
        (text as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs,
            context: nil
        )
        return ceil(measured.height)
    }

    private static func drawRight(
        _ text: String,
        font: UIFont,
        color: UIColor,
        in rect: CGRect
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = .right
        style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }

    private static func drawSingleLineTruncated(
        _ text: String,
        font: UIFont,
        color: UIColor,
        in rect: CGRect
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = .left
        style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }
}

// MARK: - MainActor Bridges from App Models

extension PrintablePDF.PuzzleItem {
    init(puzzle: Puzzle) {
        self.init(
            id: puzzle.id,
            title: puzzle.title,
            difficultyLabel: puzzle.difficulty.label,
            verse: puzzle.verse,
            reference: puzzle.reference,
            size: puzzle.size,
            grid: puzzle.grid,
            clues: puzzle.clues.map {
                PrintablePDF.ClueItem(
                    number: $0.number,
                    direction: $0.direction.rawValue,
                    row: $0.row,
                    col: $0.col,
                    text: $0.text,
                    answer: $0.answer,
                    reference: $0.reference
                )
            }
        )
    }
}

extension PrintablePDF.Document {
    init(puzzle: Puzzle) {
        self.init(
            id: puzzle.id,
            kind: .puzzle,
            title: puzzle.title,
            subtitle: nil,
            puzzles: [PrintablePDF.PuzzleItem(puzzle: puzzle)]
        )
    }

    init(pack: PuzzlePack, puzzles: [Puzzle]) {
        self.init(
            id: pack.id,
            kind: .pack,
            title: pack.title,
            subtitle: pack.blurb,
            puzzles: puzzles.map(PrintablePDF.PuzzleItem.init(puzzle:))
        )
    }

    init(quest: QuestLine, puzzles: [Puzzle]) {
        self.init(
            id: quest.id,
            kind: .journey,
            title: quest.title,
            subtitle: quest.blurb,
            puzzles: puzzles.map(PrintablePDF.PuzzleItem.init(puzzle:))
        )
    }
}
