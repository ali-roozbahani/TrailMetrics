//
//  FakeTrackingMap.swift
//  TrackingTests
//

import GoogleMaps
@testable import Tracking
import UIKit

/// A map that has what the app gave it, and keeps what it was asked for.
@MainActor
final class FakeTrackingMap: TrackingMap {
    var camera: GMSCameraPosition
    /// A new padding frees a centre that hangs (`hangsCentre`), as in the SDK.
    var padding = UIEdgeInsets.zero
    var bounds = CGRect(x: 0, y: 0, width: 402, height: 874)
    var isUserInteractionEnabled = true
    var allowsScrollWhileZooming = true
    let minZoom: Float = 2
    let maxZoom: Float = 21
    /// The SDK's defect that `watchCentre` is for: the target is not in the middle of what the padding leaves free.
    var hangsCentre = false
    let markerMap: GMSMapView? = nil

    private(set) var shownAgain: [GMSCameraPosition] = []
    private(set) var fits: [GMSCoordinateBounds] = []
    private(set) var paddingsAppliedAgain = 0

    init(camera: GMSCameraPosition) {
        self.camera = camera
    }

    var shownCentre: CGPoint {
        let free = bounds.inset(by: padding)
        return CGPoint(x: free.midX, y: free.midY + (hangsCentre ? 40 : 0))
    }

    func showAgain(_ camera: GMSCameraPosition) {
        shownAgain.append(camera)
        self.camera = camera
    }

    func applyPaddingAgain() {
        paddingsAppliedAgain += 1
        hangsCentre = false
    }

    func fit(_ bounds: GMSCoordinateBounds, coveredBottom: CGFloat) {
        fits.append(bounds)
    }
}
