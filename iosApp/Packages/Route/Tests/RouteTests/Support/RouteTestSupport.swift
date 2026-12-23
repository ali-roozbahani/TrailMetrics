//
//  RouteTestSupport.swift
//  RouteTests
//
//  Builders shared by the RouteViewModel test classes.
//

import Route
import SharedKit
import TestSupport

/// The scope of the route draft writes of the tests that do not look at the draft. Never cancelled: each
/// saver's collector only waits for its own requests, and the test process ends after the tests.
let unobservedDraftScope = SwiftTestScope()

/// The real keeper and saver over `store`, writing in `scope`.
func makeRouteDraftKeeper(
    store: FakeRouteDraftStore = FakeRouteDraftStore(),
    logger: FakeLogger = FakeLogger(),
    scope: SwiftTestScope = unobservedDraftScope
) -> RouteDraftKeeper {
    RouteDraftKeeper(saver: RouteDraftSaver(store: store, logger: logger, scope: scope))
}

/// The real position use case over `locationRepository`, and `requests` as the app's one holder.
func makeRepeatRouteSource(
    requests: RepeatRouteRequests = RepeatRouteRequests(),
    locationRepository: FakeLocationRepository
) -> RepeatRouteSource {
    RepeatRouteSource(
        requests: requests,
        observePosition: ObserveRepeatPositionUseCase(
            locationRepository: locationRepository,
            logger: FakeLogger(),
            defaultDispatcher: SwiftTestScope().dispatcher
        )
    )
}

/// The real use case over a fake history, in UTC; without activities there is no streak.
func makeObserveStreakUseCase(
    repository: FakeActivityHistoryRepository = FakeActivityHistoryRepository(emissions: [[]]),
    clock: FakeClock = FakeClock(nowMillis: 0)
) -> ObserveStreakUseCase {
    ObserveStreakUseCase(
        observeActivitiesUseCase: ObserveActivitiesUseCase(activityHistoryRepository: repository),
        clock: clock,
        timeZone: FakeLocalTimeZone()
    )
}

@MainActor
func makeViewModel(
    locationRepository: FakeLocationRepository = FakeLocationRepository(location: RouteFixtures.startPoint),
    directionsRepository: FakeDirectionsRepository = FakeDirectionsRepository(route: RouteFixtures.route),
    userProfileRepository: FakeUserProfileRepository = FakeUserProfileRepository(),
    themeModeRepository: FakeThemeModeRepository = FakeThemeModeRepository(),
    observeStreakUseCase: ObserveStreakUseCase = makeObserveStreakUseCase(),
    routeDraftKeeper: RouteDraftKeeper = makeRouteDraftKeeper(),
    locationDisclosure: LocationDisclosureConsent = FakeLocationDisclosureConsent(isAccepted: true),
    repeatRequests: RepeatRouteRequests = RepeatRouteRequests()
) -> RouteViewModel {
    RouteViewModel(
        getCurrentLocationUseCase: GetCurrentLocationUseCase(locationRepository: locationRepository),
        generateClosedRouteUseCase: GenerateClosedRouteUseCase(directionsRepository: directionsRepository),
        userProfileRepository: userProfileRepository,
        themeModeRepository: themeModeRepository,
        observeStreakUseCase: observeStreakUseCase,
        routeDraftKeeper: routeDraftKeeper,
        locationDisclosure: locationDisclosure,
        repeatRoute: makeRepeatRouteSource(requests: repeatRequests, locationRepository: locationRepository)
    )
}

/// A ViewModel with its start point loaded, `activityType` chosen, three waypoints tapped and a generated route.
@MainActor
func makeViewModelWithGeneratedRoute(
    locationRepository: FakeLocationRepository = FakeLocationRepository(location: RouteFixtures.startPoint),
    userProfileRepository: FakeUserProfileRepository = FakeUserProfileRepository(),
    activityType: ActivityType = .running
) async -> RouteViewModel {
    let viewModel = makeViewModel(
        locationRepository: locationRepository,
        userProfileRepository: userProfileRepository
    )
    await waitUntil { viewModel.startPoint != nil }
    // A route needs a chosen type: it decides the directions call's travel mode.
    viewModel.onActivityTypeSelected(activityType)
    tapWaypoints(3, on: viewModel)
    viewModel.onGenerateRouteClicked()
    await waitUntil { viewModel.generatedRoute != nil }
    return viewModel
}

@MainActor
func tapWaypoints(_ count: Int, on viewModel: RouteViewModel) {
    for index in 0..<count {
        viewModel.onMapTapped(RouteFixtures.waypoint(index))
    }
}

extension RouteUiEvent {
    var shownError: (any RouteUiError)? {
        guard case .showError(let error) = self else { return nil }
        return error
    }
}
