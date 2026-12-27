//
//  MetricsFormatTests.swift
//  DesignSystemTests
//
//  The cases of Android's MetricTextsTest (epic locale-formatted-metrics, S1 and S2): every case of domain's
//  former MetricsFormatterTest (deleted with MetricsFormatter) in en_IE, with D4's change of the calories tie
//  (half to even) and D6's hours, then the imperial locales, a comma locale, the placeholders, the negative
//  zero, the non-finite values and the hours.
//  Each test names its locale (D9), so none depends on the simulator's.
//

import DesignSystem
import XCTest

final class MetricsFormatTests: XCTestCase {

    private let irish = MetricsFormat(locale: Locale(identifier: "en_IE"))
    private let american = MetricsFormat(locale: Locale(identifier: "en_US"))
    private let british = MetricsFormat(locale: Locale(identifier: "en_GB"))
    private let german = MetricsFormat(locale: Locale(identifier: "de_DE"))

    func test_enIE_isAMetricLocale() {
        XCTAssertEqual(Locale(identifier: "en_IE").measurementSystem, .metric)
    }

    func test_enIE_keepsTodaysMetricTexts() {
        // Distance below 1000 m truncates to whole metres.
        XCTAssertEqual(irish.distance(meters: 0), "0 m")
        XCTAssertEqual(irish.distance(meters: 42.7), "42 m")
        XCTAssertEqual(irish.distance(meters: 999.9), "999 m")
        // From 1000 m kilometres with two decimals, padded and rounded (the carry reaches the integer part).
        XCTAssertEqual(irish.distance(meters: 1_000), "1.00 km")
        XCTAssertEqual(irish.distance(meters: 1_500), "1.50 km")
        XCTAssertEqual(irish.distance(meters: 10_000), "10.00 km")
        XCTAssertEqual(irish.distance(meters: 1_050), "1.05 km")
        XCTAssertEqual(irish.distance(meters: 1_004), "1.00 km")
        XCTAssertEqual(irish.distance(meters: 1_999), "2.00 km")

        // Elapsed time below an hour: minutes and seconds padded to two, the milliseconds dropped.
        XCTAssertEqual(irish.elapsedTime(milliseconds: 0), "00:00")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 1_000), "00:01")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 59_000), "00:59")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 60_000), "01:00")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 61_000), "01:01")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 3_599_000), "59:59")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 999), "00:00")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 59_999), "00:59")

        // Speed in km/h with one decimal; a tie rounds to the even tenth; a negative value keeps its sign.
        XCTAssertEqual(irish.speed(metersPerSecond: nil), "-- km/h")
        XCTAssertEqual(irish.speed(metersPerSecond: 0), "0.0 km/h")
        XCTAssertEqual(irish.speed(metersPerSecond: 1), "3.6 km/h")
        XCTAssertEqual(irish.speed(metersPerSecond: 2.5), "9.0 km/h")
        XCTAssertEqual(irish.speed(metersPerSecond: 10), "36.0 km/h")
        XCTAssertEqual(irish.speed(metersPerSecond: 2.7666667), "10.0 km/h")
        XCTAssertEqual(irish.speed(metersPerSecond: 0.125), "0.4 km/h")   // 0.45 km/h
        XCTAssertEqual(irish.speed(metersPerSecond: 0.625), "2.2 km/h")   // 2.25 km/h
        XCTAssertEqual(irish.speed(metersPerSecond: -2.5), "-9.0 km/h")
        XCTAssertEqual(irish.speed(metersPerSecond: -0.125), "-0.4 km/h")
        XCTAssertEqual(irish.speed(metersPerSecond: -0.01), "0.0 km/h")

        // Calories in whole kcal; a tie now rounds to the even neighbour (D4): 122.5 -> 122, 123.5 -> 124.
        XCTAssertEqual(irish.calories(kilocalories: nil), "-- kcal")
        XCTAssertEqual(irish.calories(kilocalories: 0), "0 kcal")
        XCTAssertEqual(irish.calories(kilocalories: 0.4), "0 kcal")
        XCTAssertEqual(irish.calories(kilocalories: 123.4), "123 kcal")
        XCTAssertEqual(irish.calories(kilocalories: 123.6), "124 kcal")
        XCTAssertEqual(irish.calories(kilocalories: 122.5), "122 kcal")
        XCTAssertEqual(irish.calories(kilocalories: 123.5), "124 kcal")
    }

    func test_enUS_showsMilesAndMph() {
        assertMilesAndMph(american)
    }

    func test_enGB_showsMilesAndMph() {
        assertMilesAndMph(british)
    }

    func test_distanceRoundedUp_raisesToTheNextShownDecimal() {
        XCTAssertEqual(american.distanceRoundedUp(meters: 200), "0.13 mi")   // 0.1243 mi
        XCTAssertEqual(british.distanceRoundedUp(meters: 200), "0.13 mi")
        XCTAssertEqual(irish.distanceRoundedUp(meters: 200.2), "201 m")
        XCTAssertEqual(irish.distanceRoundedUp(meters: 999.5), "1.00 km")
        XCTAssertEqual(german.distanceRoundedUp(meters: 1_001), "1,01 km")
    }

    func test_distanceRoundedUp_keepsAnExactValue() {
        XCTAssertEqual(irish.distanceRoundedUp(meters: 200), "200 m")
        XCTAssertEqual(irish.distanceRoundedUp(meters: 1_500), "1.50 km")
        XCTAssertEqual(american.distanceRoundedUp(meters: 0), "0.00 mi")
        XCTAssertEqual(american.distanceRoundedUp(meters: 1_609.344), "1.00 mi")
        // 0.07 * 100 is 7.000000000000001 in floating point.
        XCTAssertEqual(american.distanceRoundedUp(meters: 0.07 * 1_609.344), "0.07 mi")
    }

    func test_distanceRoundedUp_writesTheLocalesDigits() {
        let egyptian = MetricsFormat(locale: Locale(identifier: "ar_EG"))
        XCTAssertEqual(egyptian.distanceRoundedUp(meters: 200), egyptian.distance(meters: 200))
        XCTAssertTrue(egyptian.distanceRoundedUp(meters: 200).contains("٢٠٠"))
        XCTAssertEqual(egyptian.distanceRoundedUp(meters: 1_001), egyptian.distance(meters: 1_010))
    }

    func test_distanceRoundedUp_showsZeroForANegativeRestOrANonFiniteValue() {
        XCTAssertEqual(irish.distanceRoundedUp(meters: -0.5), "0 m")
        XCTAssertEqual(american.distanceRoundedUp(meters: -1), "0.00 mi")
        XCTAssertEqual(irish.distanceRoundedUp(meters: .infinity), "0 m")
    }

    func test_deDE_writesACommaAndKilometres() {
        XCTAssertEqual(german.distance(meters: 999.9), "999 m")
        XCTAssertEqual(german.distance(meters: 1_500), "1,50 km")
        XCTAssertEqual(german.distance(meters: 1_234_567), "1.234,57 km")
        XCTAssertEqual(german.speed(metersPerSecond: 1), "3,6 km/h")
        XCTAssertEqual(german.calories(kilocalories: 123.4), "123 kcal")
        XCTAssertEqual(german.elapsedTime(milliseconds: 300_000), "05:00")
    }

    func test_placeholders_followTheUnitSystem() {
        XCTAssertEqual(irish.speed(metersPerSecond: nil), "-- km/h")
        XCTAssertEqual(german.speed(metersPerSecond: nil), "-- km/h")
        XCTAssertEqual(american.speed(metersPerSecond: nil), "-- mph")
        XCTAssertEqual(british.speed(metersPerSecond: nil), "-- mph")
        XCTAssertEqual(irish.calories(kilocalories: nil), "-- kcal")
        XCTAssertEqual(american.calories(kilocalories: nil), "-- kcal")
    }

    func test_noNegativeZero() {
        XCTAssertEqual(irish.distance(meters: -0.0), "0 m")
        XCTAssertEqual(irish.distance(meters: -0.5), "0 m")
        XCTAssertEqual(irish.speed(metersPerSecond: -0.01), "0.0 km/h")
        XCTAssertEqual(irish.speed(metersPerSecond: -0.0), "0.0 km/h")
        XCTAssertEqual(irish.calories(kilocalories: -0.4), "0 kcal")
        XCTAssertEqual(american.distance(meters: -1), "0.00 mi")
        XCTAssertEqual(american.speed(metersPerSecond: -0.01), "0.0 mph")
        XCTAssertEqual(german.speed(metersPerSecond: -0.01), "0,0 km/h")
    }

    func test_aNonFiniteValue_showsZeroDistanceOrThePlaceholder() {
        XCTAssertEqual(irish.distance(meters: .nan), "0 m")
        XCTAssertEqual(irish.distance(meters: .infinity), "0 m")
        XCTAssertEqual(irish.distance(meters: -.infinity), "0 m")
        XCTAssertEqual(american.distance(meters: .nan), "0.00 mi")
        XCTAssertEqual(irish.speed(metersPerSecond: .nan), "-- km/h")
        XCTAssertEqual(american.speed(metersPerSecond: .infinity), "-- mph")
        XCTAssertEqual(irish.calories(kilocalories: .nan), "-- kcal")
        XCTAssertEqual(irish.calories(kilocalories: -.infinity), "-- kcal")
    }

    func test_anHourAndMore_showsHours() {
        XCTAssertEqual(irish.elapsedTime(milliseconds: 3_599_999), "59:59")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 3_600_000), "1:00:00")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 6_005_000), "1:40:05")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 6_005_999), "1:40:05")
        XCTAssertEqual(irish.elapsedTime(milliseconds: 36_000_000), "10:00:00")
        XCTAssertEqual(american.elapsedTime(milliseconds: 6_005_000), "1:40:05")
    }

    private func assertMilesAndMph(_ format: MetricsFormat, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(format.distance(meters: 0), "0.00 mi", file: file, line: line)
        XCTAssertEqual(format.distance(meters: 80.4672), "0.05 mi", file: file, line: line)   // 0.05 mi
        XCTAssertEqual(format.distance(meters: 1_609.344), "1.00 mi", file: file, line: line)
        XCTAssertEqual(format.distance(meters: 10_000), "6.21 mi", file: file, line: line)
        XCTAssertEqual(format.speed(metersPerSecond: 0.44704), "1.0 mph", file: file, line: line)   // 1 mph
        XCTAssertEqual(format.speed(metersPerSecond: 2), "4.5 mph", file: file, line: line)   // 4.47 mph
        XCTAssertEqual(format.speed(metersPerSecond: nil), "-- mph", file: file, line: line)
        XCTAssertEqual(format.calories(kilocalories: 123.4), "123 kcal", file: file, line: line)
    }
}
