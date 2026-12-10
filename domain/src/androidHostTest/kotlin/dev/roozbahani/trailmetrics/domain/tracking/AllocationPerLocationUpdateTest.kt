package dev.roozbahani.trailmetrics.domain.tracking

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.Logger
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import java.io.File
import java.lang.management.ManagementFactory
import java.util.concurrent.Executors
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue
import com.sun.management.ThreadMXBean as AllocationCountingThreadMXBean

/**
 * The measurement of `alloc_per_location_update_bytes` on the JVM (docs/performance/alloc-per-location-update.md):
 * the bytes the JVM allocates on the path from one location fix to the emitted tracking state of
 * [TrackingSessionManager] (speed, the state reducer, the path append, the route-completion check, and the state
 * collector's save call into a store that keeps nothing), averaged over [MEASURED_UPDATES] fixes after
 * [WARM_UP_UPDATES], in [SERIES] series, each with a new manager.
 *
 * The manager's scope runs on one thread of its own, and the feed reads that thread's allocated bytes
 * (`com.sun.management.ThreadMXBean`, in the JDK) right before the first measured fix and after the last one has been
 * handled; the feed yields after each fix, so the state collector saves each state before the next fix. The test
 * fails only when the measurement could not be taken; it has no threshold. It writes each series and their median to
 * `build/performance/alloc-per-location-update.txt` of this module.
 */
class AllocationPerLocationUpdateTest {

    @Test
    fun `measures the bytes allocated per location update`() {
        val threadBean = ManagementFactory.getThreadMXBean()
        assertIs<AllocationCountingThreadMXBean>(threadBean, "this JVM cannot count a thread's allocated bytes")
        assertTrue(threadBean.isThreadAllocatedMemorySupported, "this JVM cannot count a thread's allocated bytes")
        threadBean.isThreadAllocatedMemoryEnabled = true

        val feedOnly = List(SERIES) { measureSeries(threadBean, withManager = false) }
        val perUpdate = List(SERIES) { measureSeries(threadBean, withManager = true) }

        val report = buildString {
            append("alloc_per_location_update_bytes, JVM ${System.getProperty("java.vm.name")} ")
            appendLine("${System.getProperty("java.runtime.version")}, ${System.getProperty("os.arch")}")
            appendLine("updates per series: $WARM_UP_UPDATES warm-up, $MEASURED_UPDATES measured; series: $SERIES")
            appendLine("manager, bytes per update, by series: ${perUpdate.joinToString()}")
            appendLine("manager, median: ${perUpdate.median()}")
            appendLine("feed and dispatcher only, bytes per update, by series: ${feedOnly.joinToString()}")
            appendLine("feed and dispatcher only, median: ${feedOnly.median()}")
        }
        File("build/performance").apply { mkdirs() }.resolve("alloc-per-location-update.txt").writeText(report)
        println(report)

        assertTrue(perUpdate.all { it > 0 }, "a series counted no allocation: $perUpdate")
    }

    /** Bytes per measured update of one series; [withManager] false collects the same feed with an empty collector. */
    private fun measureSeries(threadBean: AllocationCountingThreadMXBean, withManager: Boolean): Long {
        val executor = Executors.newSingleThreadExecutor()
        val dispatcher = executor.asCoroutineDispatcher()
        val scope = CoroutineScope(SupervisorJob() + dispatcher)
        try {
            val updates = List(WARM_UP_UPDATES + MEASURED_UPDATES) { index ->
                LocationUpdate.Success(
                    coordinates = Coordinates(START_LATITUDE + index * STEP_DEGREES, START_LONGITUDE),
                    speedMetersPerSecond = SPEED_METERS_PER_SECOND,
                    accuracyMeters = ACCURACY_METERS
                )
            }
            val counted = CountedFeed(updates, threadBean)
            if (withManager) {
                val manager = TrackingSessionManager(
                    locationRepository = counted,
                    updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
                    trackingServiceLauncher = NoOpServiceLauncher,
                    speedCalculator = SpeedCalculator(),
                    clock = StepClock(),
                    logger = NoOpLogger,
                    trackingSessionStore = DiscardingStore,
                    scope = scope
                )
                val startPoint = Coordinates(START_LATITUDE, START_LONGITUDE)
                runBlocking(dispatcher) { manager.start(startPoint, ActivityType.Running) }
                val bytes = counted.awaitBytes()
                val state = manager.currentState.value
                assertIs<TrackingState.Tracking>(state)
                assertEquals(1 + updates.size, state.metrics.path.size, "every fix reached the state")
                return bytes / MEASURED_UPDATES
            }
            scope.launch(dispatcher) { counted.observeLocationUpdates().collect { } }
            return counted.awaitBytes() / MEASURED_UPDATES
        } finally {
            scope.cancel()
            executor.shutdownNow()
        }
    }

    /** The fixes, emitted one by one on the collecting thread, which this feed measures. */
    private class CountedFeed(
        private val updates: List<LocationUpdate>,
        private val threadBean: AllocationCountingThreadMXBean
    ) : LocationRepository {
        private val measured = CompletableDeferred<Long>()

        override suspend fun getCurrentLocation(): Result<Coordinates> = Result.failure(UnsupportedOperationException())

        override fun observeLocationUpdates(): Flow<LocationUpdate> = flow {
            var startBytes = 0L
            updates.forEachIndexed { index, update ->
                if (index == WARM_UP_UPDATES) startBytes = threadBean.currentThreadAllocatedBytes
                emit(update)
                yield()
            }
            measured.complete(threadBean.currentThreadAllocatedBytes - startBytes)
        }

        fun awaitBytes(): Long = runBlocking { withTimeout(TIMEOUT_MILLIS) { measured.await() } }
    }

    /** A clock that moves one second per read, so each fix is a second after the one before. */
    private class StepClock : Clock {
        private var elapsed = 0L
        override fun nowMillis(): Long = 0L
        override fun elapsedRealtimeMillis(): Long {
            elapsed += MILLIS_PER_FIX
            return elapsed
        }
    }

    private object DiscardingStore : TrackingSessionStore {
        override suspend fun save(session: StoredTrackingSession) = Unit
        override suspend fun load(): StoredTrackingSession? = null
        override suspend fun clear() = Unit
    }

    private object NoOpServiceLauncher : TrackingServiceLauncher {
        override fun start() = Unit
        override fun stop() = Unit
    }

    private object NoOpLogger : Logger {
        override fun debug(tag: String, message: String) = Unit
        override fun error(tag: String, message: String) = Unit
    }

    private fun List<Long>.median(): Long = sorted()[size / 2]

    private companion object {
        const val SERIES = 5
        const val WARM_UP_UPDATES = 100
        const val MEASURED_UPDATES = 1_000
        const val START_LATITUDE = 51.336
        const val START_LONGITUDE = 12.388

        // About 11 m north per fix: a fast run at one fix per second.
        const val STEP_DEGREES = 0.0001
        const val SPEED_METERS_PER_SECOND = 3.0f
        const val ACCURACY_METERS = 5.0f
        const val MILLIS_PER_FIX = 1_000L
        const val TIMEOUT_MILLIS = 60_000L
    }
}
