//
//  FinishSnapshotCamera.swift
//  Tracking
//
//  The camera of the picture saved at Finish: the whole recorded path, in the part of the picture that the History
//  card leaves free. The counterpart of Android's `FinishSnapshot.kt`.
//

import DesignSystem
import GoogleMaps
import SharedKit
import UIKit

enum FinishSnapshotCamera {
    /// Without a network the map's tiles may never come: then the picture is taken of what the map shows.
    static let drawLimit: Duration = .seconds(3)

    /// A short path is not shown closer than the live map shows it.
    private static let maxZoom: Float = 15
    /// The History list's margins, `TrailSpacing.space4` on each side.
    private static let cardSideMargins = 2 * TrailSpacing.space4
    /// The image's height on a card of 200 pt whose image has its centre at 38 % of the height and reaches the bottom
    /// (`HistoryCardLayout.imageFrame`).
    private static let cardImageHeight: CGFloat = 248
    /// Around the image's centre, 76 pt under the card's top: the chips end at about 40 pt, the values begin at about
    /// 122.
    private static let cardFreeHeight: CGFloat = 64
    /// Room for the position dot and the card's round corners.
    private static let pathSideMargins: CGFloat = 48

    /// The size of the part of the map's picture, around its centre, that the History card neither crops nor covers.
    static func freeBox(mapSize: CGSize) -> CGSize {
        guard mapSize.width > 0, mapSize.height > 0 else { return .zero }
        // The picture fills the card's width, or the height the card gives it when that needs more.
        let cardScale = max((mapSize.width - cardSideMargins) / mapSize.width, cardImageHeight / mapSize.height)
        return CGSize(
            // The shorter side: a picture taken in landscape is cut at its sides on a card in portrait.
            width: max(min(mapSize.width, mapSize.height) - pathSideMargins, 1),
            height: max(cardFreeHeight / cardScale, 1)
        )
    }

    /// Moves the camera so that all of `path` is in the free box. False when it did not move: there is no path or no
    /// size, or a Finish before this one moved it already.
    @MainActor
    static func show(_ path: [Coordinates], on mapView: GMSMapView) -> Bool {
        let mapSize = mapView.bounds.size
        let box = freeBox(mapSize: mapSize)
        guard !path.isEmpty, box != .zero else { return false }
        // The box is around the picture's centre; with the safe area as padding, the camera's centre is another one.
        mapView.paddingAdjustmentBehavior = .never
        var bounds = GMSCoordinateBounds()
        for point in path {
            bounds = bounds.includingCoordinate(
                CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            )
        }
        let vertical = (mapSize.height - box.height) / 2
        let horizontal = (mapSize.width - box.width) / 2
        let insets = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        guard let fitted = mapView.camera(for: bounds, insets: insets) else { return false }
        let camera = GMSCameraPosition(target: fitted.target, zoom: min(fitted.zoom, maxZoom))
        guard camera != mapView.camera else { return false }
        mapView.camera = camera
        return true
    }
}

/// One wait for the map to have drawn its new view: it ends when the map says so, at the limit, or when the waiting
/// task is cancelled.
@MainActor
final class MapDrawnWait {
    private var waiter: CheckedContinuation<Void, Never>?
    private var limit: Task<Void, Never>?
    /// The number of the last wait, so that a cancelled one does not end the next.
    private var current = 0

    func wait(atMost duration: Duration) async {
        end()
        current += 1
        let number = current
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume()
                    return
                }
                waiter = continuation
                limit = Task { [weak self] in
                    do {
                        try await Task.sleep(for: duration)
                    } catch {
                        return
                    }
                    self?.end(number)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.end(number) }
        }
    }

    func mapWasDrawn() {
        end()
    }

    private func end(_ number: Int) {
        if number == current { end() }
    }

    private func end() {
        limit?.cancel()
        limit = nil
        waiter?.resume()
        waiter = nil
    }
}
