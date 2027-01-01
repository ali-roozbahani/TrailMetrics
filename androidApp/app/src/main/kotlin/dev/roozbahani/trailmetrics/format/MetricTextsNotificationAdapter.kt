package dev.roozbahani.trailmetrics.format

import android.content.Context
import dev.roozbahani.trailmetrics.core.ui.format.MetricTexts
import dev.roozbahani.trailmetrics.data.tracking.NotificationMetricTexts

/**
 * The notifications' metric texts from core-ui's [MetricTexts], for the locale of the application context at each
 * call: no locale is captured when Koin builds this, so a notification posted after a change of region uses the new
 * one.
 *
 * Each call builds its own [MetricTexts] (cheap: ICU caches the locale data), because an instance is used by one
 * thread only and the notifications format on the service's main thread and on `Dispatchers.Default`. It keeps the
 * application context and nothing else.
 */
class MetricTextsNotificationAdapter(context: Context) : NotificationMetricTexts {

    private val appContext: Context = context.applicationContext

    override fun distance(meters: Double): String = metricTexts().distance(meters)

    override fun elapsedTime(millis: Long): String = metricTexts().elapsedTime(millis)

    override fun speed(metersPerSecond: Float?): String = metricTexts().speed(metersPerSecond)

    private fun metricTexts(): MetricTexts {
        val resources = appContext.resources
        return MetricTexts(resources.configuration.locales[0], resources)
    }
}
