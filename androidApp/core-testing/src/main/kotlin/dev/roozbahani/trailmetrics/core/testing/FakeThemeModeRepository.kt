package dev.roozbahani.trailmetrics.core.testing

import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Starts as the real repository does before its first read ([initialMode] null), until [finishFirstRead]. */
class FakeThemeModeRepository(initialMode: ThemeMode? = null) : ThemeModeRepository {

    private val _themeMode = MutableStateFlow(initialMode)
    override val themeMode: StateFlow<ThemeMode?> = _themeMode.asStateFlow()

    /** When set, [setThemeMode] throws it and [themeMode] stays as it was. */
    var setThemeModeFailure: Throwable? = null

    val savedModes = mutableListOf<ThemeMode>()

    fun finishFirstRead(storedMode: ThemeMode) {
        _themeMode.value = storedMode
    }

    override suspend fun setThemeMode(mode: ThemeMode) {
        setThemeModeFailure?.let { throw it }
        savedModes += mode
        _themeMode.value = mode
    }
}
