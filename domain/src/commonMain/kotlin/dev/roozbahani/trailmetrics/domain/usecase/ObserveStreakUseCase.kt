package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.model.ActivitiesUpdate
import dev.roozbahani.trailmetrics.domain.streak.Streak
import dev.roozbahani.trailmetrics.domain.streak.calculateStreak
import dev.roozbahani.trailmetrics.domain.streak.nextLocalDayStartAfter
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged

/**
 * The streak of the saved activities, null when there is none. It is calculated again when an activity is saved or
 * deleted and at each local midnight.
 *
 * The wait for midnight does not count the time the device sleeps, and does not see a change of the clock or the time
 * zone: a screen that comes back to the foreground collects a new flow. A history that cannot be read gives null (the
 * History screen shows that error), so the flow never fails, which Swift needs ([ObserveActivitiesUseCase]).
 */
class ObserveStreakUseCase(
    private val observeActivitiesUseCase: ObserveActivitiesUseCase,
    private val clock: Clock,
    private val timeZone: LocalTimeZone
) {
    operator fun invoke(): Flow<Streak?> =
        channelFlow {
            observeActivitiesUseCase().collectLatest { update ->
                when (update) {
                    is ActivitiesUpdate.Loaded ->
                        sendEachDay(update.activities.map { it.startedAtEpochMillis }) { send(it) }
                    ActivitiesUpdate.Failed -> send(null)
                }
            }
        }.distinctUntilChanged()

    private suspend fun sendEachDay(startedAtEpochMillis: List<Long>, send: suspend (Streak?) -> Unit) {
        do {
            val now = clock.nowMillis()
            val streak = calculateStreak(startedAtEpochMillis, now, timeZone)
            send(streak)
            // Without a streak only an activity dated after now can bring one with a later day.
            val canChange = streak != null || startedAtEpochMillis.any { it > now }
            if (canChange) delay((timeZone.nextLocalDayStartAfter(now) - now).coerceAtLeast(MIN_WAIT_MILLIS))
        } while (canChange)
    }

    private companion object {
        /** Never a busy loop, whatever the clock or the zone answers. */
        const val MIN_WAIT_MILLIS = 1_000L
    }
}
