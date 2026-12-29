package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.model.calculateRouteProgress
import dev.roozbahani.trailmetrics.domain.model.toSummary
import dev.roozbahani.trailmetrics.domain.route.DrawnPath
import dev.roozbahani.trailmetrics.domain.route.drawnLines
import dev.roozbahani.trailmetrics.domain.tracking.RouteCompletionTracker
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.domain.usecase.sessionMetrics
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import kotlinx.cinterop.BetaInteropApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.koin.core.context.stopKoin
import org.koin.mp.KoinPlatform
import platform.Foundation.NSData
import platform.Foundation.create
import platform.Foundation.dataWithContentsOfFile
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds

class UiTestFakesTest {

    @AfterTest
    fun tearDown() {
        stopKoin()
    }

    @Test
    fun `saves and deletes update observeActivities and getActivity`() = runTest {
        UiTestScenario.entries.filterNot { it.failsDelete }.forEach { scenario ->
            val launch = launchUiTest(scenario)
            launch.controls.releaseHeldCalls()
            val initial = initialHistory(scenario)
            val emissions = mutableListOf<List<ActivitySummary>>()
            val collector = backgroundScope.launch { launch.history.observeActivities().toList(emissions) }
            testScheduler.runCurrent()
            useUpFailingSave(scenario, launch.history)
            testScheduler.runCurrent()
            assertEquals(listOf(initial.map { it.toSummary() }), emissions, "$scenario: first emission")

            val id = launch.history.saveActivity(newActivity)
            val saved = newActivity.copy(id = id)
            testScheduler.runCurrent()
            assertEquals(initial.size + 1L, id, "$scenario: next id")
            assertEquals((initial + saved).map { it.toSummary() }, emissions.last(), "$scenario: after the save")
            assertEquals(saved, launch.history.getActivity(id), "$scenario: getActivity after the save")

            launch.history.deleteActivity(id)
            testScheduler.runCurrent()
            assertEquals(initial.map { it.toSummary() }, emissions.last(), "$scenario: after the delete")
            assertNull(launch.history.getActivity(id), "$scenario: getActivity after the delete")
            assertEquals(listOf(0, 0, 1, 1), launch.controls.counters(), "$scenario: counters")
            collector.cancel()
            stopKoin()
        }
    }

    @Test
    fun `a held call completes only after release and later calls do not wait`() = runTest {
        UiTestScenario.entries.forEach { scenario ->
            val heldCall = scenario.heldCall ?: return@forEach
            val launch = launchUiTest(scenario)

            val held = startCall(heldCall, launch.history, launch.directions)
            testScheduler.runCurrent()
            assertFalse(held.isCompleted, "$scenario: $heldCall completed while held")

            launch.controls.releaseHeldCalls()
            testScheduler.runCurrent()
            assertTrue(held.isCompleted, "$scenario: $heldCall still waiting after release")
            assertTrue(held.await().isSuccess, "$scenario: $heldCall failed")

            val later = startCall(heldCall, launch.history, launch.directions)
            testScheduler.runCurrent()
            assertTrue(later.isCompleted, "$scenario: $heldCall after release waited")
            stopKoin()
        }
    }

    @Test
    fun `calls a scenario does not hold never wait`() = runTest {
        UiTestScenario.entries.forEach { scenario ->
            val launch = launchUiTest(scenario)
            // The production session store's read runs on its own IO dispatcher, not on the test's scheduler.
            val inMemoryCalls = UiTestHeldCall.entries.filterNot {
                it == UiTestHeldCall.Load && scenario.productionSessionStore != null
            }
            inMemoryCalls.filterNot { it == scenario.heldCall }.forEach { call ->
                val result = startCall(call, launch.history, launch.directions)
                testScheduler.runCurrent()
                assertTrue(result.isCompleted, "$scenario: $call waited without being held")
            }
            stopKoin()
        }
    }

