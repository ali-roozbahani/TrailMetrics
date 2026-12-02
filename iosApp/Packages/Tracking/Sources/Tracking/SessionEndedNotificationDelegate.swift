//
//  SessionEndedNotificationDelegate.swift
//  Tracking
//
//  The app's `UNUserNotificationCenterDelegate` for the "session ended by itself" notification: it shows it in the
//  foreground too, and reports a tap on it. It lives in the package so a test can call it the way UIKit does.
//

import Foundation
import UserNotifications

/// Main-actor isolated, as the delegate methods are: the thunk UIKit calls runs the method on the main actor and
/// calls the completion handler where it returns, the main thread. A `nonisolated async` method returns on the generic
/// executor, and UIKit's completion of `didReceive` then throws "Call must be made on main thread".
@MainActor
public final class SessionEndedNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    private let onTap: @MainActor () -> Void

    /// `onTap` runs on the main actor, once per tap on the session-ended notification.
    public init(onTap: @escaping @MainActor () -> Void) {
        self.onTap = onTap
        super.init()
    }

    // swiftlint:disable async_without_await - the `async` form is what UIKit's thunk completes on this actor

    /// The session-ended notification is shown while the app is in the foreground too.
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        notification.request.identifier == SessionEndedNotifier.notificationIdentifier
            ? [.banner, .list, .sound] : []
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.notification.request.identifier == SessionEndedNotifier.notificationIdentifier else {
            return
        }
        onTap()
    }

    // swiftlint:enable async_without_await
}
