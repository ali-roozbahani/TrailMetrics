//
//  RouteViewModelLocationPermissionTests.swift
//  RouteTests
//
//  The location permission refused after the disclosure (design/route/spec.md#route.error-offline, "Edge cases"): the
//  panel's banner with Settings instead of an alert, no start pin, Start without a route disabled.
//

import Route
import SharedKit
import TestSupport
import XCTest

@MainActor
final class RouteViewModelLocationPermissionTests: XCTestCase {

    private var scopes: [SwiftTestScope] = []

    override func tearDown() async throws {
        scopes.forEach { $0.cancel() }
        scopes = []
        try await super.tearDown()
    }

    func test_init_permissionRefused_turnsTheBannerOn_withNoStartPin_andEmitsNothing() async {
        var viewModel = makeViewModel(
            locationRepository: FakeLocationRepository(failure: RouteError.MissingLocationPermission())
        )
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        await waitUntil { viewModel.isLocationPermissionOff }
        // The loads started in init have ended once nothing else holds the ViewModel.
        await waitUntilOnlyReference(&viewModel)

        XCTAssertTrue(recorder.events.isEmpty, "The refusal went to an alert: \(recorder.events)")
        XCTAssertNil(viewModel.startPoint)
        XCTAssertNil(viewModel.startPointOnMap)
    }

    func test_permissionOff_startWithoutRoute_isShownButDisabled() async {
        let viewModel = makeViewModel(
            locationRepository: FakeLocationRepository(failure: RouteError.MissingLocationPermission())
        )
        await waitUntil { viewModel.isLocationPermissionOff }

        viewModel.onActivityTypeSelected(.walking)

        XCTAssertTrue(viewModel.showsStartWithoutRoute)
        XCTAssertFalse(viewModel.canStartWithoutRoute)
    }

    /// A stored empty plan keeps the start point of an earlier launch: it is not shown, and Start stays disabled.
    func test_permissionOff_restoredEmptyPlan_showsNoStartPin_andStartStaysDisabled() async {
        let store = FakeRouteDraftStore(stored: StoredRouteDraft(
            startPoint: RouteFixtures.startPoint,
            waypoints: [],
            generatedRoute: nil,
            activityType: .running
        ))
        let scope = SwiftTestScope()
        scopes.append(scope)
        let viewModel = makeViewModel(
            locationRepository: FakeLocationRepository(failure: RouteError.MissingLocationPermission()),
            routeDraftKeeper: makeRouteDraftKeeper(store: store, scope: scope)
        )

        await waitUntil { viewModel.isLocationPermissionOff && viewModel.selectedActivityType == .running }

        XCTAssertEqual(viewModel.startPoint, RouteFixtures.startPoint, "The stored plan lost its start point")
        XCTAssertNil(viewModel.startPointOnMap)
        XCTAssertFalse(viewModel.canStartWithoutRoute)
    }

    /// Back from Settings with the permission turned on: the location loads and the banner goes.
    func test_onAppBecameActive_permissionTurnedOnInSettings_loadsTheLocation_andTurnsTheBannerOff() async {
        let locationRepository = FakeLocationRepository(failure: RouteError.MissingLocationPermission())
        let viewModel = makeViewModel(locationRepository: locationRepository)
        await waitUntil { viewModel.isLocationPermissionOff }
        viewModel.onActivityTypeSelected(.running)
        locationRepository.setLocation(RouteFixtures.startPoint)

        viewModel.onAppBecameActive()
        await waitUntil { viewModel.startPoint != nil }

        XCTAssertFalse(viewModel.isLocationPermissionOff)
        XCTAssertEqual(viewModel.startPointOnMap, RouteFixtures.startPoint)
        XCTAssertTrue(viewModel.canStartWithoutRoute)
    }

    func test_onAppBecameActive_permissionStillOff_keepsTheBanner_andEmitsNothing() async {
        let locationRepository = FakeLocationRepository(failure: RouteError.MissingLocationPermission())
        var viewModel = makeViewModel(locationRepository: locationRepository)
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        await waitUntil { viewModel.isLocationPermissionOff }

        viewModel.onAppBecameActive()
        await waitUntil { locationRepository.getCurrentLocationCallCount == 2 }
        // The second load's Task has ended once nothing else holds the ViewModel.
        await waitUntilOnlyReference(&viewModel)

        XCTAssertTrue(viewModel.isLocationPermissionOff)
        XCTAssertTrue(recorder.events.isEmpty, "got \(recorder.events)")
    }

    /// Nothing to recheck while the location is known: no second request.
    func test_onAppBecameActive_permissionOn_asksForNoLocationAgain() async {
        let locationRepository = FakeLocationRepository(location: RouteFixtures.startPoint)
        let viewModel = makeViewModel(locationRepository: locationRepository)
        await waitUntil { viewModel.startPoint != nil }

        viewModel.onAppBecameActive()

        XCTAssertEqual(locationRepository.getCurrentLocationCallCount, 1)
        XCTAssertFalse(viewModel.isLocationPermissionOff)
    }

    /// The other location failures keep their alert.
    func test_init_locationUnavailable_leavesTheBannerOff() async {
        let viewModel = makeViewModel(
            locationRepository: FakeLocationRepository(failure: RouteError.LocationUnavailable(ex: nil))
        )
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }

        await waitUntil { !recorder.events.isEmpty }

        XCTAssertTrue(recorder.events.first?.shownError is RouteUiErrorLocationUnavailable)
        XCTAssertFalse(viewModel.isLocationPermissionOff)
    }
}
