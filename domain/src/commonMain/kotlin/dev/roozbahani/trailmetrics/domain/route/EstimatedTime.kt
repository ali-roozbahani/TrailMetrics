package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import kotlin.math.floor

private const val METERS_PER_KILOMETER = 1000.0
private const val MINUTES_PER_HOUR = 60.0
private const val WALKING_KMH = 5.0
private const val RUNNING_KMH = 10.0
private const val CYCLING_KMH = 18.0

/**
 * The time a planned route takes at the activity type's default speed (walking 5, running 10,
 * cycling 18 km/h), in whole minutes: rounded to the nearest minute (a half rounds up), at least 1.
 * Both apps show it on the Route screen and format it with their own strings.
 */
fun estimatedMinutes(distanceMeters: Double, activityType: ActivityType): Int {
    val metersPerMinute = defaultSpeedKmh(activityType) * METERS_PER_KILOMETER / MINUTES_PER_HOUR
    // floor(x + 0.5).toInt() never throws: a distance that is not a number becomes 0, then the minimum.
    return floor(distanceMeters / metersPerMinute + 0.5).toInt().coerceAtLeast(1)
}

private fun defaultSpeedKmh(activityType: ActivityType): Double = when (activityType) {
    ActivityType.Walking -> WALKING_KMH
    ActivityType.Running -> RUNNING_KMH
    ActivityType.Cycling -> CYCLING_KMH
}
