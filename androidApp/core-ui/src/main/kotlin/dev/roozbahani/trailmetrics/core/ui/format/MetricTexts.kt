package dev.roozbahani.trailmetrics.core.ui.format

import android.content.res.Resources
import android.icu.math.BigDecimal
import android.icu.text.NumberFormat
import android.icu.util.ULocale
import androidx.annotation.StringRes
import dev.roozbahani.trailmetrics.core.ui.R
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.round
import kotlin.math.truncate

/**
 * The texts of the metrics the user reads (distance, speed, calories, elapsed time) for one [locale]: the units
 * follow the locale's measurement system ([unitSystemOf]), the numbers are formatted by `android.icu`'s
 * `NumberFormat` in the locale's digits and separators, and the unit symbols and placeholders are this module's
 * string resources, read from [resources] (older ICU writes "kph", so no unit text comes from ICU).
 *
 * - Units: the US and UK measurement systems show miles and miles per hour, every other one kilometres and km/h.
 *   Calories are kilocalories everywhere. Values are converted here from SI; ICU converts nothing.
 * - Distance: metric below 1 km in whole metres, truncated (999.9 m is "999 m"), from 1 km in kilometres with two
 *   decimals; imperial in miles with two decimals at every length. A value that is not finite shows as zero.
 * - Speed: one decimal. Calories: whole kilocalories. Decimals round half to even. An unknown or non-finite speed
 *   or calories value shows the placeholder of its unit.
 * - Elapsed time: "MM:SS" below an hour, "H:MM:SS" from an hour on, each part a whole number in the locale's
 *   digits (minutes and seconds two digits, hours unpadded); milliseconds below a second are dropped, and a
 *   negative value shows as zero.
 * - No text is a negative zero: a value that rounds to zero shows as zero, without a sign.
 *
 * Threading: ICU's `NumberFormat` is not thread-safe, and an instance keeps its formatters (built on first use) so
 * that a text formatted again builds none. An instance is therefore used by one thread only: a caller on another
 * thread (the notifications format on `Dispatchers.Default` and on the service's main thread) builds its own
 * instance (it is cheap; ICU caches the locale data). It holds no listener, no `Context` and nothing to release.
 */
class MetricTexts(locale: Locale, private val resources: Resources) {

    private val uLocale: ULocale = ULocale.forLocale(locale)

    private val imperial: Boolean = showsMiles(locale)

    private val wholeNumbers by lazy(LazyThreadSafetyMode.NONE) { decimalFormat(fractionDigits = 0) }
    private val oneDecimal by lazy(LazyThreadSafetyMode.NONE) { decimalFormat(fractionDigits = 1) }
    private val twoDecimals by lazy(LazyThreadSafetyMode.NONE) { decimalFormat(fractionDigits = 2) }
    private val clockHours by lazy(LazyThreadSafetyMode.NONE) { clockPartFormat(minimumDigits = 1) }
    private val clockMinutesAndSeconds by lazy(LazyThreadSafetyMode.NONE) { clockPartFormat(minimumDigits = 2) }

    fun distance(meters: Double): String {
        val shown = if (meters.isFinite()) meters else 0.0
        return when {
            imperial -> unitText(
                R.string.metric_value_miles,
                twoDecimals.formatWithoutNegativeZero(shown / METERS_PER_MILE)
            )
            shown >= METERS_PER_KILOMETER -> unitText(
                R.string.metric_value_kilometers,
                twoDecimals.formatWithoutNegativeZero(shown / METERS_PER_KILOMETER)
            )
            else -> unitText(R.string.metric_value_meters, wholeNumbers.formatWithoutNegativeZero(truncate(shown)))
        }
    }

