//
//  Theme.swift
//  Bible Crossword Challenge
//
//  Shared design system, inspired by YouVersion's component language: Apple's
//  grouped background with white cards (since 2026-11-03), pill CTAs, and serif type
//  reserved for scripture and hero titles — on the app's own blue accent.
//  Hierarchy (not colour) still carries emphasis.
//

import SwiftUI
import UIKit

enum Theme {
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 32
    }

    static let cornerRadius: CGFloat = 20

    /// Feature cards — the one solid-colour card a screen leads with (Today's
    /// puzzle, a Journey, memory practice). Rounder than list cards so the two
    /// kinds read as different objects, not one card at two sizes.
    static let featureCornerRadius: CGFloat = 28

    /// The system accent (blue) — kept as the brand colour; the YouVersion
    /// influence lives in the components (white cards, pills, serif
    /// scripture, streak week row), not the hue.
    static let accent = Color.accentColor

    /// Resolves one colour across every context the system can ask for: light
    /// and dark, each at default and increased contrast, and — in dark only —
    /// each at the base and elevated interface levels.
    ///
    /// Every custom colour goes through here so none of them can ship with half
    /// its contexts filled in again. They used to answer only to light and
    /// dark, which meant Increase Contrast moved the system colours around them
    /// — the accent, the tints, the bars — while the canvas, the cards and the
    /// ink pills stayed exactly where they were. The setting's whole job on
    /// this app's screens is telling a white card from the paper behind it, and
    /// that was the one pair that did not respond.
    ///
    /// Elevation is the same story one layer up. In dark, the system lifts a
    /// background when its view comes to the front — a sheet, a popover — so
    /// the layer reads as being on top of the screen rather than replacing it.
    /// A custom background opts out of that, and this app sets one on every
    /// screen: the clue list over the grid was the same near-black as the grid,
    /// with a corner radius as the only clue that anything had been presented.
    /// Light has no base/elevated split — the system's own backgrounds resolve
    /// identically there — so only dark carries elevated values, and only the
    /// colours with a reason to lift pass them.
    private static func adaptive(
        light: UIColor,
        lightHighContrast: UIColor,
        dark: UIColor,
        darkHighContrast: UIColor,
        darkElevated: UIColor? = nil,
        darkElevatedHighContrast: UIColor? = nil
    ) -> Color {
        // `@Sendable`, so not main-actor isolated: SwiftUI resolves colours on
        // its async render thread too, and under Swift 6 an isolated provider
        // trapped there (EXC_BREAKPOINT in `dispatch_assert_queue`). It only
        // reads its captured `UIColor`s, which are Sendable.
        Color(uiColor: UIColor { @Sendable trait in
            let high = trait.accessibilityContrast == .high
            guard trait.userInterfaceStyle == .dark else {
                return high ? lightHighContrast : light
            }
            guard trait.userInterfaceLevel == .elevated else {
                return high ? darkHighContrast : dark
            }
            return high
                ? (darkElevatedHighContrast ?? darkHighContrast)
                : (darkElevated ?? dark)
        })
    }

    /// The accent for small type: caption and footnote lines, the Verse pill.
    /// The system blue is 3.5:1 on white and 2.8:1 on its own tint, short of
    /// the 4.5:1 that text this size needs (2026-12-23). This is 5.9:1 and
    /// 4.7:1; in dark, 6:1 and 4.9:1. Buttons, fills and borders keep `accent`.
    static let accentText = adaptive(
        light: rgb(0x0062C4),
        lightHighContrast: rgb(0x004A99),
        dark: rgb(0x409CFF),
        darkHighContrast: rgb(0x70BAFF)
    )

    /// The rim on celebration badges (solve, achievement, freeze). One token so
    /// the three badges can't drift apart, and darker on paper so the gold still
    /// reads against a light background.
    static let badgeRim = adaptive(
        light: UIColor(red: 0.804, green: 0.596, blue: 0.106, alpha: 1),          // #CD981B
        lightHighContrast: UIColor(red: 0.671, green: 0.478, blue: 0.055, alpha: 1),
        dark: UIColor(red: 0.976, green: 0.800, blue: 0.298, alpha: 1),           // #F9CC4C
        darkHighContrast: UIColor(red: 1.0, green: 0.867, blue: 0.451, alpha: 1)
    )

    /// Gold for type and glyphs on a gold wash — an earned badge's symbol, the
    /// "to go" count on the next one. The rim's gold is too light for that on
    /// paper (2.4:1); this clears 4.5:1 on `premiumWash`.
    static let badgeInk = adaptive(
        light: UIColor(red: 0.478, green: 0.353, blue: 0.055, alpha: 1),          // #7A5A0E
        lightHighContrast: UIColor(red: 0.380, green: 0.278, blue: 0.039, alpha: 1),
        dark: UIColor(red: 0.976, green: 0.800, blue: 0.298, alpha: 1),           // #F9CC4C
        darkHighContrast: UIColor(red: 1.0, green: 0.867, blue: 0.451, alpha: 1)
    )

    /// The warm wash at the top of the Premium page, fading into the paper —
    /// the chip's gold, let down far enough to sit behind type.
    static let premiumWash = adaptive(
        light: UIColor(red: 0.953, green: 0.906, blue: 0.784, alpha: 1),          // #F3E7C8
        lightHighContrast: UIColor(red: 0.953, green: 0.906, blue: 0.784, alpha: 1),
        dark: UIColor(red: 0.169, green: 0.141, blue: 0.078, alpha: 1),           // #2B2414
        darkHighContrast: UIColor(red: 0.169, green: 0.141, blue: 0.078, alpha: 1)
    )

    // MARK: - Surfaces

    /// The canvas: Apple's grouped background (2026-11-03), so every screen,
    /// the game included, sits on the same ground as Settings and Health. It
    /// was a warm paper (#F7F5F2) that the game screen didn't share, and the
    /// ground changed temperature when a puzzle opened. The system colour
    /// carries dark, increased contrast and elevated (sheet) variants itself.
    static let background = Color(.systemGroupedBackground)

    /// Card surface: Apple's grouped cell colour — white on the grey in light,
    /// a lifted grey on black in dark, one step lighter again in a sheet.
    static let surface = Color(.secondarySystemGroupedBackground)

    /// Every progress bar off a cover, in one colour (2026-10-25). Bars took
    /// their row's colour — green, gold, the pack's, the accent blue — and a
    /// screen of them read as a chart legend. The icon beside a bar already
    /// says what it measures; the bar only says how far. Bars on a coloured
    /// cover stay white.
    static var progressBar: Color { ink }

    /// "Ink" — the solid fill behind the one loud pill CTA per screen
    /// (black-on-light, white-on-dark, YouVersion's primary-button move).
    /// Increased contrast takes it the rest of the way to black and white.
    static let ink = adaptive(
        light: UIColor(white: 0.07, alpha: 1),
        lightHighContrast: .black,
        dark: .white,
        darkHighContrast: .white
    )

    /// Text/icon colour on an `ink` fill. Mirrors `ink` so the pair always
    /// resolves to opposite ends of the same axis.
    static let onInk = adaptive(
        light: .white,
        lightHighContrast: .white,
        dark: UIColor(white: 0.07, alpha: 1),
        darkHighContrast: .black
    )

    // MARK: Crossword grid

    /// Piece by Piece's ground: the system's grouped grey. The puzzle itself
    /// stands on `boardGround`.
    static let gameCanvas = Color(.systemGroupedBackground)

    /// What a puzzle's board stands on: one system grey deeper than the page,
    /// so the white squares stand up from it and the clue-and-keys panel
    /// (`entryPanel`, the page's own grey) reads as a sheet over it with no
    /// line between them. Brand blue was tried here and dropped at Sambulo's
    /// call (2026-12-29).
    static let boardGround = adaptive(
        light: rgb(0xE5E5EA),
        lightHighContrast: rgb(0xD8D8DC),
        dark: rgb(0x1C1C1E),
        darkHighContrast: rgb(0x242426)
    )

    /// A block on `boardGround`: a flat slot a shade into the ground, where a
    /// printed crossword prints black. A tile rather than a gap, so a 15×15
    /// shows where each word ends, and faint, as blocks are about 60% of a
    /// daily. Increased contrast deepens it.
    static let boardBlock = adaptive(
        light: rgb(0xDDDDE2),
        lightHighContrast: rgb(0x8E8E93),
        dark: rgb(0x121214),
        darkHighContrast: .black
    )

    /// An empty slot in Piece by Piece: a flat tile sunk into `boardGround`
    /// for the pieces to go into. The system's own gray 4, black in dark.
    /// Increased contrast deepens it.
    static let gridBlock = adaptive(
        light: rgb(0xD1D1D6),
        lightHighContrast: rgb(0x8E8E93),
        dark: rgb(0x0A0A0B),
        darkHighContrast: .black
    )

    /// The lower edge of a square you can type in: one point, as under a
    /// system key, so a letter and the square it goes in are the same kind of
    /// object. A deeper edge read as a toy tile. System gray 2 (gray 5 in
    /// dark), opaque, as it sits over both the page and the block below.
    static let gridEdge = adaptive(
        light: rgb(0xAEAEB2),
        lightHighContrast: rgb(0x6C6C70),
        dark: rgb(0x2C2C2E),
        darkHighContrast: rgb(0x8E8E93)
    )

    // MARK: Game keyboard

    /// A key on the page: white like the squares it fills, a lifted grey in
    /// dark. It was `secondarySystemBackground`, which in light is the page's
    /// own grey, so the letters floated with nothing to aim at (2026-12-22).
    static let padKey = adaptive(
        light: .white,
        lightHighContrast: .white,
        dark: rgb(0x2C2C2E),
        darkHighContrast: rgb(0x3A3A3C)
    )

    /// The bed the game's clue strip and keys sit on: the system keyboard's
    /// own grey (2026-10-24), so the entry area reads as the iPhone keyboard
    /// every player knows. It was a warm grey under the paper, which read as
    /// print rather than as an Apple keyboard.
    static let keyboardBed = adaptive(
        light: rgb(0xD1D3D9),
        lightHighContrast: rgb(0xC2C5CC),
        dark: rgb(0x2C2C2E),
        darkHighContrast: rgb(0x1C1C1E)
    )

    /// A letter key on the bed.
    static let keyFace = adaptive(
        light: .white,
        lightHighContrast: .white,
        dark: rgb(0x6C6C70),
        darkHighContrast: rgb(0x7C7C80)
    )

    /// The pencil and delete keys: a step off the letters, as the system
    /// keyboard sets its function keys.
    static let keyFaceAlt = adaptive(
        light: rgb(0xABB0BA),
        lightHighContrast: rgb(0x9AA0AB),
        dark: rgb(0x48484A),
        darkHighContrast: rgb(0x545458)
    )

    // MARK: Feature-card fills
    //
    // Solid fills that carry white text: the puzzle leading Today, in its
    // billing's colour. Each is a darker cut of its `FeatureTint` so 15pt
    // white clears 4.5:1 — the system colours don't (blue 4.0:1, teal 2.6:1,
    // orange 2.2:1), and the hero's meta line is 15pt. Increased contrast
    // darkens them further. Light and dark match closely: the card is a lit
    // object on either paper, not a surface that should sink into the dark.

    /// The daily puzzle's hero — the brand blue, deepened.
    static let heroDaily = adaptive(
        light: rgb(0x0A6CD6),
        lightHighContrast: rgb(0x0757B0),
        dark: rgb(0x1C5FBF),
        darkHighContrast: rgb(0x154C99)
    )

    /// The Mini's hero — teal, deepened.
    static let heroMini = adaptive(
        light: rgb(0x1E7F90),
        lightHighContrast: rgb(0x166674),
        dark: rgb(0x1A6E7D),
        darkHighContrast: rgb(0x145863)
    )

    /// The Sunday Special's hero — orange, deepened to a rust.
    static let heroSunday = adaptive(
        light: rgb(0xB5560E),
        lightHighContrast: rgb(0x964609),
        dark: rgb(0xA24C0C),
        darkHighContrast: rgb(0x873F0A)
    )


    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - Scripture type