    @Test
    fun `NoConnectionThenRoute fails the first directions call with NoConnection and returns the route after`() =
        runTest {
            val launch = launchUiTest(UiTestScenario.NoConnectionThenRoute)

            val first = launch.directions.getClosedRoute(UiTestFixtures.start, emptyList(), TravelMode.Walking)
            val second = launch.directions.getClosedRoute(UiTestFixtures.start, emptyList(), TravelMode.Walking)

            assertIs<RouteError.NoConnection>(first.exceptionOrNull())
            assertEquals(UiTestFixtures.route, second.getOrNull())
            assertEquals(2, launch.controls.directionsRequestCount)
        }

    @Test
    fun `RouteThroughPins holds each directions call and then returns the loop through the request's points`() =
        runTest {
            val launch = launchUiTest(UiTestScenario.RouteThroughPins)
            val pins = UiTestFixtures.route.points.drop(1).take(3).map { it.coordinates }

            val call = async { launch.directions.getClosedRoute(UiTestFixtures.start, pins, TravelMode.Walking) }
            testScheduler.runCurrent()
            assertFalse(call.isCompleted, "the directions call completed while held")
            launch.controls.releaseHeldCalls()
            val route = call.await().getOrThrow()

            val expected = listOf(UiTestFixtures.start) + pins + UiTestFixtures.start
            assertEquals(expected, route.points.map { it.coordinates })
            assertEquals(route.points.indices.toList(), route.points.map { it.order })
            assertEquals(UiTestFixtures.ROUTE_THROUGH_PINS_DISTANCE_METERS, route.distanceMeters)
            assertEquals(1, launch.controls.directionsCompletedCount)
        }

    @Test
    fun `other scenarios return the route for the first directions call`() = runTest {
        UiTestScenario.entries
            .filterNot { it.firstDirectionsHasNoConnection || it.heldCall == UiTestHeldCall.Directions }
            .forEach { scenario ->
                val launch = launchUiTest(scenario)
                val first = launch.directions.getClosedRoute(UiTestFixtures.start, emptyList(), TravelMode.Walking)
                assertEquals(UiTestFixtures.route, first.getOrNull(), "$scenario: first directions call")
                stopKoin()
            }
    }

    @Test
    fun `FailedDelete throws on delete and keeps the activity and counts no delete`() = runTest {
        val launch = launchUiTest(UiTestScenario.FailedDelete)

        assertFailsWith<Exception> { launch.history.deleteActivity(UiTestFixtures.SEEDED_ACTIVITY_ID) }

        assertEquals(
            listOf(UiTestFixtures.seededActivity.toSummary()),
            launch.history.observeActivities().take(1).toList().single(),
        )
        assertEquals(UiTestFixtures.seededActivity, launch.history.getActivity(UiTestFixtures.SEEDED_ACTIVITY_ID))
        assertEquals(0, launch.controls.deleteCount)
    }

    @OptIn(BetaInteropApi::class) // NSData's base64 initializer, to compare the written file
    @Test
    fun `HistoryWithSnapshot seeds an old container's stored path that resolves to the written snapshot file`() =
        runTest {
            val launch = launchUiTest(UiTestScenario.HistoryWithSnapshot)

            val seeded = launch.history.getActivity(UiTestFixtures.SEEDED_ACTIVITY_ID)
            assertEquals(UiTestFixtures.SEEDED_SNAPSHOT_STORED_PATH, seeded?.snapshotFilePath)
            val resolved = KoinPlatform.getKoin().get<SnapshotFileDeleter>().resolve(seeded?.snapshotFilePath)
            assertNotNull(resolved, "The stored path resolves to no file")
            assertTrue(resolved.endsWith("/${UiTestFixtures.SEEDED_SNAPSHOT_FILE_NAME}"), resolved)
            assertFalse(resolved.startsWith("/var/mobile/Containers"), "The old container's path was kept: $resolved")
            val written = NSData.dataWithContentsOfFile(resolved)
            assertNotNull(written, "No snapshot file at $resolved")
            assertEquals(
                NSData.create(base64EncodedString = UiTestFixtures.SEEDED_SNAPSHOT_PNG_BASE64, options = 0u),
                written
            )
        }

