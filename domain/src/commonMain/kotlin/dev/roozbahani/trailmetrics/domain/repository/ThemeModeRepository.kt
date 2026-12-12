package dev.roozbahani.trailmetrics.domain.repository

import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import kotlinx.coroutines.flow.StateFlow
import kotlin.coroutines.cancellation.CancellationException

interface ThemeModeRepository {
    /**
     * The chosen mode; null until the first read of this process is done. [ThemeMode.System] when nothing was ever
     * chosen or the stored choice cannot be read.
     */
    val themeMode: StateFlow<ThemeMode?>

    /** Stores [mode], then shows it in [themeMode]. When storing fails, it throws and [themeMode] stays as it was. */
    @Throws(Exception::class, CancellationException::class)
    suspend fun setThemeMode(mode: ThemeMode)
}
