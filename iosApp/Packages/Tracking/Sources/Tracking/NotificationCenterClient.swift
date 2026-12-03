//
//  NotificationCenterClient.swift
//  Tracking
//
//  The seam between the session-ended notification and UNUserNotificationCenter: the notifier and the view model
//  reach the system only through it, so the package's tests use a fake and the app chooses the client (the UI
//  tests give a fake one, so no system alert covers the screen). `UserNotificationCenterClient` is the only
//  place in the package that calls `UNUserNotificationCenter.current()`; it is covered by the human check of
//  the PR (the locked-device check of the epic).
//

import Foundation
import os
import UserNotifications

private let notificationLogger = Logger(
    subsystem: "dev.roozbahani.trailmetrics.tracking",
    category: "NotificationCenter"
)

public enum NotificationAuthorizationStatus: Equatable, Sendable {
    /// The user was never asked: the one state in which the app asks.
    case notDetermined
    case denied
    /// Allowed, provisionally or ephemerally included.
    case authorized
}

@MainActor
public protocol NotificationCenterClient {
    /// What the user decided so far.
    func authorizationStatus() async -> NotificationAuthorizationStatus
    /// Asks for alert and sound; true when the user allows. A failed request is false, never thrown.
    func requestAuthorization() async -> Bool
    /// Delivers a notification now (no trigger). Throws what the system throws.
    func add(identifier: String, title: String, body: String) async throws
    func removeDelivered(identifiers: [String])
}

extension NotificationCenterClient {
    /// Asks only while the user has not decided (once per install); a denied answer changes nothing.
    func requestAuthorizationIfNotDetermined() async {
        guard await authorizationStatus() == .notDetermined else { return }
        _ = await requestAuthorization()
    }
}

@MainActor
public struct UserNotificationCenterClient: NotificationCenterClient {
    nonisolated public init() {}

    public func authorizationStatus() async -> NotificationAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized, .provisional, .ephemeral: return .authorized
        @unknown default: return .denied
        }
    }

    public func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            notificationLogger.error("Notification authorization request failed: \(error.localizedDescription)")
            return false
        }
    }

    public func add(identifier: String, title: String, body: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        try await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        )
    }

    public func removeDelivered(identifiers: [String]) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}
