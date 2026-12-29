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
    /// The route the activity was started on, drawn quietly under the recorded lines; empty without a plan.
    let plannedLine: [Coordinates]
    /// The recorded path as the live map drew it (`domain`'s `drawnLines`): on the planned route where it was near it,
    /// and nothing between two segments, so a Pause leaves a gap.
    let recordedLines: [[Coordinates]]
    /// The points the camera fits: the whole recorded path, then the whole plan.
    let boundsPoints: [Coordinates]
    /// The start/finish marker: the first recorded point, or the plan's when nothing was recorded.
    let startPoint: Coordinates?

    /// Goes through the whole path: make it once for an activity, not in a `body`.
    init(activity: ActivityRecord) {
        plannedLine = activity.plannedRoutePoints
        recordedLines = activity.drawnLines().map(\.points)
        boundsPoints = activity.actualPath + activity.plannedRoutePoints
        startPoint = boundsPoints.first
    }

    /// Whether the map draws a planned route, which is when the panel explains the two lines.
    var showsLegend: Bool { plannedLine.count > 1 }

    /// Whether there is an area to fit. One place alone, however often it was recorded, has none: fitting it would zoom
    /// in as far as the map goes.
    var fitsCamera: Bool { boundsPoints.contains { $0 != startPoint } }
}

/// The colors of the map's objects, resolved for one theme: the Maps SDK draws a marker image and a line once, in the
/// color it is given, and does not resolve a dynamic color again.
struct DetailsMapColors: Equatable {
    /// The quiet planned line, on the map and in the legend (design/history/index.html).
    static let plannedLineOpacity: CGFloat = 0.6

    let plannedLine: UIColor
    let recordedLine: UIColor
    let startPin: UIColor

    init(colorScheme: ColorScheme) {
        let traits = UITraitCollection(userInterfaceStyle: UIUserInterfaceStyle(colorScheme))
        plannedLine = TrailColorRole.onSurfaceVariant.uiColor.resolvedColor(with: traits)
            .withAlphaComponent(Self.plannedLineOpacity)
        recordedLine = TrailColorRole.primary.uiColor.resolvedColor(with: traits)
        startPin = TrailColorRole.primary.uiColor.resolvedColor(with: traits)
    }
}
