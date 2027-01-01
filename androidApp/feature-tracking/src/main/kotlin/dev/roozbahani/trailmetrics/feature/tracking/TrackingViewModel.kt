package dev.roozbahani.trailmetrics.feature.tracking

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.toUiError
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RouteProgress
import dev.roozbahani.trailmetrics.domain.model.TrackingControls
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.model.availableControls
import dev.roozbahani.trailmetrics.domain.model.canBeSaved
import dev.roozbahani.trailmetrics.domain.model.displayedElapsedMillis
import dev.roozbahani.trailmetrics.domain.model.isWaitingForFirstFix
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.DrawnPath
import dev.roozbahani.trailmetrics.domain.tracking.StopRequest
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.clearSavedSession
import dev.roozbahani.trailmetrics.domain.tracking.closeStopRequest
import dev.roozbahani.trailmetrics.domain.tracking.requestStop
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ShownSpeed
import dev.roozbahani.trailmetrics.domain.usecase.SpeedKind
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.usecase.sessionMetrics
import dev.roozbahani.trailmetrics.domain.usecase.shownSpeed
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.DelicateCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

class TrackingViewModel(
    private val trackingSessionManager: TrackingSessionManager,
    private val userProfileRepository: UserProfileRepository,
    private val trackingMetricsUseCase: TrackingMetricsUseCase,
    private val saveActivityUseCase: SaveActivityUseCase,
    private val activityType: ActivityType,
    private val plannedRoutePoints: List<Coordinates>,
    private val startPoint: Coordinates,
    private val clock: Clock,
    private val snapshotFileDeleter: SnapshotFileDeleter,
    mapViewModeRepository: MapViewModeRepository,
    compassRepository: CompassRepository,
    savedStateHandle: SavedStateHandle
) : ViewModel() {

    private val recordingStart = RecordingStart(trackingSessionManager, savedStateHandle)

    /**
     * Set synchronously by [finish] before the save is launched, so a second Finish (a double tap)
     * can't save the session again. Cleared by [start] for a new session, and if the save fails. The screen
     * reads it as [TrackingScreenState.isSaveStarted]. While it is set, nothing changes or ends the session being
     * saved: no Discard, no Resume, and the stop sheet stays open.
     */
    private val isSessionSaved = MutableStateFlow(false)

    /**
     * The snapshot file of the Finish whose save is running or has succeeded: a saved activity
     * references it, so it is never deleted. Cleared by [start].
     */
    private var snapshotInUse: String? = null

    /**
     * The snapshot file kept after a Finish that did not save, so the retry reuses it instead of
     * writing a new one. Deleted by [onCleared] if no retry used it, by [discard] (no retry follows it), and once
     * a Paused session records on, because the picture then lacks the new part of the path.
     */
    private val retainedSnapshotPath = MutableStateFlow<String?>(null)

    /** Why the last save from the stop sheet failed: the sheet's window covers the snackbar, so the sheet shows it. */
    private val stopSheetError = MutableStateFlow<RouteUiError?>(null)

    /**
     * The Paused session that [discard] is ending. `discard()` of the manager passes through Finished until the store
     * is cleared; [state] shows this session instead, so no Finish card appears. Set before the manager's state
     * changes and read on the main thread like it, so no state is built from the one without the other.
     */
    private var discardedPausedSession: TrackingState.Paused? = null

    /** Set by [discard], which leaves the screen itself, so the session's end is not taken for one from elsewhere. */
    private var isDiscarding = false

    private val _userProfile = MutableStateFlow<UserProfile?>(null)

    private val _events = Channel<TrackingEvent>(Channel.BUFFERED)

    private val mapViewChoice = MapViewChoice(mapViewModeRepository, viewModelScope) {
        _events.send(TrackingEvent.ShowError(RouteUiError.General))
    }

    /**
     * Where the phone points while the map is in 3D; null in 2D and while the compass gives none. Collected by the Root
     * only while the screen is visible, which is what runs the sensor. Apart from [state], as
     * [displayedElapsedMillis] is: it changes many times a second.
     */
    val compassHeading: Flow<Double?> = compassRepository.headingWhile(
        isNeeded = mapViewChoice.mode.map { it == MapViewMode.ThreeD },
        near = { trackingSessionManager.currentState.value.sessionMetrics()?.path?.lastOrNull() ?: startPoint }
    )

    /** As the manager's `locationIssues`: an issue that nothing collects is dropped. */
    private val locationIssueEvents = MutableSharedFlow<TrackingEvent>(extraBufferCapacity = 1)

    /** True until the stored session has been loaded (or the load failed): nothing starts before. */
    private val isRestoring = MutableStateFlow(true)

    init {
        // Collected here, not only in [events]: an empty session also ends while the screen is not visible.
        viewModelScope.launch {
            trackingSessionManager.locationIssues.collect { issue ->
                if (!recordingStart.endEmptySession(issue)) {
                    locationIssueEvents.tryEmit(
                        if (issue is RouteError.MissingLocationPermission) {
                            TrackingEvent.RequestLocationPermission
                        } else {
                            TrackingEvent.ShowError(issue.toUiError())
                        }
                    )
                }
            }
        }
        viewModelScope.launch {
            var isReadFailed = false
            try {
                // A live session (a new ViewModel over a running manager) is returned as it is, not replaced.
                trackingSessionManager.restore()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                isReadFailed = true
            }
            recordingStart.onStoredSessionRead(isReadFailed)
            isRestoring.value = false
            combine(trackingSessionManager.currentState, isSessionSaved) { _, isSaved -> isSaved }.collect {
                recordingStart.onSessionChanged(isLeaving = isSessionSaved.value || isDiscarding)
            }
        }
    }

    init {
        // Collected, not only done in [leavePause]: the notification's Resume records on without this screen.
        viewModelScope.launch {
            trackingSessionManager.currentState.filter { it is TrackingState.Tracking }.collect {
                stopSheetError.value = null
                deleteRetainedSnapshot()
            }
        }
    }

    private val initialProfileLoad: Job = viewModelScope.launch {
        try {
            _userProfile.value = userProfileRepository.getUserProfile()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // Without a profile there are no calories; Finish reads the profile again.
            _events.send(TrackingEvent.ShowError(RouteUiError.General))
        }
    }

    /**
     * The elapsed time the screen shows (`displayedElapsedMillis`, `domain`'s rule), apart from [state], so a tick
     * recomposes only what reads it (the metrics panel), not the whole screen. The session manager emits only on
     * location events and controls, so while Tracking the time is computed again at each full second of the shown
     * time; in any other state once. `collectLatest` cancels the ticking at the next state, and it ends with the
     * last collector (`WhileSubscribed`, [viewModelScope]). Display only; the recorded time is the metrics'
     * `elapsedMillis`.
     */
    private val elapsedTicks: Flow<Long> = channelFlow {
        trackingSessionManager.currentState.collectLatest { trackingState ->
            when (trackingState) {
                is TrackingState.Tracking -> while (true) {
                    val shown = trackingState.displayedElapsedMillis(clock.elapsedRealtimeMillis())
                    send(shown)
                    delay(MILLIS_PER_SECOND - shown % MILLIS_PER_SECOND)
                }
                TrackingState.Idle, is TrackingState.Paused, is TrackingState.Finished ->
                    send(trackingState.displayedElapsedMillis(clock.elapsedRealtimeMillis()))
            }
        }
    }

    /**
     * [elapsedTicks] for the Root, which reads it only in `MetricsDisplay` (through
     * [TrackingScreenState.shownElapsedMillis]). It starts from the manager's current state, read once here, so the
     * first read before the first tick is the session's time, not 0.
     */
    val displayedElapsedMillis: StateFlow<Long> = elapsedTicks.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(5_000L),
        initialValue = trackingSessionManager.currentState.value.displayedElapsedMillis(clock.elapsedRealtimeMillis())
    )

    private val initialState = TrackingScreenState(
        plannedRoutePoints = plannedRoutePoints,
        drawnPath = DrawnPath.of(plannedRoutePoints),
        isRestoring = true,
        // Read here too, so the first frame is not in the other view.
        knownMapViewMode = mapViewModeRepository.mapViewMode.value
    )

    /**
     * The state before the next one. Kept here and not in the flow, which starts again when the app comes back from the
     * background: it would first show [initialState], a screen without its session.
     */
    private var lastState = initialState

    /**
     * Conflated, as a `StateFlow` is: a screen that is slower than the updates gets the latest state, never a queue of
     * them (`tm-robustness` P4). Each state's [TrackingScreenState.drawnPath] goes on from the one of the state before,
     * so a new point costs one step and gives the map one new line to draw, not the whole path.
     */
    val state: StateFlow<TrackingScreenState> = combine(
        trackingSessionManager.currentState,
        trackingSessionManager.routeProgress,
        _userProfile,
        combine(
            retainedSnapshotPath,
            isSessionSaved,
            isRestoring,
            trackingSessionManager.stopRequest,
            stopSheetError,
            ::ScreenStatus
        ),
        combine(recordingStart.status, mapViewChoice.mode, ::Pair)
    ) { managerState, routeProgress, userProfile, status, (startStatus, mapViewMode) ->
        val trackingState = when (managerState) {
            is TrackingState.Finished -> discardedPausedSession ?: managerState
            is TrackingState.Paused -> recordingStart.endingSession ?: managerState
            TrackingState.Idle, is TrackingState.Tracking -> managerState
        }
        val isIdle = managerState is TrackingState.Idle
        val calories = trackingMetricsUseCase(trackingState, activityType, userProfile?.weightKg).calories

        TrackingScreenState(
            trackingState = trackingState,
            calories = calories,
            plannedRoutePoints = plannedRoutePoints,
            routeProgress = routeProgress,
            retainedSnapshotPath = status.retainedSnapshotPath,
            isSaveStarted = status.isSaveStarted,
            isRestoring = status.isRestoring,
            stopRequest = status.stopRequest,
            stopSheetError = status.stopSheetError,
            isStartDue = startStatus.isDue && isIdle,
            notStartedReason = startStatus.notStartedReason.takeIf { isIdle },
            isSessionGone = startStatus.isSessionGone,
            knownMapViewMode = mapViewMode
        )
    }.map { next ->
        next.copy(
            drawnPath = next.currentMetrics?.let(lastState.drawnPath::after) ?: initialState.drawnPath
        ).also { lastState = it }
    }.stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(5_000L),
        initialValue = initialState
    )

    // Location issues of a session that goes on keep the session manager's SharedFlow delivery (dropped while nothing
    // collects); only events the ViewModel originates go through the Channel.
    //
    // The unsaved-session warning comes from the manager's StateFlow, not the Channel: each collector, so each new Root
    // (a recreated Activity keeps this ViewModel), gets it again while it is raised, until the Root reports it shown
    // (TrackingAction.SessionNotSavedShown). A StateFlow repeats no value, so one collector gets it once.
    val events: Flow<TrackingEvent> = merge(
        _events.receiveAsFlow(),
        trackingSessionManager.unsavedSessionWarning.isRaised.filter { it }.map { TrackingEvent.ShowSessionNotSaved },
        locationIssueEvents
    )

    fun onAction(action: TrackingAction) {
        when (action) {
            is TrackingAction.Start -> start(action.startCoordinates)
            is TrackingAction.LocationPermissionGranted -> start(action.startCoordinates)
            TrackingAction.LocationRequested -> recordingStart.onLocationRequested()
            TrackingAction.Pause -> trackingSessionManager.pause()
            TrackingAction.Resume -> leavePause { resume() }
            TrackingAction.Stop -> trackingSessionManager.requestStop()
            TrackingAction.CloseStopSheet -> leavePause { closeStopRequest() }
            TrackingAction.Discard -> discard()
            is TrackingAction.Finish -> finish(action.snapshotFilePath)
            TrackingAction.SwitchMapView -> mapViewChoice.switch()
            TrackingAction.SessionNotSavedShown -> trackingSessionManager.unsavedSessionWarning.markShown()
        }
    }

    private fun start(startCoordinates: Coordinates) {
        // A stored or unsaved session is never replaced: its first save would overwrite the stored one.
        val canStart = trackingSessionManager.currentState.value.availableControls(isRestoring.value).canStart
        if (!canStart || !recordingStart.isAllowed) return
        snapshotInUse = null
        discardedPausedSession = null
        isDiscarding = false
        recordingStart.onStarted()
        trackingSessionManager.start(startCoordinates, activityType, plannedRoutePoints)
        // After the start: Idle with no save running would be a session that ended elsewhere.
        isSessionSaved.value = false
    }

    /**
     * Resume, or closing the stop sheet. Does nothing while a save runs, nor over a session that is not Paused:
     * `resume()` starts the location updates and the service whatever the state is, and the screen still shows
     * [discardedPausedSession] while the manager ends it.
     */
    private fun leavePause(answer: TrackingSessionManager.() -> Unit) {
        if (isSessionSaved.value || trackingSessionManager.currentState.value !is TrackingState.Paused) return
        trackingSessionManager.answer()
        stopSheetError.value = null
    }

    /**
     * The user deletes a finished session, or the paused one of the open stop sheet, instead of saving it, and the
     * screen leaves for the previous one ([TrackingEvent.Discarded]; owner decision of 2026-11-28, it used to stay
     * with Start offered). The discard is started first: its clear is not cancelled when the screen and this ViewModel
     * are gone. Nothing happens, and the screen stays, while a save runs ([isSessionSaved]): the save then clears it.
     */
    private fun discard() {
        if (isSessionSaved.value || discardedPausedSession != null) return
        when (val session = trackingSessionManager.currentState.value) {
            TrackingState.Idle, is TrackingState.Tracking -> return
            is TrackingState.Paused -> {
                if (trackingSessionManager.stopRequest.value == null) return
                discardedPausedSession = session
            }
            is TrackingState.Finished -> Unit
        }
        isDiscarding = true
        stopSheetError.value = null
        deleteRetainedSnapshot()
        viewModelScope.launch { trackingSessionManager.discard() }
        viewModelScope.launch { _events.send(TrackingEvent.Discarded) }
    }

    /**
     * Saves the session as an activity: a finished one, or the paused one of the stop sheet as it is, which stays
     * Paused and stored until the activity is saved, so a failed save leaves the sheet open over it.
     */
    @OptIn(DelicateCoroutinesApi::class) // ATOMIC is the point: see at the launch
    private fun finish(snapshotFilePath: String?) {
        val session = trackingSessionManager.currentState.value
        val metrics = session.takeIf { it.canBeSaved() && discardedPausedSession == null }?.sessionMetrics()
        val loadedProfile = _userProfile.value
        // The first load is still running: Finish does nothing, as before, and a later tap works.
        val isProfileLoading = loadedProfile == null && initialProfileLoad.isActive
        if (isSessionSaved.value || metrics == null || isProfileLoading) {
            deleteIfUnreferenced(snapshotFilePath)
            return
        }
        // A retry reuses the file the failed Finish kept; a file handed in again is surplus.
        val path = retainedSnapshotPath.value ?: snapshotFilePath
        snapshotInUse = path
        retainedSnapshotPath.value = null
        stopSheetError.value = null
        isSessionSaved.value = true
        val startedAtEpochMillis = trackingSessionManager.sessionDetails.value?.startedAtEpochMillis
            // A session stored by an older version has no start time: this is an estimate, the wall clock now
            // minus the time the session ran.
            ?: (clock.nowMillis() - metrics.elapsedMillis)
        deleteIfUnreferenced(snapshotFilePath)
        // The notification's Resume does nothing meanwhile: it cannot see [isSessionSaved].
        trackingSessionManager.sessionSave.begin()
        // ATOMIC: the mark outlives this screen, so the launch must reach its end() even when the scope is cancelled.
        viewModelScope.launch(start = CoroutineStart.ATOMIC) {
            try {
                val userProfile = loadedProfile ?: readProfileAgain()
                if (userProfile == null) {
                    keepForRetry(session, path)
                    return@launch
                }
                saveActivityUseCase(
                    activityType = activityType,
                    plannedRoutePoints = plannedRoutePoints,
                    metrics = metrics,
                    weightKg = userProfile.weightKg,
                    startedAtEpochMillis = startedAtEpochMillis,
                    snapshotFilePath = path
                )
                // Only now is the recorded data safe elsewhere; a failed save above keeps the stored session.
                trackingSessionManager.clearSavedSession()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                keepForRetry(session, path)
                return@launch
            } finally {
                trackingSessionManager.sessionSave.end()
            }
            _events.send(TrackingEvent.Saved)
        }
    }

    /** The save of [session] failed: shows the error where the user can see it and allows a retry. */
    private suspend fun keepForRetry(session: TrackingState, snapshotFilePath: String?) {
        isSessionSaved.value = false
        snapshotInUse = null
        retainedSnapshotPath.value = snapshotFilePath
        if (session is TrackingState.Paused) {
            stopSheetError.value = RouteUiError.General
        } else {
            _events.send(TrackingEvent.ShowError(RouteUiError.General))
        }
    }

    private fun deleteRetainedSnapshot() {
        retainedSnapshotPath.value?.let(::deleteSnapshotFile)
        retainedSnapshotPath.value = null
    }

    /** The screen only produces snapshot files; whether one is kept or deleted is decided here. */
    private fun deleteIfUnreferenced(snapshotFilePath: String?) {
        if (snapshotFilePath != null &&
            snapshotFilePath != snapshotInUse &&
            snapshotFilePath != retainedSnapshotPath.value
        ) {
            deleteSnapshotFile(snapshotFilePath)
        }
    }

    /**
     * ATOMIC: [onCleared] deletes a retained file after [viewModelScope] is cancelled, and the launch
     * must still start then. The deleter's delete is not cancellable, so it then completes.
     */
    @OptIn(DelicateCoroutinesApi::class) // ATOMIC is the point: see above
    private fun deleteSnapshotFile(path: String) {
        viewModelScope.launch(start = CoroutineStart.ATOMIC) { snapshotFileDeleter.delete(path) }
    }

    override fun onCleared() {
        retainedSnapshotPath.value?.let(::deleteSnapshotFile)
        super.onCleared()
    }

    private suspend fun readProfileAgain(): UserProfile? =
        userProfileRepository.getUserProfile().also { _userProfile.value = it }
}

