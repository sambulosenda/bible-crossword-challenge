//
//  BadgeStrip.swift
//  Bible Crossword Challenge
//
//  Four badges on Profile: the last ones earned, in gold, then the next with a
//  ring that closes as it gets nearer (2026-12-29). It was a row with a grey
//  star and "6 of 14", which named the badges and showed none of them.
//

import SwiftUI

struct BadgeStrip: View {
    let profile: PlayerProfile

    @Environment(\.dynamicTypeSize) private var typeSize

    private static let count = 4

    private var next: Achievement? { Achievements.next(for: profile) }

    /// Oldest first, so the row runs toward the one still to come. The profile
    /// lists badges as they are earned; one it hasn't listed yet is the newest.
    private var earned: [Achievement] {
        let order = profile.unlockedAchievementIDs
        return Achievements.all
            .filter { $0.isUnlocked(by: profile) }
            .enumerated()
            .sorted {
                let left = order.firstIndex(of: $0.element.id) ?? order.count
                let right = order.firstIndex(of: $1.element.id) ?? order.count
                return (left, $0.offset) < (right, $1.offset)
            }
            .map(\.element)
    }

    var body: some View {
        let next = next
        let recent = Array(earned.suffix(next == nil ? Self.count : Self.count - 1))
        let later = Achievements.all
            .filter { !$0.isUnlocked(by: profile) && $0.id != next?.id }
            .prefix(Self.count - recent.count - (next == nil ? 0 : 1))

        VStack(spacing: Theme.Spacing.m) {
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: Theme.Spacing.s, alignment: .top),
                    count: typeSize.isAccessibilitySize ? 2 : Self.count
                ),
                spacing: Theme.Spacing.m
            ) {
                ForEach(recent) { badge in
                    column(badge.title, isEarned: true) { BadgeMedal(symbol: badge.symbol, size: Self.medal) }
                }
                if let next {
                    column(next.title, isEarned: false) {
                        UnearnedMedal(symbol: next.symbol, size: Self.medal, progress: next.progress(for: profile))
                    }
                }
                ForEach(later) { badge in
                    column(badge.title, isEarned: false) {
                        UnearnedMedal(symbol: badge.symbol, size: Self.medal, progress: nil)
                    }
                }
            }
            if let next { goal(next) }
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .elevatedCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    private static let medal: CGFloat = 60

    private func column<Medal: View>(
        _ title: String, isEarned: Bool, @ViewBuilder medal: () -> Medal
    ) -> some View {
        VStack(spacing: Theme.Spacing.s) {
            medal()
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(isEarned ? .primary : .secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    /// What earns the next one, in words: a name and a ring don't say.
    private func goal(_ badge: Achievement) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Theme.Spacing.s))
        return layout {
            Text("Next: \(badge.goalPhrase)")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let left = badge.leftLine(for: profile) {
                Text(left)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundStyle(Theme.badgeInk)
                    .fixedSize()
            }
        }
        .font(.subheadline)
        .multilineTextAlignment(.leading)
    }

    private var spokenLabel: String {
        var parts = ["Badges, \(earned.count) of \(Achievements.all.count) earned"]
        if let next {
            parts.append("Next, \(next.title): \(next.goalPhrase)")
            if let left = next.leftLine(for: profile) { parts.append(left) }
        }
        return parts.joined(separator: ". ")
    }
}

/// A badge still to come: grey, with a gold ring for how much of it is done.
private struct UnearnedMedal: View {
    let symbol: String
    let size: CGFloat
    /// Nil for one further off, which gets no ring at all.
    let progress: Double?

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.36, weight: .semibold))
            .foregroundStyle(progress == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
            .frame(width: size, height: size)
            .background(Color.primary.opacity(0.05), in: .circle)
            .overlay {
                if let progress {
                    let ring = Circle().inset(by: 2)
                    ring.stroke(Color.primary.opacity(0.08), lineWidth: 4)
                    ring.trim(from: 0, to: progress)
                        .stroke(Theme.badgeRim, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .accessibilityHidden(true)
    }
}

extension Achievement {
    /// "solve 10 puzzles without hints": the detail inside a sentence.
    var goalPhrase: String { detail.prefix(1).lowercased() + detail.dropFirst() }

    /// The goal's own count; nil for a time goal.
    var target: Int? {
        switch goal {
        case .puzzles(let t), .noHints(let t), .packsCompleted(let t), .questsCompleted(let t): t
        case .difficulty(_, let t): t
        case .fastSolve: nil
        }
    }

    /// "7 to go", or for a time goal the player's best: a time goal has no
    /// count to close.
    func leftLine(for profile: PlayerProfile) -> String? {
        if let left = remaining(for: profile) { return "\(left) to go" }
        return profile.bestSolveSeconds.map { "Best \(TimeFormat.clock($0))" }
    }
}
