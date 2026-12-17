//
//  RouteViewModelStartTrackingTests.swift
//  RouteTests
//
//  Start Tracking tapped again while the first tap's profile read is still running: at most
//  one event for both taps, and the guard released on every exit (navigation, the profile
//  request, a failed read) so that a later, separate tap works again. The profile fake holds
//  the read until the test releases it. Start with a type and no point hands over an empty plan (D4).
//

import Route
import SharedKit
import TestSupport
import XCTest

@MainActor
final class RouteViewModelStartTrackingTests: XCTestCase {

    private let profile = UserProfile(weightKg: 70)

    func test_onStartTrackingClicked_tappedTwiceWhileProfileReadRuns_navigatesOnce() async {
        let userProfileRepository = FakeUserProfileRepository(profile: profile)
        var viewModel = await makeViewModelWithGeneratedRoute(userProfileRepository: userProfileRepository)
        viewModel.onActivityTypeSelected(.walking)
        // A new type regenerates the route (design/route/spec.md, "Edge cases"): Start Tracking waits for it.
        await waitUntil { viewModel.generatedRoute != nil }
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        await tapTwiceWhileProfileReadIsHeld(&viewModel, userProfileRepository)

        // Released after navigating: a later tap navigates again, and its event comes after
        // everything the two taps emitted.
        viewModel.onActivityTypeSelected(.cycling)
        // A new type regenerates the route (design/route/spec.md, "Edge cases"): Start Tracking waits for it.
        await waitUntil { viewModel.generatedRoute != nil }
        viewModel.onStartTrackingClicked()
        await waitUntil { recorder.events.last?.navigationActivityType == .cycling }
        XCTAssertEqual(
            recorder.events.map(\.navigationActivityType),
            [.walking, .cycling],
            "one navigation for the double tap, then one for the later tap, got \(recorder.events)"
        )
    }

    func test_onStartTrackingClicked_tappedTwiceWithoutProfile_requestsProfileOnce() async {
        let userProfileRepository = FakeUserProfileRepository()
        var viewModel = await makeViewModelWithGeneratedRoute(userProfileRepository: userProfileRepository)
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        await tapTwiceWhileProfileReadIsHeld(&viewModel, userProfileRepository)

        // Released after requesting the profile: the profile dialog saves, and a later tap navigates.
        viewModel.saveUserProfile(weightKg: 70)
        await waitUntil { viewModel.userProfile != nil }
        viewModel.onStartTrackingClicked()
        await waitUntil { recorder.events.last?.navigationActivityType != nil }
        XCTAssertEqual(
            recorder.events.map(\.kind),
            ["requestUserProfile", "navigateToTracking"],
            "one profile request for the double tap, then the later tap's navigation, got \(recorder.events)"
        )
    }

