package dev.roozbahani.trailmetrics.feature.tracking

import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeCompassRepository
import dev.roozbahani.trailmetrics.core.testing.FakeSnapshotFileDeleter
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeMapViewModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.util.CalorieCalculator
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import dev.roozbahani.trailmetrics.feature.tracking.di.snapshotDispatcherQualifier
import dev.roozbahani.trailmetrics.feature.tracking.di.trackingUiModule
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingSessionStore
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module

/**
 * The collaborators of the real [TrackingViewModel] that [trackingUiModule] builds, as fakes: a real
 * [TrackingSessionManager] over [locationRepository], a real [SaveActivityUseCase] over
 * [activityHistoryRepository]. Shared by the Compose UI test classes of the tracking screen.
 */
@OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
class TrackingScreenFixture(private val snapshotDispatcher: CoroutineDispatcher = UnconfinedTestDispatcher()) {

    private val testScheduler = TestCoroutineScheduler()

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private val sessionScope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(testScheduler))

    val locationRepository = FakeLocationRepository()
    val trackingServiceLauncher = FakeTrackingServiceLauncher()
    val clock = FakeClock(nowMillis = STARTED_AT, elapsedRealtimeMillis = START_ELAPSED_REALTIME)
    val userProfileRepository = FakeUserProfileRepository(PROFILE)
    val activityHistoryRepository = FakeActivityHistoryRepository()
    val store = FakeTrackingSessionStore()
    val mapViewModeRepository = FakeMapViewModeRepository(MapViewMode.TwoD)
    val compass = FakeCompassRepository()

    /** When set, clearing the stored session suspends until it is completed. */
    var storeClearGate: CompletableDeferred<Unit>? = null

    private val gatedStore = object : TrackingSessionStore by store {
        override suspend fun clear() {
            storeClearGate?.await()
            store.clear()
        }
    }

    val sessionManager = TrackingSessionManager(
        locationRepository = locationRepository,
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = trackingServiceLauncher,
        speedCalculator = SpeedCalculator(),
        clock = clock,
        logger = FakeLogger(),
        trackingSessionStore = gatedStore,
        scope = sessionScope
    )

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
        startKoin {
            modules(
                trackingUiModule,
                module {
                    single { sessionManager }
                    single<UserProfileRepository> { userProfileRepository }
                    single<MapViewModeRepository> { mapViewModeRepository }
                    single<CompassRepository> { compass }
                    single { CalorieCalculator() }
                    single { TrackingMetricsUseCase(get()) }
                    single<Clock> { clock }
                    single { SaveActivityUseCase(activityHistoryRepository, CalorieCalculator(), clock) }
                    single<SnapshotFileDeleter> { FakeSnapshotFileDeleter(deleteFromDisk = true) }
                    single<CoroutineDispatcher>(snapshotDispatcherQualifier) { snapshotDispatcher }
                }
            )
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class) // resetMain has no stable replacement
    fun tearDown() {
        stopKoin()
        sessionScope.cancel()
        Dispatchers.resetMain()
    }

    /** A location fix [millisAfterStart] after Start, as the location service would deliver it. */
    fun receiveLocation(coordinates: Coordinates, millisAfterStart: Long) {
        clock.elapsedRealtimeMillis = START_ELAPSED_REALTIME + millisAfterStart
        locationRepository.emit(LocationUpdate.Success(coordinates, speedMetersPerSecond = null, accuracyMeters = null))
    }

    /** The first fix comes at [START] at once, so the recorded time starts with the session. */
    fun receiveFirstFixAtStart() = receiveLocation(START, millisAfterStart = 0L)

    /**
     * Two fixes short of the route's end, so the speed (it needs two) and the calories have values. The recorded time
     * starts at the first one.
     */
    fun walkTwoFixes() {
        receiveLocation(NEXT, millisAfterStart = 0L)
        receiveLocation(NEAR_END, millisAfterStart = 60_000L)
    }

    /** 222 m in one minute, more than the 200 m a session needs to be saved. Without a plan it goes on. */
    fun walkSaveableDistance() {
        receiveFirstFixAtStart()
        receiveLocation(END, millisAfterStart = 60_000L)
    }

    /** Time passes with no location event: the monotonic clock and the coroutines' virtual time move together. */
    fun passTime(millis: Long) {
        clock.elapsedRealtimeMillis += millis
        testScheduler.advanceTimeBy(millis)
        testScheduler.runCurrent()
    }

    /** The session is discarded by something other than this screen. */
    fun discardSessionElsewhere() {
        sessionScope.launch { sessionManager.discard() }
        testScheduler.runCurrent()
    }

    /** Enough consecutive failures for the session manager to report [reason]. */
    fun receiveUnavailable(reason: RouteError) {
        repeat(UNAVAILABLE_THRESHOLD) { locationRepository.emit(LocationUpdate.Unavailable(reason)) }
    }

    companion object {
        const val STARTED_AT = 1_000_000L
        const val START_ELAPSED_REALTIME = 5_000L

        /** TrackingSessionManager reports a location issue after this many consecutive failures. */
        const val UNAVAILABLE_THRESHOLD = 3

        val PROFILE = UserProfile(weightKg = 70.0)
        val START = Coordinates(latitude = 52.000, longitude = 13.000)
        val NEXT = Coordinates(latitude = 52.001, longitude = 13.000)

        /** ~56 m before the route's end: farther than the completion threshold (25 m). */
        private val NEAR_END = Coordinates(latitude = 52.0015, longitude = 13.000)

        /** A short planned route from [START] to [END] (~222 m): reaching [END] completes it. */
        val END = Coordinates(latitude = 52.002, longitude = 13.000)
        val WALKED_ROUTE = listOf(START, NEXT, END)
    }
}
