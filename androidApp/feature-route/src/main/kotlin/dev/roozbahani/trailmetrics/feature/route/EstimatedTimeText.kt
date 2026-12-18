package dev.roozbahani.trailmetrics.feature.route

import android.content.res.Resources

/**
 * The estimated time of a route as the routed panel shows it (D1, `design/route/spec.md#route.routed`): under an hour
 * "≈ 25 min", from an hour "≈ 1 h 10 min", a whole number of hours "≈ 2 h". The [minutes] come from `domain`'s
 * `estimatedMinutes`, which never returns less than 1; the texts are this module's string resources.
 */
internal fun estimatedTimeText(minutes: Int, resources: Resources): String {
    val hours = minutes / MINUTES_PER_HOUR
    val minutesOfHour = minutes % MINUTES_PER_HOUR
    return when {
        hours == 0 -> resources.getString(R.string.route_estimated_time_minutes, minutes)
        minutesOfHour == 0 -> resources.getString(R.string.route_estimated_time_hours, hours)
        else -> resources.getString(R.string.route_estimated_time_hours_minutes, hours, minutesOfHour)
    }
}

private const val MINUTES_PER_HOUR = 60
