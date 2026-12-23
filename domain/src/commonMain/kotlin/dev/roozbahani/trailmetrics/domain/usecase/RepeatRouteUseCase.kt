package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.toRepeatedRoute
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext
import kotlin.coroutines.cancellation.CancellationException

/** "Repeat route" of Detail: leaves the activity's line and type for the Route screen in [RepeatRouteRequests]. */
class RepeatRouteUseCase(
    private val requests: RepeatRouteRequests,
    private val defaultDispatcher: CoroutineDispatcher
) {
    /** False, and nothing requested, when [ActivityRecord.canBeRepeated] is false; the caller opens Route on true. */
    @Throws(CancellationException::class)
    suspend operator fun invoke(activity: ActivityRecord): Boolean {
        // A recording of many hours has tens of thousands of points to simplify.
        val route = withContext(defaultDispatcher) { activity.toRepeatedRoute() } ?: return false
        requests.request(route)
        return true
    }
}
