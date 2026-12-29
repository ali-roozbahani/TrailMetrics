//
//  LocationArrow.swift
//  Tracking
//
//  The arrow at the location, as design/tracking/index.html draws it: flat in 2D, solid-looking in 3D.
//

import UIKit

/// The arrow of the 2D view, pointing up (north, until the marker is turned). The location is at `flatArrowAnchor`.
func flatArrowImage(colors: TrackingMapColors) -> UIImage {
    UIGraphicsImageRenderer(size: flatArrowSize).image { context in
        context.cgContext.translateBy(x: flatArrowOrigin.x, y: flatArrowOrigin.y)
        let arrow = closedPath([
            CGPoint(x: 0, y: -22), CGPoint(x: 16, y: 17), CGPoint(x: 0, y: 9), CGPoint(x: -16, y: 17)
        ])
        arrow.lineWidth = 3
        colors.location.setFill()
        arrow.fill()
        colors.locationOutline.setStroke()
        arrow.stroke()
    }
}

private let flatArrowSize = CGSize(width: 38, height: 46)
private let flatArrowOrigin = CGPoint(x: 19, y: 26)
let flatArrowAnchor = CGPoint(x: flatArrowOrigin.x / flatArrowSize.width, y: flatArrowOrigin.y / flatArrowSize.height)

/// The corners of the 3D arrow's upper face on the screen, from the location: as the tilted map would show it.
struct TiltedArrow: Equatable {
    let tip: CGPoint
    let right: CGPoint
    let notch: CGPoint
    let left: CGPoint

    /// `turn` is in degrees clockwise from the direction that is up on the map.
    init(turn: Double) {
        let radians = turn * .pi / 180
        func onScreen(_ east: Double, _ south: Double) -> CGPoint {
            let groundX = (east * cos(radians) - south * sin(radians)) * 1.9
            let groundY = (east * sin(radians) + south * cos(radians)) * 1.9
            let nearness = 700 / (700 - groundY * sin(.pi / 3))
            return CGPoint(x: groundX * nearness, y: -380 + (380 + groundY * cos(.pi / 3)) * nearness)
        }
        tip = onScreen(0, -24)
        right = onScreen(17, 17)
        notch = onScreen(0, 9)
        left = onScreen(-17, 17)
    }

    var outline: [CGPoint] { [tip, right, notch, left] }
}

/// The arrow of the 3D view, turned by `turn` from up. Drawn as it looks on the tilted map instead of being tilted by
/// it, which would blur it. The location is at `tiltedArrowAnchor`.
func tiltedArrowImage(turn: Double, colors: TrackingMapColors) -> UIImage {
    let arrow = TiltedArrow(turn: turn)
    return UIGraphicsImageRenderer(size: tiltedArrowSize).image { context in
        func fill(_ points: [CGPoint], _ color: UIColor, lower offset: CGFloat = 0, isStroked: Bool = false) {
            let path = closedPath(points)
            path.apply(CGAffineTransform(translationX: tiltedArrowOrigin.x, y: tiltedArrowOrigin.y + offset))
            color.setFill()
            path.fill()
            guard isStroked else { return }
            path.lineWidth = 2
            color.setStroke()
            path.stroke()
        }
        fill(arrow.outline, UIColor.black.withAlphaComponent(0.22), lower: tiltedArrowShadowOffset)
        for offset in stride(from: 6, through: 1, by: -1) {
            fill(arrow.outline, colors.locationWall, lower: CGFloat(offset), isStroked: true)
        }
        fill(arrow.outline, colors.location)
        fill([arrow.tip, arrow.notch, arrow.left], UIColor.white.withAlphaComponent(0.28))
        fill([arrow.tip, arrow.notch, arrow.right], UIColor.black.withAlphaComponent(0.16))
        context.cgContext.translateBy(x: tiltedArrowOrigin.x, y: tiltedArrowOrigin.y)
        let outline = closedPath(arrow.outline)
        outline.lineWidth = 2
        colors.locationOutline.setStroke()
        outline.stroke()
    }
}

private let tiltedArrowShadowOffset: CGFloat = 10
/// Large enough for the arrow, its walls and its shadow at every turn, so that the anchor is the same for all.
let tiltedArrowSize = CGSize(width: 104, height: 108)
let tiltedArrowOrigin = CGPoint(x: 52, y: 48)
let tiltedArrowAnchor = CGPoint(
    x: tiltedArrowOrigin.x / tiltedArrowSize.width, y: tiltedArrowOrigin.y / tiltedArrowSize.height
)

private func closedPath(_ points: [CGPoint]) -> UIBezierPath {
    let path = UIBezierPath()
    for (index, point) in points.enumerated() {
        if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    path.close()
    path.lineJoinStyle = .round
    return path
}
