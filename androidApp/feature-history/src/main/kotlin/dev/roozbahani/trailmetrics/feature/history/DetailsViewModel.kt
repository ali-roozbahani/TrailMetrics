package dev.roozbahani.trailmetrics.feature.history

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.usecase.RepeatRouteUseCase
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

class DetailsViewModel(
    private val activityId: Long,
    private val activityHistoryRepository: ActivityHistoryRepository,
    private val snapshotFileDeleter: SnapshotFileDeleter,
    private val repeatRouteUseCase: RepeatRouteUseCase
) : ViewModel() {

    private val _state = MutableStateFlow(DetailsState())
    val state: StateFlow<DetailsState> = _state.asStateFlow()

    private val _events = Channel<DetailsEvent>(Channel.BUFFERED)
    val events: Flow<DetailsEvent> = _events.receiveAsFlow()

    /**
     * Set synchronously before the delete is launched, so a second confirmation (a double tap)
     * can't delete again or send a second Deleted. Cleared if the delete fails.
     */
    private var isDeleteStarted = false

    /**
     * Set synchronously by the first tap on Repeat route, so a double tap opens the Route tab once. Cleared when the
     * screen is shown again: it stays open in the History tab, and the route can be repeated from it once more.
     */
    private var isRepeatStarted = false

    init {
        viewModelScope.launch {
            val activity = try {
                activityHistoryRepository.getActivity(activityId)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                _events.send(DetailsEvent.ShowError(RouteUiError.General))
                null
            }
            _state.update { it.copy(activity = activity, isLoading = false) }
        }
    }

    fun onAction(action: DetailsAction) {
        when (action) {
            DetailsAction.DeleteConfirmed -> deleteActivity()
            DetailsAction.RepeatRouteClicked -> repeatRoute()
            DetailsAction.ScreenShown -> isRepeatStarted = false
        }
    }

    private fun repeatRoute() {
        val activity = _state.value.activity ?: return
        if (isRepeatStarted) return
        isRepeatStarted = true
        viewModelScope.launch {
            if (repeatRouteUseCase(activity)) _events.send(DetailsEvent.OpenRoute) else isRepeatStarted = false
        }
    }

    private fun deleteActivity() {
        if (isDeleteStarted) return
        isDeleteStarted = true
        viewModelScope.launch {
            try {
                activityHistoryRepository.deleteActivity(activityId)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Keep the snapshot file: the record that references it was not deleted.
                isDeleteStarted = false
                _events.send(DetailsEvent.ShowError(RouteUiError.General))
                return@launch
            }
            snapshotFileDeleter.delete(_state.value.activity?.snapshotFilePath)
            _events.send(DetailsEvent.Deleted)
        }
    }
}

data class DetailsState(
    val activity: ActivityRecord? = null,
    val isLoading: Boolean = true
)

sealed interface DetailsAction {
    data object DeleteConfirmed : DetailsAction
    data object RepeatRouteClicked : DetailsAction

    /** The screen is visible: opened, or back from the Route tab or the background. */
    data object ScreenShown : DetailsAction
}

sealed interface DetailsEvent {
    data object Deleted : DetailsEvent

    /** The activity's route is ready for the Route tab, which takes it itself. */
    data object OpenRoute : DetailsEvent
    data class ShowError(val error: RouteUiError) : DetailsEvent
}
