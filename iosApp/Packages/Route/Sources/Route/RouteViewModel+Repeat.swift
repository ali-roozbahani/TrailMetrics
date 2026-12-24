//
//  RouteViewModel+Repeat.swift
//  Route
//
//  A repeated route on the Route screen (design/repeat-route/spec.md): an activity's line in place of a plan, shown
//  until Reset or another route.
//

import SharedKit

/// Where the repeated route comes from (Detail) and how far the user is from it.
public struct RepeatRouteSource {
    let requests: RepeatRouteRequests
    let observePosition: ObserveRepeatPositionUseCase

    public init(
        requests: RepeatRouteRequests = KoinHelper().repeatRouteRequests,
        observePosition: ObserveRepeatPositionUseCase = KoinHelper().observeRepeatPositionUseCase
    ) {
        self.requests = requests
        self.observePosition = observePosition
    }
}

/// Why Start is disabled for a repeated route, as the panel says it above Reset and Start.
public enum RepeatRouteNotice: Equatable {
    /// design/repeat-route/spec.md#repeat.locating
    case locating
    /// design/repeat-route/spec.md#repeat.too-far
    case tooFar
}

/// What the ViewModel keeps of a repeated route beside the plan; only this file writes it.
struct RepeatedRouteState {
    fileprivate(set) var position: RepeatPosition = RepeatPositionLocating.shared
    /// How many repeated routes were shown.
    fileprivate(set) var shownCount = 0
    /// Counts the position's observations: only the newest one may write `position`.
    fileprivate(set) var observation = 0
}

extension RouteViewModel {
    /// A route without waypoints, the same rule as `StoredRouteDraft.isRepeatedRoute`, also while no type is chosen.
    public var isRepeatedRoute: Bool { generatedRoute != nil && waypoints.isEmpty }

    /// Changes with every repeated route shown, an equal one too: the camera fits each of them once. Nil for no
    /// repeated route.
    public var shownRepeatedRoute: Int? { isRepeatedRoute ? repeatState.shownCount : nil }

    /// Not nil while `observeRepeatPosition()` has something to observe; another value asks for a new observation.
    /// Nothing reads the location before the disclosure is accepted, or while the permission is off.
    public var observedRepeatedRoute: Int? {
        locationDisclosure.isAccepted && !isLocationPermissionOff ? shownRepeatedRoute : nil
    }

    /// Nil when Start is enabled, and while the permission banner or the planning-off message says why it is not.
    public var repeatRouteNotice: RepeatRouteNotice? {
        guard observedRepeatedRoute != nil else { return nil }
        switch onEnum(of: repeatState.position) {
        case .locating: return .locating
        case .tooFar: return .tooFar
        case .near, .permissionOff: return nil
        }
    }

    /// Start of the routed panel: a repeated route needs the user near it, a generated one starts where it was planned.
    public var canStartRoute: Bool { !isRepeatedRoute || locationNearRepeatedRoute != nil }

    /// Where the user is, near the repeated route or not; nil until that is known.
    var currentLocationOfRepeatedRoute: Coordinates? {
        guard observedRepeatedRoute != nil else { return nil }
        switch onEnum(of: repeatState.position) {
        case .near(let near): return near.location
        case .tooFar(let tooFar): return tooFar.location
        case .locating, .permissionOff: return nil
        }
    }

    private var locationNearRepeatedRoute: Coordinates? {
        guard observedRepeatedRoute != nil, case .near(let near) = onEnum(of: repeatState.position) else { return nil }
        return near.location
    }

    /// What Start hands over to Tracking; nil when it does not navigate, as when the position near a repeated route was
    /// lost meanwhile. A repeated route is tracked from where the user is, not from the line's first point.
    var trackingStart: (startPoint: Coordinates, plannedRoutePoints: [Coordinates])? {
        guard let plannedRoutePoints = plannedRoutePointsToTrack else { return nil }
        if isRepeatedRoute {
            guard let location = locationNearRepeatedRoute else { return nil }
            return (location, repeatedLineToTrack(line: plannedRoutePoints, location: location))
        }
        return startPoint.map { ($0, plannedRoutePoints) }
    }

    /// Takes over what "Repeat route" asks for, for as long as the ViewModel lives.
    static func followRepeatRequests(
        _ requests: RepeatRouteRequests, for viewModel: RouteViewModel
    ) -> Task<Void, Never> {
        Task { [weak viewModel] in
            for await requested in requests.pending {
                if let requested { await viewModel?.showRepeatedRoute(requested) }
            }
        }
    }

    /// Replaces whatever is planned, without a question (owner decision of 2026-12-23).
    private func showRepeatedRoute(_ requested: RepeatedRoute) {
        guard repeatRoute.requests.take(route: requested) else { return }
        routeDraftKeeper.onUserChange()
        cancelGeneration()
        forgetRepeatPosition()
        repeatState.shownCount += 1
        waypoints = []
        generatedRoute = requested.route
        startPoint = requested.route.points.first?.coordinates
        selectedActivityType = requested.activityType
        savePlan()
    }

    /// Follows the user's position until the calling task is cancelled. Then it is unknown again, so that Start is
    /// never enabled by an old location.
    public func observeRepeatPosition() async {
        forgetRepeatPosition()
        guard observedRepeatedRoute != nil, let line = generatedRoute?.points.map(\.coordinates) else { return }
        let observation = repeatState.observation
        for await position in repeatRoute.observePosition.invoke(line: line) {
            await MainActor.run { apply(position, from: observation) }
        }
        if Task.isCancelled, observation == repeatState.observation { forgetRepeatPosition() }
    }

    private func apply(_ position: RepeatPosition, from observation: Int) {
        guard !Task.isCancelled, observation == repeatState.observation else { return }
        repeatState.position = position
        // The panel's banner, as for the plan's location; it also ends this observation (`observedRepeatedRoute`).
        if case .permissionOff = onEnum(of: position) { isLocationPermissionOff = true }
    }

    /// Also makes an observation that still runs stale: it writes nothing any more.
    func forgetRepeatPosition() {
        repeatState.observation += 1
        repeatState.position = RepeatPositionLocating.shared
    }
}
