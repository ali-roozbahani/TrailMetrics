package dev.roozbahani.trailmetrics.core.ui.format

import android.icu.util.LocaleData
import android.icu.util.ULocale
import android.os.Build
import java.util.Locale

/** The measurement system of a locale, as CLDR names them: SI, the US system and the UK system. */
internal enum class UnitSystem { Metric, UsCustomary, UkImperial }

/**
 * The [UnitSystem] of [locale]. On API 28 and above ICU answers (`LocaleData.getMeasurementSystem`, API 28). On
 * API 26 and 27 a fixed list from CLDR's `measurementData` answers: the US system for US, LR and MM, the UK system
 * for GB, every other region metric (the owner's decision of 2026-12-05).
 *
 * A locale with no region takes its likely region (`ULocale.addLikelySubtags`, API 24: "en" is US, "de" is DE) on
 * both ranges, as ICU itself does, so both answer the same for it.
 */
internal fun unitSystemOf(locale: Locale): UnitSystem {
    val uLocale = ULocale.forLocale(locale)
    return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        when (LocaleData.getMeasurementSystem(uLocale)) {
            LocaleData.MeasurementSystem.US -> UnitSystem.UsCustomary
            LocaleData.MeasurementSystem.UK -> UnitSystem.UkImperial
            else -> UnitSystem.Metric
        }
    } else {
        unitSystemOfRegion(uLocale.country.ifEmpty { ULocale.addLikelySubtags(uLocale).country })
    }
}

/**
 * Whether [locale] shows distances in miles: the US and the UK systems do, every other one kilometres ([unitSystemOf]).
 * The one rule for every distance a screen shows, `MetricTexts`' and the Route screen's one-decimal figure alike.
 */
fun showsMiles(locale: Locale): Boolean = when (unitSystemOf(locale)) {
    UnitSystem.Metric -> false
    UnitSystem.UsCustomary, UnitSystem.UkImperial -> true
}

// CLDR supplementalData.xml, measurementData: "US" for US LR MM, "UK" for GB, "metric" for 001 (every other region).
private fun unitSystemOfRegion(region: String): UnitSystem = when (region.uppercase(Locale.ROOT)) {
    "US", "LR", "MM" -> UnitSystem.UsCustomary
    "GB" -> UnitSystem.UkImperial
    else -> UnitSystem.Metric
}
