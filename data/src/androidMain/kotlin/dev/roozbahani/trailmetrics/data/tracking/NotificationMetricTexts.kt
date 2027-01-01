package dev.roozbahani.trailmetrics.data.tracking

/**
 * The texts of the metrics the tracking, restart and session-ended notifications show, for the user's locale. `data`
 * declares what it needs and the app binds it (over `core-ui`'s formatter): `data` depends on `domain` only, so it
 * cannot reach the formatter itself.
 *
 * Called on the service's main thread and on `Dispatchers.Default` (the session-ended notifier): an implementation
 * is safe to call from any thread, and reads the locale at the call, so a notification posted after a change of
 * region uses the new one.
 */
interface NotificationMetricTexts {
    fun distance(meters: Double): String
    fun elapsedTime(millis: Long): String

    /** Null for an unknown speed. */
    fun speed(metersPerSecond: Float?): String
}
