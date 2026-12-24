package dev.roozbahani.trailmetrics.data.location

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** As the real manager: one fix ends the updates, and stopping them drops a request that waits. */
private class FakeLocationManagerCommands : LocationManagerCommands {
    var isUpdating = false
        private set
    var isOneFixPending = false
        private set

    override fun startUpdates() {
        isUpdating = true
    }

    override fun stopUpdates() {
        isUpdating = false
        isOneFixPending = false
    }

    override fun requestOneFix() {
        isOneFixPending = true
    }

    fun endOneFix() {
        isOneFixPending = false
        isUpdating = false
    }
}

class LocationUpdateHubTest {

    private val manager = FakeLocationManagerCommands()
    private val hub = LocationUpdateHub(manager)
    private val sessionUpdates = mutableListOf<LocationUpdate>()
    private val screenUpdates = mutableListOf<LocationUpdate>()
    private val oneFixes = mutableListOf<Result<Coordinates>>()
    private val session: (LocationUpdate) -> Unit = { sessionUpdates += it }
    private val screen: (LocationUpdate) -> Unit = { screenUpdates += it }
    private val oneFix: (Result<Coordinates>) -> Unit = { oneFixes += it }

    @Test
    fun `a screen that stops collecting does not end the updates of a session`() {
        hub.addCollector(screen)
        hub.addCollector(session)
        hub.onFix(FIX)

        hub.removeCollector(screen)
        hub.onFix(FIX)

        assertTrue(manager.isUpdating)
        assertEquals(listOf<LocationUpdate>(FIX), screenUpdates)
        assertEquals(listOf<LocationUpdate>(FIX, FIX), sessionUpdates)
    }

    @Test
    fun `the updates stop with the last collector`() {
        hub.addCollector(screen)
        hub.addCollector(session)

        hub.removeCollector(session)
        hub.removeCollector(screen)

        assertEquals(false, manager.isUpdating)
    }

    @Test
    fun `removing a collector that was refused the permission stops nothing`() {
        hub.addCollector(session)

        hub.removeCollector(screen)

        assertTrue(manager.isUpdating)
    }

    @Test
    fun `one fix comes from the running updates and does not end them`() {
        hub.addCollector(session)

        hub.addOneFix(oneFix)
        assertEquals(false, manager.isOneFixPending)
        hub.onFix(FIX)
        hub.onFix(FIX)

        assertEquals(listOf(Result.success(FIX.coordinates)), oneFixes)
        assertTrue(manager.isUpdating)
    }

    @Test
    fun `updates that began while one fix was requested go on after it`() {
        hub.addOneFix(oneFix)
        hub.addCollector(session)

        manager.endOneFix()
        hub.onFix(FIX)

        assertEquals(listOf(Result.success(FIX.coordinates)), oneFixes)
        assertTrue(manager.isUpdating)
    }

    @Test
    fun `one fix that waits when the last collector leaves is requested again`() {
        hub.addCollector(session)
        hub.addOneFix(oneFix)

        hub.removeCollector(session)

        assertTrue(manager.isOneFixPending)
    }

    @Test
    fun `an error reaches the collectors and everybody who waits for one fix`() {
        val error = RouteError.LocationUnavailable()
        hub.addOneFix(oneFix)
        hub.addOneFix { oneFixes += it }
        hub.addCollector(session)

        hub.onError(error)

        assertEquals(listOf<LocationUpdate>(LocationUpdate.Unavailable(error)), sessionUpdates)
        assertEquals(listOf(Result.failure(error), Result.failure<Coordinates>(error)), oneFixes)
    }

    @Test
    fun `a cancelled wait for one fix gets nothing`() {
        hub.addOneFix(oneFix)

        hub.removeOneFix(oneFix)
        hub.onFix(FIX)

        assertEquals(emptyList(), oneFixes)
    }

    private companion object {
        val FIX = LocationUpdate.Success(Coordinates(47.0, 8.0), speedMetersPerSecond = null, accuracyMeters = 5f)
    }
}
