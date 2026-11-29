package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class UiTestPreparedRouteDraftStoreTest {

    private val earlierDraft = StoredRouteDraft(
        startPoint = UiTestFixtures.start,
        waypoints = emptyList(),
        generatedRoute = UiTestFixtures.route,
        activityType = ActivityType.entries.first()
    )

    @Test
    fun `what is stored is cleared before the first call and not again`() = runTest {
        val production = InMemoryRouteDraftStore(stored = earlierDraft)
        val controls = UiTestControls(UiTestScenario.PlannedRouteInRoomStore)
        val store = UiTestPreparedRouteDraftStore(production, controls)
        assertFalse(controls.isSessionStorePrepared, "prepared before any call")

        assertNull(store.load(), "the earlier plan was not cleared")
        assertTrue(controls.isSessionStorePrepared, "not prepared after the first call")

        store.save(earlierDraft)
        assertEquals(earlierDraft, store.load(), "cleared again after the first call")
        assertEquals(1, production.clears)
    }

    @Test
    fun `a failing clear is thrown and tried again by the next call`() = runTest {
        val production = InMemoryRouteDraftStore(stored = earlierDraft, failsNextClear = true)
        val controls = UiTestControls(UiTestScenario.PlannedRouteInRoomStore)
        val store = UiTestPreparedRouteDraftStore(production, controls)

        assertFailsWith<IllegalStateException> { store.load() }
        assertFalse(controls.isSessionStorePrepared, "prepared although the clear failed")

        assertNull(store.load(), "the second call did not clear")
        assertTrue(controls.isSessionStorePrepared)
    }

    @Test
    fun `the clearing scenario is prepared only when both its stores are`() = runTest {
        val controls = UiTestControls(UiTestScenario.ClearedRoomSessionStore)
        val draftStore = UiTestPreparedRouteDraftStore(InMemoryRouteDraftStore(stored = earlierDraft), controls)

        draftStore.load()
        assertFalse(controls.isSessionStorePrepared, "prepared with the session store not yet cleared")

        controls.markSessionStorePrepared()
        assertTrue(controls.isSessionStorePrepared)
    }

    /** A production store stand-in: one draft in memory and the clears it received. */
    private class InMemoryRouteDraftStore(
        private var stored: StoredRouteDraft?,
        private var failsNextClear: Boolean = false
    ) : RouteDraftStore {
        var clears = 0

        override suspend fun save(draft: StoredRouteDraft) {
            stored = draft
        }

        override suspend fun load(): StoredRouteDraft? = stored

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
