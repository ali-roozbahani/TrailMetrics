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
