//
//  RouteViewModelGenerationErrorTests.swift
//  RouteTests
//
//  A failed route generation (design/route/spec.md#route.error-offline): the failure is state for the panel's banner,
//  not an event, the points stay, and Try again, Reset or a change of the points clears it.
//

@testable import Route
import SharedKit
import TestSupport
import XCTest

@MainActor
final class RouteViewModelGenerationErrorTests: XCTestCase {

    private static let noConnection = RouteError.NoConnection(networkException: KotlinThrowable(message: "offline"))
    private static let apiError = RouteError.DirectionsApiError(apiException: KotlinThrowable(message: "HTTP 500"))

    // MARK: - The failure

    func test_onGenerateRouteClicked_noConnection_showsTheNoConnectionBannerAndKeepsThePoints() async {
        let (viewModel, recorder) = await makeFailedViewModel(failure: Self.noConnection)
        defer { recorder.stop() }

        XCTAssertEqual(viewModel.generationError, .noConnection)
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertNil(viewModel.generatedRoute)
        XCTAssertEqual(viewModel.waypoints.count, 3)
        XCTAssertNotNil(viewModel.startPoint)
        await assertNoErrorEvent(viewModel, recorder)
    }

    func test_onGenerateRouteClicked_otherFailure_showsTheOtherBannerAndKeepsThePoints() async {
        let (viewModel, recorder) = await makeFailedViewModel(failure: Self.apiError)
        defer { recorder.stop() }

        XCTAssertEqual(viewModel.generationError, .other)
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertNil(viewModel.generatedRoute)
        XCTAssertEqual(viewModel.waypoints.count, 3)
        await assertNoErrorEvent(viewModel, recorder)
    }

    func test_onGenerateRouteClicked_noCyclingRoute_showsTheCyclingBannerAndKeepsThePoints() async {
        let (viewModel, recorder) = await makeFailedViewModel(
            failure: RouteError.NoRouteFound(travelMode: .bicycling), activityType: .cycling
        )
        defer { recorder.stop() }

        XCTAssertEqual(viewModel.generationError, .noCyclingRoute)
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertNil(viewModel.generatedRoute)
        XCTAssertEqual(viewModel.waypoints.count, 3)
        await assertNoErrorEvent(viewModel, recorder)
    }

    func test_onGenerateRouteClicked_noWalkingRoute_showsTheWalkingBannerForARunAndAWalk() async {
        for activityType in [ActivityType.running, .walking] {
            let (viewModel, recorder) = await makeFailedViewModel(
                failure: RouteError.NoRouteFound(travelMode: .walking), activityType: activityType
            )

            XCTAssertEqual(viewModel.generationError, .noWalkingRoute, "\(activityType)")
            XCTAssertEqual(viewModel.waypoints.count, 3, "\(activityType)")
            await assertNoErrorEvent(viewModel, recorder)
            recorder.stop()
        }
    }

    func test_onGenerateRouteClicked_requestCarriesTheTravelModeOfTheChosenType() async {
        let expected: [(ActivityType, TravelMode)] = [
            (.running, .walking), (.walking, .walking), (.cycling, .bicycling)
        ]
        for (activityType, travelMode) in expected {
            let directionsRepository = FakeDirectionsRepository(failure: Self.noConnection)
            let (_, recorder) = await makeFailedViewModel(
                directionsRepository: directionsRepository, activityType: activityType
            )
            recorder.stop()

            XCTAssertEqual(directionsRepository.requests.map(\.travelMode), [travelMode], "\(activityType)")
        }
    }

    // MARK: - Try again

    func test_tryAgain_succeeding_clearsTheBannerAndShowsTheRoute() async {
        let directionsRepository = FakeDirectionsRepository(results: [
            SwiftTestResult.shared.failure(exception: Self.noConnection),
            SwiftTestResult.shared.success(value: RouteFixtures.route)
        ])
        let (viewModel, recorder) = await makeFailedViewModel(directionsRepository: directionsRepository)
        defer { recorder.stop() }

        viewModel.onGenerateRouteClicked()
        XCTAssertNil(viewModel.generationError, "the banner stays while the route is generated again")
        XCTAssertTrue(viewModel.isLoading)

        await waitUntil { viewModel.generatedRoute != nil }
        XCTAssertEqual(viewModel.generatedRoute, RouteFixtures.route)
        XCTAssertNil(viewModel.generationError)
        XCTAssertEqual(directionsRepository.requests.count, 2)
    }

