package dev.roozbahani.trailmetrics

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.roozbahani.trailmetrics.core.navigation.AppRoute
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

private const val TAG = "SavedSessionOffer"

/** The session that survived process death as the Tracking route that shows it; null when none or consumed. */
data class SavedSessionOfferState(val offer: AppRoute.Tracking? = null)

sealed interface SavedSessionOfferAction {
    /** The nav host navigated to the offer or found the back stack already on the Tracking screen. */
    data object OfferConsumed : SavedSessionOfferAction

    /** The user asked for the running session (the notification's body): offer it again. */
    data object OpenLiveSession : SavedSessionOfferAction

    /**
     * The notification's Stop (MainActivity checked its secret): discard the session. It runs in the application
     * scope, not in [androidx.lifecycle.viewModelScope]: the Activity, and this ViewModel with it, may be gone
     * before the stored session is cleared.
     */
    data object DiscardSession : SavedSessionOfferAction
}

sealed interface SavedSessionOfferEvent {
    /** The stored session could not be read: nothing is offered, and it stays stored for the next start. */
    data object RestoreFailed : SavedSessionOfferEvent

    /**
     * The notification's Stop could not discard the session: the screen is back on Route, and the session stays stored
     * and is offered again by the next restore.
     */
    data object DiscardFailed : SavedSessionOfferEvent
}

/**
 * Restores the stored tracking session once, when the app starts, and offers a [TrackingState.Paused],
 * [TrackingState.Finished] or (the service outlived the Activity) still [TrackingState.Tracking] one with a
 * recorded path as a navigation target. [SavedSessionOfferAction.OpenLiveSession] offers the current one again.
 * The offer stays in [state] until [SavedSessionOfferAction.OfferConsumed], so a recreated Activity or a
 * recomposition does not lose it and the ViewModel never offers it a second time.
 * [SavedSessionOfferAction.DiscardSession] drops the offer and discards the session in [applicationScope], the
 * process-wide scope.
 */
class SavedSessionOfferViewModel(
    private val trackingSessionManager: TrackingSessionManager,
    private val logger: Logger,
    private val applicationScope: CoroutineScope
) : ViewModel() {

    private val _state = MutableStateFlow(SavedSessionOfferState())
    val state: StateFlow<SavedSessionOfferState> = _state.asStateFlow()

    private val _events = Channel<SavedSessionOfferEvent>(Channel.BUFFERED)
    val events: Flow<SavedSessionOfferEvent> = _events.receiveAsFlow()

    init {
        viewModelScope.launch {
            try {
                _state.value = SavedSessionOfferState(offerFor(trackingSessionManager.restore()))
            } catch (e: CancellationException) {
                throw e
            } catch (expected: Exception) {
                logger.debug(TAG, "Restoring the stored session failed: ${expected::class.simpleName}")
                _events.send(SavedSessionOfferEvent.RestoreFailed)
            }
        }
    }

    fun onAction(action: SavedSessionOfferAction) {
        when (action) {
            SavedSessionOfferAction.OfferConsumed -> _state.update { SavedSessionOfferState() }
            SavedSessionOfferAction.OpenLiveSession ->
                _state.value = SavedSessionOfferState(offerFor(trackingSessionManager.currentState.value))
            SavedSessionOfferAction.DiscardSession -> discardSession()
        }
    }

    private fun discardSession() {
        // The session being discarded is not offered any more: a restore at creation can have offered the live session
        // just before the Root forwarded the Stop.
        _state.update { SavedSessionOfferState() }
        // Locals, so the coroutine that outlives this ViewModel does not hold it.
        val manager = trackingSessionManager
        val log = logger
        val events = _events
        applicationScope.launch {
            try {
                manager.discard()
            } catch (e: CancellationException) {
                throw e
            } catch (expected: Exception) {
                // The scope has no handler, so an uncaught failure would end the process. The screen is
                // already on its way back to Route; the stored session is offered again by the next restore, and
                // the user is told (tm-robustness E4). A buffered channel: trySend never suspends, and with the
                // ViewModel gone nothing collects it.
                log.debug(
                    TAG,
                    "Discarding the session from the notification Stop failed: ${expected::class.simpleName}"
                )
                events.trySend(SavedSessionOfferEvent.DiscardFailed)
            }
        }
    }

    private fun offerFor(restored: TrackingState): AppRoute.Tracking? {
        val metrics = when (restored) {
            is TrackingState.Paused -> restored.metrics
            is TrackingState.Finished -> restored.metrics
            is TrackingState.Tracking -> restored.metrics
            TrackingState.Idle -> return null
        }
        val startPoint = metrics.path.firstOrNull() ?: return null
        val details = trackingSessionManager.sessionDetails.value
        return AppRoute.Tracking(
            startPoint = startPoint,
            // The route the session was started on; empty for one stored before the plan was kept.
            plannedRoutePoints = details?.plannedRoute.orEmpty(),
            // A session stored before the type was saved has none: Running, this offer's own fallback (the Route
            // screen has no default type).
            selectedActivityType = details?.activityType ?: ActivityType.Running
        )
    }
}
