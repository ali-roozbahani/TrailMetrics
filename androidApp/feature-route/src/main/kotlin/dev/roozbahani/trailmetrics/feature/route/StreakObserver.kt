package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.domain.usecase.ObserveStreakUseCase
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/**
 * Keeps [RouteState.streak] up to date once [restart] is called. The screen restarts it each time it comes back to the
 * foreground, because a running flow misses the time the device slept and a change of the clock or the time zone
 * ([ObserveStreakUseCase]). The old streak stays in the state until the new flow sends one.
 */
internal class StreakObserver(
    private val state: MutableStateFlow<RouteState>,
    private val scope: CoroutineScope,
    private val observeStreakUseCase: ObserveStreakUseCase
) {
    private var job: Job? = null

    fun restart() {
        job?.cancel()
        job = scope.launch {
            observeStreakUseCase().collect { streak -> state.update { it.copy(streak = streak) } }
        }
    }
}
