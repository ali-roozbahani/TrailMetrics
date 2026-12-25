package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RouteProgress
import dev.roozbahani.trailmetrics.domain.model.SessionEndedByItself
import dev.roozbahani.trailmetrics.domain.model.TrackingEvent
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.finishedState
import dev.roozbahani.trailmetrics.domain.model.pausedState
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.Logger
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.getAndUpdate
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlin.coroutines.cancellation.CancellationException

class TrackingSessionManager(
    private val locationRepository: LocationRepository,
    private val updateTrackingStateUseCase: UpdateTrackingStateUseCase,
    private val trackingServiceLauncher: TrackingServiceLauncher,
    private val speedCalculator: SpeedCalculator,
    private val clock: Clock,
    private val logger: Logger,
    private val trackingSessionStore: TrackingSessionStore,
    private val scope: CoroutineScope
) {
    private val _state = MutableStateFlow<TrackingState>(TrackingState.Idle)
    val currentState: StateFlow<TrackingState> = _state.asStateFlow()

    private val _sessionDetails = MutableStateFlow<SessionDetails?>(null)

    /**
     * The activity type, start time and planned route of the current session: set by [start] and by
     * [restore], null while idle.
     */
    val sessionDetails: StateFlow<SessionDetails?> = _sessionDetails.asStateFlow()

    private val _routeProgress = MutableStateFlow<RouteProgress?>(null)

    /**
     * Progress along the planned route after the latest fix of the session; null before the first fix, for
     * a session without a plan and while there is no session (after [clearSession] or [discard]; a finished
     * session that is not cleared keeps its progress). The manager ends the session by itself when the
     * route's end is reached.
     */
    val routeProgress: StateFlow<RouteProgress?> = _routeProgress.asStateFlow()

    private val _sessionsEndedByItself = Channel<SessionEndedByItself>(Channel.BUFFERED)

    /**
     * One event each time the manager ends a session by itself at the end of its planned route, after the
     * state is [TrackingState.Finished], with that state's distance and time. Never raised by [stop],
     * [discard], [discardLiveOrStored], [clearSession] or [restore]. Delivery: buffered, so an event with no
     * collector is kept until one collects (nothing is lost in this process), and each event goes to one
     * collector only, so collect it in one place.
     */
    val sessionsEndedByItself: Flow<SessionEndedByItself> = _sessionsEndedByItself.receiveAsFlow()

    private val _locationIssues = MutableSharedFlow<RouteError>(extraBufferCapacity = 1)
    val locationIssues: SharedFlow<RouteError> = _locationIssues.asSharedFlow()

    /**
     * Raised by the first failed save of the current session, at most once per session; [start], [stop] and
     * [clearSession] (so [discard] and a saved Finish too) clear it (owner decision of 2026-11-25).
     */
    val unsavedSessionWarning = UnsavedSessionWarning()

    private var consecutiveUnavailableCount = 0
    private var locationObservationJob: Job? = null

    // The route-completion rule of the current session. start() and restore() replace it as a whole, and
    // observeLocation() hands the value it reads to its collector, which never reads this field itself: a
    // collector that is still winding down when a new session starts keeps its own session's tracker.
    private var routeCompletion = SessionRouteCompletion(RouteCompletionTracker(emptyList()), hasPlan = false)

    internal val stopRequests = StopRequestHolder(_state)

    /**
     * The Stop the user has not answered yet, null while there is none. Opened by [requestStop] and
     * [requestStopLiveOrStored], over a [TrackingState.Paused] session only. [closeStopRequest] closes it, and so does
     * everything that answers it or ends the session: [start], [resume], [stop], [discard], [discardLiveOrStored],
     * [clearSavedSession], and a [clearSession] that ends the session. Not stored: after process death the session
     * is Paused with no request.
     */
    val stopRequest: StateFlow<StopRequest?> = stopRequests.current

    private val sessionSaver =
        SessionSaver(trackingSessionStore, _state, _sessionDetails, unsavedSessionWarning, logger)

    // Set when a session was discarded from memory (by clearSession, clearSavedSession or discardLiveOrStored):
    // this process's restore does not bring it back. A row left behind by a failed clear is for the next
    // process to restore, not this one, or the saved session would come back.
    private val isSessionDiscarded = MutableStateFlow(false)

    init {
        // Conflation is fine: the path is cumulative, so the latest state holds everything.
        scope.launch { with(sessionSaver) { _state.collect { persist(it) } } }
    }

    fun start(startPoint: Coordinates, activityType: ActivityType) {
        start(startPoint, activityType, emptyList())
    }

    /** As [start], for a session on [plannedRoute]; the plan is in [sessionDetails] and stored with the session. */
    fun start(startPoint: Coordinates, activityType: ActivityType, plannedRoute: List<Coordinates>) {
        consecutiveUnavailableCount = 0
        stopRequests.close()
        unsavedSessionWarning.startSession()
        _sessionDetails.value = SessionDetails(activityType, clock.nowMillis(), plannedRoute)
        speedCalculator.reset()
        routeCompletion = SessionRouteCompletion(
            tracker = RouteCompletionTracker(plannedRoute),
            hasPlan = plannedRoute.isNotEmpty()
        )
        _routeProgress.value = null
        _state.dispatch(updateTrackingStateUseCase, TrackingEvent.Start(startPoint, clock.elapsedRealtimeMillis()))
        observeLocation()
        trackingServiceLauncher.start()
    }

    fun pause() {
        locationObservationJob?.cancel()
        _state.dispatch(updateTrackingStateUseCase, TrackingEvent.Pause(clock.elapsedRealtimeMillis()))
    }

    /**
     * Starts the service launcher as [start] does: a session restored after process death has no service,
     * and in a live session the launcher is started a second time, which both launchers allow.
     */
    fun resume() {
        stopRequests.close()
        _state.dispatch(updateTrackingStateUseCase, TrackingEvent.Resume(clock.elapsedRealtimeMillis()))
        stopRequests.closeUnlessPaused()
        observeLocation()
        trackingServiceLauncher.start()
    }

    /** Ends the session; does nothing when it is [TrackingState.Idle] or already [TrackingState.Finished]. */
    fun stop() {
        if (_state.value is TrackingState.Idle || _state.value is TrackingState.Finished) return
        locationObservationJob?.cancel()
        // Before the dispatch: the save of the Finished state that follows must not raise it again.
        unsavedSessionWarning.endSession()
        stopRequests.close()
        _state.dispatch(updateTrackingStateUseCase, TrackingEvent.Stop(clock.elapsedRealtimeMillis()))
        stopRequests.closeUnlessPaused()
        trackingServiceLauncher.stop()
    }

    /**
     * The Live Activity's Stop: discards the session as the in-app Stop does ([discard]), also in a process the
     * system has just launched for it, where the session is only in the store ([restore] runs first when the
     * state is [TrackingState.Idle]). With no session it does nothing. Unlike [discard], the stored session is
     * cleared first, under the store's lock, and a failing load or clear is thrown with the session left as it
     * was, in memory and in the store, so the next launch offers it. Only after the clear is the session ended
     * in memory, straight to [TrackingState.Idle] (never through [TrackingState.Finished], so a screen that shows
     * the session sees it end, not a Finish card), with no [sessionDetails] and no [routeProgress]. Not cancelled
     * with the caller, as [discard].
     */
    @Throws(Exception::class, CancellationException::class)
    suspend fun discardLiveOrStored() {
        if (_state.value is TrackingState.Idle) restore()
        if (_state.value is TrackingState.Idle) return
        withContext(NonCancellable) {
            sessionSaver.storeMutex.withLock {
                trackingSessionStore.clear()
                locationObservationJob?.cancel()
                stopRequests.close()
                val discarded = _state.getAndUpdate { TrackingState.Idle }
                stopRequests.closeUnlessPaused()
                // A save of the discarded state still pending in the collector must not bring the session back.
                sessionSaver.clearedState = discarded
                if (discarded !is TrackingState.Finished) trackingServiceLauncher.stop()
                unsavedSessionWarning.endSession()
                isSessionDiscarded.value = true
                _sessionDetails.value = null
                _routeProgress.value = null
            }
        }
    }

    /**
     * Loads the stored session after the process died and makes it the state: a session that was
     * [TrackingState.Tracking] or [TrackingState.Paused] comes back [TrackingState.Paused], because a
     * restored session never records by itself (the gap is not counted and no GPS starts without the
     * user); a [TrackingState.Finished] one stays finished. No location observation and no service
     * launch. The session's type, start time and planned route are then in [sessionDetails]. With no stored
     * session, or when a session is already running, the state is not replaced.
     */
    @Throws(Exception::class, CancellationException::class)
    suspend fun restore(): TrackingState {
        if (_state.value !is TrackingState.Idle || isSessionDiscarded.value) return _state.value
        // The read and the state change run under one hold of the store's lock, and the check above runs again
        // inside it: a discard (discardLiveOrStored clears under the same lock) then runs wholly before this
        // restore, which finds the session discarded, or wholly after it, and ends the restored session. Outside
        // the lock, a discard that ran between the read and the state change was undone in memory (main's red run
        // 46202062189). Nothing in here takes the lock again (it is not reentrant): the state collector saves in
        // its own coroutine, once this hold ends.
        return sessionSaver.storeMutex.withLock {
            if (_state.value !is TrackingState.Idle || isSessionDiscarded.value) return@withLock _state.value
            val stored = trackingSessionStore.load()
            val restored = restoredState(stored?.state)
            // A session the user started while the load ran is not replaced. The details are set first: the
            // state change below is saved with them.
            if (stored != null && restored !is TrackingState.Idle) {
                _sessionDetails.compareAndSet(
                    null,
                    SessionDetails(stored.activityType, stored.startedAtEpochMillis, stored.plannedRoute)
                )
            }
            if (_state.compareAndSet(TrackingState.Idle, restored)) {
                if (restored !is TrackingState.Idle) {
                    val plan = stored?.plannedRoute.orEmpty()
                    routeCompletion = SessionRouteCompletion(RouteCompletionTracker(plan), plan.isNotEmpty())
                    _routeProgress.value = null
                }
                restored
            } else {
                _state.value
            }
        }
    }

    /**
     * Removes the stored session once its data is safe elsewhere (saved as an activity) or the user
     * discarded it, and returns a [TrackingState.Finished] session to [TrackingState.Idle] (with no
     * [sessionDetails] and no [routeProgress]) so the next session can start. A running or paused session
     * keeps its state.
     * The in-memory session is discarded even when the store fails: that failure is logged and not
     * thrown, and the next process's restore offers the stored row again, which loses nothing; this
     * manager's own [restore] no longer does.
     */
    suspend fun clearSession() = clearStoredSession(endsPaused = false)

    /** [clearSession], or [clearSavedSession] when it [endsPaused]. */
    internal suspend fun clearStoredSession(endsPaused: Boolean) {
        // The state changes under the store's lock too: a restore that waits for it finds the session discarded.
        sessionSaver.storeMutex.withLock {
            val clearing = _state.value
            if (endsPaused && clearing is TrackingState.Tracking) return@withLock
            sessionSaver.clearedState = clearing
            try {
                trackingSessionStore.clear()
            } catch (e: CancellationException) {
                throw e
            } catch (expected: Exception) {
                logger.debug(TAG, "Clearing the stored session failed: ${expected::class.simpleName}")
            }
            val isEnding = clearing is TrackingState.Finished || (endsPaused && clearing is TrackingState.Paused)
            // A session that was started or resumed while the clear ran is not touched, nor is its request.
            if (!isEnding || _state.value != clearing) return@withLock
            stopRequests.close()
            val details = _sessionDetails.value
            if (_state.compareAndSet(clearing, TrackingState.Idle)) {
                stopRequests.closeUnlessPaused()
                isSessionDiscarded.value = true
                if (clearing is TrackingState.Paused) trackingServiceLauncher.stop()
                // A Paused session, or a Finished one restored in this process, was never stopped here, so its
                // warning ends here.
                unsavedSessionWarning.endSession()
                _sessionDetails.compareAndSet(details, null)
                // No session, no progress: the next screen must not show this session's traveled segment.
                _routeProgress.value = null
            }
        }
    }

    /**
     * Ends the session the user does not want: [stop] (skipped when it is already [TrackingState.Finished]),
     * then [clearSession]. The clear is not cancelled with the caller, because a half-done clear keeps the
     * session, and the caller (a screen that is left, an Activity that is recreated) is often gone by then.
     */
    @Throws(Exception::class, CancellationException::class)
    suspend fun discard() {
        if (_state.value !is TrackingState.Finished) stop()
        withContext(NonCancellable) { clearSession() }
    }

    private fun observeLocation() {
        locationObservationJob?.cancel()
        val sessionRouteCompletion = routeCompletion
        locationObservationJob = scope.launch {
            locationRepository.observeLocationUpdates().collect { update ->
                when (update) {
                    is LocationUpdate.Success -> {
                        consecutiveUnavailableCount = 0
                        // One read per fix: the speed and the accounting see the same moment.
                        val fixElapsedRealtimeMillis = clock.elapsedRealtimeMillis()
                        val speed = speedCalculator.calculate(
                            coordinates = update.coordinates,
                            elapsedRealtimeMillis = fixElapsedRealtimeMillis,
                            reportedSpeedMetersPerSecond = update.speedMetersPerSecond,
                            accuracyMeters = update.accuracyMeters
                        )
                        _state.dispatch(
                            updateTrackingStateUseCase,
                            TrackingEvent.LocationReceived(
                                coordinates = update.coordinates,
                                elapsedRealtimeMillis = fixElapsedRealtimeMillis,
                                speedMetersPerSecond = speed
                            )
                        )
                        val completion = sessionRouteCompletion.tracker.update(update.coordinates, _state.value)
                        if (sessionRouteCompletion.hasPlan) _routeProgress.value = completion.progress
                        if (completion.reachedNow) {
                            // Not stop(), which would also end a session that a Stop request paused since the state
                            // was read above, and leave the request without a session to answer for.
                            val finished = unsavedSessionWarning.endSessionWith {
                                _state.finishIfTracking(updateTrackingStateUseCase, clock)
                            }
                            if (finished == null) {
                                sessionRouteCompletion.tracker.onEndNotTaken()
                            } else {
                                locationObservationJob?.cancel()
                                trackingServiceLauncher.stop()
                                // This coroutine is cancelled now: trySend does not suspend.
                                _sessionsEndedByItself.trySend(
                                    SessionEndedByItself(
                                        distanceMeters = finished.metrics.distanceMeters,
                                        elapsedMillis = finished.metrics.elapsedMillis,
                                        finishedState = finished
                                    )
                                )
                            }
                        }
                    }

                    is LocationUpdate.Unavailable -> {
                        consecutiveUnavailableCount++
                        logger.debug(TAG, "Location unavailable: ${update.reason::class.simpleName}")
                        if (consecutiveUnavailableCount >= UNAVAILABLE_THRESHOLD) {
                            _locationIssues.tryEmit(update.reason)
                        }
                    }
                }
            }
        }
    }

    /** One session's [tracker] and whether it has a plan; immutable, so a collector can hold it safely. */
    private class SessionRouteCompletion(val tracker: RouteCompletionTracker, val hasPlan: Boolean)

    private companion object {
        const val TAG = "TrackingSessionManager"
        const val UNAVAILABLE_THRESHOLD = 3
    }
}

