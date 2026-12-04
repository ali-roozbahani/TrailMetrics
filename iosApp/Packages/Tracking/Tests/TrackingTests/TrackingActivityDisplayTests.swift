//
//  TrackingActivityDisplayTests.swift
//  TrackingTests
//
//  What the Live Activity shows of a state as text (`shownDistance`, `shownSpeed`, the widget's formatters until
//  2026-12-04, moved unchanged into the content state so the controller compares what the widget draws), and when
//  two states draw the same (`showsTheSame`).
//

@testable import Tracking
import XCTest

final class TrackingActivityDisplayTests: XCTestCase {

    private let anchor = Date(timeIntervalSinceReferenceDate: 1_000_000)

    private func state(
        meters: Double = 400,
        speed: Double? = 2,
        timerStart: Date? = nil,
        pausedAt: Date? = nil
    ) -> TrackingActivityAttributes.ContentState {
        .init(
            distanceMeters: meters,
            currentSpeedMetersPerSecond: speed,
            timerStart: timerStart ?? anchor,
            pausedAt: pausedAt
        )
    }

    func test_shownDistance_wholeMetresBelowAKilometre_kilometresWithTwoDecimalsFromOne() {
        XCTAssertEqual(state(meters: 0).shownDistance, "0 m")
        XCTAssertEqual(state(meters: 999.9).shownDistance, "999 m")
        XCTAssertEqual(state(meters: 1_000).shownDistance, "1.00 km")
        XCTAssertEqual(state(meters: 12_345).shownDistance, "12.35 km")
    }

    func test_shownSpeed_kilometresPerHourWithOneDecimal_orDashesWithNoSpeed() {
        XCTAssertEqual(state(speed: 2).shownSpeed, "7.2 km/h")
        XCTAssertEqual(state(speed: 0).shownSpeed, "0.0 km/h")
        XCTAssertEqual(state(speed: nil).shownSpeed, "-- km/h")
    }

    func test_showsTheSame_aTimerAnchorWithinTheTolerance_drawsTheSame() {
        let moved = anchor.addingTimeInterval(TrackingLiveActivityController.timerAnchorTolerance / 2)

        XCTAssertTrue(TrackingLiveActivityController.showsTheSame(state(timerStart: moved), state()))
    }

    func test_showsTheSame_aTimerAnchorBeyondTheTolerance_drawsDifferently() {
        let moved = anchor.addingTimeInterval(TrackingLiveActivityController.timerAnchorTolerance * 2)

        XCTAssertFalse(TrackingLiveActivityController.showsTheSame(state(timerStart: moved), state()))
    }

    func test_showsTheSame_heldAndRunningTimers_drawDifferently() {
        XCTAssertFalse(TrackingLiveActivityController.showsTheSame(state(pausedAt: anchor), state()))
        XCTAssertTrue(TrackingLiveActivityController.showsTheSame(state(pausedAt: anchor), state(pausedAt: anchor)))
    }
}
