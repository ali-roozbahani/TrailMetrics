//
//  RouteViewModelRepeatTests.swift
//  RouteTests
//
//  "Repeat route" on the Route screen (design/repeat-route/spec.md): the line that Detail hands over replaces the plan,
//  Start waits for a position near it, and the type, the map and Reset behave as the spec says.
//

@testable import Route
import SharedKit
import TestSupport
import XCTest

@MainActor
final class RouteViewModelRepeatTests: XCTestCase {

    private let requests = RepeatRouteRequests()
    /// 1 km north, open.
    private let openLine = [
        Coordinates(latitude: 52.0, longitude: 4.0), Coordinates(latitude: 52.009, longitude: 4.0)
    ]
    /// A square of about 1 km a side, closed.
    private let loop = [
        Coordinates(latitude: 52.0, longitude: 4.0), Coordinates(latitude: 52.009, longitude: 4.0),
        Coordinates(latitude: 52.009, longitude: 4.0146), Coordinates(latitude: 52.0, longitude: 4.0146),
        Coordinates(latitude: 52.0, longitude: 4.0)
    ]
    private let farAway = Coordinates(latitude: 53, longitude: 5)

    // MARK: - Showing the route

    func test_request_showsTheLineWithItsTypeAndNoWaypoints() async {
        let viewModel = makeRepeatViewModel()

        await request(loop, type: .cycling)
        await waitUntil { viewModel.isRepeatedRoute }

        XCTAssertEqual(viewModel.startPoint, loop.first)
        XCTAssertEqual(viewModel.selectedActivityType, .cycling)
        XCTAssertEqual(viewModel.routeSummary?.activityType, .cycling)
        XCTAssertEqual(viewModel.repeatRouteNotice, .locating)
        XCTAssertFalse(viewModel.canStartRoute)
        XCTAssertNil(requests.pending.value, "The request was not taken")
    }

    func test_request_replacesAnUnfinishedPlan_andItsRunningGeneration() async {
        let directions = FakeDirectionsRepository(route: RouteFixtures.route)
        directions.holdRequests()
        let viewModel = makeRepeatViewModel(directions: directions)
        await waitUntil { viewModel.startPoint != nil }
        viewModel.onActivityTypeSelected(.running)
        tapWaypoints(3, on: viewModel)
        viewModel.onGenerateRouteClicked()
        await waitUntil { directions.requests.count == 1 }

        await request(openLine)
        await waitUntil { viewModel.isRepeatedRoute }
        directions.releaseAll()
        await waitUntil { directions.completedRequestCount == 1 }

        XCTAssertFalse(viewModel.isLoading)
        XCTAssertTrue(viewModel.isRepeatedRoute)
        XCTAssertEqual(viewModel.generatedRoute?.points.first?.coordinates, openLine.first)
    }

    func test_request_waitingAtCreation_winsOverTheStoredPlan() async {
        let store = FakeRouteDraftStore(stored: StoredRouteDraft(
            startPoint: RouteFixtures.startPoint,
            waypoints: [RoutePoint(coordinates: RouteFixtures.waypoint(0), order: 0)],
            generatedRoute: nil,
            activityType: .walking
        ))
        store.holdLoad()
        await request(openLine)
        let viewModel = makeRepeatViewModel(store: store)
        await waitUntil { viewModel.isRepeatedRoute && store.loadCount == 1 }

        store.releaseLoad()
        await waitUntil { store.storedDraft?.isRepeatedRoute == true }

        XCTAssertTrue(viewModel.isRepeatedRoute)
        XCTAssertEqual(viewModel.selectedActivityType, .running)
    }

    func test_storedRepeatedRoute_comesBack() async {
        let store = FakeRouteDraftStore()
        let first = makeRepeatViewModel(store: store)
        await request(openLine)
        await waitUntil { store.storedDraft != nil && first.isRepeatedRoute }

        let second = makeRepeatViewModel(store: store)
        await waitUntil { second.isRepeatedRoute }

        XCTAssertEqual(second.startPoint, openLine.first)
        XCTAssertEqual(second.generatedRoute, first.generatedRoute)
        XCTAssertNotNil(second.shownRepeatedRoute)
    }

    func test_sameRouteRequestedAgain_isShownAsANewOne() async {
        let viewModel = makeRepeatViewModel()
        await request(openLine)
        await waitUntil { viewModel.isRepeatedRoute }
        let shown = viewModel.shownRepeatedRoute

        await request(openLine)
        await waitUntil { viewModel.shownRepeatedRoute != shown }

        XCTAssertTrue(viewModel.isRepeatedRoute)
    }

    // MARK: - Type, map and Reset

    func test_typeChange_keepsLineAndDistance_updatesTheTime_withNoDirectionsRequest() async {
        let directions = FakeDirectionsRepository(route: RouteFixtures.route)
        let viewModel = makeRepeatViewModel(directions: directions)
        await request(openLine)
        await waitUntil { viewModel.isRepeatedRoute }
        let before = viewModel.routeSummary

        viewModel.onActivityTypeSelected(.walking)

        XCTAssertEqual(viewModel.routeSummary?.distanceMeters, before?.distanceMeters)
        XCTAssertNotEqual(viewModel.routeSummary?.estimatedMinutes, before?.estimatedMinutes)
        XCTAssertFalse(viewModel.isLoading)
        XCTAssertTrue(directions.requests.isEmpty)
    }

