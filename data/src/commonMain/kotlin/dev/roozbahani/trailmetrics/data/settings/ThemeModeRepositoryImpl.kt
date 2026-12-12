package dev.roozbahani.trailmetrics.data.settings

import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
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
 * Keeps the theme choice in [storage]. Creating it starts the first read in [scope] on [ioDispatcher] and returns at
 * once. One instance for the app; [scope] lives as long as the app.
 */
class ThemeModeRepositoryImpl(
    private val storage: KeyValueStorage,
    private val ioDispatcher: CoroutineDispatcher,
    private val logger: Logger,
    scope: CoroutineScope
) : ThemeModeRepository {

    private val _themeMode = MutableStateFlow<ThemeMode?>(null)
    override val themeMode: StateFlow<ThemeMode?> = _themeMode.asStateFlow()

    // Orders the writes only: a choice does not wait for a slow first read.
    private val writes = Mutex()

    init {
        scope.launch(ioDispatcher) {
            // Only while still null: a choice made during this read is newer than what it read.
            _themeMode.compareAndSet(expect = null, update = readStoredMode())
        }
    }

    override suspend fun setThemeMode(mode: ThemeMode) = writes.withLock {
        withContext(ioDispatcher) {
            storage.putString(KEY_THEME_MODE, mode.name)
            // In this block, because withContext throws instead of returning when the caller was cancelled meanwhile:
            // the stored mode and the shown one would then differ.
            _themeMode.value = mode
        }
    }

    private fun readStoredMode(): ThemeMode =
        try {
            storage.getString(KEY_THEME_MODE)?.let(::modeNamed) ?: ThemeMode.System
        } catch (e: CancellationException) {
            throw e
        } catch (expected: Exception) {
            logger.error(TAG, "Reading the stored theme mode failed: ${expected::class.simpleName}")
            ThemeMode.System
        }

    private fun modeNamed(stored: String): ThemeMode? {
        val mode = ThemeMode.entries.firstOrNull { it.name == stored }
        if (mode == null) logger.error(TAG, "The stored theme mode is unknown")
        return mode
    }

    private companion object {
        const val TAG = "ThemeModeRepository"
        const val KEY_THEME_MODE = "theme_mode"
    }
}
