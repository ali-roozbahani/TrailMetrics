//
//  RoutePlanningStep.swift
//  Route
//

/// How far the plan is before a route exists, by waypoint count (`RouteViewModel.planningStep`). It does not depend
/// on the activity type (D8).
public enum RoutePlanningStep: Equatable {
    /// No waypoint: design/route/spec.md#route.empty-no-type and #route.empty-type.
    case empty
    /// Fewer waypoints than a route needs: design/route/spec.md#route.placing.
    case placing(pointCount: Int)
    /// Enough waypoints to generate a route: design/route/spec.md#route.ready and #route.ready-no-type.
    case ready
}