    func test_mapTap_doesNothing() async {
        let viewModel = makeRepeatViewModel()
        await request(openLine)
        await waitUntil { viewModel.isRepeatedRoute }

        viewModel.onMapTapped(RouteFixtures.waypoint(0))

        XCTAssertTrue(viewModel.waypoints.isEmpty)
        XCTAssertTrue(viewModel.isRepeatedRoute)
    }

    func test_reset_removesTheLine_keepsTheType_andLoadsTheCurrentLocation() async {
        let viewModel = makeRepeatViewModel(fixes: [openLine[0]])
        await request(openLine, type: .cycling)
        await waitUntil { viewModel.isRepeatedRoute }
        await viewModel.observeRepeatPosition()

        viewModel.onResetClicked()
        await waitUntil { viewModel.startPoint == RouteFixtures.startPoint }

        XCTAssertNil(viewModel.shownRepeatedRoute)
        XCTAssertEqual(viewModel.startPointOnMap, RouteFixtures.startPoint)
        XCTAssertEqual(viewModel.selectedActivityType, .cycling)
        XCTAssertTrue(viewModel.showsStartWithoutRoute)
    }

    // MARK: - Position and Start

    func test_near_enablesStart_withThePinAtTheUsersLocation() async {
        let viewModel = await viewModelShowing(openLine, fixes: [openLine[0]])

        XCTAssertTrue(viewModel.canStartRoute)
        XCTAssertNil(viewModel.repeatRouteNotice)
        XCTAssertEqual(viewModel.startPointOnMap, openLine[0])
    }

    func test_tooFar_disablesStart_withTheWarning() async {
        let viewModel = await viewModelShowing(openLine, fixes: [farAway])

        XCTAssertFalse(viewModel.canStartRoute)
        XCTAssertEqual(viewModel.repeatRouteNotice, .tooFar)
        XCTAssertEqual(viewModel.startPointOnMap, farAway, "The pin is where the user is, not on the line")
    }

    func test_start_onAnOpenLine_tracksTheLineAsItIs_fromTheUsersLocation() async {
        let location = Coordinates(latitude: 52.005, longitude: 4.0)
        let viewModel = await viewModelShowing(openLine, fixes: [location])

        let event = await startEvent(of: viewModel)

        XCTAssertEqual(event?.startPoint, location)
        XCTAssertEqual(event?.points, viewModel.generatedRoute?.points.map(\.coordinates))
    }

    func test_start_onALoop_tracksItFromTheNearestPointAndBackToIt() async {
        let location = Coordinates(latitude: 52.009, longitude: 4.007)
        let viewModel = await viewModelShowing(loop, fixes: [location])

        let event = await startEvent(of: viewModel)

        XCTAssertEqual(event?.startPoint, location)
        XCTAssertEqual(event?.points.first, event?.points.last)
        XCTAssertEqual(event?.points.first?.longitude ?? 0, location.longitude, accuracy: 0.0001)
        XCTAssertEqual(event?.points.first?.latitude ?? 0, location.latitude, accuracy: 0.0001)
    }

    func test_start_doesNotNavigate_whenThePositionIsLostWhileTheProfileIsRead() async {
        let profiles = FakeUserProfileRepository(profile: UserProfile(weightKg: 70))
        var viewModel = makeRepeatViewModel(fixes: [openLine[0]], profiles: profiles)
        await request(openLine)
        await waitUntil { viewModel.isRepeatedRoute }
        await viewModel.observeRepeatPosition()
        await waitUntilOnlyReference(&viewModel)
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        let readCount = profiles.getUserProfileCallCount
        profiles.holdReads()

        viewModel.onStartTrackingClicked()
        await waitUntil { profiles.getUserProfileCallCount == readCount + 1 }
        viewModel.forgetRepeatPosition()
        profiles.releaseReads()
        await waitUntilOnlyReference(&viewModel)

        XCTAssertTrue(recorder.events.isEmpty, "Tracking opened from an old location: \(recorder.events)")
    }

    func test_cancelledObservation_forgetsThePosition() async {
        let viewModel = await viewModelShowing(openLine, fixes: [openLine[0]])
        XCTAssertTrue(viewModel.canStartRoute)

        let covered = Task { await viewModel.observeRepeatPosition() }
        covered.cancel()
        await covered.value

        XCTAssertFalse(viewModel.canStartRoute, "An old location enables Start")
        XCTAssertNil(viewModel.trackingStart)
        XCTAssertEqual(viewModel.repeatRouteNotice, .locating)
        XCTAssertNil(viewModel.startPointOnMap, "A pin at an old location")
    }

    // MARK: - Permission and disclosure