    @Test
    fun `HistoryOverTwoMonths has a planned route on the first activity only and an image on all but the last`() =
        runTest {
            val launch = launchUiTest(UiTestScenario.HistoryOverTwoMonths)

            val summaries = launch.history.observeActivities().take(1).toList().single()
            val records = summaries.map { assertNotNull(launch.history.getActivity(it.id)) }

            assertEquals(summaries.sortedByDescending { it.startedAtEpochMillis }, summaries, "newest first")
            val (december, november) = records.partition { it.startedAtEpochMillis >= DECEMBER_2026_EPOCH_MILLIS }
            assertEquals(listOf(2, 2), listOf(december.size, november.size), "activities per month")
            assertEquals(listOf(true, false, false, false), records.map { it.plannedRoutePoints.isNotEmpty() })
            val deleter = KoinPlatform.getKoin().get<SnapshotFileDeleter>()
            val hasImage = records.map { record ->
                deleter.resolve(record.snapshotFilePath)?.let { NSData.dataWithContentsOfFile(it) } != null
            }
            assertEquals(listOf(true, true, true, false), hasImage)
            records.forEach { assertEquals(2, it.drawnLines().size, "lines of ${it.id}") }
        }

    @Test
    fun `DeleteTwice counts both held deletes of the same id and empties the history`() = runTest {
        val launch = launchUiTest(UiTestScenario.DeleteTwice)
        val first = async { launch.history.deleteActivity(UiTestFixtures.SEEDED_ACTIVITY_ID) }
        val second = async { launch.history.deleteActivity(UiTestFixtures.SEEDED_ACTIVITY_ID) }
        testScheduler.runCurrent()
        assertEquals(0, launch.controls.deleteCount)

        launch.controls.releaseHeldCalls()
        first.await()
        second.await()

        assertEquals(2, launch.controls.deleteCount)
        assertEquals(emptyList(), launch.history.observeActivities().take(1).toList().single())
    }

    @Test
    fun `GenerateTwice counts both held directions requests and completes both after release`() = runTest {
        val launch = launchUiTest(UiTestScenario.GenerateTwice)
        val first = async { launch.directions.getClosedRoute(UiTestFixtures.start, emptyList(), TravelMode.Walking) }
        val second = async { launch.directions.getClosedRoute(UiTestFixtures.start, emptyList(), TravelMode.Walking) }
        testScheduler.runCurrent()
        assertEquals(2, launch.controls.directionsRequestCount)
        assertEquals(0, launch.controls.directionsCompletedCount)

        launch.controls.releaseHeldCalls()

        assertEquals(UiTestFixtures.route, first.await().getOrThrow())
        assertEquals(UiTestFixtures.route, second.await().getOrThrow())
        assertEquals(2, launch.controls.directionsCompletedCount)
    }

    @Test
    fun `FinishTwice counts both held saves and keeps both activities with their own ids`() = runTest {
        val launch = launchUiTest(UiTestScenario.FinishTwice)
        val first = async { launch.history.saveActivity(newActivity) }
        val second = async { launch.history.saveActivity(newActivity) }
        testScheduler.runCurrent()
        assertEquals(0, launch.controls.saveCount)
        assertEquals(emptyList(), launch.history.observeActivities().take(1).toList().single())

        launch.controls.releaseHeldCalls()

        assertEquals(setOf(1L, 2L), setOf(first.await(), second.await()))
        assertEquals(2, launch.controls.saveCount)
        assertEquals(
            listOf(1L, 2L),
            launch.history.observeActivities().take(1).toList().single().map { it.id }
        )
    }

