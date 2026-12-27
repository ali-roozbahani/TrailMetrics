package dev.roozbahani.trailmetrics

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.roozbahani.trailmetrics.core.navigation.AppRoute
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.requestStopLiveOrStored
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

private const val TAG = "SavedSessionOffer"

/**
 * [offer]: the held session as the Tracking route that shows it; null when none or consumed. [offerNumber] tells two
 * offers of the same session apart: the second can come before the consumed first one has left the composition.
 */
data class SavedSessionOfferState(val offer: AppRoute.Tracking? = null, val offerNumber: Int = 0)

sealed interface SavedSessionOfferAction {
    /** The nav host navigated to the offer or found the back stack already on the Tracking screen. */
    data object OfferConsumed : SavedSessionOfferAction

    /** The user asked for the running session (the notification's body): offer it again. */
    data object OpenLiveSession : SavedSessionOfferAction

    /**
     * The notification's Stop (MainActivity checked its secret): opens the manager's Stop request, which pauses the
     * session, and offers the session, whose Tracking screen shows the stop sheet. Nothing is discarded.
     */
    data object StopSession : SavedSessionOfferAction
}

sealed interface SavedSessionOfferEvent {
    /** The stored session could not be read: nothing is offered, and it stays stored for the next start. */
    data object RestoreFailed : SavedSessionOfferEvent
}

/**
 * Restores the stored tracking session once, when the app starts, and offers a [TrackingState.Paused],
 * [TrackingState.Finished] or (the service outlived the Activity) still [TrackingState.Tracking] one with a
 * recorded path as a navigation target. [SavedSessionOfferAction.OpenLiveSession] offers the current one again.
 * The offer stays in [state] until [SavedSessionOfferAction.OfferConsumed], so a recreated Activity or a
 * recomposition does not lose it and the ViewModel never offers it a second time.
 * [SavedSessionOfferAction.StopSession] restores the session itself when this process does not hold it yet.
 */
class SavedSessionOfferViewModel(
    private val trackingSessionManager: TrackingSessionManager,
    private val logger: Logger
) : ViewModel() {

    private val _state = MutableStateFlow(SavedSessionOfferState())
    val state: StateFlow<SavedSessionOfferState> = _state.asStateFlow()

    private val _events = Channel<SavedSessionOfferEvent>(Channel.BUFFERED)
    val events: Flow<SavedSessionOfferEvent> = _events.receiveAsFlow()

    private val restoreAtLaunch: Job = offerSessionAfter { restore() }

    fun onAction(action: SavedSessionOfferAction) {
        when (action) {
            SavedSessionOfferAction.OfferConsumed -> _state.update { it.copy(offer = null) }
            SavedSessionOfferAction.OpenLiveSession -> offerHeldSession()
            SavedSessionOfferAction.StopSession -> {
                // The Stop reads the store itself: one read, one offer, and one message if it fails.
                restoreAtLaunch.cancel()
                offerSessionAfter { requestStopLiveOrStored() }
            }
        }
    }

    /** In [viewModelScope]: a Stop or restore cut off with the Activity has lost nothing, the session stays stored. */
    private fun offerSessionAfter(prepare: suspend TrackingSessionManager.() -> Unit): Job = viewModelScope.launch {
        try {
            trackingSessionManager.prepare()
            offerHeldSession()
        } catch (e: CancellationException) {
            throw e
        } catch (expected: Exception) {
            logger.debug(TAG, "Restoring the stored session failed: ${expected::class.simpleName}")
            _events.send(SavedSessionOfferEvent.RestoreFailed)
        }
    }

    private fun offerHeldSession() {
        val offer = offerFor(trackingSessionManager.currentState.value)
        _state.update { SavedSessionOfferState(offer, it.offerNumber + 1) }
    }

    private fun offerFor(session: TrackingState): AppRoute.Tracking? {
        val metrics = when (session) {
            is TrackingState.Paused -> session.metrics
            is TrackingState.Finished -> session.metrics
            is TrackingState.Tracking -> session.metrics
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
