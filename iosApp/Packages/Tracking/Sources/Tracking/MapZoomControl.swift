//
//  MapZoomControl.swift
//  Tracking
//

import SwiftUI

/// The way of the screen's Zoom in and Zoom out to the map, which alone knows the zoom it shows.
@MainActor
final class MapZoomControl {
    /// Set by the map that is on the screen.
    var onZoom: (_ levels: Float) -> Void = { _ in }

    func zoom(by levels: Float) { onZoom(levels) }
}
