//
//  MapViewModeModelTests.swift
//  TrackingTests
//

import SharedKit
import TestSupport
@testable import Tracking
import XCTest

@MainActor
final class MapViewModeModelTests: XCTestCase {

    func test_untilTheChoiceIsRead_itIs3D_andThenTheStoredOne() async {
        let (modes, gate) = AsyncStream.makeStream(of: MapViewMode?.self)
        let model = MapViewModeModel(modes: modes, store: { _ in })
        XCTAssertEqual(model.mode, .threeD)
        XCTAssertFalse(model.isRead)

        gate.yield(nil)
        gate.yield(.twoD)
        gate.finish()
        await model.observe()

        XCTAssertEqual(model.mode, .twoD)
        XCTAssertTrue(model.isRead)
        XCTAssertEqual(model.otherMode, .threeD)
    }

    func test_aChoiceReadBeforeTheScreenOpened_isThereAtOnce() {
        let model = MapViewModeModel(repository: FakeMapViewModeRepository(mode: .threeD))

        XCTAssertEqual(model.mode, .threeD)
        XCTAssertTrue(model.isRead)
    }

    func test_theChosenView_isShownAtOnce_andKeptForTheNextSession() async {
        let repository = FakeMapViewModeRepository()
        repository.holdWrites()
        let model = MapViewModeModel(repository: repository)

        model.onSwitchClicked { XCTFail("Nothing failed") }

        XCTAssertEqual(model.mode, .threeD)
        await waitUntil { repository.heldWriteCount == 1 }
        repository.releaseWrites()
        await model.writing?.value
        XCTAssertEqual(MapViewModeModel(repository: repository).mode, .threeD)
    }

    func test_twoQuickTaps_areStoredInTheirOrder() async {
        let repository = FakeMapViewModeRepository()
        let model = MapViewModeModel(repository: repository)

        model.onSwitchClicked { XCTFail("Nothing failed") }
        model.onSwitchClicked { XCTFail("Nothing failed") }
        await model.writing?.value

        XCTAssertEqual(repository.savedModes, [.threeD, .twoD])
        XCTAssertEqual(model.mode, .twoD)
    }

    func test_aChoiceThatCannotBeStored_isReported_andStaysForThisSession() async {
        let repository = FakeMapViewModeRepository()
        repository.setFailing(true)
        let model = MapViewModeModel(repository: repository)
        var failures = 0

        model.onSwitchClicked { failures += 1 }
        await model.writing?.value

        XCTAssertEqual(failures, 1)
        XCTAssertEqual(model.mode, .threeD)
        XCTAssertEqual(repository.savedModes, [])
    }

    func test_aChoiceMadeBeforeTheStoredOneIsRead_isNotReplacedByIt() async {
        let (modes, gate) = AsyncStream.makeStream(of: MapViewMode?.self)
        let model = MapViewModeModel(modes: modes, store: { _ in })

        model.onSwitchClicked {}
        gate.yield(.threeD)
        gate.finish()
        await model.observe()

        XCTAssertEqual(model.mode, .twoD)
    }
}
