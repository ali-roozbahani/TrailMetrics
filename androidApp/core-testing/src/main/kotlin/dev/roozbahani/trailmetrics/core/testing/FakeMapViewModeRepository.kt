package dev.roozbahani.trailmetrics.core.testing

import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Starts as the real repository does before its first read ([initialMode] null), until [finishFirstRead]. */
class FakeMapViewModeRepository(initialMode: MapViewMode? = null) : MapViewModeRepository {

    private val _mapViewMode = MutableStateFlow(initialMode)
    override val mapViewMode: StateFlow<MapViewMode?> = _mapViewMode.asStateFlow()

    /** When set, [setMapViewMode] throws it and [mapViewMode] stays as it was. */
    var setMapViewModeFailure: Throwable? = null

    /** When set, [setMapViewMode] waits for it before it stores or throws; waiting calls go on in their order. */
    var setMapViewModeGate: CompletableDeferred<Unit>? = null

    val savedModes = mutableListOf<MapViewMode>()

    fun finishFirstRead(storedMode: MapViewMode) {
        _mapViewMode.value = storedMode
    }

    override suspend fun setMapViewMode(mode: MapViewMode) {
        val failure = setMapViewModeFailure
        setMapViewModeGate?.await()
        failure?.let { throw it }
        savedModes += mode
        _mapViewMode.value = mode
    }
}
