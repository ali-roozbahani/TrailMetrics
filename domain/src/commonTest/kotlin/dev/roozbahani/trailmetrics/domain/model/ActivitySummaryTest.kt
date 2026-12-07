package dev.roozbahani.trailmetrics.domain.model

import kotlin.test.Test
import kotlin.test.assertEquals

class ActivitySummaryTest {

    @Test
    fun `the summary of a record keeps the columns the list shows and no path`() {
        val record = ActivityRecord(
            id = 7,
            activityType = ActivityType.Cycling,
            startedAtEpochMillis = 1_000L,
            endedAtEpochMillis = 61_000L,
            distanceMeters = 250.0,
            durationMillis = 60_000L,
            averageSpeedMetersPerSecond = 4.2f,
            calories = 18.0,
            plannedRoutePoints = listOf(Coordinates(1.0, 2.0)),
            actualPath = listOf(Coordinates(1.0, 2.0), Coordinates(1.1, 2.1)),
            snapshotFilePath = "/snapshots/a.png",
            actualPathSegmentStarts = listOf(1)
        )

        assertEquals(
            ActivitySummary(
                id = 7,
                activityType = ActivityType.Cycling,
                startedAtEpochMillis = 1_000L,
                distanceMeters = 250.0,
                durationMillis = 60_000L,
                calories = 18.0,
                snapshotFilePath = "/snapshots/a.png"
            ),
            record.toSummary()
        )
    }
}
