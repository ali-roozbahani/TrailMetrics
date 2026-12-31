package dev.roozbahani.trailmetrics.feature.tracking

import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch

/**
 * The view of the map, 2D or 3D: the stored choice, and from the first [switch] on the one made here, which stays for
 * this session when storing it fails ([onStoreFailed]). Used on the main thread only.
 */
internal class MapViewChoice(
    private val repository: MapViewModeRepository,
    private val scope: CoroutineScope,
    private val onStoreFailed: suspend () -> Unit
) {
    private val chosen = MutableStateFlow<MapViewMode?>(null)

    /** Null until the stored choice is read. */
    val mode: Flow<MapViewMode?> = combine(chosen, repository.mapViewMode) { chosen, stored -> chosen ?: stored }

    fun switch() {
        val newMode = (chosen.value ?: repository.mapViewMode.value ?: MapViewMode.ThreeD).other
        chosen.value = newMode
        scope.launch {
            try {
                repository.setMapViewMode(newMode)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                onStoreFailed()
            }
        }
    }
}

/** The view the button switches to. */
val MapViewMode.other: MapViewMode
    get() = when (this) {
        MapViewMode.TwoD -> MapViewMode.ThreeD
        MapViewMode.ThreeD -> MapViewMode.TwoD
    }