    @Test
    fun `of the in-memory stores only four store a session and it restores as Paused`() = runTest {
        val storing = inMemorySessionStoreScenarios().filter { scenario ->
            launchUiTest(scenario).controls.releaseHeldCalls()
            val stored = KoinPlatform.getKoin().get<TrackingSessionStore>().load()
            stopKoin()
            stored != null
        }
        assertEquals(
            listOf(
                UiTestScenario.RestoredPausedSession,
                UiTestScenario.FailedSavesAtStop,
                UiTestScenario.RestoredPlannedSession,
                UiTestScenario.PlannedSessionOffRoute
            ),
            storing
        )
        launchUiTest(UiTestScenario.RestoredPausedSession)

        val restored = KoinPlatform.getKoin().get<TrackingSessionManager>().restore()

        val paused = assertIs<TrackingState.Paused>(restored)
        assertEquals(UiTestFixtures.route.points.take(3).map { it.coordinates }, paused.metrics.path)
        assertEquals(
            ActivityType.Running,
            KoinPlatform.getKoin().get<TrackingSessionManager>().sessionDetails.value?.activityType
        )
        stopKoin()
    }

    @Test
    fun `HeldSessionRead holds the read of the stored session until release and then reads none`() = runTest {
        val controls = launchUiTest(UiTestScenario.HeldSessionRead).controls
        val store = KoinPlatform.getKoin().get<TrackingSessionStore>()
        val read = backgroundScope.async { store.load() }
        testScheduler.runCurrent()
        assertFalse(read.isCompleted, "the read completed while held")

        controls.releaseHeldCalls()
        testScheduler.runCurrent()

        assertTrue(read.isCompleted, "the read still waiting after release")
        assertNull(read.await())
    }

    @Test
    fun `FailedSessionSave throws on every session save and other in-memory stores save silently`() = runTest {
        inMemorySessionStoreScenarios().forEach { scenario ->
            launchUiTest(scenario)
            val store = KoinPlatform.getKoin().get<TrackingSessionStore>()
            val session = UiTestFixtures.pausedSession
            if (scenario.sessionStore == UiTestSessionStore.FailsEverySave) {
                assertFailsWith<IllegalStateException>("$scenario") { store.save(session) }
            } else {
                store.save(session)
            }
            stopKoin()
        }
    }

    @Test
    fun `FailedSavesAtStop fails the save of a Paused session only once a Tracking one was saved`() = runTest {
        launchUiTest(UiTestScenario.FailedSavesAtStop)
        val store = KoinPlatform.getKoin().get<TrackingSessionStore>()
        val paused = UiTestFixtures.pausedSession
        val metrics = assertIs<TrackingState.Paused>(paused.state).metrics

        store.save(paused)
        store.save(paused.copy(state = TrackingState.Tracking(metrics)))

        assertFailsWith<IllegalStateException> { store.save(paused) }
    }

    @Test
    fun `LocationIssueThenFailedSessionSave reports an issue between two fixes and fails saves only after it`() =
        runTest {
            val launch = launchUiTest(UiTestScenario.LocationIssueThenFailedSessionSave)
            val store = KoinPlatform.getKoin().get<TrackingSessionStore>()
            val points = UiTestFixtures.route.points.map { it.coordinates }
            val updates = mutableListOf<LocationUpdate>()

            val collector = backgroundScope.launch { launch.location.observeLocationUpdates().toList(updates) }
            testScheduler.runCurrent()
            assertEquals(points[1], assertIs<LocationUpdate.Success>(updates.single()).coordinates)
            store.save(UiTestFixtures.pausedSession)

            launch.controls.releaseHeldCalls()
            testScheduler.runCurrent()

            assertLocationIssue(updates.drop(1).dropLast(1))
            assertEquals(points[2], assertIs<LocationUpdate.Success>(updates.last()).coordinates)
            assertTrue(collector.isActive, "the location flow completed")
            assertFailsWith<IllegalStateException> { store.save(UiTestFixtures.pausedSession) }
        }

