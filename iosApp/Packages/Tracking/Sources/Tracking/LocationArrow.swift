//
//  LocationArrow.swift
//  Tracking
//
//  The arrow at the location, as design/tracking/index.html draws it: flat in 2D, solid-looking in 3D.
//

import UIKit

/// The arrow of the 2D view, pointing up (north, until the marker is turned). The location is at `flatArrowAnchor`.
func flatArrowImage(factor: MapSizeFactor, colors: TrackingMapColors) -> UIImage {
    arrowImage(canvas: flatArrowCanvas, anchor: flatArrowAnchor, pointsPerUnit: flatArrowUnit * factor.value) {
        let arrow = closedPath([
            CGPoint(x: 0, y: -22), CGPoint(x: 16, y: 17), CGPoint(x: 0, y: 9), CGPoint(x: -16, y: 17)
        ])
        arrow.lineWidth = 3.5
        colors.location.setFill()
        arrow.fill()
        colors.locationOutline.setStroke()
        arrow.stroke()
    }
}

/// The page's units, around the location. It draws this arrow at 0.68.
private let flatArrowCanvas = CGSize(width: 38, height: 46)
private let flatArrowOrigin = CGPoint(x: 19, y: 26)
private let flatArrowUnit: CGFloat = 0.68
let flatArrowAnchor = CGPoint(
    x: flatArrowOrigin.x / flatArrowCanvas.width, y: flatArrowOrigin.y / flatArrowCanvas.height
)

/// Draws in the units of `canvas` around the location, at the size and for the screen the image is shown with.
private func arrowImage(
    canvas: CGSize, anchor: CGPoint, pointsPerUnit: CGFloat, draw: () -> Void
) -> UIImage {
    // Whole points, as the renderer would make them itself: the location is at `anchor` of the size it gets.
    let size = CGSize(
        width: (canvas.width * pointsPerUnit).rounded(.up), height: (canvas.height * pointsPerUnit).rounded(.up)
    )
    return UIGraphicsImageRenderer(size: size).image { context in
        context.cgContext.translateBy(x: anchor.x * size.width, y: anchor.y * size.height)
        context.cgContext.scaleBy(x: pointsPerUnit, y: pointsPerUnit)
        draw()
    }
}

/// The corners of the 3D arrow's upper face on the screen, from the location: as the tilted map would show it, at the
/// size factor 1.
struct TiltedArrow: Equatable {
    private static let enlarged = 1.2

    let tip: CGPoint
    let right: CGPoint
    let notch: CGPoint
    let left: CGPoint

    /// `turn` is in degrees clockwise from the direction that is up on the map.
    init(turn: Double) {
        let radians = turn * .pi / 180
        func onScreen(_ east: Double, _ south: Double) -> CGPoint {
            let groundX = (east * cos(radians) - south * sin(radians)) * Self.enlarged
            let groundY = (east * sin(radians) + south * cos(radians)) * Self.enlarged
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
func tiltedArrowImage(turn: Double, factor: MapSizeFactor, colors: TrackingMapColors) -> UIImage {
    let arrow = TiltedArrow(turn: turn)
    return arrowImage(canvas: tiltedArrowSize, anchor: tiltedArrowAnchor, pointsPerUnit: factor.value) {
        func fill(_ points: [CGPoint], _ color: UIColor, lower offset: CGFloat = 0, isStroked: Bool = false) {
            let path = closedPath(points)
            path.apply(CGAffineTransform(translationX: 0, y: offset))
            color.setFill()
            path.fill()
            guard isStroked else { return }
            path.lineWidth = 2
            color.setStroke()
            path.stroke()
        }
        fill(arrow.outline, UIColor.black.withAlphaComponent(0.22), lower: tiltedArrowShadowOffset)
        for offset in stride(from: 4, through: 1, by: -1) {
            fill(arrow.outline, colors.locationWall, lower: CGFloat(offset), isStroked: true)
        }
        fill(arrow.outline, colors.location)
        fill([arrow.tip, arrow.notch, arrow.left], UIColor.white.withAlphaComponent(0.28))
        fill([arrow.tip, arrow.notch, arrow.right], UIColor.black.withAlphaComponent(0.16))
        let outline = closedPath(arrow.outline)
        outline.lineWidth = 2
        colors.locationOutline.setStroke()
        outline.stroke()
    }
}

private let tiltedArrowShadowOffset: CGFloat = 6
/// Large enough for the arrow, its walls and its shadow at every turn, so that the anchor is the same for all.
let tiltedArrowSize = CGSize(width: 64, height: 66)
let tiltedArrowOrigin = CGPoint(x: 32, y: 29)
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
