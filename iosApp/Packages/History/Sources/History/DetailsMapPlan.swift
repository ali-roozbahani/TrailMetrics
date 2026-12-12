//
//  DetailsMapPlan.swift
//  History
//
//  What the details map of a saved activity draws, decided without a map so a package test can check it.
//

import DesignSystem
import SharedKit
import SwiftUI

struct DetailsMapPlan: Equatable {
    /// The route the activity was started on, drawn gray under the recorded lines; empty without a plan.
    let plannedLine: [Coordinates]
    /// One line per segment of the recorded path (`domain`'s `actualPathSegmentsToDraw`): nothing between two
    /// segments, so a Pause leaves a gap, and a segment of fewer than two points draws nothing. An activity saved
    /// before segments were kept is one segment.
    let recordedLines: [[Coordinates]]
    /// The points the camera fits: the recorded path, or the plan when nothing was recorded.
    let boundsPoints: [Coordinates]

    init(activity: ActivityRecord) {
        plannedLine = activity.plannedRoutePoints
        recordedLines = activity.actualPathSegmentsToDraw
        boundsPoints = activity.actualPath.isEmpty ? activity.plannedRoutePoints : activity.actualPath
    }

    /// The start/finish marker: the first point of the bounds.
    var startPoint: Coordinates? { boundsPoints.first }
}

/// The colors of the map's objects, resolved for one theme: the Maps SDK draws a marker image and a line once, in the
/// color it is given, and does not resolve a dynamic color again.
struct DetailsMapColors: Equatable {
    let plannedLine: UIColor
    let recordedLine: UIColor
    let startPin: UIColor

    init(colorScheme: ColorScheme) {
        let traits = UITraitCollection(userInterfaceStyle: UIUserInterfaceStyle(colorScheme))
        plannedLine = TrailColorRole.outline.uiColor.resolvedColor(with: traits)
        recordedLine = TrailColorRole.primary.uiColor.resolvedColor(with: traits)
        startPin = TrailColorRole.primary.uiColor.resolvedColor(with: traits)
    }
}
