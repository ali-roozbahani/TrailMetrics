package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * The production route-draft store of a scenario that clears it at launch
 * ([UiTestProductionRouteDraftStore.Cleared]). Before the first call of this launch reaches [production], what it
 * holds is cleared; then [UiTestControls.isSessionStorePrepared] counts it as prepared. Every call, that first one
 * included, then goes to [production] unchanged.
 *
 * A failing clear is thrown to the caller, as a failing store would throw, and is tried again by the next call.
 */
internal class UiTestPreparedRouteDraftStore(
    private val production: RouteDraftStore,
    private val controls: UiTestControls
) : RouteDraftStore {
    private val preparation = Mutex()
    private var isPrepared = false

    override suspend fun save(draft: StoredRouteDraft) {
        prepareOnce()
        production.save(draft)
    }

    override suspend fun load(): StoredRouteDraft? {
        prepareOnce()
        return production.load()
    }

    override suspend fun clear() {
        prepareOnce()
        production.clear()
    }

    private suspend fun prepareOnce() = preparation.withLock {
        if (isPrepared) return@withLock
        production.clear()
        isPrepared = true
        controls.markSessionStorePrepared()
    }
}
