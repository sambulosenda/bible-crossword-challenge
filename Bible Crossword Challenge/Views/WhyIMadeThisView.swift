//
//  WhyIMadeThisView.swift
//  Bible Crossword Challenge
//
//  The maker's note, from Settings → About (2026-11-04). A letter,
//  signed: a note from the person who built the app, not marketing.
//  Kept out of onboarding and Today on purpose — day 0 is where players are
//  lost, and Today already opens on a verse.
//

import SwiftUI

struct WhyIMadeThisView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                // The verse behind it leads, on the blue card every page
                // leads with (2026-12-29); the note is set as a letter.
                VStack(spacing: Theme.Spacing.m) {
                    Text("Your word is a lamp to my feet and a light to my path.")
                        .font(.scripture(.title, weight: .semibold))
                        .lineSpacing(4)
                    Text("Psalm 119:105")
                        .font(.subheadline.weight(.semibold))
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.xl)
                .heroCard()
                .accessibilityElement(children: .combine)

                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    Text("I built Bible Crossword so that a few minutes with a puzzle become a few minutes in God's Word.")
                    Text("Every clue leads back to a verse. Each answer you fill in is a line of Scripture you've read, thought about and carried with you. Day by day, that adds up.")
                    Text("Wherever you are in your walk with Christ, I'm glad you're here.")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sambulo")
                            .font(.scripture(.title2, weight: .semibold))
                            .italic()
                        Text("Maker of Bible Crossword")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, Theme.Spacing.s)
                    .accessibilityElement(children: .combine)
                }
                .font(.scripture(.title3))
                .lineSpacing(5)
                .padding(.horizontal, Theme.Spacing.s)
            }
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 560, alignment: .leading)
            .padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Why I made this")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack { WhyIMadeThisView() }
}
