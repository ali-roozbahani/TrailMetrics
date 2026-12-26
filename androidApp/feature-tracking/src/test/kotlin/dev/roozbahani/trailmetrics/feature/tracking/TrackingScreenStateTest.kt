package dev.roozbahani.trailmetrics.feature.tracking

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteProgress
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.availableControls
import dev.roozbahani.trailmetrics.domain.tracking.StopRequest
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull

/** The derived properties of [TrackingScreenState], for every domain [TrackingState]. */
class TrackingScreenStateTest {

    private fun <T> assertForEveryState(expected: Map<TrackingState, T>, property: (TrackingScreenState) -> T) {
        assertEquals(ALL_STATES.toSet(), expected.keys, "the table must cover every TrackingState")
        expected.forEach { (trackingState, value) ->
            assertEquals(value, property(TrackingScreenState(trackingState = trackingState)), "for $trackingState")
        }
    }

    @Test
    fun `currentPath is the session path once a session exists and empty while idle`() {
        assertForEveryState(
            mapOf(IDLE to emptyList(), TRACKING to PATH, PAUSED to PATH, FINISHED to PATH)
        ) { it.currentPath }
    }

    @Test
    fun `recordedSegmentsToDraw is empty for an empty path and for a one-point path`() {
        assertEquals(emptyList(), TrackingScreenState().recordedSegmentsToDraw)
        val onePoint = TrackingScreenState(trackingState = TrackingState.Tracking(metricsOf(PATH.take(1))))
        assertEquals(emptyList(), onePoint.recordedSegmentsToDraw)
    }

    @Test
    fun `recordedSegmentsToDraw is the path as one line from two points on also when restored or finished`() {
        val twoPoints = TrackingState.Tracking(metricsOf(PATH))
        assertEquals(listOf(PATH), TrackingScreenState(trackingState = twoPoints).recordedSegmentsToDraw)
        assertForEveryState(
            mapOf(IDLE to emptyList(), TRACKING to listOf(PATH), PAUSED to listOf(PATH), FINISHED to listOf(PATH))
        ) { it.recordedSegmentsToDraw }
    }

    @Test
    fun `recordedSegmentsToDraw draws one line per segment and nothing between them`() {
        val resumed = METRICS.copy(path = PATH + AFTER_RESUME, pathSegmentStarts = listOf(PATH.size))
        listOf(TrackingState.Tracking(resumed), TrackingState.Paused(resumed), TrackingState.Finished(resumed))
            .forEach { trackingState ->
                val state = TrackingScreenState(trackingState = trackingState)
                assertEquals(listOf(PATH, AFTER_RESUME), state.recordedSegmentsToDraw, "for $trackingState")
            }
    }

    @Test
    fun `recordedSegmentsToDraw leaves out a one-point segment after a resume`() {
        val resumed = METRICS.copy(path = PATH + AFTER_RESUME.take(1), pathSegmentStarts = listOf(PATH.size))
        val state = TrackingScreenState(trackingState = TrackingState.Tracking(resumed))
        assertEquals(listOf(PATH), state.recordedSegmentsToDraw)
    }

    @Test
    fun `recordedSegmentsToDraw does not depend on a planned route`() {
        val state = TrackingScreenState(trackingState = PAUSED, plannedRoutePoints = emptyList(), routeProgress = null)
        assertEquals(listOf(PATH), state.recordedSegmentsToDraw)
    }

    @Test
    fun `traveledSegmentToDraw is the segment while the recorded path is not drawn`() {
        val segment = RouteProgress(traveledSegment = PATH, remainingSegment = emptyList(), lastIndex = 1)
        assertEquals(PATH, TrackingScreenState(routeProgress = segment).traveledSegmentToDraw)
        val onePoint = TrackingScreenState(
            trackingState = TrackingState.Tracking(metricsOf(PATH.take(1))),
            routeProgress = segment
        )
        assertEquals(PATH, onePoint.traveledSegmentToDraw)
    }