extension Font {
    /// Scripture and hero titles are set in a serif (New York), matching how
    /// YouVersion renders verse content; UI chrome stays on the default sans.
    static func scripture(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .serif).weight(weight)
    }
}

// MARK: - Appearance preference

/// User-selectable app appearance, persisted via `@AppStorage("appTheme")` and
/// applied with `.preferredColorScheme` at the app root.
enum AppTheme: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// `nil` means follow the device setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

// MARK: - Elevated card surface

private struct ElevatedCard: ViewModifier {
    var fill: Color
    var cornerRadius: CGFloat

    @Environment(\.isInCardGroup) private var isInCardGroup

    func body(content: Content) -> some View {
        // Inside a `CardGroup` the row gives its card up to the group's one,
        // keeping a rectangle to tap across — without a fill, the empty
        // space beside the text stops taking touches.
        if isInCardGroup {
            content.contentShape(.rect)
        } else {
            // White card on warm paper, separated by the fill alone — the way
            // the system's own grouped content sits flat on iOS 26, where the
            // floating Liquid Glass bars are the one layer that lifts. A 5%
            // shadow used to ride under every card; thirty of them side by side
            // on a wide window read as haze.
            content
                .background(fill, in: .rect(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

extension EnvironmentValues {
    /// True for a row inside a `CardGroup`, whose `.elevatedCard()` then
    /// draws nothing: the group draws one card around all its rows.
    @Entry var isInCardGroup = false
}

/// The padding of an icon-title-chevron row. On its own the row is a card and
/// keeps a card's 24pt; inside a `CardGroup` it's a list row, and 24pt above
/// and below made each one ~96pt tall — three cards fused together rather
/// than a list. 16pt brings a row to 76pt.
private struct CardRowPadding: ViewModifier {
    @Environment(\.isInCardGroup) private var isInCardGroup

    func body(content: Content) -> some View {
        // Inside a group, the system list's measure: a 16pt margin and 12pt
        // above and below, so a 36pt icon row lands near 60pt. It was 24 and
        // 16 — rows ran ~80pt and read as stacked cards, not a list.
        content
            .padding(.horizontal, isInCardGroup ? Theme.Spacing.m : Theme.Spacing.l)
            .padding(.vertical, isInCardGroup ? 12 : Theme.Spacing.l)
    }
}

extension View {
    /// See `CardRowPadding`.
    func cardRowPadding() -> some View {
        modifier(CardRowPadding())
    }
}

/// Rows that each draw their own card, shown as one card: the inset-grouped
/// list shape, for things that are one list rather than separate headlines.
/// No lines between rows, here or in any list in the app (2026-12-29): the
/// rows' own padding keeps them apart.
struct CardGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        // The flag goes on the content before it's split into rows. Set on
        // each resolved row instead, it reached rows inside a button or link
        // (whose labels resolve late) but not a plain row — a Journey's
        // not-yet-open steps kept their standalone 24pt padding.
        Group(subviews: content.environment(\.isInCardGroup, true)) { rows in
            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(rows) { $0 }
                }
                // Outside the flag, so the group's own card is drawn.
                .elevatedCard()
            }
        }
    }
}

/// Separate buttons, one under another, each on its own card: for places to go
/// that aren't one list (2026-12-29). As with `CardGroup`, rows that render
/// nothing leave no gap, and with none there is nothing at all.
struct CardStack<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Group(subviews: content) { cards in
            if !cards.isEmpty {
                VStack(spacing: 12) {
                    ForEach(cards) { $0 }
                }
            }
        }
    }
}

