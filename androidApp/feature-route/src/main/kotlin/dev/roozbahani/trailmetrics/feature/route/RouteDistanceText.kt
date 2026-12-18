package dev.roozbahani.trailmetrics.feature.route

import android.content.res.Resources
import android.icu.math.BigDecimal
import android.icu.text.NumberFormat
import android.icu.util.LocaleData
import android.icu.util.ULocale
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalResources
import java.util.Locale
import dev.roozbahani.trailmetrics.core.ui.R as CoreR

/**
 * The routed panel's distance (D15, `design/route/spec.md#route.routed`: "4.2 km"): one decimal in the [locale]'s unit,
 * kilometres or miles at every length (a route under a kilometre is "0.8 km"), in the locale's digits, a tie rounded to
 * the even tenth. A value that is not finite, or below zero, shows as zero. The unit symbols are `core-ui`'s.
 *
 * Only Route's figure: the Tracking screen keeps `core-ui`'s `MetricTexts` and its two decimals. The unit system is
 * decided as `MetricTexts` decides it (`core-ui`'s `unitSystemOf`, internal to that module), so both screens show the
 * same unit.
 *
 * Threading: ICU's `NumberFormat` is not thread-safe; an instance is used on the composition's thread only.
 */
internal class RouteDistanceText(locale: Locale, private val resources: Resources) {

    private val imperial: Boolean = usesMiles(locale)

    private val oneDecimal: NumberFormat = NumberFormat.getInstance(ULocale.forLocale(locale)).apply {
        minimumFractionDigits = 1
        maximumFractionDigits = 1
        roundingMode = BigDecimal.ROUND_HALF_EVEN
    }

    fun text(meters: Double): String {
        val shown = if (meters.isFinite() && meters > 0.0) meters else 0.0
        return if (imperial) {
            resources.getString(CoreR.string.metric_value_miles, oneDecimal.format(shown / METERS_PER_MILE))
        } else {
            resources.getString(CoreR.string.metric_value_kilometers, oneDecimal.format(shown / METERS_PER_KILOMETER))
        }
    }

    private companion object {
        const val METERS_PER_KILOMETER = 1000.0
        const val METERS_PER_MILE = 1609.344
    }
}

/** The [RouteDistanceText] of the composition's locale, remembered per locale. */
@Composable
internal fun rememberRouteDistanceText(): RouteDistanceText {
    val locale = LocalConfiguration.current.locales[0]
    val resources = LocalResources.current
    return remember(locale, resources) { RouteDistanceText(locale, resources) }
}

/**
 * The US and the UK measurement systems show miles, every other one kilometres: ICU answers from API 28, CLDR's
 * `measurementData` list below it (US, LR and MM in the US system, GB in the UK one); a locale with no region takes its
 * likely region. The same rule as `core-ui`'s `unitSystemOf`.
 */
private fun usesMiles(locale: Locale): Boolean {
    val uLocale = ULocale.forLocale(locale)
    return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        when (LocaleData.getMeasurementSystem(uLocale)) {
            LocaleData.MeasurementSystem.US, LocaleData.MeasurementSystem.UK -> true
            else -> false
        }
    } else {
        uLocale.country.ifEmpty { ULocale.addLikelySubtags(uLocale).country }.uppercase(Locale.ROOT) in MILES_REGIONS
    }
}

private val MILES_REGIONS = setOf("US", "LR", "MM", "GB")