    @Test
    fun `traveledSegmentToDraw is empty once the recorded path is drawn`() {
        val segment = RouteProgress(traveledSegment = PATH, remainingSegment = emptyList(), lastIndex = 1)
        val twoPoints = TrackingScreenState(
            trackingState = TrackingState.Tracking(metricsOf(PATH)),
            routeProgress = segment
        )
        assertEquals(emptyList(), twoPoints.traveledSegmentToDraw)
    }

    @Test
    fun `traveledSegmentToDraw is empty once any segment is drawn`() {
        val segment = RouteProgress(traveledSegment = PATH, remainingSegment = emptyList(), lastIndex = 1)
        // The first segment has one point and is not drawn, the second has two and is.
        val resumed = METRICS.copy(path = PATH.take(1) + AFTER_RESUME, pathSegmentStarts = listOf(1))
        val state = TrackingScreenState(trackingState = TrackingState.Tracking(resumed), routeProgress = segment)
        assertEquals(emptyList(), state.traveledSegmentToDraw)
    }

    @Test
    fun `traveledSegmentToDraw is empty without a segment`() {
        assertEquals(emptyList(), TrackingScreenState().traveledSegmentToDraw)
        assertEquals(emptyList(), TrackingScreenState(trackingState = PAUSED).traveledSegmentToDraw)
    }

    @Test
    fun `camera does nothing for an empty path`() {
        listOf(false, true).forEach { isRecording ->
            assertEquals(CameraPlan.None, cameraPlanFor(emptyList(), pathAlreadySeen = false, isRecording))
            assertEquals(CameraPlan.None, cameraPlanFor(emptyList(), pathAlreadySeen = true, isRecording))
        }
    }

    @Test
    fun `camera follows a live session from its first path on, with one point or more`() {
        listOf(PATH.take(1), PATH).forEach { path ->
            val plan = cameraPlanFor(path, pathAlreadySeen = false, isRecording = true)
            assertEquals(CameraPlan.FollowLastPoint, plan, "for ${path.size} points")
        }
    }

    @Test
    fun `camera fits a restored path of two or more points once, when it is the first path seen`() {
        assertEquals(CameraPlan.FitPath, cameraPlanFor(PATH, pathAlreadySeen = false, isRecording = false))
        assertEquals(
            CameraPlan.FollowLastPoint,
            cameraPlanFor(PATH.take(1), pathAlreadySeen = false, isRecording = false)
        )
    }

    @Test
    fun `camera follows the last point once a path was seen, so a live session is never fitted`() {
        listOf(false, true).forEach { isRecording ->
            assertEquals(CameraPlan.FollowLastPoint, cameraPlanFor(PATH, pathAlreadySeen = true, isRecording))
            assertEquals(CameraPlan.FollowLastPoint, cameraPlanFor(PATH.take(1), pathAlreadySeen = true, isRecording))
        }
    }

    @Test
    fun `there is no location to show without a session or before the first fix`() {
        assertNull(locationToShow(emptyList()))
        // The first point is where the session was started.
        assertNull(locationToShow(listOf(Coordinates(52.0, 13.0))))
    }

    @Test
    fun `the location to show is the last point once there is a fix, also at the start point`() {
        val start = Coordinates(52.0, 13.0)
        val next = Coordinates(52.001, 13.0)

        assertEquals(start, locationToShow(listOf(start, start)))
        assertEquals(next, locationToShow(listOf(start, start, next)))
    }

    @Test
    fun `currentMetrics are the session metrics once a session exists and null while idle`() {
        assertForEveryState(
            mapOf(IDLE to null, TRACKING to METRICS, PAUSED to METRICS, FINISHED to METRICS)
        ) { it.currentMetrics }
    }

