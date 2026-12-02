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
    private(set) var authorizationRequestCount = 0
    /// Every `add`, oldest first, delivered or since removed.
    private(set) var posted: [Posted] = []
    /// What is still in Notification Center.
    private(set) var delivered: [Posted] = []
    private(set) var removedIdentifiers: [[String]] = []

    nonisolated init(
        status: NotificationAuthorizationStatus = .notDetermined,
        grantsWhenAsked: Bool = true,
        failsToPost: Bool = false
    ) {
        self.status = status
        self.grantsWhenAsked = grantsWhenAsked
        self.failsToPost = failsToPost
    }

    // swiftlint:disable:next async_without_await - `NotificationCenterClient` declares it `async`
    func authorizationStatus() async -> NotificationAuthorizationStatus {
        status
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
