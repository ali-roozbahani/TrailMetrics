package dev.roozbahani.trailmetrics.data.settings

import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.StateFlow

/** Keeps the choice of the map's view in [storage], as [StoredChoice] says: one instance for the app. */
class MapViewModeRepositoryImpl(
    storage: KeyValueStorage,
    ioDispatcher: CoroutineDispatcher,
    logger: Logger,
    scope: CoroutineScope
) : MapViewModeRepository {

    private val choice = StoredChoice(
        setting = ChoiceSetting(
            key = "map_view_mode",
            entries = MapViewMode.entries,
            default = MapViewMode.ThreeD,
            logTag = "MapViewModeRepository",
            logName = "map view mode"
        ),
        storage = storage,
        ioDispatcher = ioDispatcher,
        logger = logger,
        scope = scope
    )

    override val mapViewMode: StateFlow<MapViewMode?> = choice.value

    override suspend fun setMapViewMode(mode: MapViewMode) = choice.set(mode)
}
