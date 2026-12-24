//
//  RouteViewModel+Plan.swift
//  Route
//

import SharedKit

extension RouteViewModel {
    /// Why Generate is disabled while no type is chosen: with no waypoint or with enough of them; nil otherwise.
    public var activityTypeHint: ActivityTypeHint? {
        guard selectedActivityType == nil else { return nil }
        if waypoints.isEmpty { return .chooseToStart }
        return waypoints.count >= Self.minWaypoints ? .chooseFirst : nil
    }

    /// Counts the waypoints only, so it is also the step while a route is shown or generated.
    public var planningStep: RoutePlanningStep {
        if waypoints.isEmpty { return .empty }
        if waypoints.count < Self.minWaypoints { return .placing(pointCount: waypoints.count) }
        return .ready
    }

    /// A type is chosen and nothing is planned yet (design/route/spec.md#route.empty-type): the panel offers Start
    /// with no route (D4). The first waypoint takes it away.
    public var showsStartWithoutRoute: Bool {
        selectedActivityType != nil && waypoints.isEmpty && generatedRoute == nil
    }

    /// The pin on the map: the start point, or with a repeated route the current location, which moves with the user
    /// (design/repeat-route/spec.md, "Layout"). None while the permission is off, unless something was planned from the
    /// start point.
    public var startPointOnMap: Coordinates? {
        if isRepeatedRoute { return currentLocationOfRepeatedRoute }
        return isLocationPermissionOff && !isPlannedFromStart ? nil : startPoint
    }

    /// Start without a route needs the current location as its start point: shown but disabled until it is known, and
    /// while the permission is off (a restored plan's start point is an old location).
    public var canStartWithoutRoute: Bool {
        showsStartWithoutRoute && startPoint != nil && !isLocationPermissionOff
    }

    /// The routed panel's distance and estimated time (design/route/spec.md#route.routed): nil without a route or a
    /// type, and while a route is generated.
    public var routeSummary: RouteSummary? {
        guard let generatedRoute, let selectedActivityType, !isLoading else { return nil }
        return RouteSummary(
            distanceMeters: generatedRoute.distanceMeters,
            estimatedMinutes: Int(estimatedMinutes(
                distanceMeters: generatedRoute.distanceMeters,
                activityType: selectedActivityType
            )),
            activityType: selectedActivityType
        )
    }

    /// What Start hands over to Tracking: the route's points, or none while nothing is planned (D4); nil when Start
    /// does not navigate (waypoints without a route yet).
    var plannedRoutePointsToTrack: [Coordinates]? {
        if let generatedRoute, !generatedRoute.points.isEmpty {
            return generatedRoute.points.map(\.coordinates)
        }
        return waypoints.isEmpty && generatedRoute == nil ? [] : nil
    }

    /// The plan on screen as it is stored: not the profile, not `isLoading`; nil while no type is chosen.
    var plan: StoredRouteDraft? {
        guard let selectedActivityType else { return nil }
        return StoredRouteDraft(
            startPoint: startPoint,
            waypoints: waypoints,
            generatedRoute: generatedRoute,
            activityType: selectedActivityType
        )
    }

    /// An empty plan, which clears the stored one whatever its type (`RouteDraftStore.save`).
    var clearedPlan: StoredRouteDraft {
        // An empty draft's type is not read, so any type stands in for a missing one.
        StoredRouteDraft(
            startPoint: nil,
            waypoints: [],
            generatedRoute: nil,
            activityType: selectedActivityType ?? .running
        )
    }

    /// `StoredRouteDraft.isPlannedFromStart` of the plan on screen, also while no type is chosen.
    var isPlannedFromStart: Bool {
        // The rule stays in domain and does not read the type, so any type stands in for a missing one.
        StoredRouteDraft(
            startPoint: startPoint,
            waypoints: waypoints,
            generatedRoute: generatedRoute,
            activityType: selectedActivityType ?? .running
        ).isPlannedFromStart
    }
}
