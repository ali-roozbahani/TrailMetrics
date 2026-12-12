package dev.roozbahani.trailmetrics.data.settings

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Runnable
import kotlin.coroutines.CoroutineContext

/**
 * Runs nothing until [runPending], which may be called from inside a running block: a test can so let one storage
 * call finish in the middle of another, which the one queue of a test scheduler does not allow.
 */
internal class ManualDispatcher : CoroutineDispatcher() {
    private val pending = ArrayDeque<Runnable>()

    override fun dispatch(context: CoroutineContext, block: Runnable) {
        pending += block
    }

    fun runPending() {
        while (pending.isNotEmpty()) pending.removeFirst().run()
    }
}
