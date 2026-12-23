package dev.roozbahani.trailmetrics.feature.history

import android.content.res.Resources
import android.text.format.DateFormat.getBestDateTimePattern
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalResources
import java.text.DateFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * The dates of History and Detail for one [locale] and [timeZone]: the fields are fixed, their order and punctuation
 * are the locale's own, and the time is its short time. Not thread-safe, as `SimpleDateFormat` is not: use it on the
 * composition's thread, one per screen.
 */
internal class ActivityDateTexts(
    private val locale: Locale,
    private val timeZone: TimeZone,
    private val resources: Resources
) {
    private val monthFormat = skeletonFormat("yMMMM")
    private val dayFormat = skeletonFormat("EEEdMMM")
    private val dayWithYearFormat = skeletonFormat("yEEEdMMM")
    private val timeFormat = DateFormat.getTimeInstance(DateFormat.SHORT, locale).also { it.timeZone = timeZone }

    /** A month header: "December 2026". */
    fun month(epochMillis: Long): String = monthFormat.format(Date(epochMillis))

    /** A History card: "Sun, 20 Dec · 09:14" in Ireland. */
    fun dayAndTime(epochMillis: Long): String = withTime(dayFormat, epochMillis)

    /** Detail: "Sun 20 Dec 2026 · 09:14" in Ireland. */
    fun dayWithYearAndTime(epochMillis: Long): String = withTime(dayWithYearFormat, epochMillis)

    private fun withTime(format: DateFormat, epochMillis: Long): String {
        val date = Date(epochMillis)
        return resources.getString(R.string.activity_date_and_time, format.format(date), timeFormat.format(date))
    }

    private fun skeletonFormat(skeleton: String): DateFormat =
        SimpleDateFormat(getBestDateTimePattern(locale, skeleton), locale).also { it.timeZone = timeZone }
}

/** The [ActivityDateTexts] of the composition's locale, built again only when the locale or [timeZone] changes. */
@Composable
internal fun rememberActivityDateTexts(timeZone: TimeZone): ActivityDateTexts {
    val locale = LocalConfiguration.current.locales[0]
    val resources = LocalResources.current
    return remember(locale, timeZone, resources) { ActivityDateTexts(locale, timeZone, resources) }
}
