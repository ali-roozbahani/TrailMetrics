//
//  FinishSnapshotCameraTests.swift
//  TrackingTests
//
//  The picture saved at Finish: where the recorded path goes in it, checked against the History card's crop
//  (design/history/spec.md, "History card"), and the wait for the map to draw it.
//

@testable import Tracking
import XCTest

@MainActor
final class FinishSnapshotCameraTests: XCTestCase {
    /// Where the card of 200 pt shows the picture's free box: its top and bottom, and its sides from the card's edges.
    private func boxOnCard(mapSize: CGSize, cardWidth: CGFloat) -> CGRect {
        let box = FinishSnapshotCamera.freeBox(mapSize: mapSize)
        let scale = max(cardWidth / mapSize.width, 248 / mapSize.height)
        let size = CGSize(width: box.width * scale, height: box.height * scale)
        return CGRect(
            x: (cardWidth - size.width) / 2, y: 76 - size.height / 2, width: size.width, height: size.height
        )
    }

    private func assertFree(_ box: CGRect, cardWidth: CGFloat, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(box.minY, 40, "under the chips", line: line)
        XCTAssertLessThanOrEqual(box.maxY, 122, "above the values", line: line)
        XCTAssertGreaterThan(box.minX, 0, line: line)
        XCTAssertLessThan(box.maxX, cardWidth, line: line)
    }

    func test_theFreeBox_isClearOfTheCardsContent_onNarrowAndWidePhones() {
        for (width, height) in [(375.0, 667.0), (402, 874), (440, 956)] {
            let mapSize = CGSize(width: width, height: height)
            let cardWidth = mapSize.width - 32
            assertFree(boxOnCard(mapSize: mapSize, cardWidth: cardWidth), cardWidth: cardWidth)
        }
    }

    func test_aPictureTakenInLandscape_isClearOnACardInPortrait() {
        let box = boxOnCard(mapSize: CGSize(width: 874, height: 402), cardWidth: 370)

        assertFree(box, cardWidth: 370)
    }

    /// Whatever view the map shows (design/tracking/spec.md: the picture is the same for every way of saving).
    func test_thePicture_isFlatAndNorthUp_andNotCloserThanTheLiveMap() {
        let center = TrackingFixtures.startPoint

        XCTAssertEqual(
            FinishSnapshotCamera.position(center: center, zoom: 12.5),
            TrackingCameraPosition(target: center, zoom: 12.5, bearing: 0, viewingAngle: 0)
        )
        XCTAssertEqual(FinishSnapshotCamera.position(center: center, zoom: 19).zoom, FinishSnapshotCamera.maxZoom)
    }

    func test_aMapWithoutASize_hasNoFreeBox() {
        XCTAssertEqual(FinishSnapshotCamera.freeBox(mapSize: .zero), .zero)
    }

    func test_theWait_endsAtItsLimit_whenTheMapNeverDraws() async {
        let wait = MapDrawnWait()
        let ended = expectation(description: "the wait ended")

        Task {
            await wait.wait(atMost: .milliseconds(20))
            ended.fulfill()
        }

        await fulfillment(of: [ended], timeout: 2)
    }

    func test_aNewWait_endsTheOneBefore() async {
        let wait = MapDrawnWait()
        let first = expectation(description: "the first wait ended")
        Task {
            await wait.wait(atMost: .seconds(60))
            first.fulfill()
        }
        await Task.yield()

        let second = Task { await wait.wait(atMost: .seconds(60)) }

        await fulfillment(of: [first], timeout: 2)
        wait.mapWasDrawn()
        await second.value
    }
}
