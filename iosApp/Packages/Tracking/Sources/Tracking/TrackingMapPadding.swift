//
//  TrackingMapPadding.swift
//  Tracking
//
//  Which part of the map the card and the controls leave free, in portrait and in landscape.
//

import DesignSystem
import UIKit

/// The part of the map that nothing covers, as the map's padding (`GMSMapView.padding`): the SDK draws its logo inside
/// it and shows the location and a fitted path in its middle. `mapEdges` (top and bottom), `topMaxY` (the end of the
/// card and the Back row) and `controlsMinY` are measured in one coordinate space; zero until the screen is laid out.
func trackingMapPadding(mapEdges: ClosedRange<CGFloat>, topMaxY: CGFloat, controlsMinY: CGFloat) -> UIEdgeInsets {
    guard controlsMinY > mapEdges.lowerBound, controlsMinY <= mapEdges.upperBound else { return .zero }
    return UIEdgeInsets(
        top: max(0, min(topMaxY, controlsMinY) - mapEdges.lowerBound),
        left: 0,
        bottom: mapEdges.upperBound - controlsMinY + TrailSpacing.space2,
        right: 0
    )
}

/// The part of the screen's height above the location in 3D, from design/tracking/index.html: in its lower third.
private let tiltedLocationHeight: CGFloat = 0.68
/// Between the location in 3D and what covers the bottom of the map, where large text makes the controls tall.
private let tiltedLocationMargin: CGFloat = 40

/// `padding` for the 3D view: the camera shows its target in the middle of what the padding leaves free, so a larger
/// top puts the location into the lower third. The logo stays where it is.
func tiltedMapPadding(_ padding: UIEdgeInsets, mapHeight: CGFloat) -> UIEdgeInsets {
    guard padding != .zero else { return .zero }
    let freeMaxY = mapHeight - padding.bottom
    let locationY = min(mapHeight * tiltedLocationHeight, freeMaxY - tiltedLocationMargin)
    var tilted = padding
    tilted.top = max(padding.top, 2 * locationY - freeMaxY)
    return tilted
}

/// Whether `point`, where the map shows its camera's target, is in the middle of what `padding` leaves free.
func isCentre(_ point: CGPoint, ofMap mapSize: CGSize, padding: UIEdgeInsets) -> Bool {
    let free = CGRect(origin: .zero, size: mapSize).inset(by: padding)
    return abs(point.x - free.midX) < 1 && abs(point.y - free.midY) < 1
}

/// The margin around a path fitted into the part of the map inside `padding`: 64, less where large text leaves little.
func trackingFitMargin(mapSize: CGSize, padding: UIEdgeInsets) -> CGFloat {
    let free = min(mapSize.width - padding.left - padding.right, mapSize.height - padding.top - padding.bottom)
    return max(0, min(64, free / 4))
}

/// The insets of a whole path from the edges of `padding`: the margin, and at the bottom also what of `coveredBottom`
/// the padding leaves out (in landscape the padding ends at the logo, beside the controls).
func trackingFitInsets(mapSize: CGSize, padding: UIEdgeInsets, coveredBottom: CGFloat) -> UIEdgeInsets {
    var free = padding
    free.bottom = max(padding.bottom, coveredBottom)
    let margin = trackingFitMargin(mapSize: mapSize, padding: free)
    return UIEdgeInsets(top: margin, left: margin, bottom: margin + free.bottom - padding.bottom, right: margin)
}

/// The height of what `bottomArea` (the controls or the finish card) covers of the map, with the gap above it.
func coveredMapBottom(map: CGRect, bottomArea: CGRect) -> CGFloat {
    guard bottomArea.minY > map.minY, bottomArea.maxY <= map.maxY else { return 0 }
    return map.maxY - bottomArea.minY + TrailSpacing.space2
}

/// `trackingMapPadding` for landscape. The controls cover the map's right only, so the logo stays in the bottom left
/// corner and the location in the middle of the screen's width. Only what comes near the location there (the finish
/// card, tall controls on a small phone) ends the map above it, and the logo with it.
func landscapeMapPadding(map: CGRect, topMaxY: CGFloat, bottomArea: CGRect, safeArea: CGFloat) -> UIEdgeInsets {
    let covered = coveredMapBottom(map: map, bottomArea: bottomArea)
    guard covered > 0 else { return .zero }
    var bottom = TrackingLandscape.edgeMargin
    let top = max(0, topMaxY - map.minY)
    let locationY = map.minY + (top + map.height - bottom) / 2
    let isInTheMiddle = bottomArea.minX < map.midX + tiltedLocationMargin
        && bottomArea.maxX > map.midX - tiltedLocationMargin
    if isInTheMiddle && bottomArea.minY < locationY + tiltedLocationMargin { bottom = covered }
    let logoMaxY = map.height - bottom
    let side = TrackingLandscape.sideMargin(
        from: logoMaxY - logoHeight, to: logoMaxY, screenHeight: map.height, safeArea: safeArea
    )
    return UIEdgeInsets(top: min(top, map.height - bottom), left: side, bottom: bottom, right: side)
}

/// About the height of the SDK's Google logo with its own margin.
private let logoHeight: CGFloat = 24
