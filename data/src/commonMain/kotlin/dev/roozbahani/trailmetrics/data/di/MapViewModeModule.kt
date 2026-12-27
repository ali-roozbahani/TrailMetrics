package dev.roozbahani.trailmetrics.data.di

import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.data.settings.MapViewModeRepositoryImpl
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import org.koin.core.qualifier.named
import org.koin.dsl.module

private val MAP_VIEW_MODE_SCOPE = named("mapViewModeScope")

val mapViewModeModule = module {
    // The choice outlives the Tracking screen that shows it: the scope lives as long as the app.
    single<CoroutineScope>(MAP_VIEW_MODE_SCOPE) {
        CoroutineScope(SupervisorJob() + Dispatchers.Default)
    }

    single<MapViewModeRepository> {
        MapViewModeRepositoryImpl(
            storage = get<KeyValueStorage>(),
            ioDispatcher = get<CoroutineDispatcher>(ioDispatcherQualifier),
            logger = get<Logger>(),
            scope = get<CoroutineScope>(MAP_VIEW_MODE_SCOPE)
        )
    }
}
