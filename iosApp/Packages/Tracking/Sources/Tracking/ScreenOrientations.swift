//
//  ScreenOrientations.swift
//  Tracking
//
//  Only the Tracking screen turns with the phone; the other screens stay portrait (design/tracking/spec.md, "Layout").
//

import SwiftUI
import UIKit

func allowedOrientations(isTrackingShown: Bool) -> UIInterfaceOrientationMask {
    isTrackingShown ? .allButUpsideDown : .portrait
}

/// The directions the app may turn to now. The app delegate answers the system with `allowed`.
@MainActor
public final class ScreenOrientations {
    public static let shared = ScreenOrientations { _ in askAgainForOrientations() }

    /// A screen that replaces another can appear before the other one went.
    private var turningScreens = 0
    private let onChanged: (UIInterfaceOrientationMask) -> Void

    public var allowed: UIInterfaceOrientationMask { allowedOrientations(isTrackingShown: turningScreens > 0) }

    /// `onChanged` has to make the system ask again: it does not notice a new answer by itself.
    init(onChanged: @escaping (UIInterfaceOrientationMask) -> Void) {
        self.onChanged = onChanged
    }

    fileprivate func countTurningScreens(_ difference: Int) {
        let before = allowed
        turningScreens += difference
        if allowed != before { onChanged(allowed) }
    }
}

/// The system then turns the window, when its direction is not allowed any more or the one of the phone is now.
@MainActor
private func askAgainForOrientations() {
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

/// One screen that may turn, from its appearance to its disappearance.
@MainActor
final class TurningScreen {
    private let orientations: ScreenOrientations
    /// SwiftUI may report an appearance twice.
    private var isShown = false

    init(orientations: ScreenOrientations) {
        self.orientations = orientations
    }

    func appeared() {
        guard !isShown else { return }
        isShown = true
        orientations.countTurningScreens(1)
    }

    func disappeared() {
        guard isShown else { return }
        isShown = false
        orientations.countTurningScreens(-1)
    }
}

private struct TurnsWithThePhone: ViewModifier {
    @State private var screen: TurningScreen

    init(orientations: ScreenOrientations) {
        _screen = State(initialValue: TurningScreen(orientations: orientations))
    }

    func body(content: Content) -> some View {
        content
            .onAppear { screen.appeared() }
            .onDisappear { screen.disappeared() }
    }
}

extension View {
    /// The app may turn to landscape while this view is shown, and is back in portrait after it, however it is left.
    @MainActor
    func turnsWithThePhone(_ orientations: ScreenOrientations = .shared) -> some View {
        modifier(TurnsWithThePhone(orientations: orientations))
    }
}
