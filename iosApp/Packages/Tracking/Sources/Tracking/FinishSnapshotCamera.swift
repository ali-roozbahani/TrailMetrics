//
//  FinishSnapshotCamera.swift
//  Tracking
//
//  Where the picture saved at Finish shows the recorded path: in the part that the History card leaves free. The
//  counterpart of Android's `FinishSnapshot.kt`; `TrackingMapView` moves the camera.
//

import DesignSystem
import SharedKit
import UIKit

enum FinishSnapshotCamera {
    /// Without a network the map's tiles may never come: then the picture is taken of what the map shows.
    static let drawLimit: Duration = .seconds(3)

    /// A short path is not shown closer than the live map shows it.
    static let maxZoom: Float = 15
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

    /// The picture's camera on a path that fits at `zoom` around `center`: flat and north up, whatever the map shows.
    static func position(center: Coordinates, zoom: Float) -> TrackingCameraPosition {
        TrackingCameraPosition(target: center, zoom: min(zoom, maxZoom), bearing: 0, viewingAngle: 0)
    }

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
