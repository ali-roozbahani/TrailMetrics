//
//  HistoryRowSnapshotUITests.swift
//  TrailMetricsUITests
//

import XCTest

// Scenario HistoryWithSnapshot (owner decision of 2026-12-08): one seeded activity whose stored snapshot path is an
// absolute path in another app container, as a record saved before a reinstall keeps it, and the snapshot file under
// that name in the current Application Support directory. The History row shows the map snapshot: only the file name
// of the stored path is resolved, so the old container's path still shows its image (`IosSnapshotFileDeleter.resolve`,
// `HistoryViewModel.snapshotURL(for:)`). The image carries `history.activityRow.snapshot` only once it has loaded.
final class HistoryRowSnapshotUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func test_aStoredSnapshotPathOfAnOldContainer_showsTheRowsImage() {
        let app = XCUIApplication.launched(scenario: "HistoryWithSnapshot")

        let historyTab = app.tabBars.buttons["History"]
        XCTAssertTrue(historyTab.waitForExistence(timeout: 10), "History tab button not found")
        historyTab.tap()

        XCTAssertTrue(
            app.buttons["history.activityRow"].waitForExistence(timeout: 10),
            "Seeded activity row not found"
        )
        XCTAssertTrue(
            app.images["history.activityRow.snapshot"].waitForExistence(timeout: 10),
            "The row shows no snapshot image: the stored path did not resolve to the seeded file"
        )
    }
}
