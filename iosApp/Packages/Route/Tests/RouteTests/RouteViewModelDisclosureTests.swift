//
//  RouteViewModelDisclosureTests.swift
//  RouteTests
//

import Route
import SharedKit
import TestSupport
import XCTest

/// The location and directions disclosure: nothing is asked or sent before the user accepts it (App Review 5.1.2(i)).
@MainActor
final class RouteViewModelDisclosureTests: XCTestCase {

    func test_init_notAccepted_presentsTheDisclosure_andAsksForNoLocation() async {
        let locationRepository = FakeLocationRepository(location: RouteFixtures.startPoint)
        let profileRepository = FakeUserProfileRepository(profile: UserProfile(weightKg: 70))
        let viewModel = makeViewModel(
            locationRepository: locationRepository,
            userProfileRepository: profileRepository,
            locationDisclosure: FakeLocationDisclosureConsent(isAccepted: false)
        )

        // The profile load started in init has returned: the location load, had it started, ran first.
        await waitUntil { viewModel.userProfile != nil }

        XCTAssertTrue(viewModel.isDisclosurePresented)
        XCTAssertFalse(viewModel.isRoutePlanningOff)
        XCTAssertEqual(locationRepository.getCurrentLocationCallCount, 0)
        XCTAssertNil(viewModel.startPoint)
    }

    func test_init_accepted_presentsNothing_andLoadsTheLocation() async {
        let viewModel = makeViewModel(locationDisclosure: FakeLocationDisclosureConsent(isAccepted: true))

        await waitUntil { viewModel.startPoint != nil }

        XCTAssertFalse(viewModel.isDisclosurePresented)
        XCTAssertFalse(viewModel.isRoutePlanningOff)
    }

    func test_onDisclosureAccepted_storesTheAnswer_closesTheSheet_andLoadsTheLocation() async {
        let consent = FakeLocationDisclosureConsent(isAccepted: false)
        let viewModel = makeViewModel(locationDisclosure: consent)

        viewModel.onDisclosureAccepted()
        await waitUntil { viewModel.startPoint != nil }

        XCTAssertEqual(consent.acceptCallCount, 1)
        XCTAssertTrue(consent.isAccepted)
        XCTAssertFalse(viewModel.isDisclosurePresented)
        XCTAssertFalse(viewModel.isRoutePlanningOff)
        XCTAssertEqual(viewModel.startPoint, RouteFixtures.startPoint)
    }

    func test_onDisclosureDeclined_turnsPlanningOff_andAsksAndSendsNothing() async {
        let locationRepository = FakeLocationRepository(location: RouteFixtures.startPoint)
        let directionsRepository = FakeDirectionsRepository(route: RouteFixtures.route)
        let profileRepository = FakeUserProfileRepository(profile: UserProfile(weightKg: 70))
        let consent = FakeLocationDisclosureConsent(isAccepted: false)
        let viewModel = makeViewModel(
            locationRepository: locationRepository,
            directionsRepository: directionsRepository,
            userProfileRepository: profileRepository,
            locationDisclosure: consent
        )

        viewModel.onDisclosureDeclined()
        tapWaypoints(3, on: viewModel)
        await waitUntil { viewModel.userProfile != nil }

        XCTAssertFalse(viewModel.isDisclosurePresented)
        XCTAssertTrue(viewModel.isRoutePlanningOff)
        // No system request was made, so the permission is not off: no Settings banner, the disclosure is the way back.
        XCTAssertFalse(viewModel.isLocationPermissionOff)
        XCTAssertEqual(consent.acceptCallCount, 0)
        XCTAssertEqual(viewModel.waypoints, [], "A map tap planned a route while planning is off")
        XCTAssertEqual(locationRepository.getCurrentLocationCallCount, 0)
        XCTAssertTrue(directionsRepository.requests.isEmpty)
    }

    func test_onGenerateRouteClicked_notAccepted_presentsTheDisclosure_andSendsNothing() {
        let directionsRepository = FakeDirectionsRepository(route: RouteFixtures.route)
        let viewModel = makeViewModel(
            directionsRepository: directionsRepository,
            locationDisclosure: FakeLocationDisclosureConsent(isAccepted: false)
        )
        viewModel.onDisclosureDeclined()

        viewModel.onGenerateRouteClicked()

        XCTAssertTrue(viewModel.isDisclosurePresented)
        XCTAssertFalse(viewModel.isLocationPermissionOff)
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertTrue(directionsRepository.requests.isEmpty)
    }

    func test_onTurnOnRoutePlanningClicked_presentsTheDisclosureAgain() {
        let viewModel = makeViewModel(locationDisclosure: FakeLocationDisclosureConsent(isAccepted: false))
        viewModel.onDisclosureDeclined()

        viewModel.onTurnOnRoutePlanningClicked()

        // Not the banner's Settings: after "Not now" the system was never asked, so the way back is the disclosure.
        XCTAssertTrue(viewModel.isDisclosurePresented)
        XCTAssertFalse(viewModel.isLocationPermissionOff)
    }

    /// A generated route restored from before the disclosure existed does not start tracking without it.
    func test_onStartTrackingClicked_notAccepted_presentsTheDisclosure() async {
        let consent = FakeLocationDisclosureConsent(isAccepted: true)
        let viewModel = makeViewModel(
            userProfileRepository: FakeUserProfileRepository(profile: UserProfile(weightKg: 70)),
            locationDisclosure: consent
        )
        await waitUntil { viewModel.startPoint != nil }
        viewModel.onActivityTypeSelected(.running)
        tapWaypoints(3, on: viewModel)
        viewModel.onGenerateRouteClicked()
        await waitUntil { viewModel.generatedRoute != nil }
        consent.isAccepted = false

        viewModel.onStartTrackingClicked()

        XCTAssertTrue(viewModel.isDisclosurePresented)
    }
}
