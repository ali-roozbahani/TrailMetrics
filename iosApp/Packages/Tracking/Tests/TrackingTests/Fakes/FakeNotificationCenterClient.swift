//
//  FakeNotificationCenterClient.swift
//  TrackingTests
//
//  An in-memory stand-in for UNUserNotificationCenter: the status the "user" has chosen, the notifications
//  delivered, and every call made on it.
//

import Foundation
@testable import Tracking

@MainActor
final class FakeNotificationCenterClient: NotificationCenterClient {
    struct Posted: Equatable {
        let identifier: String
        let title: String
        let body: String
    }

    struct PostFailure: Error {}

    private(set) var status: NotificationAuthorizationStatus
    /// What the user answers when asked.
    private let grantsWhenAsked: Bool
    private let failsToPost: Bool
    /// When set, `authorizationStatus()` waits until `releaseAuthorization()`, so a test can change the session
    /// while the notifier is suspended there.
    private let holdsAuthorization: Bool
    private var authorizationWaiter: CheckedContinuation<Void, Never>?
    /// True while a held `authorizationStatus()` waits for its release.
    var isWaitingForAuthorization: Bool { authorizationWaiter != nil }
    private(set) var authorizationRequestCount = 0
    /// Every `add`, oldest first, delivered or since removed.
    private(set) var posted: [Posted] = []
    /// What is still in Notification Center.
    private(set) var delivered: [Posted] = []
    private(set) var removedIdentifiers: [[String]] = []

    nonisolated init(
        status: NotificationAuthorizationStatus = .notDetermined,
        grantsWhenAsked: Bool = true,
        failsToPost: Bool = false,
        holdsAuthorization: Bool = false
    ) {
        self.status = status
        self.grantsWhenAsked = grantsWhenAsked
        self.failsToPost = failsToPost
        self.holdsAuthorization = holdsAuthorization
    }

    func authorizationStatus() async -> NotificationAuthorizationStatus {
        if holdsAuthorization {
            await withCheckedContinuation { authorizationWaiter = $0 }
        }
        return status
    }

    /// Lets a held `authorizationStatus()` return.
    func releaseAuthorization() {
        authorizationWaiter?.resume()
        authorizationWaiter = nil
    }

    // swiftlint:disable:next async_without_await - `NotificationCenterClient` declares it `async`
    func requestAuthorization() async -> Bool {
        authorizationRequestCount += 1
        status = grantsWhenAsked ? .authorized : .denied
        return grantsWhenAsked
    }

    // swiftlint:disable:next async_without_await - `NotificationCenterClient` declares it `async`
    func add(identifier: String, title: String, body: String) async throws {
        if failsToPost { throw PostFailure() }
        let notification = Posted(identifier: identifier, title: title, body: body)
        posted.append(notification)
        delivered.removeAll { $0.identifier == identifier }
        delivered.append(notification)
    }

    func removeDelivered(identifiers: [String]) {
        removedIdentifiers.append(identifiers)
        delivered.removeAll { identifiers.contains($0.identifier) }
    }
}
