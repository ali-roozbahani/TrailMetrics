//
//  SessionEndedNotificationTap.swift
//  TrailMetrics
//

import Combine
import Foundation

/// A tap on the "session ended by itself" notification, from the notification delegate to `ContentView`, which
/// observes `isPending` as it observes `onOpenURL` for the Live Activity. The tap only asks for the Route tab: a
/// session that is still shown has its Tracking screen at the top of that tab's path (with the Finish card), and a
/// session of an earlier process is offered by the saved-session restore of the launch, the same path as every
/// other launch. A tap with no session to offer leaves the Route tab and nothing else.
@MainActor
final class SessionEndedNotificationTap: ObservableObject {
    static let shared = SessionEndedNotificationTap()

    /// True from a tap until `ContentView` took it, so a tap that launched the app (before the view exists) is kept.
    @Published private(set) var isPending = false

    init() {}

    func request() {
        isPending = true
    }

    /// Reads and clears the tap: true when there was one.
    func take() -> Bool {
        defer { isPending = false }
        return isPending
    }
}
