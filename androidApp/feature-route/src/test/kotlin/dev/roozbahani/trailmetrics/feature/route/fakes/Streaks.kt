package dev.roozbahani.trailmetrics.feature.route.fakes

import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLocalTimeZone
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.usecase.ObserveActivitiesUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveStreakUseCase
import dev.roozbahani.trailmetrics.domain.util.Clock
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestCoroutineScheduler

const val DAY_MILLIS = 86_400_000L

/** Noon of a day, in UTC. */
const val NOON_MILLIS = 20_454 * DAY_MILLIS + DAY_MILLIS / 2

/** A wall clock that starts at [NOON_MILLIS] and follows [scheduler]; [aheadMillis] is what no coroutine waited for. */
class SchedulerClock(private val scheduler: TestCoroutineScheduler) : Clock {
    var aheadMillis = 0L

    @OptIn(ExperimentalCoroutinesApi::class) // currentTime has no stable replacement
    override fun nowMillis(): Long = NOON_MILLIS + scheduler.currentTime + aheadMillis

    @OptIn(ExperimentalCoroutinesApi::class) // currentTime has no stable replacement
    override fun elapsedRealtimeMillis(): Long = scheduler.currentTime + aheadMillis
}

/** The real use case over [history], in UTC. */
fun streakOf(history: FakeActivityHistoryRepository, clock: Clock) =
    ObserveStreakUseCase(ObserveActivitiesUseCase(history), clock, FakeLocalTimeZone())

fun activityStartedAt(startedAtEpochMillis: Long, id: Long = startedAtEpochMillis) = ActivityRecord(
    id = id,
    activityType = ActivityType.Running,
    startedAtEpochMillis = startedAtEpochMillis,
    endedAtEpochMillis = startedAtEpochMillis + 600_000L,
    distanceMeters = 1_000.0,
    durationMillis = 600_000L,
    averageSpeedMetersPerSecond = null,
    calories = null,
    plannedRoutePoints = emptyList(),
    actualPath = emptyList(),
    snapshotFilePath = null
)
