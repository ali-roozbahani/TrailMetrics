//
//  MapSizeFactor.swift
//  Tracking
//

import CoreGraphics

/// The size of the arrow and the width of the lines on a map, as a multiple of those at the opening zoom of its view
/// (design/tracking/spec.md, "Behaviour"). In steps, each less than a point of the widest arrow: nothing is drawn again
/// for another zoom of the same step. Android has the same numbers in `MapViewOpening.kt`.
struct MapSizeFactor: Equatable {
    private static let stepsPerWhole: Float = 50
    static let one = MapSizeFactor(zoom: 0, openingZoom: 0)

    let step: Int

    init(zoom: Float, openingZoom: Float) {
        let factor = min(max(1 + 0.2 * (zoom - openingZoom), 0.6), 1.4)
        step = Int((factor * Self.stepsPerWhole).rounded())
    }

    var value: CGFloat { CGFloat(step) / CGFloat(Self.stepsPerWhole) }
}
