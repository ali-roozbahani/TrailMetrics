//
//  MapSnapshotRequestHandler.swift
//  Tracking
//

import UIKit

/// The snapshot request of a save (Save or Finish) on the tracking map (`TrackingMapView`), in a type of its own so a
/// package test can drive it without a `GMSMapView` (owner decision of 2026-12-08): the preparation of the map and the
/// render are given with each request, the write and the discard of a file are closures. What it does with a request:
/// - a request id is handled once: SwiftUI calls `updateUIView` many times while the id is set;
/// - the render comes after the preparation, which waits for the map to draw the picture's camera; a request cancelled
///   or replaced by then renders nothing;
/// - `cancel()` (the map view went away) drops a result still being written, and its file is removed;
/// - a result whose request is no longer the current one (a newer request came) is dropped, and its file removed;
/// - a result of the current request first resets the request, then is delivered; the delivery ends
///   `TrackingViewModel.isTakingPicture`, which until then keeps a second tap on Save or Finish from asking again.
/// The snapshot is part of the saved History, and the write keeps #553's rule: a snapshot that cannot be excluded
/// from backup is removed and the activity is saved without one (`writeMapSnapshot`).
@MainActor
final class MapSnapshotRequestHandler {
    /// Writes the rendered image and returns the stored file's path, or nil when nothing was stored. Called off the
    /// main actor: it does file access.
    typealias Write = @Sendable (UIImage) async -> String?
    /// Removes the file of a result nobody receives. Called off the main actor: it does file access.
    typealias Discard = @Sendable (String?) async -> Void

    private let write: Write
    private let discard: Discard
    private(set) var handledRequestID: UUID?
    /// The work of the last request, until it has delivered or dropped its result.
    private(set) var task: Task<Void, Never>?

    init(
        write: @escaping Write = { image in writeToSnapshotDirectory(image) },
        discard: @escaping Discard = { path in discardSnapshotFile(atPath: path) }
    ) {
        self.write = write
        self.discard = discard
    }

    /// Handles `requestID` unless it is nil or already handled: waits for `prepare`, renders (`render` needs the main
    /// thread; nil when the map is gone), writes off the main actor, then calls `resetRequest` and `deliver` with the
    /// path, or drops the result as the type describes.
    func handle(
        requestID: UUID?,
        prepare: @escaping @MainActor () async -> Void,
        render: @escaping @MainActor () -> UIImage?,
        resetRequest: @escaping () -> Void,
        deliver: @escaping (String?) -> Void
    ) {
        guard let requestID, requestID != handledRequestID else { return }
        handledRequestID = requestID
        task?.cancel()
        let write = write
        let discard = discard
        task = Task {
            await prepare()
            guard !Task.isCancelled, handledRequestID == requestID else { return }
            let image = render()
            // Explicit hop: the encoding and the write must not run on the main actor.
            let path = await Task.detached { () -> String? in
                guard let image else { return nil }
                return await write(image)
            }.value
            guard !Task.isCancelled, handledRequestID == requestID else {
                // File access: off the main actor, like the write.
                await Task.detached { await discard(path) }.value
                return
            }
            resetRequest()
            deliver(path)
        }
    }

    /// The map view went away: a result still being written is dropped.
    func cancel() {
        task?.cancel()
    }
}

/// The production write: the image into `snapshotDirectory()`, or nil when there is none.
func writeToSnapshotDirectory(_ image: UIImage) -> String? {
    guard let directory = snapshotDirectory() else { return nil }
    return writeMapSnapshot(image, to: directory)
}
