//
//  TrackingMapLines.swift
//  Tracking
//

import DesignSystem
import GoogleMaps
import SharedKit

/// The lines on the map. Only what changed is touched: a line is updated in place, or removed when it is empty now,
/// instead of clearing the map and drawing everything again.
@MainActor
final class TrackingMapLines {
    private(set) var planned: GMSPolyline?
    private(set) var traveled: GMSPolyline?
    /// One line per drawn line of the recorded path, in order.
    private(set) var recorded: [GMSPolyline] = []
    /// Of the lines' width. The lines are touched only for another one.
    var factor = MapSizeFactor.one {
        didSet {
            guard factor != oldValue else { return }
            ([planned, traveled].compactMap { $0 } + recorded).forEach { $0.strokeWidth = width }
        }
    }

    private var width: CGFloat { TrailMapLine.width * factor.value }

    func apply(
        _ changes: TrackingMapChanges, of content: TrackingMapContent, colors: TrackingMapColors,
        on mapView: GMSMapView?
    ) {
        if changes.recolors { recolor(with: colors) }
        if changes.redrawsPlannedRoute {
            planned = draw(content.plannedRoute, with: planned, color: colors.plannedLine,
                           layer: TrackingMapLayer.plannedRoute, on: mapView)
        }
        if changes.redrawsTraveledSegment {
            traveled = draw(content.traveledSegment, with: traveled, color: colors.travelLine,
                            layer: TrackingMapLayer.traveledSegment, on: mapView)
        }
        if let removedFrom = changes.removesRecordedLinesFrom {
            recorded[removedFrom...].forEach { $0.map = nil }
            recorded.removeSubrange(removedFrom...)
        }
        for index in changes.redrawsRecordedLines {
            let shown = index < recorded.count ? recorded[index] : nil
            let line = draw(content.recordedLines[index].points, with: shown, color: colors.travelLine,
                            layer: TrackingMapLayer.recordedLine, on: mapView)
            if let line, shown == nil { recorded.append(line) }
        }
    }

    private func recolor(with colors: TrackingMapColors) {
        planned?.strokeColor = colors.plannedLine
        traveled?.strokeColor = colors.travelLine
        recorded.forEach { $0.strokeColor = colors.travelLine }
    }

    /// Nil, and `line` is off the map, when there are no points.
    private func draw(
        _ points: [Coordinates], with line: GMSPolyline?, color: UIColor, layer: Int32, on mapView: GMSMapView?
    ) -> GMSPolyline? {
        guard !points.isEmpty else {
            line?.map = nil
            return nil
        }
        let path = GMSMutablePath()
        points.forEach { path.add($0.locationCoordinate) }
        if let line {
            line.path = path
            return line
        }
        let new = GMSPolyline(path: path)
        new.strokeWidth = width
        new.strokeColor = color
        new.zIndex = layer
        new.map = mapView
        return new
    }
}
