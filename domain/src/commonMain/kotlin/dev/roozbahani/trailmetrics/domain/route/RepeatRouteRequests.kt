package dev.roozbahani.trailmetrics.domain.route

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Hands the route of "Repeat route" from Detail to the Route screen, one instance for the app. State and not an event:
 * the Route screen may not exist yet when Detail asks. The newest request replaces one that was not taken.
 */
class RepeatRouteRequests {
    private val _pending = MutableStateFlow<RepeatedRoute?>(null)

    /** The route the Route screen has to show and has not taken yet. */
    val pending: StateFlow<RepeatedRoute?> = _pending.asStateFlow()

    internal fun request(route: RepeatedRoute) {
        _pending.value = route
    }

    /** The Route screen shows [route] now. False when a newer request replaced it, which [pending] then holds. */
    fun take(route: RepeatedRoute): Boolean = _pending.compareAndSet(expect = route, update = null)
}
