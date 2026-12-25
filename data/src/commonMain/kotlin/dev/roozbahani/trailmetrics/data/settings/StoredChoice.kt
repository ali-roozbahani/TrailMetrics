package dev.roozbahani.trailmetrics.data.settings

import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlin.coroutines.cancellation.CancellationException

/**
 * What a [StoredChoice] chooses from: its [entries], stored by name under [key], and the [default] when nothing
 * readable is stored. [logTag] and [logName] name it in the log.
 */
internal class ChoiceSetting<T : Enum<T>>(
    val key: String,
    val entries: List<T>,
    val default: T,
    val logTag: String,
    val logName: String
)

/**
 * Keeps one choice of the user in [storage]. Creating it starts the first read in [scope] on [ioDispatcher] and returns
 * at once. One instance per [setting] for the app; [scope] lives as long as the app.
 */
internal class StoredChoice<T : Enum<T>>(
    private val setting: ChoiceSetting<T>,
    private val storage: KeyValueStorage,
    private val ioDispatcher: CoroutineDispatcher,
    private val logger: Logger,
    scope: CoroutineScope
) {
    private val _value = MutableStateFlow<T?>(null)

    /** Null until the first read is done. */
    val value: StateFlow<T?> = _value.asStateFlow()

    // Orders the writes only: a choice does not wait for a slow first read.
    private val writes = Mutex()

    init {
        scope.launch(ioDispatcher) {
            // Only while still null: a choice made during this read is newer than what it read.
            _value.compareAndSet(expect = null, update = readStored())
        }
    }

    suspend fun set(choice: T) = writes.withLock {
        withContext(ioDispatcher) {
            storage.putString(setting.key, choice.name)
            // In this block, because withContext throws instead of returning when the caller was cancelled meanwhile:
            // the stored choice and the shown one would then differ.
            _value.value = choice
        }
    }

    private fun readStored(): T =
        try {
            storage.getString(setting.key)?.let(::entryNamed) ?: setting.default
        } catch (e: CancellationException) {
            throw e
        } catch (expected: Exception) {
            logger.error(setting.logTag, "Reading the stored ${setting.logName} failed: ${expected::class.simpleName}")
            setting.default
        }

    private fun entryNamed(stored: String): T? {
        val entry = setting.entries.firstOrNull { it.name == stored }
        if (entry == null) logger.error(setting.logTag, "The stored ${setting.logName} is unknown")
        return entry
    }
}
