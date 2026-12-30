package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class RepeatRouteUseCaseTest {

    private val requests = RepeatRouteRequests()

    @Test
    fun `the route waits until the Route screen takes it once`() = runTest {
        assertTrue(repeatRoute()(activity(ActivityType.Cycling)))

        val pending = assertNotNull(requests.pending.value)
        assertEquals(ActivityType.Cycling, pending.activityType)
        assertTrue(requests.take(pending))
        assertNull(requests.pending.value)
        assertFalse(requests.take(pending))
    }

    @Test
    fun `a newer route replaces one that was not taken`() = runTest {
        repeatRoute()(activity(ActivityType.Cycling))
        val older = assertNotNull(requests.pending.value)

        repeatRoute()(activity(ActivityType.Walking))

        assertFalse(requests.take(older))
        assertEquals(ActivityType.Walking, requests.pending.value?.activityType)
    }

    @Test
    fun `an equal route requested right after the first was taken is handed over too`() = runTest {
        var takenCount = 0
        backgroundScope.launch {
            requests.pending.collect { pending ->
                if (pending != null && requests.take(pending)) {
                    takenCount += 1
                    // Before the collector reads the state again, so it never sees that nothing was pending in between.
                    if (takenCount == 1) repeatRoute()(activity(ActivityType.Cycling))
                }
            }
        }

        repeatRoute()(activity(ActivityType.Cycling))
        testScheduler.runCurrent()

        assertEquals(2, takenCount)
        assertNull(requests.pending.value)
    }

    @Test
    fun `an activity without a line leaves nothing`() = runTest {
        assertFalse(repeatRoute()(activity(ActivityType.Running, path = listOf(Coordinates(47.0, 8.0)))))

        assertNull(requests.pending.value)
    }

    private fun TestScope.repeatRoute() = RepeatRouteUseCase(requests, StandardTestDispatcher(testScheduler))

    private fun activity(
        type: ActivityType,
        path: List<Coordinates> = listOf(Coordinates(47.0, 8.0), Coordinates(47.01, 8.0))
    ) = ActivityRecord(
        id = 1L,
        activityType = type,
        startedAtEpochMillis = 0L,
        endedAtEpochMillis = 1_000L,
        distanceMeters = 0.0,
        durationMillis = 1_000L,
        averageSpeedMetersPerSecond = null,
        calories = null,
        plannedRoutePoints = emptyList(),
        actualPath = path,
        snapshotFilePath = null
    )
}
