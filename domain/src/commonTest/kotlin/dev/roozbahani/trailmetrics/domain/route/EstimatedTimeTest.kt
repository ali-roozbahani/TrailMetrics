package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import kotlin.test.Test
import kotlin.test.assertEquals

class EstimatedTimeTest {

    @Test
    fun `walking covers 5 km in an hour`() {
        assertEquals(60, estimatedMinutes(distanceMeters = 5_000.0, activityType = ActivityType.Walking))
    }

    @Test
    fun `running covers 2_5 km in 15 minutes`() {
        assertEquals(15, estimatedMinutes(distanceMeters = 2_500.0, activityType = ActivityType.Running))
    }

    @Test
    fun `cycling covers 9 km in 30 minutes`() {
        assertEquals(30, estimatedMinutes(distanceMeters = 9_000.0, activityType = ActivityType.Cycling))
    }

    @Test
    fun `a route of 0 m takes the minimum of 1 minute`() {
        ActivityType.entries.forEach { type ->
            assertEquals(1, estimatedMinutes(distanceMeters = 0.0, activityType = type), "for $type")
        }
    }

    @Test
    fun `a route shorter than half a minute takes the minimum of 1 minute`() {
        assertEquals(1, estimatedMinutes(distanceMeters = 10.0, activityType = ActivityType.Walking))
    }

    @Test
    fun `the time is rounded to the nearest minute and a half rounds up`() {
        // Cycling at 18 km/h covers 300 m a minute.
        assertEquals(2, estimatedMinutes(distanceMeters = 740.0, activityType = ActivityType.Cycling))
        assertEquals(3, estimatedMinutes(distanceMeters = 750.0, activityType = ActivityType.Cycling))
        assertEquals(3, estimatedMinutes(distanceMeters = 760.0, activityType = ActivityType.Cycling))
    }

    @Test
    fun `a route over an hour gives the whole time in minutes`() {
        assertEquals(90, estimatedMinutes(distanceMeters = 7_500.0, activityType = ActivityType.Walking))
        assertEquals(125, estimatedMinutes(distanceMeters = 37_500.0, activityType = ActivityType.Cycling))
    }

    @Test
    fun `a distance that is not a number gives the minimum instead of failing`() {
        assertEquals(1, estimatedMinutes(distanceMeters = Double.NaN, activityType = ActivityType.Running))
    }
}
