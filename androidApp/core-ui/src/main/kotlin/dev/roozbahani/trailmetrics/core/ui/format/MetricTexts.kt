package dev.roozbahani.trailmetrics.core.ui.format

import android.content.res.Resources
import android.icu.text.MeasureFormat
import android.icu.text.NumberFormat
import android.icu.util.LocaleData
import android.icu.util.Measure
import android.icu.util.MeasureUnit
import android.icu.util.ULocale
import dev.roozbahani.trailmetrics.core.ui.R
import java.util.Locale
import kotlin.math.abs
import kotlin.math.truncate

/**
 * The texts of the metrics the user reads (distance, speed, calories), formatted by
 * `android.icu` for one [locale]: the units follow the locale's measurement system, the numbers its
 * digits and separators.
 *
 * - Units: the US and UK measurement systems show miles and miles per hour, every other one kilometres
 *   and km/h. Calories are kilocalories everywhere. The unit is always passed to ICU explicitly; ICU
 *   converts nothing by itself.
 * - Distance: metric below 1 km in whole metres, truncated (999.9 m is "999 m"), from 1 km in kilometres
 *   with two decimals; imperial in miles with two decimals at every length. A value that is not finite
 *   shows as zero.
 * - Speed: one decimal. Calories: whole kilocalories. Decimals round half to even. An unknown or
 *   non-finite speed or calories value shows the placeholder of its unit, from [resources].
 * - No text is a negative zero: a value that rounds to zero shows as zero, without a sign.
 *
 * Threading: ICU's `MeasureFormat` and `NumberFormat` are not thread-safe, and an instance keeps its
 * formatters (built on first use) so that a text formatted again builds none. An instance is
 * therefore used by one thread only: a caller on another thread builds its own instance (it is cheap;
 * ICU caches the locale data). It holds no listener, no `Context` and nothing to release.
 */
class MetricTexts(locale: Locale, private val resources: Resources) {

    private val uLocale: ULocale = ULocale.forLocale(locale)

    // ICU knows the systems SI, US and UK; `MeasurementSystem.UK` needs API 28 (minSdk is 26), so "not
    // SI" names the US and UK systems together.
    private val imperial: Boolean = LocaleData.getMeasurementSystem(uLocale) != LocaleData.MeasurementSystem.SI

    private val wholeNumbers by lazy(LazyThreadSafetyMode.NONE) { measureFormat(fractionDigits = 0) }
    private val oneDecimal by lazy(LazyThreadSafetyMode.NONE) { measureFormat(fractionDigits = 1) }
    private val twoDecimals by lazy(LazyThreadSafetyMode.NONE) { measureFormat(fractionDigits = 2) }

    fun distance(meters: Double): String {
        val shown = if (meters.isFinite()) meters else 0.0
        return when {
            imperial -> twoDecimals.formatWithoutNegativeZero(shown / METERS_PER_MILE, MeasureUnit.MILE)
            shown >= METERS_PER_KILOMETER ->
                twoDecimals.formatWithoutNegativeZero(shown / METERS_PER_KILOMETER, MeasureUnit.KILOMETER)
            else -> wholeNumbers.formatWithoutNegativeZero(truncate(shown), MeasureUnit.METER)
        }
    }

    fun speed(metersPerSecond: Float?): String {
        if (metersPerSecond == null || !metersPerSecond.isFinite()) {
            return resources.getString(
                if (imperial) R.string.metric_placeholder_speed_miles_per_hour
                else R.string.metric_placeholder_speed_kilometers_per_hour
            )
        }
        return if (imperial) {
            oneDecimal.formatWithoutNegativeZero(
                metersPerSecond.toDouble() * MILES_PER_HOUR_PER_METER_PER_SECOND,
                MeasureUnit.MILE_PER_HOUR
            )
        } else {
            oneDecimal.formatWithoutNegativeZero(
                metersPerSecond.toDouble() * KILOMETERS_PER_HOUR_PER_METER_PER_SECOND,
                MeasureUnit.KILOMETER_PER_HOUR
            )
        }
    }

    fun calories(kilocalories: Double?): String {
        if (kilocalories == null || !kilocalories.isFinite()) {
            return resources.getString(R.string.metric_placeholder_calories)
        }
        return wholeNumbers.formatWithoutNegativeZero(kilocalories, MeasureUnit.KILOCALORIE)
    }

    private fun measureFormat(fractionDigits: Int): MeasureFormat {
        val numbers = NumberFormat.getInstance(uLocale).apply {
            minimumFractionDigits = fractionDigits
            maximumFractionDigits = fractionDigits
            roundingMode = android.icu.math.BigDecimal.ROUND_HALF_EVEN
        }
        return MeasureFormat.getInstance(uLocale, MeasureFormat.FormatWidth.SHORT, numbers)
    }

    // ICU writes the sign of a negative value that rounds to zero ("-0.0"), and API 26 has no option to
    // drop it: a value whose magnitude shows as zero is shown as zero.
    private fun MeasureFormat.formatWithoutNegativeZero(value: Double, unit: MeasureUnit): String {
        val zero = format(Measure(0, unit))
        return if (format(Measure(abs(value), unit)) == zero) zero else format(Measure(value, unit))
    }

    private companion object {
        const val METERS_PER_KILOMETER = 1000.0
        const val METERS_PER_MILE = 1609.344
        const val KILOMETERS_PER_HOUR_PER_METER_PER_SECOND = 3.6
        const val MILES_PER_HOUR_PER_METER_PER_SECOND = 3600.0 / METERS_PER_MILE
    }
}