private const val MILLIS_PER_SECOND = 1_000L

/** The parts of [TrackingScreenState] beside the session itself; `combine` takes five flows at most. */
private data class ScreenStatus(
    val retainedSnapshotPath: String?,
    val isSaveStarted: Boolean,
    val isRestoring: Boolean,
    val stopRequest: StopRequest?,
    val stopSheetError: RouteUiError?
)

/** Named to avoid colliding with the domain [TrackingState] it wraps. */
data class TrackingScreenState(
    val trackingState: TrackingState = TrackingState.Idle,
    val calories: Double? = null,
    val plannedRoutePoints: List<Coordinates> = emptyList(),
    val routeProgress: RouteProgress? = null,
    /** Set after a save that failed: the screen sends this file again instead of a new one. */
    val retainedSnapshotPath: String? = null,
    /**
     * True from a Finish's save on, until it fails or a new session starts (so also after a save that succeeded, while
     * the screen leaves): Discard and the stop sheet's other answers are not offered meanwhile.
     */
    val isSaveStarted: Boolean = false,
    /** True until the stored session has been loaded; nothing starts meanwhile. */
    val isRestoring: Boolean = false,
    /**
     * How the map shows the recorded path: its lines, the location and its direction, on the planned route while the
     * session is near it. For the drawing only; every number comes from [currentMetrics].
     */
    val drawnPath: DrawnPath = DrawnPath.of(emptyList()),
    /** `domain`'s open Stop request, the only source of the stop sheet's visibility ([isStopSheetShown]). */
    val stopRequest: StopRequest? = null,
    /** Why the last save from the stop sheet failed; null once another starts or the sheet is answered. */
    val stopSheetError: RouteUiError? = null,
    /** The screen was opened to record and nothing was asked yet: it asks for location and starts, once. */
    val isStartDue: Boolean = false,
    /** Why no session runs, or null: the message of the not-started state, in which Start is offered. */
    val notStartedReason: NotStartedReason? = null,
    /** The session this screen showed was ended by something else: the screen is left. */
    val isSessionGone: Boolean = false,
    /** The chosen view of the map; null until the stored choice is read. */
    val knownMapViewMode: MapViewMode? = null
) {
    val mapViewMode: MapViewMode
        get() = knownMapViewMode ?: MapViewMode.ThreeD

    val currentPath: List<Coordinates>
        get() = trackingState.sessionMetrics()?.path.orEmpty()

    val currentMetrics: TrackingMetrics?
        get() = trackingState.sessionMetrics()

    /** The place the map follows: before the first fix it is where the session was started; null without a session. */
    val followedPlace: Coordinates?
        get() = drawnPath.location ?: currentPath.lastOrNull()

    /**
     * The speed the metrics panel shows: `domain`'s rule (current while Tracking, the average once it stops), and 0
     * while no fix has come.
     */
    val shownSpeed: ShownSpeed?
        get() = if (isWaitingForFirstFix) ShownSpeed(SpeedKind.Current, 0f) else trackingState.shownSpeed()

    val shownCalories: Double?
        get() = if (isWaitingForFirstFix) 0.0 else calories

    /** The session records but has no location yet (`domain`'s rule): the card shows zeros. */
    val isWaitingForFirstFix: Boolean
        get() = trackingState.isWaitingForFirstFix()

    /**
     * The traveled segment of the planned route the map draws: only while no recorded line is drawn. Once one is,
     * the recorded lines alone show the way travelled, and the planned route stays gray under them; drawing both gave
     * a doubled ring, as the two lines differ a little.
     */
    val traveledSegmentToDraw: List<Coordinates>
        get() = if (drawnPath.lines.isNotEmpty()) emptyList() else routeProgress?.traveledSegment.orEmpty()

    /** The controls the user may use now: the rules are `domain`'s, this only asks (`availableControls`). */
    private val controls: TrackingControls
        get() = trackingState.availableControls(isRestoring)

    /** Only in the not-started state: a screen opened to record starts by itself. */
    val canStart: Boolean
        get() = controls.canStart && notStartedReason != null

    val canPause: Boolean
        get() = controls.canPause

    /** Pause is shown, but there is nothing to pause before the first fix. */
    val isPauseEnabled: Boolean
        get() = canPause && !isWaitingForFirstFix

    val canResume: Boolean
        get() = controls.canResume

    val canStop: Boolean
        get() = controls.canStop

    val canSave: Boolean
        get() = controls.canSave

    val canDiscard: Boolean
        get() = controls.canDiscard

    /**
     * The request belongs to a Paused session; the two arrive from two flows, so for a moment after a Resume the
     * request can still be here with a Tracking session, over which no sheet is drawn.
     */
    val isStopSheetShown: Boolean
        get() = stopRequest != null && trackingState is TrackingState.Paused

    /** Whether the stop sheet offers Save (`domain`'s rule); without it the sheet says why. */
    val canSaveFromStopSheet: Boolean
        get() = trackingState.canBeSaved()

    /**
     * The time the Time cell shows, given the latest [tick] of `TrackingViewModel.displayedElapsedMillis`. The tick
     * and this state come from two collectors, so at a state change one can arrive before the other: outside
     * Tracking the time is this state's own recorded time, and while Tracking the tick, never less than the recorded
     * time. So a Pause, a Stop or a fix never shows the tick of the state before it.
     */
    fun shownElapsedMillis(tick: Long): Long = when (trackingState) {
        is TrackingState.Tracking -> maxOf(tick, trackingState.metrics.elapsedMillis)
        TrackingState.Idle, is TrackingState.Paused, is TrackingState.Finished ->
            trackingState.sessionMetrics()?.elapsedMillis ?: 0L
    }
}