    @Test
    fun `canStart is true only when idle and the recording could not start`() {
        assertForEveryState(mapOf(IDLE to false, TRACKING to false, PAUSED to false, FINISHED to false)) { it.canStart }
        assertForEveryState(mapOf(IDLE to true, TRACKING to false, PAUSED to false, FINISHED to false)) {
            it.copy(notStartedReason = NotStartedReason.PermissionRefused).canStart
        }
    }

    @Test
    fun `canStart is false in every state while the stored session is loading`() {
        ALL_STATES.forEach { trackingState ->
            val state = TrackingScreenState(trackingState = trackingState, isRestoring = true)
            assertFalse(state.canStart, "for $trackingState")
        }
    }

    @Test
    fun `canPause is true only while tracking`() {
        assertForEveryState(mapOf(IDLE to false, TRACKING to true, PAUSED to false, FINISHED to false)) { it.canPause }
    }

    @Test
    fun `canResume is true only while paused`() {
        assertForEveryState(mapOf(IDLE to false, TRACKING to false, PAUSED to true, FINISHED to false)) { it.canResume }
    }

    @Test
    fun `canStop is true only while tracking or paused`() {
        assertForEveryState(mapOf(IDLE to false, TRACKING to true, PAUSED to true, FINISHED to false)) { it.canStop }
    }

    @Test
    fun `the controls are exactly what domain says, for every state and both restoring values`() {
        ALL_STATES.forEach { trackingState ->
            listOf(false, true).forEach { restoring ->
                // Start is offered in the not-started state only, so that one is compared.
                val state = TrackingScreenState(
                    trackingState = trackingState,
                    isRestoring = restoring,
                    notStartedReason = NotStartedReason.LocationUnavailable
                )
                val expected = trackingState.availableControls(isRestoring = restoring)
                val message = "for $trackingState, restoring $restoring"
                assertEquals(expected.canStart, state.canStart, message)
                assertEquals(expected.canPause, state.canPause, message)
                assertEquals(expected.canResume, state.canResume, message)
                assertEquals(expected.canStop, state.canStop, message)
                assertEquals(expected.canSave, state.canSave, message)
            }
        }
    }

    @Test
    fun `the stop sheet is shown for an open Stop request over a paused session only`() {
        ALL_STATES.forEach { trackingState ->
            val request = StopRequest(wasRecording = true)
            val state = TrackingScreenState(trackingState = trackingState, stopRequest = request)
            assertEquals(trackingState == PAUSED, state.isStopSheetShown, "for $trackingState")
            assertFalse(state.copy(stopRequest = null).isStopSheetShown, "no request, for $trackingState")
        }
    }

    @Test
    fun `the stop sheet offers Save from 200 m on`() {
        listOf(199.9 to false, 200.0 to true).forEach { (meters, isOffered) ->
            val paused = TrackingState.Paused(METRICS.copy(distanceMeters = meters))
            assertEquals(isOffered, TrackingScreenState(trackingState = paused).canSaveFromStopSheet, "at $meters m")
        }
    }

    private fun metricsOf(path: List<Coordinates>) = METRICS.copy(path = path)

    private companion object {
        val AFTER_RESUME = listOf(
            Coordinates(latitude = 52.010, longitude = 13.010),
            Coordinates(latitude = 52.011, longitude = 13.010)
        )
        val PATH = listOf(
            Coordinates(latitude = 52.000, longitude = 13.000),
            Coordinates(latitude = 52.001, longitude = 13.000)
        )
        val METRICS = TrackingMetrics(
            elapsedMillis = 60_000L,
            lastUpdateElapsedRealtimeMillis = 60_000L,
            distanceMeters = 111.0,
            path = PATH
        )

        val IDLE: TrackingState = TrackingState.Idle
        val TRACKING: TrackingState = TrackingState.Tracking(METRICS)
        val PAUSED: TrackingState = TrackingState.Paused(METRICS)
        val FINISHED: TrackingState = TrackingState.Finished(METRICS)
        val ALL_STATES = listOf(IDLE, TRACKING, PAUSED, FINISHED)
    }
}
