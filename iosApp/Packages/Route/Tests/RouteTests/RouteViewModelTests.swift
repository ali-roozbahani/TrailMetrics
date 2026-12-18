//
//  RouteViewModelTests.swift
//  RouteTests
//

import Route
import SharedKit
import TestSupport
import XCTest

@MainActor
final class RouteViewModelTests: XCTestCase {

    // MARK: - Init

    func test_init_loadsCurrentLocationAndUserProfile() async {
        let profile = UserProfile(weightKg: 70)
        let viewModel = makeViewModel(userProfileRepository: FakeUserProfileRepository(profile: profile))

        await waitUntil { viewModel.startPoint != nil && viewModel.userProfile != nil }

        XCTAssertEqual(viewModel.startPoint, RouteFixtures.startPoint)
        XCTAssertEqual(viewModel.userProfile, profile)
        XCTAssertNil(viewModel.selectedActivityType, "no activity type is chosen at a fresh start")
        XCTAssertFalse(viewModel.isLoading)
    }

    func test_init_missingLocationPermission_emitsShowErrorMissingLocationPermission() async {
        let viewModel = makeViewModel(
            locationRepository: FakeLocationRepository(failure: RouteError.MissingLocationPermission())
        )
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        await waitUntil { !recorder.events.isEmpty }

        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorMissingLocationPermission)
        XCTAssertNil(viewModel.startPoint)
    }

    func test_init_locationUnavailable_emitsShowErrorLocationUnavailable() async {
        let viewModel = makeViewModel(
            locationRepository: FakeLocationRepository(failure: RouteError.LocationUnavailable(ex: nil))
        )
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        await waitUntil { !recorder.events.isEmpty }

        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorLocationUnavailable)
    }

    func test_init_profileLoadFails_emitsGeneralErrorAndLeavesProfileNil() async {
        let userProfileRepository = FakeUserProfileRepository(profile: UserProfile(weightKg: 70), isFailing: true)
        let viewModel = makeViewModel(userProfileRepository: userProfileRepository)
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorGeneral)
        XCTAssertNil(viewModel.userProfile)

        userProfileRepository.setFailing(false)
        viewModel.onResetClicked()

        await waitUntil { viewModel.userProfile != nil }
        XCTAssertEqual(viewModel.userProfile, UserProfile(weightKg: 70))
        XCTAssertEqual(recorder.events.count, 1)
    }

    // MARK: - Waypoints

    func test_onMapTapped_appendsWaypointsInTapOrder() {
        let viewModel = makeViewModel()

        tapWaypoints(3, on: viewModel)

        XCTAssertEqual(viewModel.waypoints.map(\.coordinates), (0..<3).map(RouteFixtures.waypoint))
        XCTAssertEqual(viewModel.waypoints.map(\.order), [0, 1, 2])
    }

    func test_onWaypointRemoved_renumbersRemainingWaypointsAndClearsGeneratedRoute() async {
        let viewModel = await makeViewModelWithGeneratedRoute()

        viewModel.onWaypointRemoved(viewModel.waypoints[1])

        XCTAssertEqual(
            viewModel.waypoints.map(\.coordinates),
            [RouteFixtures.waypoint(0), RouteFixtures.waypoint(2)]
        )
        XCTAssertEqual(viewModel.waypoints.map(\.order), [0, 1])
        XCTAssertNil(viewModel.generatedRoute)
    }

    // MARK: - canGenerateRoute

    func test_canGenerateRoute_requiresStartPointAndThreeWaypoints() async {
        let viewModel = makeViewModel()
        // A type is needed too (test_canGenerateRoute_withoutActivityType_isFalseUntilATypeIsChosen).
        viewModel.onActivityTypeSelected(.running)
        tapWaypoints(3, on: viewModel)
        XCTAssertFalse(viewModel.canGenerateRoute, "no start point yet")

        await waitUntil { viewModel.startPoint != nil }
        viewModel.onWaypointRemoved(viewModel.waypoints[2])
        XCTAssertFalse(viewModel.canGenerateRoute, "only two waypoints")

        viewModel.onMapTapped(RouteFixtures.waypoint(2))
        XCTAssertTrue(viewModel.canGenerateRoute)
    }

    func test_canGenerateRoute_isFalseWhileGenerating() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }
        tapWaypoints(3, on: viewModel)

        viewModel.onGenerateRouteClicked()

        XCTAssertTrue(viewModel.isLoading)
        XCTAssertFalse(viewModel.canGenerateRoute)
        await waitUntil { !viewModel.isLoading }
    }

    func test_canGenerateRoute_withoutActivityType_isFalseUntilATypeIsChosen() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }
        tapWaypoints(3, on: viewModel)

        XCTAssertFalse(viewModel.canGenerateRoute, "no activity type chosen yet")

        viewModel.onActivityTypeSelected(.cycling)
        XCTAssertTrue(viewModel.canGenerateRoute)
    }

    // MARK: - Activity type hint

    func test_activityTypeHint_withoutTypeAndPoints_asksToChooseATypeToStart() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }

        XCTAssertEqual(viewModel.activityTypeHint, .chooseToStart)
    }

    func test_activityTypeHint_withoutTypeAndThreePoints_asksToChooseATypeFirst() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }
        tapWaypoints(3, on: viewModel)

        XCTAssertEqual(viewModel.activityTypeHint, .chooseFirst)
    }

    func test_activityTypeHint_withAChosenType_isNil() async {
        let viewModel = makeViewModel()
        await waitUntil { viewModel.startPoint != nil }
        viewModel.onActivityTypeSelected(.walking)
        XCTAssertNil(viewModel.activityTypeHint)

        tapWaypoints(3, on: viewModel)
        XCTAssertNil(viewModel.activityTypeHint)
    }

    // MARK: - Generate

    func test_onGenerateRouteClicked_success_publishesRouteAndStopsLoading() async {
        let directionsRepository = FakeDirectionsRepository(route: RouteFixtures.route)
        let viewModel = makeViewModel(directionsRepository: directionsRepository)
        await waitUntil { viewModel.startPoint != nil }
        tapWaypoints(3, on: viewModel)

        viewModel.onGenerateRouteClicked()
        XCTAssertTrue(viewModel.isLoading)

        await waitUntil { viewModel.generatedRoute != nil }
        XCTAssertEqual(viewModel.generatedRoute, RouteFixtures.route)
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertEqual(
            directionsRepository.requests,
            [.init(startPoint: RouteFixtures.startPoint, waypoints: (0..<3).map(RouteFixtures.waypoint))]
        )
    }

    func test_onGenerateRouteClicked_routeError_stopsLoadingAndEmitsGeneralError() async {
        let failure = RouteError.DirectionsApiError(apiException: KotlinThrowable(message: "HTTP 500"))
        let viewModel = makeViewModel(directionsRepository: FakeDirectionsRepository(failure: failure))
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        await waitUntil { viewModel.startPoint != nil }
        tapWaypoints(3, on: viewModel)

        viewModel.onGenerateRouteClicked()

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorGeneral)
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertNil(viewModel.generatedRoute)
    }

    func test_onGenerateRouteClicked_noConnection_stopsLoadingAndEmitsShowNoConnection() async {
        let failure = RouteError.NoConnection(networkException: KotlinThrowable(message: "offline"))
        let viewModel = makeViewModel(directionsRepository: FakeDirectionsRepository(failure: failure))
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        await waitUntil { viewModel.startPoint != nil }
        tapWaypoints(3, on: viewModel)

        viewModel.onGenerateRouteClicked()

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        guard case .showNoConnection = recorder.events.first else {
            return XCTFail("expected showNoConnection, got \(recorder.events)")
        }
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertNil(viewModel.generatedRoute)
    }

    // MARK: - Start tracking

    func test_onStartTrackingClicked_withoutProfile_emitsRequestUserProfile() async {
        let viewModel = await makeViewModelWithGeneratedRoute(userProfileRepository: FakeUserProfileRepository())
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        viewModel.onStartTrackingClicked()

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        guard case .requestUserProfile = recorder.events.first else {
            return XCTFail("Expected requestUserProfile, got \(recorder.events)")
        }
    }

    func test_onStartTrackingClicked_withProfileAndRoute_emitsNavigateToTrackingWithRoutePayload() async {
        let viewModel = await makeViewModelWithGeneratedRoute(
            userProfileRepository: FakeUserProfileRepository(profile: UserProfile(weightKg: 70))
        )
        viewModel.onActivityTypeSelected(.cycling)
        // A new type regenerates the route (design/route/spec.md, "Edge cases"): Start Tracking waits for it.
        await waitUntil { viewModel.generatedRoute != nil }
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        viewModel.onStartTrackingClicked()

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        guard case let .navigateToTracking(startPoint, plannedRoutePoints, activityType) = recorder.events.first else {
            return XCTFail("Expected navigateToTracking, got \(recorder.events)")
        }
        XCTAssertEqual(startPoint, RouteFixtures.startPoint)
        XCTAssertEqual(plannedRoutePoints, RouteFixtures.route.points.map(\.coordinates))
        XCTAssertEqual(activityType, .cycling)
    }

    func test_onStartTrackingClicked_withoutActivityType_doesNotNavigate() async {
        var viewModel = await makeViewModelWithGeneratedRoute(
            userProfileRepository: FakeUserProfileRepository(profile: UserProfile(weightKg: 70)),
            activityType: nil
        )
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        XCTAssertNil(viewModel.selectedActivityType)

        viewModel.onStartTrackingClicked()
        await waitUntilOnlyReference(&viewModel)
        // The later tap with a type is the barrier: anything the first tap emitted would come before its event.
        viewModel.onActivityTypeSelected(.walking)
        viewModel.onStartTrackingClicked()

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1, "the tap without a type emitted something, got \(recorder.events)")
        guard case let .navigateToTracking(_, _, activityType) = recorder.events.first else {
            return XCTFail("Expected navigateToTracking, got \(recorder.events)")
        }
        XCTAssertEqual(activityType, .walking)
    }

    func test_onStartTrackingClicked_profileLoadFails_emitsGeneralErrorWithoutNavigating() async {
        let userProfileRepository = FakeUserProfileRepository(profile: UserProfile(weightKg: 70))
        let viewModel = await makeViewModelWithGeneratedRoute(userProfileRepository: userProfileRepository)
        await waitUntil { viewModel.userProfile != nil }
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        userProfileRepository.setFailing(true)

        viewModel.onStartTrackingClicked()

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorGeneral, "got \(recorder.events)")

        userProfileRepository.setFailing(false)
        viewModel.onStartTrackingClicked()

        await waitUntil { recorder.events.count == 2 }
        guard case .navigateToTracking = recorder.events.last else {
            return XCTFail("Expected navigateToTracking after the retry, got \(recorder.events)")
        }
    }

    // MARK: - Reset, profile, activity type

    func test_onResetClicked_restoresDefaultsAndReloadsLocationAndProfile() async {
        let locationRepository = FakeLocationRepository(location: RouteFixtures.startPoint)
        let userProfileRepository = FakeUserProfileRepository(profile: UserProfile(weightKg: 70))
        let viewModel = await makeViewModelWithGeneratedRoute(
            locationRepository: locationRepository,
            userProfileRepository: userProfileRepository
        )
        await waitUntil { viewModel.userProfile != nil }
        viewModel.onActivityTypeSelected(.walking)
        let movedLocation = Coordinates(latitude: 48.85, longitude: 2.35)
        locationRepository.setLocation(movedLocation)

        viewModel.onResetClicked()

        XCTAssertNil(viewModel.startPoint)
        XCTAssertTrue(viewModel.waypoints.isEmpty)
        XCTAssertNil(viewModel.generatedRoute)
        XCTAssertNil(viewModel.userProfile)
        XCTAssertEqual(viewModel.selectedActivityType, .walking, "Reset keeps the chosen type (O2)")
        XCTAssertFalse(viewModel.isLoading)

        await waitUntil { viewModel.startPoint != nil && viewModel.userProfile != nil }
        XCTAssertEqual(viewModel.startPoint, movedLocation)
        XCTAssertEqual(viewModel.userProfile, UserProfile(weightKg: 70))
        XCTAssertEqual(locationRepository.getCurrentLocationCallCount, 2)
        XCTAssertEqual(userProfileRepository.getUserProfileCallCount, 2)
    }

    func test_saveUserProfile_savesAndPublishesProfile() async {
        let userProfileRepository = FakeUserProfileRepository(profile: UserProfile(weightKg: 70))
        let viewModel = makeViewModel(userProfileRepository: userProfileRepository)
        // The initial profile load must finish first: if it resumes after the save, it
        // overwrites userProfile with what it read before the save (see the PR's Follow-ups).
        await waitUntil { viewModel.userProfile != nil }

        viewModel.saveUserProfile(weightKg: 82.5)

        await waitUntil { viewModel.userProfile == UserProfile(weightKg: 82.5) }
        XCTAssertEqual(userProfileRepository.savedProfiles, [UserProfile(weightKg: 82.5)])
    }

    func test_saveUserProfile_saveFails_emitsGeneralErrorAndKeepsPreviousProfile() async {
        let userProfileRepository = FakeUserProfileRepository(profile: UserProfile(weightKg: 70))
        let viewModel = makeViewModel(userProfileRepository: userProfileRepository)
        await waitUntil { viewModel.userProfile != nil }
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        userProfileRepository.setFailing(true)

        viewModel.saveUserProfile(weightKg: 82.5)

        await waitUntil { !recorder.events.isEmpty }
        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorGeneral)
        XCTAssertEqual(viewModel.userProfile, UserProfile(weightKg: 70))
        XCTAssertTrue(userProfileRepository.savedProfiles.isEmpty)

        userProfileRepository.setFailing(false)
        viewModel.saveUserProfile(weightKg: 82.5)

        await waitUntil { viewModel.userProfile == UserProfile(weightKg: 82.5) }
        XCTAssertEqual(userProfileRepository.savedProfiles, [UserProfile(weightKg: 82.5)])
        XCTAssertEqual(recorder.events.count, 1)
    }

    func test_onActivityTypeSelected_updatesSelection() {
        let viewModel = makeViewModel()

        viewModel.onActivityTypeSelected(.walking)

        XCTAssertEqual(viewModel.selectedActivityType, .walking)
    }

    // MARK: - Events stream

    func test_makeEventsStream_secondCallReturnsFreshWorkingStream() async {
        let viewModel = makeViewModel(userProfileRepository: FakeUserProfileRepository())
        let firstRecorder = EventRecorder(viewModel.makeEventsStream())
        viewModel.onStartTrackingClicked()
        await waitUntil { !firstRecorder.events.isEmpty }
        // Like RouteView's `.task` being cancelled when Tracking is pushed over it.
        firstRecorder.stop()

        let secondRecorder = EventRecorder(viewModel.makeEventsStream())
        defer { secondRecorder.stop() }
        viewModel.onStartTrackingClicked()

        await waitUntil { !secondRecorder.events.isEmpty }
        XCTAssertEqual(secondRecorder.events.count, 1)
        XCTAssertEqual(firstRecorder.events.count, 1)
        guard case .requestUserProfile = secondRecorder.events.first else {
            return XCTFail("Expected requestUserProfile, got \(secondRecorder.events)")
        }
    }
}