    func test_tryAgain_failingAgain_showsTheBannerAgain() async {
        let (viewModel, recorder) = await makeFailedViewModel(failure: Self.noConnection)
        defer { recorder.stop() }

        viewModel.onGenerateRouteClicked()
        XCTAssertNil(viewModel.generationError)
        await waitUntil { viewModel.generationError != nil }

        XCTAssertEqual(viewModel.generationError, .noConnection)
        XCTAssertEqual(viewModel.waypoints.count, 3)
        await assertNoErrorEvent(viewModel, recorder)
    }

    // MARK: - What clears it

    func test_onResetClicked_clearsTheBanner() async {
        let (viewModel, recorder) = await makeFailedViewModel(failure: Self.noConnection)
        defer { recorder.stop() }

        viewModel.onResetClicked()

        XCTAssertNil(viewModel.generationError)
        XCTAssertTrue(viewModel.waypoints.isEmpty)
    }

    func test_onMapTapped_clearsTheBanner() async {
        let (viewModel, recorder) = await makeFailedViewModel(failure: Self.noConnection)
        defer { recorder.stop() }

        viewModel.onMapTapped(RouteFixtures.waypoint(3))

        XCTAssertNil(viewModel.generationError)
        XCTAssertEqual(viewModel.waypoints.count, 4)
    }

    func test_onWaypointRemoved_clearsTheBanner() async {
        let (viewModel, recorder) = await makeFailedViewModel(failure: Self.noConnection)
        defer { recorder.stop() }

        viewModel.onWaypointRemoved(viewModel.waypoints[0])

        XCTAssertNil(viewModel.generationError)
        XCTAssertEqual(viewModel.waypoints.count, 2)
    }

    // MARK: - The mapping

    func test_init_fromRouteError_noConnectionAndNoRouteAreTheirOwnCasesAndTheRestAreOther() {
        XCTAssertEqual(RouteGenerationError(Self.noConnection), .noConnection)
        XCTAssertEqual(RouteGenerationError(RouteError.NoRouteFound(travelMode: .bicycling)), .noCyclingRoute)
        XCTAssertEqual(RouteGenerationError(RouteError.NoRouteFound(travelMode: .walking)), .noWalkingRoute)
        XCTAssertEqual(RouteGenerationError(Self.apiError), .other)
        XCTAssertEqual(RouteGenerationError(RouteError.InsufficientWaypoints(required: 3, actual: 1)), .other)
        XCTAssertEqual(RouteGenerationError(RouteError.LocationUnavailable(ex: nil)), .other)
        XCTAssertEqual(RouteGenerationError(RouteError.MissingLocationPermission()), .other)
        XCTAssertEqual(RouteGenerationError(nil), .other)
    }

    // MARK: - Helpers

    private func makeFailedViewModel(
        failure: RouteError,
        activityType: ActivityType = .running
    ) async -> (RouteViewModel, EventRecorder) {
        await makeFailedViewModel(
            directionsRepository: FakeDirectionsRepository(failure: failure), activityType: activityType
        )
    }

    /// A ViewModel with `activityType` chosen, its start point and three waypoints whose first Generate failed, plus a
    /// recorder of its events.
    private func makeFailedViewModel(
        directionsRepository: FakeDirectionsRepository,
        activityType: ActivityType = .running
    ) async -> (RouteViewModel, EventRecorder) {
        let viewModel = makeViewModel(directionsRepository: directionsRepository)
        let recorder = EventRecorder(viewModel.makeEventsStream())
        await waitUntil { viewModel.startPoint != nil }
        viewModel.onActivityTypeSelected(activityType)
        tapWaypoints(3, on: viewModel)
        viewModel.onGenerateRouteClicked()
        await waitUntil { directionsRepository.completedRequestCount >= 1 && !viewModel.isLoading }
        return (viewModel, recorder)
    }

    /// Barrier first: without a profile, Start Tracking emits `.requestUserProfile`, which reaches the recorder after
    /// any event the failure emitted.
    private func assertNoErrorEvent(_ viewModel: RouteViewModel, _ recorder: EventRecorder) async {
        let requestCount = recorder.events.filter(\.isRequestUserProfile).count
        viewModel.onStartTrackingClicked()
        await waitUntil { recorder.events.filter(\.isRequestUserProfile).count > requestCount }
        XCTAssertEqual(
            recorder.events.filter { !$0.isRequestUserProfile }.count, 0, "got \(recorder.events)"
        )
    }
}

private extension RouteUiEvent {
    var isRequestUserProfile: Bool {
        guard case .requestUserProfile = self else { return false }
        return true
    }
}