    func test_onStartTrackingClicked_tappedTwiceWhileProfileReadFails_showsOneErrorAndLaterTapWorks() async {
        let userProfileRepository = FakeUserProfileRepository(profile: profile)
        var viewModel = await makeViewModelWithGeneratedRoute(userProfileRepository: userProfileRepository)
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        await waitUntil { viewModel.userProfile != nil }
        userProfileRepository.setFailing(true)

        await tapTwiceWhileProfileReadIsHeld(&viewModel, userProfileRepository)

        // Released after the failed read: a later tap navigates.
        userProfileRepository.setFailing(false)
        viewModel.onStartTrackingClicked()
        await waitUntil { recorder.events.last?.navigationActivityType != nil }
        XCTAssertEqual(
            recorder.events.map(\.kind),
            ["showError", "navigateToTracking"],
            "one error for the double tap, then the later tap's navigation, got \(recorder.events)"
        )
        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorGeneral, "got \(recorder.events)")
    }

    func test_onStartTrackingClicked_afterFirstTapFinished_navigatesAgain() async {
        let userProfileRepository = FakeUserProfileRepository(profile: profile)
        let viewModel = await makeViewModelWithGeneratedRoute(userProfileRepository: userProfileRepository)
        viewModel.onActivityTypeSelected(.cycling)
        // A new type regenerates the route (design/route/spec.md, "Edge cases"): Start Tracking waits for it.
        await waitUntil { viewModel.generatedRoute != nil }
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        viewModel.onStartTrackingClicked()
        await waitUntil { recorder.events.count == 1 }
        // Like returning from Tracking to Route and tapping Start Tracking again.
        viewModel.onStartTrackingClicked()

        await waitUntil { recorder.events.count == 2 }
        XCTAssertEqual(
            recorder.events.map(\.navigationActivityType),
            [.cycling, .cycling],
            "got \(recorder.events)"
        )
    }

    // MARK: - Start without a route (design/route/spec.md#route.empty-type, D4)

    func test_startWithoutRoute_isOfferedWithATypeAndNoPointOnly() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }
        XCTAssertFalse(viewModel.showsStartWithoutRoute, "offered without a type")

        viewModel.onActivityTypeSelected(.walking)
        XCTAssertTrue(viewModel.showsStartWithoutRoute, "not offered with a type and no point")
        XCTAssertTrue(viewModel.canStartWithoutRoute, "not enabled with a known start point")

        viewModel.onMapTapped(RouteFixtures.waypoint(0))
        XCTAssertFalse(viewModel.showsStartWithoutRoute, "still offered after the first point")
        XCTAssertFalse(viewModel.canStartWithoutRoute)

        viewModel.onWaypointRemoved(RoutePoint(coordinates: RouteFixtures.waypoint(0), order: 0))
        XCTAssertTrue(viewModel.showsStartWithoutRoute, "not offered again once the last point is removed")
    }

    func test_onStartTrackingClicked_withTypeAndNoPoint_navigatesFromTheCurrentLocationWithAnEmptyPlan() async {
        let userProfileRepository = FakeUserProfileRepository(profile: profile)
        let viewModel = makeViewModel(userProfileRepository: userProfileRepository)
        await waitUntil { viewModel.startPoint != nil && viewModel.userProfile != nil }
        viewModel.onActivityTypeSelected(.cycling)
        let readCount = userProfileRepository.getUserProfileCallCount
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        viewModel.onStartTrackingClicked()

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1, "got \(recorder.events)")
        guard case let .navigateToTracking(startPoint, plannedRoutePoints, activityType) = recorder.events.first else {
            return XCTFail("Expected navigateToTracking, got \(recorder.events)")
        }
        XCTAssertEqual(startPoint, RouteFixtures.startPoint)
        XCTAssertEqual(plannedRoutePoints, [], "a start without a route plans no points")
        XCTAssertEqual(activityType, .cycling)
        XCTAssertEqual(userProfileRepository.getUserProfileCallCount, readCount + 1, "the profile is read once")
    }

    func test_onStartTrackingClicked_withTypeAndNoPointWithoutProfile_requestsTheProfile() async {
        let viewModel = makeViewModel(userProfileRepository: FakeUserProfileRepository())
        await waitUntil { viewModel.startPoint != nil }
        viewModel.onActivityTypeSelected(.running)
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        viewModel.onStartTrackingClicked()

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.map(\.kind), ["requestUserProfile"], "got \(recorder.events)")
    }

    func test_onStartTrackingClicked_withPointsAndNoRoute_doesNotNavigate() async {
        var viewModel = makeViewModel(userProfileRepository: FakeUserProfileRepository(profile: profile))
        await waitUntil { viewModel.startPoint != nil && viewModel.userProfile != nil }
        viewModel.onActivityTypeSelected(.running)
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        viewModel.onMapTapped(RouteFixtures.waypoint(0))

        viewModel.onStartTrackingClicked()
        await waitUntilOnlyReference(&viewModel)
        // The tap with no point left is the barrier: anything the first tap emitted would come before its event.
        viewModel.onWaypointRemoved(RoutePoint(coordinates: RouteFixtures.waypoint(0), order: 0))
        viewModel.onStartTrackingClicked()

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1, "the tap with a point and no route emitted: \(recorder.events)")
        XCTAssertEqual(recorder.events.first?.navigationPlannedRoutePoints, [], "got \(recorder.events)")
    }

    func test_onStartTrackingClicked_withNoPointBeforeTheStartPointIsKnown_doesNotNavigate() async {
        let locationRepository = FakeLocationRepository(failure: RouteError.LocationUnavailable(ex: nil))
        var viewModel = makeViewModel(
            locationRepository: locationRepository,
            userProfileRepository: FakeUserProfileRepository(profile: profile)
        )
        viewModel.onActivityTypeSelected(.walking)
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        await waitUntil { !recorder.events.isEmpty && viewModel.userProfile != nil }
        XCTAssertNil(viewModel.startPoint)
        XCTAssertTrue(viewModel.showsStartWithoutRoute)
        XCTAssertFalse(viewModel.canStartWithoutRoute, "enabled with no start point")

        viewModel.onStartTrackingClicked()
        await waitUntilOnlyReference(&viewModel)
        // The tap once the location is known is the barrier: anything the first tap emitted would come before it.
        locationRepository.setLocation(RouteFixtures.startPoint)
        viewModel.onResetClicked()
        await waitUntil { viewModel.startPoint != nil }
        viewModel.onStartTrackingClicked()

        await waitUntil { recorder.events.count >= 2 }
        XCTAssertEqual(
            recorder.events.map(\.kind),
            ["showError", "navigateToTracking"],
            "the tap with no start point emitted something, got \(recorder.events)"
        )
    }

    // MARK: - Helpers

    /// Taps Start Tracking, waits until that tap's profile read is held in the fake, taps
    /// again, releases the read and waits until every Task the ViewModel started has finished.
    /// The caller holds the only reference to `viewModel` (see `waitUntilOnlyReference`).
    private func tapTwiceWhileProfileReadIsHeld(
        _ viewModel: inout RouteViewModel,
        _ userProfileRepository: FakeUserProfileRepository
    ) async {
        await waitUntilOnlyReference(&viewModel)
        let readCount = userProfileRepository.getUserProfileCallCount
        userProfileRepository.holdReads()
        defer { userProfileRepository.releaseReads() }

        viewModel.onStartTrackingClicked()
        await waitUntil { userProfileRepository.getUserProfileCallCount == readCount + 1 }
        viewModel.onStartTrackingClicked()
        userProfileRepository.releaseReads()

        await waitUntilOnlyReference(&viewModel)
        XCTAssertEqual(
            userProfileRepository.getUserProfileCallCount,
            readCount + 1,
            "the second tap reads the profile again"
        )
    }
}

private extension RouteUiEvent {
    var navigationActivityType: ActivityType? {
        guard case let .navigateToTracking(_, _, activityType) = self else { return nil }
        return activityType
    }

    var navigationPlannedRoutePoints: [Coordinates]? {
        guard case let .navigateToTracking(_, plannedRoutePoints, _) = self else { return nil }
        return plannedRoutePoints
    }

    var kind: String {
        switch self {
        case .showError: "showError"
        case .showNoConnection: "showNoConnection"
        case .requestUserProfile: "requestUserProfile"
        case .navigateToTracking: "navigateToTracking"
        }
    }
}
