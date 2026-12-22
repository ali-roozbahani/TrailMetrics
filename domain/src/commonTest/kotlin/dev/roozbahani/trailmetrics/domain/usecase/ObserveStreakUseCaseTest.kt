package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.fakes.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.fakes.FakeLocalTimeZone
import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.streak.Streak
import dev.roozbahani.trailmetrics.domain.streak.StreakDeadline
import dev.roozbahani.trailmetrics.domain.util.Clock
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals

@OptIn(ExperimentalCoroutinesApi::class)
class ObserveStreakUseCaseTest {

    private val activities = MutableStateFlow<List<ActivitySummary>>(emptyList())
    private val repository = FakeActivityHistoryRepository().apply { activitiesFlow = activities }

    @Test
    fun `no saved activity gives no streak`() = runTest {
        assertEquals(listOf<Streak?>(null), collectStreaks())
    }

    @Test
    fun `saving and deleting an activity change the streak`() = runTest {
        val streaks = collectStreaks()

        activities.value = listOf(activityAt(NOON))
        activities.value = listOf(activityAt(NOON), activityAt(NOON - DAY))
        activities.value = emptyList()

        assertEquals(
            listOf(null, Streak(1, StreakDeadline.NotNear), Streak(2, StreakDeadline.NotNear), null),
            streaks
        )
    }

    @Test
    fun `the streak changes at each local midnight until it is over`() = runTest {
        activities.value = listOf(activityAt(NOON - 4 * DAY))
        val streaks = collectStreaks(FakeLocalTimeZone(offsetHours = 2))
        val safe = Streak(1, StreakDeadline.NotNear)
        val endsTomorrow = Streak(1, StreakDeadline.EndsTomorrow)
        val endsToday = Streak(1, StreakDeadline.EndsToday)

        // Noon in UTC is 14:00 in the zone, so its midnight is 10 hours away.
        advanceTimeBy(10 * HOUR)
        assertEquals(listOf<Streak?>(safe), streaks)
        advanceTimeBy(1)
        assertEquals(listOf<Streak?>(safe, endsTomorrow), streaks)
        advanceTimeBy(DAY)
        assertEquals(listOf<Streak?>(safe, endsTomorrow, endsToday), streaks)
        advanceTimeBy(DAY)
        assertEquals(listOf(safe, endsTomorrow, endsToday, null), streaks)
    }

    @Test
    fun `an activity dated tomorrow counts when its day comes`() = runTest {
        activities.value = listOf(activityAt(NOON + DAY))
        val streaks = collectStreaks()

        advanceTimeBy(DAY)

        assertEquals(listOf(null, Streak(1, StreakDeadline.NotNear)), streaks)
    }

    @Test
    fun `a history that cannot be read gives no streak and does not fail`() = runTest {
        repository.activitiesFlow = flow {
            emit(listOf(activityAt(NOON)))
            error("unreadable")
        }

        assertEquals(null, collectStreaks().last())
    }

    /** What the use case emits, with a wall clock that starts at [NOON] and follows the test's time. */
    private fun TestScope.collectStreaks(zone: FakeLocalTimeZone = FakeLocalTimeZone()): List<Streak?> {
        val clock = object : Clock {
            override fun nowMillis(): Long = NOON + currentTime
            override fun elapsedRealtimeMillis(): Long = currentTime
        }
        val streaks = mutableListOf<Streak?>()
        val useCase = ObserveStreakUseCase(ObserveActivitiesUseCase(repository), clock, zone)
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { useCase().collect { streaks += it } }
        return streaks
    }

    private fun activityAt(startedAtEpochMillis: Long) = ActivitySummary(
        id = startedAtEpochMillis,
        activityType = ActivityType.Running,
        startedAtEpochMillis = startedAtEpochMillis,
        distanceMeters = 1_000.0,
        durationMillis = 600_000L,
        calories = null,
        snapshotFilePath = null
    )

    private companion object {
        const val HOUR = 3_600_000L
        const val DAY = 24 * HOUR
        const val NOON = 20_454 * DAY + 12 * HOUR
    }
}
