package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class UiTestPreparedSessionStoreTest {

    private val earlierSession = UiTestFixtures.pausedSession.copy(
        state = TrackingState.Finished(UiTestFixtures.pausedSession.state.metricsOrFail()),
        startedAtEpochMillis = 1L
    )

    @Test
    fun `the seed replaces what is stored before the first call and is not written again`() = runTest {
        val production = InMemorySessionStore(stored = earlierSession)
        val controls = UiTestControls(UiTestScenario.PausedSessionInRoomStore)
        val store = UiTestPreparedSessionStore(production, seed = UiTestFixtures.pausedSession, controls = controls)
        assertFalse(controls.isSessionStorePrepared, "prepared before any call")

        assertEquals(UiTestFixtures.pausedSession, store.load())
        assertTrue(controls.isSessionStorePrepared, "not prepared after the first call")

        store.save(earlierSession)
        assertEquals(earlierSession, store.load(), "the seed was written again")
        assertEquals(2, production.saves, "saves: the seed and the one of the test")
    }

    @Test
    fun `without a seed what is stored is cleared before the first call and not again`() = runTest {
        val production = InMemorySessionStore(stored = earlierSession)
        val controls = UiTestControls(UiTestScenario.PausedSessionInRoomStore) // one store to prepare
        val store = UiTestPreparedSessionStore(production, seed = null, controls = controls)

        store.save(UiTestFixtures.pausedSession)

        assertTrue(controls.isSessionStorePrepared, "not prepared after the first call")
        assertEquals(1, production.clears, "clears before the first save")
        assertEquals(UiTestFixtures.pausedSession, store.load(), "cleared again after the first call")
        assertEquals(1, production.clears)
    }

    @Test
    fun `a failing preparation is thrown and tried again by the next call`() = runTest {
        val production = InMemorySessionStore(stored = earlierSession, failsNextClear = true)
        val controls = UiTestControls(UiTestScenario.PausedSessionInRoomStore) // one store to prepare
        val store = UiTestPreparedSessionStore(production, seed = null, controls = controls)

        assertFailsWith<IllegalStateException> { store.load() }
        assertFalse(controls.isSessionStorePrepared, "prepared although the clear failed")

        assertNull(store.load(), "the second call did not clear")
        assertTrue(controls.isSessionStorePrepared)
    }

    @Test
    fun `the other scenarios never report a prepared session store`() {
        UiTestScenario.entries.forEach { scenario ->
            assertFalse(UiTestControls(scenario).isSessionStorePrepared, "$scenario")
        }
    }

    private fun TrackingState.metricsOrFail() = when (this) {
        is TrackingState.Paused -> metrics
        is TrackingState.Tracking -> metrics
        is TrackingState.Finished -> metrics
        TrackingState.Idle -> error("the fixture is not Idle")
    }

    /** A production store stand-in: one session in memory, the saves and clears it received. */
    private class InMemorySessionStore(
        private var stored: StoredTrackingSession?,
        private var failsNextClear: Boolean = false
    ) : TrackingSessionStore {
        var saves = 0
        var clears = 0

        override suspend fun save(session: StoredTrackingSession) {
            saves++
            stored = session
        }

        override suspend fun load(): StoredTrackingSession? = stored

        override suspend fun clear() {
            if (failsNextClear) {
                failsNextClear = false
                error("test: the clear failed")
            }
            clears++
            stored = null
        }
    }
}
