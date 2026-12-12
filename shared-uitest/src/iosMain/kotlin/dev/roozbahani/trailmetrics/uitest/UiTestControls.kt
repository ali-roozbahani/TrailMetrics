package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import org.koin.mp.KoinPlatform

/**
 * What a UI test reads and drives in one launch started by [doInitKoinIosForUiTest].
 *
 * The counters are incremented by the fakes on whatever thread their coroutine runs on and read
 * from the main thread. Each one is a [MutableStateFlow] incremented with [update], an atomic
 * compare-and-set, so no increment is lost and a read always sees a whole value.
 */
class UiTestControls internal constructor(private val scenario: UiTestScenario) {
    private val directionsRequests = MutableStateFlow(0)
    private val directionsCompleted = MutableStateFlow(0)
    private val saves = MutableStateFlow(0)
    private val deletes = MutableStateFlow(0)
    private val gate = CompletableDeferred<Unit>()
    private val locationIssueReported = MutableStateFlow(false)
    private val preparedStores = MutableStateFlow(0)

    /** `getClosedRoute` calls received, counted on entry, before any hold. */
    val directionsRequestCount: Int get() = directionsRequests.value

    /** `getClosedRoute` calls that returned a route. */
    val directionsCompletedCount: Int get() = directionsCompleted.value

    /** `saveActivity` calls that completed and added an activity. */
    val saveCount: Int get() = saves.value

    /** `deleteActivity` calls that completed without failing. */
    val deleteCount: Int get() = deletes.value

    /** Whether the session manager's unsaved-session warning is raised (not yet shown by a screen). */
    val isSessionWarningRaised: Boolean
        get() = KoinPlatform.getKoin().get<TrackingSessionManager>().unsavedSessionWarning.isRaised.value

    /**
     * Whether every production store of a scenario that seeds or clears them at launch (the session store of
     * [UiTestScenario.PausedSessionInRoomStore], the session store and the route-draft store of
     * [UiTestScenario.ClearedRoomSessionStore], the route-draft store of [UiTestScenario.PlannedRouteInRoomStore])
     * has done so in this launch; always false in the other scenarios, [UiTestScenario.ThemeInUserDefaults] included,
     * whose theme is cleared before the launch's first screen.
     */
    val isSessionStorePrepared: Boolean
        get() = scenario.preparedStoreCount > 0 && preparedStores.value >= scenario.preparedStoreCount

    /** Completes every held call. Calls made after this are not held. */
    fun releaseHeldCalls() {
        gate.complete(Unit)
    }

    internal suspend fun awaitReleaseIfHeld(call: UiTestHeldCall) {
        if (scenario.heldCall == call) gate.await()
    }

    /** Whether the location fake of [UiTestScenario.LocationIssueThenFailedSessionSave] has reported its issue. */
    internal val hasReportedLocationIssue: Boolean get() = locationIssueReported.value

    internal fun markLocationIssueReported() {
        locationIssueReported.value = true
    }

    internal fun markSessionStorePrepared() {
        preparedStores.update { it + 1 }
    }

    internal fun countDirectionsRequest() = directionsRequests.update { it + 1 }

    internal fun countDirectionsCompleted() = directionsCompleted.update { it + 1 }

    internal fun countSave() = saves.update { it + 1 }

    internal fun countDelete() = deletes.update { it + 1 }
}
