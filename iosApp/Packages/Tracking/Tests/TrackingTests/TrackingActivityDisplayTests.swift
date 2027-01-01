//
//  TrackingActivityDisplayTests.swift
//  TrackingTests
//
//  What the Live Activity shows of a state as text (`shownDistance`, `shownSpeed`, in the content state so the
//  controller compares what the widget draws; DesignSystem's `MetricsFormat` since the locale-formatted-metrics
//  epic), and when two states draw the same (`showsTheSame`). Every case names its locale (D9): en_IE is metric with
//  today's texts, en_US shows miles.
//

@testable import Tracking
import XCTest

final class TrackingActivityDisplayTests: XCTestCase {

    private let anchor = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let irish = Locale(identifier: "en_IE")
    private let american = Locale(identifier: "en_US")

    private func state(
        meters: Double = 400,
        speed: Double? = 2,
        timerStart: Date? = nil,
        pausedAt: Date? = nil
    ) -> TrackingActivityAttributes.ContentState {
        .init(
            status: pausedAt == nil ? .recording : .paused,
            distanceMeters: meters,
            speedMetersPerSecond: speed,
            timerStart: timerStart ?? anchor,
            pausedAt: pausedAt
        )
    }

    func test_shownDistance_enIE_wholeMetresBelowAKilometre_kilometresWithTwoDecimalsFromOne() {
        XCTAssertEqual(state(meters: 0).shownDistance(locale: irish), "0 m")
        XCTAssertEqual(state(meters: 999.9).shownDistance(locale: irish), "999 m")
        XCTAssertEqual(state(meters: 1_000).shownDistance(locale: irish), "1.00 km")
        XCTAssertEqual(state(meters: 12_346).shownDistance(locale: irish), "12.35 km")
        // A tie of the second decimal rounds to the even neighbour (D4); `String(format:)` showed "12.35 km".
        XCTAssertEqual(state(meters: 12_345).shownDistance(locale: irish), "12.34 km")
    }

    func test_shownSpeed_enIE_kilometresPerHourWithOneDecimal_orDashesWithNoSpeed() {
        XCTAssertEqual(state(speed: 2).shownSpeed(locale: irish), "7.2 km/h")
        XCTAssertEqual(state(speed: 0).shownSpeed(locale: irish), "0.0 km/h")
        XCTAssertEqual(state(speed: nil).shownSpeed(locale: irish), "-- km/h")
    }

    func test_shownDistanceAndSpeed_enUS_milesAndMph() {
        XCTAssertEqual(state(meters: 0).shownDistance(locale: american), "0.00 mi")
        XCTAssertEqual(state(meters: 1_609.344).shownDistance(locale: american), "1.00 mi")
        XCTAssertEqual(state(speed: 2).shownSpeed(locale: american), "4.5 mph")
        XCTAssertEqual(state(speed: nil).shownSpeed(locale: american), "-- mph")
    }

    func test_showsTheSame_aTimerAnchorWithinTheTolerance_drawsTheSame() {
        let moved = anchor.addingTimeInterval(TrackingLiveActivityController.timerAnchorTolerance / 2)

        XCTAssertTrue(TrackingLiveActivityController.showsTheSame(state(timerStart: moved), state(), locale: irish))
    }

    func test_showsTheSame_aTimerAnchorBeyondTheTolerance_drawsDifferently() {
        let moved = anchor.addingTimeInterval(TrackingLiveActivityController.timerAnchorTolerance * 2)

        XCTAssertFalse(TrackingLiveActivityController.showsTheSame(state(timerStart: moved), state(), locale: irish))
    }

    func test_showsTheSame_heldAndRunningTimers_drawDifferently() {
        XCTAssertFalse(TrackingLiveActivityController.showsTheSame(state(pausedAt: anchor), state(), locale: irish))
        XCTAssertTrue(
            TrackingLiveActivityController.showsTheSame(state(pausedAt: anchor), state(pausedAt: anchor), locale: irish)
        )
    }
}
