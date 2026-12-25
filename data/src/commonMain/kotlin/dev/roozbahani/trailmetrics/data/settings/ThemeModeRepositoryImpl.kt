package dev.roozbahani.trailmetrics.data.settings

import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.StateFlow

/** Keeps the theme choice in [storage], as [StoredChoice] says: one instance for the app. */
class ThemeModeRepositoryImpl(
    storage: KeyValueStorage,
    ioDispatcher: CoroutineDispatcher,
    logger: Logger,
    scope: CoroutineScope
) : ThemeModeRepository {

    private val choice = StoredChoice(
        setting = ChoiceSetting(
            key = "theme_mode",
            entries = ThemeMode.entries,
            default = ThemeMode.System,
            logTag = "ThemeModeRepository",
            logName = "theme mode"
        ),
        storage = storage,
        ioDispatcher = ioDispatcher,
        logger = logger,
        scope = scope
    )

    override val themeMode: StateFlow<ThemeMode?> = choice.value

    override suspend fun setThemeMode(mode: ThemeMode) = choice.set(mode)
}
