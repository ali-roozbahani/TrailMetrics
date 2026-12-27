//
//  MetricsFormat.swift
//  DesignSystem
//
//  The one iOS formatter of the metrics the user reads (distance, speed, calories, elapsed time), for the app and the
//  Live Activity widget alike (epic locale-formatted-metrics, D3 to D7). Plain Swift values in, text out, for one
//  locale: the units follow the locale's measurement system, the numbers its separators and digits, and the
//  placeholders come from this package's catalog.
//

import Foundation

public struct MetricsFormat: Sendable {
    private let locale: Locale
    /// The US and the UK systems show miles and miles per hour; every other system kilometres and km/h (D3).
    private let usesMiles: Bool

    public init(locale: Locale) {
        self.locale = locale
        usesMiles = Self.usesMiles(locale: locale)
    }

    /// Whether `locale` shows distances in miles: the US and the UK systems (D3). The one rule for every distance the
    /// app shows, these metrics' and the Route screen's one-decimal figure alike.
    public static func usesMiles(locale: Locale) -> Bool {
        switch locale.measurementSystem {
        case .us, .uk:
            true
        default:
            false
        }
    }

    /// Metric: whole metres below 1 km, truncated ("999 m"), then kilometres with two decimals ("1.00 km").
    /// Imperial: miles with two decimals at every length ("0.05 mi"). A value that is not finite shows as zero.
    public func distance(meters: Double) -> String {
        distance(meters: meters) { value, _ in value }
    }

    /// `distance(meters:)` for a minimum the user has to reach: never less than `meters`, so that a distance that reads
    /// the same has reached it. A value that is exact at the shown decimals stays as it is.
    public func distanceRoundedUp(meters: Double) -> String {
        distance(meters: meters, adjusted: Self.roundedUp)
    }

    /// `adjusted` gets the value in the shown unit and the number of decimals shown.
    private func distance(meters: Double, adjusted: (Double, Int) -> Double) -> String {
        let length = Measurement(value: meters.isFinite ? meters : 0, unit: UnitLength.meters)
        if usesMiles {
            let miles = adjusted(length.converted(to: .miles).value, 2)
            return text(Measurement(value: miles, unit: UnitLength.miles), fractionLength: 2)
        }
        let metres = adjusted(length.value, 0)
        if metres < Self.metresPerKilometre {
            return text(Measurement(value: metres, unit: UnitLength.meters), fractionLength: 0, rounding: .towardZero)
        }
        let kilometres = adjusted(length.converted(to: .kilometers).value, 2)
        return text(Measurement(value: kilometres, unit: UnitLength.kilometers), fractionLength: 2)
    }

    /// Not the format style's own `.up`: a unit conversion can leave 7.000000000000001 for 7, which `.up` makes 8.
    private static func roundedUp(_ value: Double, fractionLength: Int) -> Double {
        let scale = pow(10, Double(fractionLength))
        let scaled = value * scale
        let nearest = scaled.rounded()
        let isExact = abs(scaled - nearest) < conversionRest
        return (isExact ? nearest : scaled.rounded(.up)) / scale
    }

    /// One decimal, km/h or mph; an unknown or non-finite speed shows the placeholder of the locale's unit.
    public func speed(metersPerSecond: Double?) -> String {
        guard let metersPerSecond, metersPerSecond.isFinite else {
            return usesMiles
                ? String(localized: "speed_placeholder_miles_per_hour", bundle: .module)
                : String(localized: "speed_placeholder_kilometers_per_hour", bundle: .module)
        }
        if usesMiles {
            let milesPerHour = Measurement(value: metersPerSecond, unit: UnitSpeed.metersPerSecond)
                .converted(to: .milesPerHour)
            return text(milesPerHour, fractionLength: 1)
        }
        // Not `converted(to: .kilometersPerHour)`: Foundation's coefficient for that unit is rounded (0.277778 m/s),
        // which turns 2.25 km/h into 2.2499982 and so moves which way a tie rounds. 1 m/s is exactly 3.6 km/h.
        let kilometresPerHour = Measurement(
            value: metersPerSecond * Self.kilometresPerHourInOneMetrePerSecond,
            unit: UnitSpeed.kilometersPerHour
        )
        return text(kilometresPerHour, fractionLength: 1)
    }

    /// Whole kilocalories, a tie to the even neighbour ("122 kcal" for 122.5); unknown or non-finite: the placeholder.
    public func calories(kilocalories: Double?) -> String {
        guard let kilocalories, kilocalories.isFinite else {
            return String(localized: "calories_placeholder", bundle: .module)
        }
        return text(Measurement(value: kilocalories, unit: UnitEnergy.kilocalories), fractionLength: 0)
    }

    /// "MM:SS" below an hour ("05:00"), "H:MM:SS" from an hour on ("1:40:05"), in the locale's digits; the
    /// milliseconds below a second are dropped, never rounded up.
    public func elapsedTime(milliseconds: Int64) -> String {
        let elapsed = Duration.milliseconds(milliseconds)
        let pattern: Duration.TimeFormatStyle.Pattern = elapsed >= .seconds(Self.secondsPerHour)
            ? .hourMinuteSecond(padHourToLength: 1, fractionalSecondsLength: 0, roundFractionalSeconds: .towardZero)
            : .minuteSecond(padMinuteToLength: 2, fractionalSecondsLength: 0, roundFractionalSeconds: .towardZero)
        return elapsed.formatted(.time(pattern: pattern).locale(locale))
    }

    private static let metresPerKilometre: Double = 1_000
    private static let conversionRest: Double = 1e-6
    private static let kilometresPerHourInOneMetrePerSecond: Double = 3.6
    private static let secondsPerHour: Int64 = 3_600

    /// The measurement in the unit it is given (`usage: .asProvided`: the format style converts nothing by itself),
    /// abbreviated, with `fractionLength` decimals. A value that rounds to zero shows as zero, never "-0".
    private func text<UnitType: Dimension>(
        _ measurement: Measurement<UnitType>,
        fractionLength: Int,
        rounding: FloatingPointRoundingRule = .toNearestOrEven
    ) -> String {
        let style = Measurement<UnitType>.FormatStyle(
            width: .abbreviated,
            locale: locale,
            usage: .asProvided,
            numberFormatStyle: FloatingPointFormatStyle<Double>(locale: locale)
                .precision(.fractionLength(fractionLength))
                .rounded(rule: rounding)
        )
        let zero = style.format(Measurement(value: 0, unit: measurement.unit))
        if measurement.value.sign == .minus,
           style.format(Measurement(value: -measurement.value, unit: measurement.unit)) == zero {
            return zero
        }
        return style.format(measurement)
    }
}
