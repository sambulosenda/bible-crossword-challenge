//
//  VerseWithGaps.swift
//  Bible Crossword Challenge
//
//  A memory verse as the next round will ask it: the words on show in serif,
//  the hidden ones as empty squares, one a letter (2026-12-29). The Memory
//  Verses page leads with it, so what practising means is seen, not described.
//

import SwiftUI

struct VerseWithGaps: View {
    /// A word of the verse, and whether the round hides it.
    struct Word: Identifiable {
        let id: Int
        let text: String
        /// Squares to draw for it. Zero while it's on show.
        let gap: Int
        /// The comma or full stop a hidden word leaves behind.
        let tail: String
    }

    let words: [Word]

    @ScaledMetric(relativeTo: .title3) private var square: CGFloat = 11
    @ScaledMetric(relativeTo: .title3) private var space: CGFloat = 6

    /// The verse with this level's words hidden. Whole when it can't be cut
    /// one word to one square run, which the store's own limits all but rule
    /// out.
    init(reference: String, verseText: String, level: Int) {
        let shown = verseText.split(separator: " ").map(String.init)
        let built = MemoryCloze.build(reference: reference, verseText: verseText, level: level)
        let hidden = built?.wordCount == shown.count ? built?.blankedWordIndices ?? [] : []
        words = shown.enumerated().map { index, text in
            let letters = text.count(where: \.isLetter)
            guard hidden.contains(index), letters > 0 else {
                return Word(id: index, text: text, gap: 0, tail: "")
            }
            let tail = String(text.reversed().prefix { !$0.isLetter }.reversed())
            return Word(id: index, text: text, gap: letters, tail: tail)
        }
    }

    var body: some View {
        CenteredFlow(spacing: space, lineSpacing: space) {
            ForEach(words) { word in
                if word.gap > 0 {
                    HStack(spacing: 2) {
                        ForEach(0..<word.gap, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: square * 0.22, style: .continuous)
                                .fill(.white)
                                .frame(width: square, height: square * 1.45)
                        }
                        Text(word.tail)
                    }
                } else {
                    Text(word.text)
                }
            }
        }
        .font(.scripture(.title3))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        words.map { $0.gap > 0 ? "blank" + $0.tail : $0.text }.joined(separator: " ")
    }
}

/// Words in centred lines, as a title sets them.
private struct CenteredFlow: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(width: proposal.width ?? .infinity, subviews: subviews)
        let height = lines.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: proposal.width ?? lines.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + (bounds.width - line.width) / 2
            for index in line.range {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + line.height / 2), anchor: .leading, proposal: .unspecified)
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    private struct Line { var range: Range<Int>; var width: CGFloat; var height: CGFloat }

    private func lines(width: CGFloat, subviews: Subviews) -> [Line] {
        var lines: [Line] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if var last = lines.last, last.width + spacing + size.width <= width {
                last.range = last.range.lowerBound..<(index + 1)
                last.width += spacing + size.width
                last.height = max(last.height, size.height)
                lines[lines.count - 1] = last
            } else {
                lines.append(Line(range: index..<(index + 1), width: size.width, height: size.height))
            }
        }
        return lines
    }
}