private fun MutableStateFlow<TrackingState>.dispatch(useCase: UpdateTrackingStateUseCase, newEvent: TrackingEvent) {
    update { useCase(it, newEvent) }
}

/** Finishes the session in one step if it is Tracking, and returns the state it ended in; null when it is not. */
private fun MutableStateFlow<TrackingState>.finishIfTracking(
    useCase: UpdateTrackingStateUseCase,
    clock: Clock
): TrackingState.Finished? {
    val stop = TrackingEvent.Stop(clock.elapsedRealtimeMillis())
    while (true) {
        val tracking = value as? TrackingState.Tracking ?: return null
        val finished = useCase(tracking, stop)
        if (compareAndSet(tracking, finished)) return finished as? TrackingState.Finished
    }
}

/**
 * The state a stored session comes back as: a Tracking or Paused one comes back Paused (a restored session never
 * records by itself), a Finished one stays Finished; neither keeps the speed of its last fix.
 */
private fun restoredState(stored: TrackingState?): TrackingState = when (stored) {
    null, TrackingState.Idle -> TrackingState.Idle
    // A stored Tracking session holds the speed of its last fix, and so can a Paused one that an older version stored.
    is TrackingState.Tracking -> pausedState(stored.metrics)
    is TrackingState.Paused -> pausedState(stored.metrics)
    is TrackingState.Finished -> stored
}.let { state ->
    // A Finished session an older version stored can hold the speed of its last fix: a restored one has none. A step
    // of its own: built as a `when` branch above, Kotlin/Native (iosSimulatorArm64 tests, 2026-11-27) took a
    // restored Paused session for Idle (LEARNINGS.md).
    if (state is TrackingState.Finished) finishedState(state.metrics) else state
}
