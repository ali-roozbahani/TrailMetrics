package dev.roozbahani.trailmetrics.data.tracking

/**
 * A [NotificationMetricTexts] that returns the given literals and records what it was asked, so a test checks both
 * the values the notification passed and the text around them, independent of the machine's locale.
 */
class FakeNotificationMetricTexts(
    private val distanceText: String = "1.23 km",
    private val elapsedTimeText: String = "01:00"
) : NotificationMetricTexts {

    val distancesAsked = mutableListOf<Double>()
    val elapsedTimesAsked = mutableListOf<Long>()

    override fun distance(meters: Double): String {
        distancesAsked += meters
        return distanceText
    }

    override fun elapsedTime(millis: Long): String {
        elapsedTimesAsked += millis
        return elapsedTimeText
    }
}