sealed interface TrackingAction {
    data class Start(val startCoordinates: Coordinates) : TrackingAction
    data class LocationPermissionGranted(val startCoordinates: Coordinates) : TrackingAction

    /** The screen has just asked for location, for a start; when it was granted already, the session runs by now. */
    data object LocationRequested : TrackingAction
    data object Pause : TrackingAction
    data object Resume : TrackingAction

    /** The Stop button or Back during a session: pauses it and opens the stop sheet. */
    data object Stop : TrackingAction

    /** The stop sheet was closed without an answer: the session goes on as it was before [Stop]. */
    data object CloseStopSheet : TrackingAction

    data object SwitchMapView : TrackingAction

    /** Finish on the completed card, or Save on the stop sheet. */
    data class Finish(val snapshotFilePath: String?) : TrackingAction

    /** The user confirmed deleting the finished session, or the paused one of the stop sheet, without saving it. */
    data object Discard : TrackingAction

    /** The screen showed [TrackingEvent.ShowSessionNotSaved]: the warning is not shown again for this session. */
    data object SessionNotSavedShown : TrackingAction
}

sealed interface TrackingEvent {
    data object RequestLocationPermission : TrackingEvent
    data class ShowError(val error: RouteUiError) : TrackingEvent

    /** Saving the in-progress session failed: the recording may not be saved. Once per session. */
    data object ShowSessionNotSaved : TrackingEvent
    data object Saved : TrackingEvent

    /** The session was discarded, from the finish card or the stop sheet: the screen leaves. */
    data object Discarded : TrackingEvent
}
