//
//  MapSnapshotWriterTests.swift
//  TrackingTests
//

@testable import Tracking
import UIKit
import XCTest

final class MapSnapshotWriterTests: XCTestCase {

    // XCTest makes a new instance per test method, so every test gets its own directory.
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private func image() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
    }

    func test_write_createsPngFileInDirectory() throws {
        let path = writeMapSnapshot(image(), to: directory)

        let writtenPath = try XCTUnwrap(path)
        let url = URL(fileURLWithPath: writtenPath)
        XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL, directory.standardizedFileURL)
        XCTAssertTrue(url.lastPathComponent.hasPrefix("activity_"))
        XCTAssertEqual(url.pathExtension, "png")
        XCTAssertNotNil(UIImage(contentsOfFile: writtenPath))
    }

    func test_write_excludesTheFileFromBackup() throws {
        let path = try XCTUnwrap(writeMapSnapshot(image(), to: directory))

        let values = try URL(fileURLWithPath: path).resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    /// A snapshot that cannot be excluded from backup is not kept: no path, and no file left in the directory.
    func test_write_exclusionFails_returnsNil_andRemovesTheFile() throws {
        struct ExclusionFailed: Error {}

        let path = writeMapSnapshot(image(), to: directory, excludeFromBackup: { _ in throw ExclusionFailed() })

        XCTAssertNil(path)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(files, [], "The snapshot that could not be excluded from backup was left behind")
    }

    func test_aNewFile_isIncludedInBackup_untilExcluded() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("plain.png")
        try Data([0]).write(to: fileURL)

        let values = try URL(fileURLWithPath: fileURL.path).resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, false)
    }

    /// An image `pixelWidth` x `pixelHeight` pixels, drawn at `scale`.
    private func image(pixelWidth: Int, pixelHeight: Int, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let size = CGSize(width: CGFloat(pixelWidth) / scale, height: CGFloat(pixelHeight) / scale)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    /// The pixel size of the PNG file written for `image`.
    private func storedPixelSize(of image: UIImage) throws -> CGSize {
        let path = try XCTUnwrap(writeMapSnapshot(image, to: directory))
        let stored = try XCTUnwrap(UIImage(contentsOfFile: path)?.cgImage)
        return CGSize(width: stored.width, height: stored.height)
    }

    func test_write_wideImage_isStoredAt600PixelsWideLikeAndroid() throws {
        let size = try storedPixelSize(of: image(pixelWidth: 1_200, pixelHeight: 900, scale: 1))

        XCTAssertEqual(size, CGSize(width: 600, height: 450))
    }

    func test_write_screenScaleRender_isStoredAt600PixelsWide() throws {
        // A 400-point map rendered at the screen's scale of 3 is 1,200 pixels wide.
        let size = try storedPixelSize(of: image(pixelWidth: 1_200, pixelHeight: 2_400, scale: 3))

        XCTAssertEqual(size, CGSize(width: 600, height: 1_200))
    }

    func test_write_heightInProportion_isRoundedDownLikeAndroid() throws {
        // 333 * 600 / 1000 = 199.8: Android's integer division stores 199.
        let size = try storedPixelSize(of: image(pixelWidth: 1_000, pixelHeight: 333, scale: 1))

        XCTAssertEqual(size, CGSize(width: 600, height: 199))
    }

    func test_write_imageNotWiderThan600Pixels_isStoredAsItIs() throws {
        let size = try storedPixelSize(of: image(pixelWidth: 500, pixelHeight: 300, scale: 1))

        XCTAssertEqual(size, CGSize(width: 500, height: 300))
    }

    func test_write_unwritableDirectory_returnsNil() throws {
        // A regular file where the directory should be: creating the directory fails.
        let blocker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: blocker)

        let path = writeMapSnapshot(image(), to: blocker.appendingPathComponent("sub"))

        XCTAssertNil(path)
        try FileManager.default.removeItem(at: blocker)
    }

    func test_discard_removesFile() throws {
        let written = writeMapSnapshot(image(), to: directory)
        let path = try XCTUnwrap(written)

        discardSnapshotFile(atPath: path)

        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    func test_discard_missingFile_doesNotCrashAndLeavesDirectoryAlone() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let missing = directory.appendingPathComponent("activity_missing.png").path

        discardSnapshotFile(atPath: missing)

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
    }

    func test_discard_nilPath_doesNothing() {
        discardSnapshotFile(atPath: nil)
    }
}