/// Press feedback for whole-card tap targets (navigation cards, upsell rows).
/// `.plain` leaves them dead on touch — Apple's first fluid-interface rule is to
/// respond on pointer-down, so a card should subtly depress and dim the instant
/// a finger lands, not only navigate on release. Scale is dropped under Reduce
/// Motion; the dim stays as a non-vestibular press cue.
struct PressableCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressableCardBody(configuration: configuration)
    }
}

private struct PressableCardBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.98 : 1))
            .opacity(configuration.isPressed ? 0.9 : 1)
            // Asymmetric: depress lands instantly (nil on press-in), release
            // settles over a short bounce-free spring — decisive, not springy.
            .animation(configuration.isPressed ? nil : .spring(duration: 0.2, bounce: 0), value: configuration.isPressed)
    }
}

// MARK: - Pill CTA

/// YouVersion-style capsule CTA. `.primary` is the single loud action on a
/// screen (solid ink fill); `.tonal` is its quiet sibling for replay/secondary
/// actions. The `onColor` pair is the same two weights for a feature card's
/// solid fill, where ink would sink into the colour: a white pill, and a
/// darker cut of the fill. Same press behaviour as `PressableCardStyle`.
struct PillButtonStyle: ButtonStyle {
    enum Emphasis { case primary, accent, tonal, onColor, onColorTonal }
    var emphasis: Emphasis = .primary

    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, emphasis: emphasis)
    }
}