    func test_permissionOff_showsTheBannerOnly_andObservesAgainOnceItIsBack() async {
        let location = FakeLocationRepository(
            location: RouteFixtures.startPoint,
            updates: [LocationUpdateUnavailable(reason: RouteError.MissingLocationPermission())]
        )
        let viewModel = makeRepeatViewModel(location: location)
        await waitUntil { viewModel.startPoint != nil }
        await request(openLine)
        await waitUntil { viewModel.isRepeatedRoute }

        await viewModel.observeRepeatPosition()

        XCTAssertTrue(viewModel.isLocationPermissionOff)
        XCTAssertNil(viewModel.repeatRouteNotice)
        XCTAssertFalse(viewModel.canStartRoute)
        XCTAssertNil(viewModel.observedRepeatedRoute)
        XCTAssertNil(viewModel.startPointOnMap, "A pin while the location is unknown")

        viewModel.onAppBecameActive()
        await waitUntil { !viewModel.isLocationPermissionOff }
        XCTAssertNotNil(viewModel.observedRepeatedRoute)
        XCTAssertTrue(viewModel.isRepeatedRoute)
    }

    func test_disclosureNotAccepted_readsNoLocation() async {
        let location = FakeLocationRepository(location: RouteFixtures.startPoint, updates: [fix(openLine[0])])
        let viewModel = makeRepeatViewModel(
            location: location, disclosure: FakeLocationDisclosureConsent(isAccepted: false)
        )
        await request(openLine)
        await waitUntil { viewModel.isRepeatedRoute }

        await viewModel.observeRepeatPosition()

        XCTAssertEqual(location.observeCallCount, 0)
        XCTAssertNil(viewModel.observedRepeatedRoute)
        XCTAssertNil(viewModel.repeatRouteNotice)
        XCTAssertFalse(viewModel.canStartRoute)

        viewModel.onDisclosureAccepted()
        XCTAssertNotNil(viewModel.observedRepeatedRoute)
    }

    func test_generatedRoute_isNotARepeatedOne() async {
        let viewModel = await makeViewModelWithGeneratedRoute()

        XCTAssertFalse(viewModel.isRepeatedRoute)
        XCTAssertNil(viewModel.observedRepeatedRoute)
        XCTAssertTrue(viewModel.canStartRoute)
        XCTAssertEqual(viewModel.trackingStart?.startPoint, RouteFixtures.startPoint)
    }

    // MARK: - Helpers

    private func makeRepeatViewModel(
        fixes: [Coordinates] = [],
        location: FakeLocationRepository? = nil,
        directions: FakeDirectionsRepository = FakeDirectionsRepository(route: RouteFixtures.route),
        profiles: FakeUserProfileRepository = FakeUserProfileRepository(profile: UserProfile(weightKg: 70)),
        store: FakeRouteDraftStore = FakeRouteDraftStore(),
        disclosure: LocationDisclosureConsent = FakeLocationDisclosureConsent(isAccepted: true)
    ) -> RouteViewModel {
        makeViewModel(
            locationRepository: location
                ?? FakeLocationRepository(location: RouteFixtures.startPoint, updates: fixes.map(fix)),
            directionsRepository: directions,
            userProfileRepository: profiles,
            routeDraftKeeper: makeRouteDraftKeeper(store: store),
            locationDisclosure: disclosure,
            repeatRequests: requests
        )
    }

    /// The route shown and its position observed until the fake's fixes end.
    private func viewModelShowing(_ line: [Coordinates], fixes: [Coordinates]) async -> RouteViewModel {
        let viewModel = makeRepeatViewModel(fixes: fixes)
        await request(line)
        await waitUntil { viewModel.isRepeatedRoute }
        await viewModel.observeRepeatPosition()
        return viewModel
    }

    private func fix(_ coordinates: Coordinates) -> any LocationUpdate {
        LocationUpdateSuccess(coordinates: coordinates, speedMetersPerSecond: nil, accuracyMeters: nil)
    }

    /// As Detail asks for it, through the real use case.
    private func request(_ line: [Coordinates], type: ActivityType = .running) async {
        let useCase = RepeatRouteUseCase(
            requests: requests, defaultDispatcher: SwiftTestScope().dispatcher
        )
        let activity = ActivityRecord(
            id: 1, activityType: type, startedAtEpochMillis: 0, endedAtEpochMillis: 60_000,
            distanceMeters: 1, durationMillis: 60_000, averageSpeedMetersPerSecond: nil, calories: nil,
            plannedRoutePoints: line, actualPath: [], snapshotFilePath: nil, actualPathSegmentStarts: []
        )
        do {
            let isRequested = try await useCase.invoke(activity: activity).boolValue
            XCTAssertTrue(isRequested, "The activity cannot be repeated")
        } catch {
            XCTFail("RepeatRouteUseCase failed: \(error)")
        }
    }

    private func startEvent(
        of viewModel: RouteViewModel
    ) async -> (startPoint: Coordinates, points: [Coordinates])? {
        let recorder = EventRecorder(viewModel.makeEventsStream())
        defer { recorder.stop() }
        viewModel.onStartTrackingClicked()
        await waitUntil { !recorder.events.isEmpty }
        guard case .navigateToTracking(let startPoint, let points, _) = recorder.events.first else { return nil }
        return (startPoint, points)
    }
}
