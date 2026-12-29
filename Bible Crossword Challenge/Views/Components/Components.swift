//
//  Components.swift
//  Bible Crossword Challenge
//
//  Small reusable views shared across screens.
//

import SwiftUI

// MARK: - Row icons

extension EnvironmentValues {
    /// Draws `CoverRow`s grey instead of their feature tint. On everywhere
    /// since 2026-11-02: a hue per feature put five colours on a screen. Blue
    /// is for actions; set false only where colour is status.
    @Entry var rowIconsNeutral = true
}

/// Feature tints for `CoverRow`. One place, so a feature is the same colour
/// wherever it's listed.
enum FeatureTint {
    static let daily = Theme.accent
    static let mini = Color.teal
    static let sunday = Color.orange
    static let journey = Color.green
    // Indigo, not purple: the iOS 26 system purple renders near-magenta
    // and shouted beside the muted pack covers on the shelf below.
    static let memory = Color.indigo
    static let badge = Theme.badgeRim
    static let readingPlan = Color.brown
    /// The Bible row on Today: the reading family, so it matches its plans.
    static let bible = readingPlan
    /// Done, as everywhere in the app.
    static let solved = Color.green
}

// MARK: - Difficulty pill

struct DifficultyBadge: View {
    let difficulty: PuzzleDifficulty

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Text(difficulty.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, 4)
            // The capsule firms up under increased contrast too. A tint at 0.18
            // is a whisper of a shape, and the setting is asking for the shape.
            .background(difficulty.tint.opacity(contrast == .increased ? 0.28 : 0.18), in: .capsule)
            .foregroundStyle(textColor)
    }

    /// The bright system tints fail WCAG contrast on the faint tinted capsule in
    /// light mode, so use a darker same-hue shade there.
    ///
    /// Dark mode reads fine on the system tint, and that tint already carries
    /// its own increased-contrast variant, so dark needs nothing here. Light is
    /// hand-mixed and therefore has to mix its own darker step as well.
    private var textColor: Color {
        guard scheme == .light else { return difficulty.tint }
        let high = contrast == .increased
        switch difficulty {
        case .easy:   return high ? Color(red: 0.04, green: 0.31, blue: 0.11)
                                  : Color(red: 0.10, green: 0.42, blue: 0.18)
        case .medium: return high ? Color(red: 0.42, green: 0.22, blue: 0.0)
                                  : Color(red: 0.55, green: 0.31, blue: 0.0)
        case .hard:   return high ? Color(red: 0.33, green: 0.10, blue: 0.52)
                                  : Color(red: 0.45, green: 0.18, blue: 0.66)
        }
    }
}

// MARK: - Title revealed on scroll

/// For a detail screen whose header card already names it: the bar shows the
/// title only once that header has scrolled up under it — the App Store's
/// detail-page pattern — rather than saying the name twice on arrival.
/// `navigationTitle` stays set underneath, so the back button on any screen
/// pushed from here still reads the name.
private struct RevealedTitle: ViewModifier {
    let title: String
    let isRevealed: Bool

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .principal) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(isRevealed ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: isRevealed)
                    .accessibilityHidden(!isRevealed)
            }
        }
    }
}

extension View {
    func revealedTitle(_ title: String, when isRevealed: Bool) -> some View {
        modifier(RevealedTitle(title: title, isRevealed: isRevealed))
    }

    /// Reports whether this view has (nearly) scrolled up under the navigation
    /// bar. The bar ends a little under 120pt in window space on current
    /// iPhones; 150 trips once only the header's last strip is left, by which
    /// point the name it carries is long gone — at 120 a short page could
    /// never scroll far enough to hand the name to the bar.
    func onScrolledUnderBar(_ action: @escaping (Bool) -> Void) -> some View {
        onGeometryChange(for: Bool.self) { proxy in
            proxy.frame(in: .global).maxY < 150
        } action: { action($0) }
    }
}