    /**
     * As [distance], but never less than [meters]: for a minimum the user has to reach, which [distance] can already
     * read before it is reached (200 m is 0.1243 mi, so "0.12 mi"). A value that is exact as shown is not raised.
     */
    fun distanceRoundedUp(meters: Double): String {
        if (!meters.isFinite()) return distance(meters)
        val shownStep = when {
            imperial -> METERS_PER_MILE / HUNDREDTHS
            meters >= METERS_PER_KILOMETER -> METERS_PER_KILOMETER / HUNDREDTHS
            else -> 1.0
        }
        val steps = meters / shownStep
        val nearest = round(steps)
        // The division leaves a rest in the last bits of an exact value.
        val raised = if (abs(steps - nearest) < ROUNDING_NOISE) nearest else ceil(steps)
        return distance(raised * shownStep)
    }

    fun speed(metersPerSecond: Float?): String {
        if (metersPerSecond == null || !metersPerSecond.isFinite()) {
            return resources.getString(
                if (imperial) R.string.metric_placeholder_speed_miles_per_hour
                else R.string.metric_placeholder_speed_kilometers_per_hour
            )
        }
        return if (imperial) {
            unitText(
                R.string.metric_value_miles_per_hour,
                oneDecimal.formatWithoutNegativeZero(metersPerSecond.toDouble() * MILES_PER_HOUR_PER_METER_PER_SECOND)
            )
        } else {
            unitText(
                R.string.metric_value_kilometers_per_hour,
                oneDecimal.formatWithoutNegativeZero(
                    metersPerSecond.toDouble() * KILOMETERS_PER_HOUR_PER_METER_PER_SECOND
                )
            )
        }
    }

    fun calories(kilocalories: Double?): String {
        if (kilocalories == null || !kilocalories.isFinite()) {
            return resources.getString(R.string.metric_placeholder_calories)
        }
        return unitText(R.string.metric_value_kilocalories, wholeNumbers.formatWithoutNegativeZero(kilocalories))
    }

    fun elapsedTime(millis: Long): String {
        val totalSeconds = millis.coerceAtLeast(0L) / MILLIS_PER_SECOND
        val hours = totalSeconds / SECONDS_PER_HOUR
        val minutes = totalSeconds % SECONDS_PER_HOUR / SECONDS_PER_MINUTE
        val seconds = totalSeconds % SECONDS_PER_MINUTE
        val shownMinutes = clockMinutesAndSeconds.format(minutes)
        val shownSeconds = clockMinutesAndSeconds.format(seconds)
        return if (hours == 0L) {
            resources.getString(R.string.metric_elapsed_minutes_seconds, shownMinutes, shownSeconds)
        } else {
            resources.getString(
                R.string.metric_elapsed_hours_minutes_seconds,
                clockHours.format(hours),
                shownMinutes,
                shownSeconds
            )
        }
    }

    private fun unitText(@StringRes unit: Int, number: String): String = resources.getString(unit, number)

    private fun decimalFormat(fractionDigits: Int): NumberFormat = NumberFormat.getInstance(uLocale).apply {
        minimumFractionDigits = fractionDigits
        maximumFractionDigits = fractionDigits
        roundingMode = BigDecimal.ROUND_HALF_EVEN
    }

    private fun clockPartFormat(minimumDigits: Int): NumberFormat = NumberFormat.getInstance(uLocale).apply {
        minimumIntegerDigits = minimumDigits
        maximumFractionDigits = 0
        isGroupingUsed = false
    }

    // ICU writes the sign of a negative value that rounds to zero ("-0.0"), and API 26 has no option to drop it: a
    // value whose magnitude shows as zero is shown as zero.
    private fun NumberFormat.formatWithoutNegativeZero(value: Double): String {
        val zero = format(0.0)
        return if (format(abs(value)) == zero) zero else format(value)
    }

    private companion object {
        const val HUNDREDTHS = 100
        const val ROUNDING_NOISE = 1e-6
        const val METERS_PER_KILOMETER = 1000.0
        const val METERS_PER_MILE = 1609.344
        const val KILOMETERS_PER_HOUR_PER_METER_PER_SECOND = 3.6
        const val MILES_PER_HOUR_PER_METER_PER_SECOND = 3600.0 / METERS_PER_MILE
        const val MILLIS_PER_SECOND = 1000L
        const val SECONDS_PER_MINUTE = 60L
        const val SECONDS_PER_HOUR = 3600L
    }
}
