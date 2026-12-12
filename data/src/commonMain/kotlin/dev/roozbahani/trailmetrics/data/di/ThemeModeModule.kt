package dev.roozbahani.trailmetrics.data.di

import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.data.settings.ThemeModeRepositoryImpl
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import org.koin.core.qualifier.named
import org.koin.dsl.module

private val THEME_MODE_SCOPE = named("themeModeScope")

val themeModeModule = module {
    // Every screen shows the theme: the scope lives as long as the app.
    single<CoroutineScope>(THEME_MODE_SCOPE) {
        CoroutineScope(SupervisorJob() + Dispatchers.Default)
    }

    single<ThemeModeRepository> {
        ThemeModeRepositoryImpl(
            storage = get<KeyValueStorage>(),
            ioDispatcher = get<CoroutineDispatcher>(ioDispatcherQualifier),
            logger = get<Logger>(),
            scope = get<CoroutineScope>(THEME_MODE_SCOPE)
        )
    }
}
