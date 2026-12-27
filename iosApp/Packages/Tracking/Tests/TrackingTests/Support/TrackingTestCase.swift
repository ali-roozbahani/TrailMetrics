//
//  TrackingTestCase.swift
//  TrackingTests
//

import SharedKit
import TestSupport
import Tracking
import XCTest

/// Base class of the TrackingViewModel test classes: builds subjects and cancels their
/// TrackingSessionManager scopes when each test ends.
@MainActor
class TrackingTestCase: XCTestCase {

    static let weightKg = 70.0
    static let startedAtMillis: Int64 = 1_700_000_000_000
    static let finishedAtMillis: Int64 = 1_700_000_600_000

    private var scopes: [SwiftTestScope] = []

    override func tearDown() async throws {
        scopes.forEach { $0.cancel() }
        scopes = []
        try await super.tearDown()
    }

    func makeSubject(
        updates: [any LocationUpdate] = [],
        profile: UserProfile? = nil,
        activityHistoryRepository: FakeActivityHistoryRepository = FakeActivityHistoryRepository(),
        isProfileStorageFailing: Bool = false,
        notificationCenter: FakeNotificationCenterClient = FakeNotificationCenterClient(),
        sessionStore: FakeTrackingSessionStore = FakeTrackingSessionStore(),
        userProfileRepository: FakeUserProfileRepository? = nil,
        isRestoring: Bool = false,
        opensRestoredSession: Bool = false,
        plannedRoutePoints: [Coordinates] = TrackingFixtures.plannedRoutePoints,
        changingLocationRepository: ChangingLocationRepository? = nil
    ) -> TrackingSubject {
        let scope = SwiftTestScope()
        scopes.append(scope)
        return TrackingSubject(
            scope: scope,
            updates: updates,
            profile: profile,
            activityHistoryRepository: activityHistoryRepository,
            clockMillis: Self.startedAtMillis,
            isProfileStorageFailing: isProfileStorageFailing,
            notificationCenter: notificationCenter,
            sessionStore: sessionStore,
            userProfileRepository: userProfileRepository,
            isRestoring: isRestoring,
            opensRestoredSession: opensRestoredSession,
            plannedRoutePoints: plannedRoutePoints,
            changingLocationRepository: changingLocationRepository
        )
    }

    /// The manager ends the session by itself, as at the end of a planned route, and the ViewModel shows it.
    func finishAsAtTheRouteEnd(_ subject: TrackingSubject) async {
        subject.trackingSessionManager.stop()
        await waitUntil { subject.viewModel.trackingState is TrackingStateFinished }
    }

    /// Every collection of the location that the manager begins from now on reports it unavailable (three times in a
    /// row, `locationIssues`' threshold). The ViewModel subscribes to the issues in a task of its own and misses those
    /// before that, so the manager is asked to collect again (what `resume()` does while Tracking) until `condition`
    /// holds.
    func reportLocationUnavailable(
        _ reason: RouteError = RouteError.LocationUnavailable(ex: nil),
        from locationRepository: ChangingLocationRepository,
        to subject: TrackingSubject,
        file: StaticString = #filePath,
        line: UInt = #line,
        until condition: () -> Bool
    ) async {
        locationRepository.setUpdates(Array(repeating: LocationUpdateUnavailable(reason: reason), count: 3))
        await waitUntil(file: file, line: line) {
            if condition() { return true }
            subject.trackingSessionManager.resume()
            return false
        }
    }

    /// A session with a loaded profile, both moving fixes recorded (222 m), then paused by Stop with the sheet open.
    func makeStoppedSubject(
        activityHistoryRepository: FakeActivityHistoryRepository = FakeActivityHistoryRepository(),
        sessionStore: FakeTrackingSessionStore = FakeTrackingSessionStore()
    ) async -> TrackingSubject {
        let subject = await makeRecordingSubject(
            activityHistoryRepository: activityHistoryRepository,
            sessionStore: sessionStore
        )
        subject.viewModel.onStopClicked()
        return subject
    }

    /// A session with a loaded profile, both moving fixes recorded, then finished as at the route's end.
    func makeFinishedSubject(
        activityHistoryRepository: FakeActivityHistoryRepository = FakeActivityHistoryRepository(),
        sessionStore: FakeTrackingSessionStore = FakeTrackingSessionStore()
    ) async -> TrackingSubject {
        let subject = await makeRecordingSubject(
            activityHistoryRepository: activityHistoryRepository,
            sessionStore: sessionStore
        )
        await finishAsAtTheRouteEnd(subject)
        return subject
    }

    /// A session with a loaded profile and both moving fixes recorded, still Tracking.
    func makeRecordingSubject(
        activityHistoryRepository: FakeActivityHistoryRepository = FakeActivityHistoryRepository(),
        sessionStore: FakeTrackingSessionStore = FakeTrackingSessionStore()
    ) async -> TrackingSubject {
        let subject = makeSubject(
            updates: TrackingFixtures.movingUpdates,
            profile: UserProfile(weightKg: Self.weightKg),
            activityHistoryRepository: activityHistoryRepository,
            sessionStore: sessionStore
        )
        let viewModel = subject.viewModel
        viewModel.onScreenShown()
        // calories != nil means the profile has been loaded into the ViewModel.
        await waitUntil {
            viewModel.currentPath.count == TrackingFixtures.movingPath.count && viewModel.calories != nil
        }
        return subject
    }

    func expectedCalories(for viewModel: TrackingViewModel) -> Double? {
        viewModel.currentMetrics.flatMap { expectedCalories(metrics: $0, activityType: viewModel.activityType) }
    }

    func expectedCalories(metrics: TrackingMetrics, activityType: ActivityType) -> Double? {
        guard let averageSpeed = metrics.averageSpeedMetersPerSecond?.floatValue else { return nil }
        return CalorieCalculator().calculate(
            activityType: activityType,
            averageSpeedMetersPerSecond: averageSpeed,
            weightKg: Self.weightKg,
            durationMillis: metrics.elapsedMillis
        )
    }
}
