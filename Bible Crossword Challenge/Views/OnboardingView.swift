//
//  OnboardingView.swift
//  Bible Crossword Challenge
//
//  First-run experience: one clue to solve, then the first real puzzle.
//
//  The clue is under the welcome headline (design canvas, 2026-10-25), so a
//  player is solving on screen one. Its button, or Skip, ends onboarding and
//  `RootView` opens the first puzzle.
//
//  The reminder and Premium pages came between the two until 2026-12-26.
//  They now follow the first puzzle: see `FirstRunAsks` for why and when, and
//  `FirstRunAsksView` for the pages.
//
//  Gone earlier, and staying gone: a brand page before the clue and a
//  celebration page after it (2026-10-25), and a name page (2026-10-24; the
//  name is asked at the first challenge instead).
//
//  Blue since 2026-12-29, the splash's colour carried on and the same card
//  colour Today leads with. On the app's grey it was the palest screen in the
//  app, straight after the richest, and half of it was empty.
//

import SwiftUI
import Lottie

struct OnboardingView: View {
    var onFinish: () -> Void

    @Environment(\.analytics) private var analytics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.splashIsUp) private var splashIsUp

    /// Hardware-keyboard focus. The game screen takes typed letters (iPad,
    /// Bluetooth keyboards); the one puzzle a new player meets before it
    /// should too, or the first screen teaches that keys don't work here.
    @FocusState private var solveFocused: Bool

    @State private var entries: [MiniPoint: Character] = [:]
    @State private var focus: MiniPoint? = MiniCrossword.firstSolveBlanks.first
    @State private var solved = false
    /// The blue's height above the keys, measured while unsolved and kept once
    /// solved, so the board doesn't change size as the keys go. It decides
    /// how large the squares are and whether the welcome line fits.
    @State private var room: CGFloat = 400
    /// On the way out: everything fades and the blue is left, for
    /// `FirstPuzzleIntro` to carry on from.
    @State private var leaving = false
    @State private var wrongAttempts = 0
    /// The first letter has been filled in for a player who paused or guessed
    /// wrong. It stays put: Delete and a second wrong guess leave it.
    @State private var helped = false
    /// `onAppear` can run again and a double press can reach the button twice.
    @State private var didLogStep = false
    @State private var finished = false

    var body: some View {
        // A stack for its bar alone: Skip is where iOS puts it, and the bar's
        // dark scheme is what turns the clock and battery white on the blue.
        NavigationStack {
            page
                .background(Theme.heroDaily.ignoresSafeArea())
                .toolbar {
                    // Never trap a player on a puzzle.
                    if arrived && !solved && !leaving {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Skip") { finish() }
                                .tint(.white)
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .solidBar(Theme.heroDaily)
        }
        .sensoryFeedback(.success, trigger: solved)
        .onChange(of: solved) { _, isSolved in
            if isSolved { SoundEffects.shared.play(.puzzleComplete) }
        }
        .sensoryFeedback(.error, trigger: wrongAttempts)
        .onAppear {
            guard !didLogStep else { return }
            didLogStep = true
            // Index 1: the page's number since there were five of them, kept
            // so `step_index` compares across versions.
            analytics.log(.onboardingStep(index: 1, name: "first_solve"))
        }
        // Restarts on every key, so the letter only lands on an untouched
        // clue. Not under VoiceOver, where ten seconds is still reading.
        .task(id: entries.count) {
            guard !solved, !helped, entries.isEmpty, !voiceOverEnabled else { return }
            try? await Task.sleep(for: .seconds(Self.helpSeconds))
            guard !Task.isCancelled else { return }
            giveFirstLetter()
        }
    }

    // MARK: - Page

    /// The board on blue over the clue and keys, stacked as the game stacks them.
    /// Side by side where the screen is too short to stack them (an iPhone on
    /// its side). One layout that changes, not two, so a rotation can't reset
    /// the page.
    private var page: some View {
        let layout = isWide
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            boardPage
            if !solved && !leaving {
                keyPanel
                    .offset(y: arrived || reduceMotion ? 0 : 380)
                    .opacity(arrived || !reduceMotion ? 1 : 0)
                    .animation(reduceMotion ? .easeOut(duration: 0.25) : .spring(duration: 0.55, bounce: 0.12), value: arrived)
                    .transition(reduceMotion ? .opacity : .move(edge: isWide ? .trailing : .bottom))
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.3) : .spring(duration: 0.55, bounce: 0.1), value: solved)
        // Same routing as CrosswordGameView: the page takes focus and feeds
        // letters and backspace into the mini. Only while unsolved — after
        // the solve the keypad is gone and its button is the only action.
        .focusable()
        .focusEffectDisabled()
        .focused($solveFocused)
        .onKeyPress(characters: .letters, phases: .down) { press in
            guard !solved, let letter = press.characters.uppercased().first else { return .ignored }
            type(letter)
            return .handled
        }
        .onKeyPress(.delete, phases: .down) { _ in
            guard !solved else { return .ignored }
            deleteLetter()
            return .handled
        }
        // Once the tree has settled: a write at appear time doesn't take.
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            solveFocused = true
        }
    }

    /// The splash has cleared: the word settles in and the keys rise.
    private var arrived: Bool { !splashIsUp }

    private var isWide: Bool { verticalSizeClass == .compact }

    /// The welcome and the word, then the word and its verse.
    private var boardPage: some View {
        OnboardingPage(
            spacing: solved ? Theme.Spacing.xl : Theme.Spacing.l + Theme.Spacing.s,
            padding: EdgeInsets(top: Theme.Spacing.s, leading: Theme.Spacing.l,
                                bottom: Theme.Spacing.s, trailing: Theme.Spacing.l),
            onVisibleHeight: { height in if !solved && !leaving { room = height } }
        ) {
            // What the app is, in a line, over the clue that shows it. It goes
            // once the word is solved: by then the puzzle has said it better,
            // and the verse needs the room.
            if !solved && room >= Self.welcomeRoom {
                Text("Know the Word,\none clue at a time.")
                    .font(.scripture(.largeTitle, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    // Past this size the board it introduces left the screen.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityAddTraits(.isHeader)
                    .entrance(active: arrived, reduceMotion: reduceMotion)
                    .transition(.opacity)
            }

            MiniCrossword(
                layout: MiniCrossword.firstSolve,
                entries: entries,
                focus: solved ? nil : focus,
                activeWord: solved ? [] : MiniCrossword.firstSolveWord,
                celebrated: solved ? MiniCrossword.firstSolveWord : [],
                numbers: [MiniPoint(row: 0, col: 2): 1],
                animatesIn: false,
                tileSide: tileSide,
                maxTypeScale: 1,
                onColor: true
            ) { tapped in
                if !solved, !isGift(tapped) { focus = tapped }
            }
            .modifier(Shake(travel: CGFloat(wrongAttempts)))
            .entrance(active: arrived, delay: 0.06, reduceMotion: reduceMotion)
            // The solved word is the celebration; the confetti bursts from
            // it, not from a second badge lower down.
            .background {
                if solved, !reduceMotion {
                    LottieView(animation: .named("puzzle_complete"))
                        .configure { $0.contentMode = .scaleAspectFit }
                        .playing(loopMode: .playOnce)
                        .frame(width: 360, height: 360)
                        .allowsHitTesting(false)
                }
            }

            if solved {
                verseReveal
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .offset(y: 24).combined(with: .opacity),
                                removal: .opacity
                            )
                    )
            }
        }
        .foregroundStyle(.white)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if solved { playButton.transition(.opacity) }
        }
        .opacity(leaving ? 0 : 1)
    }

    /// The largest square the blue has room for. The word is five wide, and
    /// 58 is what five of them can be on the narrowest iPhone.
    private var tileSide: CGFloat {
        switch room {
        case 640...: 72
        case 400...: 58
        case 290...: 50
        default: 44
        }
    }

    /// The clue on the keys that answer it, where every puzzle after this one
    /// keeps them. The clue was above the grid until 2026-12-29, the one
    /// screen in the app that had it there.
    private var keyPanel: some View {
        VStack(spacing: Theme.Spacing.xs) {
            VStack(spacing: Theme.Spacing.xs) {
                (Text("1 Down · ").foregroundStyle(.secondary) + clueInstruction)
                    .font(.footnote.weight(.semibold))
                    .contentTransition(.opacity)
                Text("Noah built one to save his family")
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            // The game's clue stops growing here too: the keys under it can't
            // give up any more room.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.top, Theme.Spacing.m + Theme.Spacing.xs)
            .padding(.horizontal, Theme.Spacing.l)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("1 Down, 3 letters. Noah built one to save his family.")
            .accessibilityValue(spokenWord)
            .accessibilityHint("Type the missing letters on the keyboard below")

            // The game's keys, so the first keyboard a player meets is the
            // one they'll solve every puzzle with.
            LetterKeyboardView(onLetter: type(_:), onDelete: deleteLetter)
        }
        .frame(maxWidth: isWide ? 460 : .infinity)
        .frame(maxHeight: isWide ? .infinity : nil)
        // Full width under a side rail, as the game's dock: folded, iPhone Duo
        // insets the whole height for buttons that are only at the top. Open,
        // the keys have room to spare and centre under the board instead.
        .ignoresSafeArea(.container, edges: isWide || horizontalSizeClass == .regular ? [] : .horizontal)
        .entryPanel(beside: isWide)
    }

    private var clueInstruction: Text {
        Text(helped ? "One more letter" : "Tap a letter below").foregroundStyle(Theme.accentText)
    }

    /// The word as it stands, for VoiceOver: the grid is hidden from it, so
    /// this is how a player hears the length and the letters they have.
    private var spokenWord: String {
        let letters = [MiniPoint(row: 0, col: 2)] + MiniCrossword.firstSolveBlanks
        return letters.map { point in
            if case .given(let letter) = MiniCrossword.firstSolve[point.row][point.col] { return String(letter) }
            return entries[point].map(String.init) ?? "blank"
        }.joined(separator: ", ")
    }

    /// The payoff: the line, the verse at reading size, the reference. All
    /// plain white, as on Today's lead card: at 90% the small lines fall
    /// under 4.5:1 on the blue.
    private var verseReveal: some View {
        VStack(spacing: Theme.Spacing.m) {
            Text("That’s the whole game.")
                .font(.headline)

            Text("“By faith Noah, when warned about things not yet seen, in godly fear built an ark to save his family.”")
                .font(.scripture(.title2))
                .lineSpacing(5)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text("Hebrews 11:7")
                .font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Solved. The answer is ARK. That’s the whole game. By faith Noah, when warned about things not yet seen, in godly fear built an ark to save his family. Hebrews 11:7")
    }

    /// The blue the welcome line needs over the smallest full-width board.
    /// iPhone Duo closed has about 200, an iPhone SE about 340.
    private static let welcomeRoom: CGFloat = 290
    /// How long an untouched clue waits before its first letter lands. One
    /// more than the first puzzle's (`GameViewModel.firstLetterHelpSeconds`),
    /// because the splash covers the first.
    private static let helpSeconds = 9

    // MARK: - Controls

    private var playButton: some View {
        // Names what's next: "Continue" didn't say a puzzle was coming.
        Button("Play your first puzzle") { finish() }
            .buttonStyle(.pillOnColor)
            .controlSize(.large)
            // Match the page column above, so the button never grows wider
            // than the content it belongs to.
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.m)
            .padding(.bottom, Theme.Spacing.s)
            // Take the height the label needs at accessibility text sizes,
            // where it truncated rather than wrapped.
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - First solve

    private func type(_ letter: Character) {
        guard let target = focus ?? nextBlank() else { return }
        // Typing the whole word, or the letter we gave: carry on from there
        // rather than putting it in the next square as a wrong guess.
        guard !MiniCrossword.repeatsShownLetter(letter, at: target, entries: entries) else { return }
        entries[target] = letter
        focus = nextBlank(after: target)
        check()
    }

    private func deleteLetter() {
        // Backspace clears the focused cell if it holds a letter, otherwise it
        // steps back — the same rule the real grid uses.
        if let focus, entries[focus] != nil {
            entries[focus] = nil
            return
        }
        if let previous = MiniCrossword.firstSolveBlanks.last(where: { entries[$0] != nil && !isGift($0) }) {
            entries[previous] = nil
            focus = previous
        }
    }

    private func nextBlank(after point: MiniPoint? = nil) -> MiniPoint? {
        let blanks = MiniCrossword.firstSolveBlanks
        if let point, let i = blanks.firstIndex(of: point), i + 1 < blanks.count {
            return blanks[i + 1]
        }
        return blanks.first { entries[$0] == nil }
    }

    private func check() {
        let blanks = MiniCrossword.firstSolveBlanks
        guard blanks.allSatisfy({ entries[$0] != nil }) else { return }

        let correct = blanks.allSatisfy { point in
            if case .blank(let answer) = MiniCrossword.firstSolve[point.row][point.col] {
                return entries[point] == answer
            }
            return false
        }

        if correct {
            solved = true
            focus = nil
        } else {
            withAnimation(.spring(duration: 0.4, bounce: 0.5)) { wrongAttempts += 1 }
            // Clear and hand the first cell back rather than leaving the player
            // to work out which letter was wrong on a two-letter word.
            entries.removeAll()
            focus = blanks.first
            // Two wrong letters and an empty grid is where a stuck player
            // skipped. The first letter goes in, and one is left to find.
            if helped { AccessibilityNotification.Announcement("Not quite. Try another letter.").post() }
            giveFirstLetter()
        }
    }

    /// Fills the word's first missing letter and moves on to the next.
    private func giveFirstLetter() {
        guard !solved, let first = MiniCrossword.firstSolveBlanks.first,
              case .blank(let answer) = MiniCrossword.firstSolve[first.row][first.col] else { return }
        entries[first] = answer
        focus = nextBlank(after: first)
        if !helped {
            helped = true
            AccessibilityNotification.Announcement("The next letter is \(answer). One more to find.").post()
        }
    }

    private func isGift(_ point: MiniPoint) -> Bool {
        helped && point == MiniCrossword.firstSolveBlanks.first
    }

    // MARK: - Flow

    private func finish() {
        guard !finished else { return }
        finished = true
        // Logged on the way out, not on solving, so a skip is recorded too —
        // the two outcomes are the comparison.
        analytics.log(.onboardingFirstSolve(solved: solved, attempts: wrongAttempts, helped: helped))
        analytics.log(.onboardingCompleted(solvedFirstClue: solved))
        // Fades as the title card comes in over it, both on the same blue.
        withAnimation(.easeOut(duration: 0.2)) { leaving = true }
        onFinish()
    }
}

// MARK: - Page frame

/// The frame the first-run pages share: scrollable (so a long clue or a large
/// text size can never clip), centred when it fits, with the same gutters.
struct OnboardingPage<Content: View>: View {
    var spacing: CGFloat
    var alignment: Alignment = .center
    var padding = EdgeInsets(top: Theme.Spacing.l, leading: Theme.Spacing.l,
                             bottom: Theme.Spacing.l, trailing: Theme.Spacing.l)
    var onVisibleHeight: ((CGFloat) -> Void)?
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: spacing) { content }
                    // Same readable column every tab screen uses — on iPad a
                    // full-bleed onboarding page reads as a stretched phone.
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .padding(padding)
                    .frame(minHeight: geo.size.height, alignment: alignment)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .onChange(of: geo.size.height, initial: true) { _, height in
                onVisibleHeight?(height)
            }
        }
    }
}

// MARK: - Staggered entrance

/// Internal rather than file-private so `PremiumOfferView` can stagger its own
/// blocks the way this file's pages do — the offer moved out, the page
/// treatment around it did not.
struct Entrance: ViewModifier {
    let active: Bool
    let delay: Double
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .opacity(active ? 1 : 0)
            .offset(y: reduceMotion ? 0 : (active ? 0 : 18))
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.25)
                    : .spring(duration: 0.55).delay(active ? delay : 0),
                value: active
            )
    }
}

extension View {
    func entrance(active: Bool, delay: Double = 0, reduceMotion: Bool) -> some View {
        modifier(Entrance(active: active, delay: delay, reduceMotion: reduceMotion))
    }
}

// MARK: - Wrong-answer shake

/// A single damped wobble, driven by an incrementing attempt count so repeated
/// wrong answers each get their own shake.
/// `nonisolated`: SwiftUI may evaluate an effect on its async render thread,
/// and under the target's main-actor default a Swift 6 isolation check would
/// trap there (as `Theme.adaptive`'s colour provider did).
nonisolated private struct Shake: GeometryEffect {
    var travel: CGFloat
    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(translationX: 9 * sin(travel * .pi * 3), y: 0)
        )
    }
}
