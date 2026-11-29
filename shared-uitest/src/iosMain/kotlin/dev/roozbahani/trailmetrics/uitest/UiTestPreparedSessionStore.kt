package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * The production session store of a scenario that seeds or clears it at launch
 * ([UiTestProductionSessionStore.ReplacedByPausedSession], [UiTestProductionSessionStore.Cleared]). Before the first
 * call of this launch reaches [production] (the app's restore at launch), what [production] holds is replaced by
 * [seed], or cleared when [seed] is null; then [UiTestControls.isSessionStorePrepared] turns true. Every call,
 * that first one included, then goes to [production] unchanged.
 *
 * A failing seed or clear is thrown to the caller, as a failing store would throw, and is tried again by the
 * next call.
 */
internal class UiTestPreparedSessionStore(
    private val production: TrackingSessionStore,
    private val seed: StoredTrackingSession?,
    private val controls: UiTestControls
) : TrackingSessionStore {
    private val preparation = Mutex()
    private var isPrepared = false

    override suspend fun save(session: StoredTrackingSession) {
        prepareOnce()
        production.save(session)
    }

    override suspend fun load(): StoredTrackingSession? {
        prepareOnce()
        return production.load()
    }

    override suspend fun clear() {
        prepareOnce()
        production.clear()
    }

    private suspend fun prepareOnce() = preparation.withLock {
        if (isPrepared) return@withLock
        if (seed == null) production.clear() else production.save(seed)
        isPrepared = true
        controls.markSessionStorePrepared()
    }
}
