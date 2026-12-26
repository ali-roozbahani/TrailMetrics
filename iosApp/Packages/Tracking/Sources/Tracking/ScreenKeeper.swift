//
//  ScreenKeeper.swift
//  Tracking
//
//  The screen stays on while the Tracking screen is shown (design/tracking/spec.md, "Owner decisions").
//

import SwiftUI
import UIKit

/// The system's idle timer, which turns the screen off; a test passes a fake.
@MainActor
protocol IdleTimer: AnyObject {
    var isIdleTimerDisabled: Bool { get set }
}

extension UIApplication: IdleTimer {}

/// Turns the idle timer off while a screen is shown and then gives it back the value it had.
@MainActor
final class ScreenKeeper {
    private let idleTimer: any IdleTimer
    /// Nil while the screen is not shown. SwiftUI may report an appearance twice: the first one's value counts.
    private var valueBefore: Bool?

    init(idleTimer: any IdleTimer) {
        self.idleTimer = idleTimer
    }

    func screenAppeared() {
        guard valueBefore == nil else { return }
        valueBefore = idleTimer.isIdleTimerDisabled
        idleTimer.isIdleTimerDisabled = true
    }

    func screenDisappeared() {
        guard let valueBefore else { return }
        idleTimer.isIdleTimerDisabled = valueBefore
        self.valueBefore = nil
    }
}

private struct KeepsScreenOn: ViewModifier {
    @State private var keeper: ScreenKeeper

    init(idleTimer: any IdleTimer) {
        _keeper = State(initialValue: ScreenKeeper(idleTimer: idleTimer))
    }

    func body(content: Content) -> some View {
        content
            .onAppear { keeper.screenAppeared() }
            .onDisappear { keeper.screenDisappeared() }
    }
}

extension View {
    /// The screen does not turn off by itself while this view is shown.
    @MainActor
    func keepsScreenOn(idleTimer: any IdleTimer = UIApplication.shared) -> some View {
        modifier(KeepsScreenOn(idleTimer: idleTimer))
    }
}