    @Test
    fun `NoLocationAtFirst reports an issue once released and a fix to every later collection`() = runTest {
        val launch = launchUiTest(UiTestScenario.NoLocationAtFirst)
        val first = mutableListOf<LocationUpdate>()
        val firstCollector = backgroundScope.launch { launch.location.observeLocationUpdates().toList(first) }
        testScheduler.runCurrent()
        assertEquals(emptyList(), first, "updates before the release")

        launch.controls.releaseHeldCalls()
        testScheduler.runCurrent()

        assertLocationIssue(first)
        assertTrue(firstCollector.isActive, "the location flow completed")
        val second = mutableListOf<LocationUpdate>()
        backgroundScope.launch { launch.location.observeLocationUpdates().toList(second) }
        testScheduler.runCurrent()
        assertEquals(
            UiTestFixtures.route.points[1].coordinates,
            assertIs<LocationUpdate.Success>(second.single()).coordinates
        )
    }

    /** Three unavailable updates: the number after which the session manager reports a location issue. */
    private fun assertLocationIssue(updates: List<LocationUpdate>) {
        assertEquals(3, updates.size)
        updates.forEach { assertIs<RouteError.LocationUnavailable>(assertIs<LocationUpdate.Unavailable>(it).reason) }
    }

    @Test
    fun `the Repeat route scenarios emit their one fix and stay open`() = runTest {
        mapOf(
            UiTestScenario.RepeatRouteNear to UiTestFixtures.start,
            UiTestScenario.RepeatRouteTooFar to UiTestFixtures.farFromEveryRoute
        ).forEach { (scenario, fix) ->
            val launch = launchUiTest(scenario)
            val updates = mutableListOf<LocationUpdate>()

            val collector = backgroundScope.launch { launch.location.observeLocationUpdates().toList(updates) }
            testScheduler.runCurrent()

            assertEquals(fix, assertIs<LocationUpdate.Success>(updates.single()).coordinates, "$scenario")
            assertTrue(collector.isActive, "$scenario: the location flow completed")
            stopKoin()
        }
    }

    @Test
    fun `FinishTwice walks the route point by point to its second-to-last point and stays open`() = runTest {
        val launch = launchUiTest(UiTestScenario.FinishTwice)
        val points = UiTestFixtures.route.points
        val updates = mutableListOf<LocationUpdate>()

        val collector = backgroundScope.launch { launch.location.observeLocationUpdates().toList(updates) }
        testScheduler.runCurrent()

        assertEquals(
            points.dropLast(1).map { it.coordinates },
            updates.map { assertIs<LocationUpdate.Success>(it).coordinates }
        )
        assertTrue(collector.isActive, "the location flow completed")
    }

    @Test
    fun `RestoredPlannedSession records on after the first Resume and completes its route after the second`() =
        runTest {
            val launch = launchUiTest(UiTestScenario.RestoredPlannedSession)
            val stored = UiTestFixtures.plannedSession
            val metrics = assertIs<TrackingState.Paused>(stored.state).metrics
            val pathLength = metrics.path.zipWithNext { from, to -> from.distanceTo(to) }.sum()
            assertEquals(pathLength, metrics.distanceMeters, absoluteTolerance = 1.0)

            val collections = List(2) {
                mutableListOf<LocationUpdate>().also { updates ->
                    backgroundScope.launch { launch.location.observeLocationUpdates().toList(updates) }
                    testScheduler.runCurrent()
                }
            }

            val tracker = RouteCompletionTracker(stored.plannedRoute)
            val completions = collections.map { updates ->
                updates.map { update ->
                    val fix = assertIs<LocationUpdate.Success>(update).coordinates
                    tracker.update(fix, TrackingState.Tracking(metrics)).reachedNow
                }
            }
            assertEquals(listOf(false, false, false), completions.first())
            assertEquals(listOf(4), completions.last().indices.filter { completions.last()[it] })
        }

