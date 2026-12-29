//
//  AchievementsView.swift
//  Bible Crossword Challenge
//
//  The badges. A pushed screen since 2.8, reached from Profile's Badges row
//  and Today's next-badge row; it held a tab of its own before that, while
//  the reader, memory verses and the journey map had no front door at all
//  (see `ReadView`).
//
//  Three groups since 2026-10-24 (design canvas): what you've earned, as gold
//  medallions; the one badge the next puzzles count toward; and the rest,
//  quietly. It was fourteen identical cards, earned and locked alike, each
//  with a bar — on day one fourteen empty bars, read as homework.
//

import SwiftUI

struct AchievementsView: View {
    let profile: PlayerProfile
    /// Which surface pushed it — `profile` or `home_card`.
    var source: String = "profile"

    @Environment(\.analytics) private var analytics
    @Environment(\.dynamicTypeSize) private var typeSize

    private var earned: [Achievement] {
        Achievements.all.filter { $0.isUnlocked(by: profile) }
    }

    /// The badge Today's row names when one is within reach, so the two
    /// agree; otherwise the first not yet earned, in the list's own order.
    private var next: Achievement? {
        Achievements.next(for: profile)
    }

    private var stillToEarn: [Achievement] {
        Achievements.all.filter { !$0.isUnlocked(by: profile) && $0.id != next?.id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                // The one the next puzzles count toward leads, on the blue
                // card every page leads with (2026-12-29). It sat under the
                // medals, a row among rows.
                if let next {
                    nextCard(next)
                }
                if !earned.isEmpty {
                    earnedSection
                }
                if !stillToEarn.isEmpty {
                    lockedSection
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.xl)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Badges")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { analytics.log(.achievementsOpened(source: source)) }
    }

    // MARK: - Earned

    private var earnedSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Earned").sectionHeader()
                Spacer(minLength: Theme.Spacing.s)
                Text("\(earned.count) of \(Achievements.all.count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, Theme.Spacing.xs)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 3),
                spacing: 12
            ) {
                ForEach(earned) { badge in
                    medallion(badge)
                }
            }
        }
    }

    /// An earned badge: its symbol in gold on a gold-rimmed disc, the name
    /// under it. No date — the profile records which badges are earned, not
    /// when.
    private func medallion(_ badge: Achievement) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            BadgeMedal(symbol: badge.symbol, size: 60)
            // Two lines kept for the name, so a row's cards end level.
            Text(badge.title)
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: !typeSize.isAccessibilitySize)
        }
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.top, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .top)
        .elevatedCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(badge.title), earned. \(badge.detail)")
    }

    // MARK: - Next up

    private func nextCard(_ badge: Achievement) -> some View {
        let left = badge.remaining(for: profile)
        return VStack(spacing: Theme.Spacing.m) {
            BadgeMedal(symbol: badge.symbol, size: 88)
                .padding(.top, Theme.Spacing.s)
            VStack(spacing: Theme.Spacing.xs) {
                Text("Next badge")
                    .font(.footnote.weight(.semibold))
                Text(badge.title)
                    .font(.scripture(.title, weight: .bold))
                Text(badge.detail)
                    .font(.subheadline)
            }
            .fixedSize(horizontal: false, vertical: true)
            // A square a puzzle once there's something to fill, and never for
            // a time goal, which is met or not.
            VStack(spacing: Theme.Spacing.s) {
                if let left, let target = badge.target, target > 1, target <= 50 {
                    CountSquares(
                        filled: (0..<target).map { $0 < target - left },
                        columns: min(target, 25), side: target <= 12 ? 20 : 14,
                        ink: .white, empty: .white.opacity(0.34)
                    )
                } else if left != nil {
                    ProgressView(value: badge.progress(for: profile))
                        .tint(.white)
                        .frame(maxWidth: 240)
                }
                if let line = badge.leftLine(for: profile) {
                    Text(line)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.s)
        .heroCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Next badge: \(badge.title). \(badge.detail). \(badge.leftLine(for: profile) ?? "")")
    }

    // MARK: - Still to earn

    private var lockedSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Still to earn").sectionHeader()
                .padding(.horizontal, Theme.Spacing.xs)
            CardStack {
                ForEach(stillToEarn) { lockedRow($0) }
            }
        }
    }

    /// No bar and no count: the goal is all a badge this far off needs to say.
    private func lockedRow(_ badge: Achievement) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            // The medal before it's struck: the same disc and rim, in grey.
            Image(systemName: badge.symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 52, height: 52)
                .background(Color(.tertiarySystemFill), in: .circle)
                .overlay(Circle().strokeBorder(Color(.systemFill), lineWidth: 2))
            VStack(alignment: .leading, spacing: 2) {
                Text(badge.title)
                    .font(.headline)
                Text(badge.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .cardRowPadding()
        .elevatedCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(badge.title), not earned yet. \(badge.detail)")
    }
}
