//
//  ActivityTypeHint.swift
//  Route
//

/// The panel's hint while no activity type is chosen (`RouteViewModel.activityTypeHint`).
public enum ActivityTypeHint: Equatable {
    /// No waypoint yet: design/route/spec.md#route.empty-no-type.
    case chooseToStart
    /// Enough waypoints to generate a route: design/route/spec.md#route.ready-no-type.
    case chooseFirst
}