    @Test
    fun `the planned session records every fix of the first Resume and then shows their speed`() = runTest {
        listOf(UiTestScenario.RestoredPlannedSession, UiTestScenario.PlannedSessionOffRoute).forEach { scenario ->
            val path = resumedPlannedSession(scenario).path

            val fixes = checkNotNull(scenario.fixesPerCollection).first().map { it.coordinates }
            assertEquals(fixes, path.takeLast(fixes.size), "$scenario")
        }
    }

    @Test
    fun `only PlannedSessionOffRoute leaves the planned route`() = runTest {
        listOf(UiTestScenario.RestoredPlannedSession, UiTestScenario.PlannedSessionOffRoute).forEach { scenario ->
            val metrics = resumedPlannedSession(scenario)

            val drawn = DrawnPath.of(UiTestFixtures.plannedSession.plannedRoute).after(metrics)
            assertEquals(scenario == UiTestScenario.RestoredPlannedSession, drawn.isOnRoute, "$scenario")
        }
    }

    /** What is recorded once the real session manager has taken every fix of the first Resume at its speed. */
    private suspend fun resumedPlannedSession(scenario: UiTestScenario): TrackingMetrics {
        launchUiTest(scenario).controls.releaseHeldCalls()
        val manager = KoinPlatform.getKoin().get<TrackingSessionManager>()
        manager.restore()
        manager.resume()
        val last = checkNotNull(scenario.fixesPerCollection).first().last()
        // The manager's own scope is not the test's, so the wait is in real time.
        val metrics = withContext(Dispatchers.Default) {
            withTimeout(10.seconds) {
                manager.currentState.map { it.sessionMetrics() }.first {
                    it?.path?.last() == last.coordinates &&
                        it.currentSpeedMetersPerSecond == last.speedMetersPerSecond
                }
            }
        }
        stopKoin()
        return checkNotNull(metrics)
    }

    @Test
    fun `the end of the walk completes the route when route progress jumps there at once`() {
        val planned = UiTestFixtures.route.points.map { it.coordinates }
        val walkEnd = planned[planned.size - 2]

        // TrackingView's rule: progress from index 0 with a window of 10, then at least
        // size - 3 and within 25 m of the last planned point.
        val progress = calculateRouteProgress(planned, walkEnd, previousIndex = 0, searchWindow = 10)

        assertTrue(progress.lastIndex >= planned.size - 3, "lastIndex ${progress.lastIndex}")
        assertTrue(walkEnd.distanceTo(planned.last()) <= 25.0, "walk end is too far from the route's end")
    }

    @Test
    fun `scenarios that do not walk emit no location update and stay open`() = runTest {
        val silent = UiTestScenario.entries
            .filterNot {
                it.walksRoute || it.locationIssue != null || it.onlyFix != null || it.fixesPerCollection != null
            }
        silent.forEach { scenario ->
            val launch = launchUiTest(scenario)
            val updates = mutableListOf<LocationUpdate>()

            val collector = backgroundScope.launch { launch.location.observeLocationUpdates().toList(updates) }
            testScheduler.runCurrent()

            assertEquals(emptyList(), updates, "$scenario: updates")
            assertTrue(collector.isActive, "$scenario: the location flow completed")
            collector.cancel()
            stopKoin()
        }
    }

    @Test
    fun `the route is closed with at most ten points in ascending order`() {
        val points = UiTestFixtures.route.points

        assertTrue(points.size <= 10, "route has ${points.size} points")
        assertEquals(points.indices.toList(), points.map { it.order })
        assertEquals(UiTestFixtures.start, points.first().coordinates)
        assertEquals(UiTestFixtures.start, points.last().coordinates)
    }

    private companion object {
        /** 2026-12-01 00:00 UTC. */
        const val DECEMBER_2026_EPOCH_MILLIS = 1_796_083_200_000L
    }
}
