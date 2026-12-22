package dev.roozbahani.trailmetrics.core.testing

import dev.roozbahani.trailmetrics.domain.usecase.ObserveActivitiesUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveStreakUseCase

/** The real use case over an empty history, for a test that is not about the streak: no pill, no wait for midnight. */
fun noStreak(): ObserveStreakUseCase = ObserveStreakUseCase(
    observeActivitiesUseCase = ObserveActivitiesUseCase(
        FakeActivityHistoryRepository().apply { setActivities(emptyList()) }
    ),
    clock = FakeClock(),
    timeZone = FakeLocalTimeZone()
)
