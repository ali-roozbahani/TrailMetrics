package dev.roozbahani.trailmetrics.domain.repository

import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import kotlinx.coroutines.flow.StateFlow
import kotlin.coroutines.cancellation.CancellationException

interface MapViewModeRepository {
    /**
     * The chosen view; null until the first read of this process is done. [MapViewMode.ThreeD] when nothing was ever
     * chosen or the stored choice cannot be read.
     */
    val mapViewMode: StateFlow<MapViewMode?>

    /**
     * Stores [mode], then shows it in [mapViewMode]. When storing fails, it throws and [mapViewMode] stays as it was.
     */
    @Throws(Exception::class, CancellationException::class)
    suspend fun setMapViewMode(mode: MapViewMode)
}
