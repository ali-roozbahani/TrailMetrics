package dev.roozbahani.trailmetrics.domain.model

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class SaveableSessionTest {

    private fun metrics(distanceMeters: Double) = TrackingMetrics(
        elapsedMillis = 60_000L,
        lastUpdateElapsedRealtimeMillis = 60_000L,
        distanceMeters = distanceMeters,
        path = listOf(Coordinates(1.0, 1.0), Coordinates(1.1, 1.1))
    )

    @Test
    fun `a Paused session can be saved from 200 m on`() {
        assertEquals(200.0, MIN_SAVEABLE_DISTANCE_METERS)
        assertFalse(TrackingState.Paused(metrics(199.9)).canBeSaved())
        assertTrue(TrackingState.Paused(metrics(200.0)).canBeSaved())
    }

    @Test
    fun `a Finished session can be saved at any distance`() {
        assertTrue(TrackingState.Finished(metrics(0.0)).canBeSaved())
    }

    @Test
    fun `a Tracking session and Idle cannot be saved`() {
        assertFalse(TrackingState.Tracking(metrics(5_000.0)).canBeSaved())
        assertFalse(TrackingState.Idle.canBeSaved())
    }
}
