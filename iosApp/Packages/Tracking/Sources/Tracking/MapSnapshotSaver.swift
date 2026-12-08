//
//  MapSnapshotSaver.swift
//  Tracking
//

import os
import UIKit

private let snapshotLogger = Logger(subsystem: "dev.roozbahani.trailmetrics.tracking", category: "MapSnapshotSaver")

/// iOS equivalent of Android's `saveSnapshotToFile`: `GMSMapView` has no
/// `map.snapshot(callback)` API like Android's `GoogleMap`, so this renders the map
/// view's current contents directly via `UIGraphicsImageRenderer`. `drawHierarchy` only
/// works on the main thread, so the render stays here and `writeMapSnapshot` does the rest.
@MainActor
func renderMapSnapshot(_ mapView: UIView) -> UIImage {
    let renderer = UIGraphicsImageRenderer(bounds: mapView.bounds)
    return renderer.image { _ in
        mapView.drawHierarchy(in: mapView.bounds, afterScreenUpdates: true)
    }
}

/// The directory the snapshot files live in (Kotlin's `IosSnapshotFileDeleter.resolve` resolves
/// stored paths against the same one).
func snapshotDirectory() -> URL? {
    guard let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
        snapshotLogger.error("No Application Support directory: the map snapshot is not saved")
        return nil
    }
    return directory
}

/// The widest snapshot that is stored, in pixels: Android's `SNAPSHOT_MAX_WIDTH` (`MapSnapshotSaver.kt`), so both
/// platforms store one size, which History and Details show (owner decision of 2026-12-07).
let snapshotMaxWidthPixels = 600

/// `image` as it is stored: scaled to `snapshotMaxWidthPixels` pixels wide at scale 1, its height in proportion and
/// rounded down (as Android's integer division); an image that is not wider is returned as it is. A full-screen render
/// is several times that width (the screen's points times its scale), so the stored file is several times smaller
/// (`tm-robustness` M5). Drawing into an image renderer is safe off the main thread, where `writeMapSnapshot` runs.
func scaledForStorage(_ image: UIImage) -> UIImage {
    let pixelWidth = Int(image.size.width * image.scale)
    guard pixelWidth > snapshotMaxWidthPixels else { return image }
    let pixelHeight = Int(image.size.height * image.scale)
    let size = CGSize(width: snapshotMaxWidthPixels, height: pixelHeight * snapshotMaxWidthPixels / pixelWidth)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
        image.draw(in: CGRect(origin: .zero, size: size))
    }
}

/// Scales `image` for storage (`scaledForStorage`), PNG-encodes it, writes it into `directory` and excludes the file
/// from backup (`excludeFromBackup`, a parameter so a test can make it fail). Returns the file path, or nil when the
/// encoding or the write fails, or when the file cannot be excluded from backup: that file is removed, because the
/// owner's decision of 2026-12-08 keeps the map of a recorded route out of backups. A nil path saves the activity
/// without a snapshot, as a failed write always has.
///
/// Isolation, as this module is compiled: the `Tracking` package sets no default actor isolation and no
/// upcoming feature (its compiler call has `-swift-version 5` and no `-default-isolation`), so this
/// synchronous function is nonisolated and runs on its caller's thread; called from the main actor, its
/// file write blocks the main actor. The caller hops off the main actor first (`MapSnapshotRequestHandler` calls it
/// from `Task.detached`).
func writeMapSnapshot(
    _ image: UIImage,
    to directory: URL,
    excludeFromBackup: (URL) throws -> Void = excludeFromBackup
) -> String? {
    guard let data = scaledForStorage(image).pngData() else { return nil }

    let fileName = "activity_\(Int(Date().timeIntervalSince1970 * 1000)).png"
    let fileURL = directory.appendingPathComponent(fileName)

    do {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL)
    } catch {
        return nil
    }
    do {
        try excludeFromBackup(fileURL)
    } catch {
        snapshotLogger.error("Map snapshot not kept: excluding it from backup failed: \(logName(of: error))")
        discardSnapshotFile(atPath: fileURL.path)
        return nil
    }
    return fileURL.path
}

/// Excludes a written snapshot from backup (owner decision of 2026-12-08, as Android's #535): the map of a recorded
/// route stays on this device. Set on each file as it is written, the one time it is saved (Apple: some file operations
/// reset the flag, so it is set each time a file is saved).
func excludeFromBackup(_ fileURL: URL) throws {
    var url = fileURL
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
}

/// Removes a snapshot file whose result nobody will receive. Best effort: a file that cannot be
/// removed is an orphaned image the user cannot act on, so the failure is logged. This is file
/// access: the caller must not run it on the main actor (`MapSnapshotRequestHandler` calls it from
/// `Task.detached`).
func discardSnapshotFile(atPath path: String?) {
    guard let path else { return }
    do {
        try FileManager.default.removeItem(atPath: path)
    } catch {
        snapshotLogger.error("Failed to remove discarded map snapshot: \(logName(of: error))")
    }
}
