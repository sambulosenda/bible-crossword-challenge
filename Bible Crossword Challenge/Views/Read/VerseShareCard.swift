//
//  VerseShareCard.swift
//  Bible Crossword Challenge
//
//  A verse as a shareable image, from the reader's long-press. The brand blue
//  and white of the app's own verse cards since 2026-12-29: it was a navy
//  gradient with gold, which matched nothing the friend would find on
//  installing. Fixed colours and sizes, so the picture is the same whatever
//  the sender's settings.
//

import SwiftUI

struct VerseShareCard: View {
    let verse: String
    let reference: String

    private static let size = CGSize(width: 340, height: 425)

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(spacing: 18) {
                Text(verse)
                    .font(.system(size: 30, weight: .semibold, design: .serif))
                    .lineSpacing(6)
                    .lineLimit(11)
                    .minimumScaleFactor(0.5)
                Text(reference)
                    .font(.system(size: 18, weight: .semibold))
            }
            .multilineTextAlignment(.center)

            Spacer(minLength: 24)

            HStack(spacing: 10) {
                mark
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bible Crossword")
                        .font(.system(size: 14, weight: .semibold))
                    Text(ShareConfig.siteName)
                        .font(.system(size: 12, weight: .medium))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(28)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(red: 0x0A / 255, green: 0x6C / 255, blue: 0xD6 / 255))
        .environment(\.dynamicTypeSize, .large)
    }

    /// A few squares of a board: what the app is, without a word for it.
    private var mark: some View {
        GridThumbnail(grid: ["..A..", "AAAAA", "..A.A", "..AAA", "....A"], tint: .white, gap: 1, cropsToContent: true)
            .frame(width: 32, height: 32)
    }
}

#Preview {
    VerseShareCard(
        verse: "For God so loved the world that He gave His one and only Son, that everyone who believes in Him shall not perish but have eternal life.",
        reference: "John 3:16"
    )
}
