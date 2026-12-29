//
//  PuzzleZoom.swift
//  Bible Crossword Challenge
//
//  Today's cards open into their puzzle and the puzzle closes back into its
//  card (2026-12-22): the system zoom, as the App Store and Photos use it.
//

import SwiftUI

extension EnvironmentValues {
    /// Today's namespace for the zoom. Nil elsewhere, where the same views
    /// push as usual.
    @Entry var puzzleZoom: Namespace.ID?
}

extension View {
    /// Marks the view a puzzle grows out of. `backdrop` is the colour it sits
    /// on: without it a closing puzzle left a pale square on the blue hero.
    func puzzleZoomSource(_ puzzleID: String, cornerRadius: CGFloat = 0, backdrop: Color = .clear) -> some View {
        modifier(PuzzleZoomSource(puzzleID: puzzleID, cornerRadius: cornerRadius, backdrop: backdrop))
    }

    /// The puzzle's screen, zoomed out of its source. A plain push when
    /// `isOn` is false or Reduce Motion is on.
    func zoomsFromPuzzleCard(_ puzzleID: String, in namespace: Namespace.ID, isOn: Bool = true) -> some View {
        modifier(PuzzleZoomDestination(puzzleID: puzzleID, namespace: namespace, isOn: isOn))
    }
}

private struct PuzzleZoomSource: ViewModifier {
    let puzzleID: String
    let cornerRadius: CGFloat
    let backdrop: Color
    @Environment(\.puzzleZoom) private var namespace

    func body(content: Content) -> some View {
        // The namespace is fixed for a view's life, so the branch is too.
        if let namespace {
            content.matchedTransitionSource(id: puzzleID, in: namespace) {
                $0.background(backdrop).clipShape(.rect(cornerRadius: cornerRadius))
            }
        } else {
            content
        }
    }
}

private struct PuzzleZoomDestination: ViewModifier {
    let puzzleID: String
    let namespace: Namespace.ID
    /// Read once: the two branches are different views, and a setting changed
    /// mid-puzzle would swap them and end the session (CLAUDE.md, view
    /// identity).
    @State private var zooms: Bool

    init(puzzleID: String, namespace: Namespace.ID, isOn: Bool) {
        self.puzzleID = puzzleID
        self.namespace = namespace
        _zooms = State(initialValue: isOn && !UIAccessibility.isReduceMotionEnabled)
    }

    func body(content: Content) -> some View {
        if zooms {
            content
                .gesture(PullDownGuard())
                .navigationTransition(.zoom(sourceID: puzzleID, in: namespace))
        } else {
            content
        }
    }
}

/// Keeps a downward drag from closing the puzzle.
///
/// The system zoom adds a pull-down that shrinks the screen back into its
/// card. That suits a photo; on a board, a thumb sliding down a column ended
/// the session. SwiftUI has no switch for it, so this pan claims downward
/// drags first and does nothing with them. The swipe from the edge is
/// sideways, so it still goes back, and scroll views still scroll.
private struct PullDownGuard: UIGestureRecognizerRepresentable {
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator
        return pan
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return false }
            let move = pan.translation(in: pan.view)
            return move.y > abs(move.x)
        }

        func gestureRecognizer(
            _ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIPanGestureRecognizer && !(other.view is UIScrollView)
        }

        func gestureRecognizer(
            _ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            other.view is UIScrollView || !(other is UIPanGestureRecognizer)
        }
    }
}