private struct PillButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let emphasis: PillButtonStyle.Emphasis
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// `.large` is the one taller pill: the Premium offer's button, the only
    /// action on its page (2026-11-22).
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(foreground)
            .padding(.vertical, controlSize == .large ? 19 : 15)
            .padding(.horizontal, Theme.Spacing.l)
            .frame(maxWidth: .infinity)
            .background(fill, in: .capsule)
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.98 : 1))
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(configuration.isPressed ? nil : .spring(duration: 0.2, bounce: 0), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch emphasis {
        case .primary: Theme.onInk
        case .accent: .white
        case .tonal: .primary
        // Fixed near-black, not `ink`: the pill is white in both appearances,
        // so its label must not flip to white in dark mode.
        case .onColor: Color(white: 0.07)
        case .onColorTonal: .white
        }
    }

    private var fill: Color {
        switch emphasis {
        case .primary: Theme.ink
        case .accent: Theme.accent
        case .tonal: Color.primary.opacity(0.08)
        case .onColor: .white
        // Darker, not lighter: white on a white wash was 3.6:1 on the hero.
        case .onColorTonal: .black.opacity(0.2)
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pillProminent: PillButtonStyle { PillButtonStyle(emphasis: .primary) }
    static var pillTonal: PillButtonStyle { PillButtonStyle(emphasis: .tonal) }
    /// Blue, white label: the day's puzzle on Today's white hero card — the
    /// screen's one colour (2026-11-02).
    static var pillAccent: PillButtonStyle { PillButtonStyle(emphasis: .accent) }
    /// The loud action on a feature card's solid fill.
    static var pillOnColor: PillButtonStyle { PillButtonStyle(emphasis: .onColor) }
    /// The quiet action on a feature card's solid fill.
    static var pillOnColorTonal: PillButtonStyle { PillButtonStyle(emphasis: .onColorTonal) }
}

extension View {
    /// Applies the standard card treatment: a rounded grouped-background fill.
    func elevatedCard(fill: Color = Theme.surface, cornerRadius: CGFloat = Theme.cornerRadius) -> some View {
        modifier(ElevatedCard(fill: fill, cornerRadius: cornerRadius))
    }

    /// Today's lead card: the brand blue with white type and a white button
    /// (`pillOnColor`), so the day's puzzle is the one thing on the page that
    /// can't be missed. It was white with a blue button from 2026-11-02 to
    /// 2026-12-29, one white card above others. Blue whichever puzzle leads.
    /// All its type is plain white: at 90% the small lines fall under 4.5:1.
    ///
    /// A pack's or a Journey's card passes its own colour (`coverFill`).
    func heroCard(fill: Color = Theme.heroDaily) -> some View {
        self
            .foregroundStyle(.white)
            .elevatedCard(fill: fill, cornerRadius: Theme.featureCornerRadius)
    }

    /// A section's title on a feed screen — "Keep going", "Packs ›": bold,
    /// sentence case, full ink, the way iOS 26's own shelves (App Store,
    /// Music) title theirs. The uppercase tracked kicker is for labels inside
    /// a card, not for naming a stretch of the page.
    func sectionHeader() -> some View {
        self
            .font(.title3.weight(.bold))
            .foregroundStyle(.primary)
            .accessibilityAddTraits(.isHeader)
    }

    /// The shared eyebrow/kicker label style used above every card heading.
    /// Muted grey by default (as on YouVersion's "VERSE OF THE DAY" label) so
    /// the scarlet stays reserved for interactive and identity moments.
    func kicker(_ color: Color = Color.secondary) -> some View {
        modifier(Kicker(color: color))
    }
}

/// Letterspaced uppercase eyebrow. The letterspacing is deliberate — it is what
/// makes a 12pt uppercase run read as a label rather than shouting — but it is
/// set as a scaled metric rather than a flat point value: `tracking` takes
/// absolute points, so a fixed 1.0 stayed 1.0 while the caption grew to 30pt
/// and the letterspacing quietly tightened away to nothing at the sizes that
/// need it most.
private struct Kicker: ViewModifier {
    let color: Color

    @ScaledMetric(relativeTo: .caption) private var tracking: CGFloat = 1.0

    func body(content: Content) -> some View {
        content
            .font(.caption.weight(.bold))
            .textCase(.uppercase)
            .tracking(tracking)
            .foregroundStyle(color)
    }
}

enum CellPalette {
    /// An empty square. In dark a square can't lift by shadow, so it lifts by
    /// being lighter, as the system's own surfaces do: gray 3 on the blocks'
    /// gray 6, about 1.9:1.
    static let empty = Color(uiColor: UIColor { @Sendable trait in  // nonisolated: see `Theme.adaptive`
        (trait.userInterfaceStyle == .dark
            ? UIColor.systemGray3
            : UIColor.secondarySystemGroupedBackground
        ).resolvedColor(with: trait)
    })

    /// A clue number on an empty square: the secondary grey, lifted in dark,
    /// where on gray 3 it fell to 3.9:1.
    static let number = Color(uiColor: UIColor { @Sendable trait in  // nonisolated: see `Theme.adaptive`
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.7)
            : UIColor.secondaryLabel.resolvedColor(with: trait)
    })

    /// Active-word tint. Stronger in dark mode, where an 0.18 accent wash over
    /// near-black cells is barely distinguishable from the empty fill.
    private static let inWord = Color(uiColor: UIColor { @Sendable trait in  // nonisolated: see `Theme.adaptive`
        .tintColor.withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.30 : 0.18)
    })

    /// A wrong square's wash, over its normal fill, with the letter in
    /// `error` (2026-10-24). On tiles the square is the unit, so the square
    /// carries the state, as blue carries the word; the red rule under each
    /// letter it replaced read as form-field errors across the board. Light
    /// enough not to be a red block: an earlier pink fill, on the flat printed
    /// board and as the only cue, was dropped as the loudest thing on screen.
    static let errorWash = Color(uiColor: UIColor { @Sendable trait in  // nonisolated: see `Theme.adaptive`
        .systemRed.withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.24 : 0.12)
    })

    /// Selected-cell tint: a deeper step of the active-word wash, not a solid
    /// block. At 0.85 the cell was the loudest thing on the screen and turned
    /// its letter white; the 2pt border in CellView now carries the focus.
    private static let selected = Color(uiColor: UIColor { @Sendable trait in  // nonisolated: see `Theme.adaptive`
        .tintColor.withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.55 : 0.38)
    })

    /// A wrong letter and its underline. The system red, which deepens under
    /// Increase Contrast and lightens for dark.
    static let error = Color(.systemRed)

    static func fill(isSelected: Bool, isInWord: Bool, isCorrect: Bool) -> Color {
        if isSelected { return selected }
        if isCorrect { return Color.green.opacity(0.18) }
        if isInWord { return inWord }
        return empty
    }

    /// Letters stay ink on every fill, the selected cell included, now that
    /// its tint is light enough to read black on.
    static func textColor(isPencil: Bool = false) -> Color {
        isPencil ? .secondary : .primary
    }
}
