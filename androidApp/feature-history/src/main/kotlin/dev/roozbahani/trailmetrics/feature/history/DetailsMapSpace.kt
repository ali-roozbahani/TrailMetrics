package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import com.google.android.gms.maps.CameraUpdate
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import dev.roozbahani.trailmetrics.core.map.MAP_WORLD_SIZE_DP
import dev.roozbahani.trailmetrics.core.map.MapWorldPoint
import dev.roozbahani.trailmetrics.core.map.toMapWorldPoint
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import kotlin.math.log2

/** The map of Detail in pixels: its whole [size], and [free], the part of it that no button and no panel covers. */
internal data class DetailsMapSpace(val size: IntSize, val free: IntRect) {

    /**
     * The camera that shows the whole recorded path and the whole planned route in the free part, [fitPadding] from
     * its edges. The SDK gets the whole map's size: it takes the map's own padding off itself, and off the free part
     * it would be taken twice. One single point has no extent to fit and gets the default zoom. Null when there is
     * nothing to show or no space to show it in.
     */
    fun fittingCamera(activity: ActivityRecord, fitPadding: Int): CameraUpdate? {
        val bounds = boundsToFit(activity) ?: return null
        if (bounds.isOnePoint) return CameraUpdateFactory.newLatLngZoom(bounds.center, DEFAULT_ZOOM)
        return CameraUpdateFactory.newLatLngBounds(bounds, size.width, size.height, paddingOf(fitPadding))
    }

    /**
     * What [fittingCamera] shows, as a position: `CameraUpdateFactory` throws until a map exists, and a map without a
     * position shows the world until its first camera move. Null as [fittingCamera] is.
     */
    fun fittingCameraPosition(activity: ActivityRecord, fitPadding: Int, density: Density): CameraPosition? {
        val bounds = boundsToFit(activity) ?: return null
        if (bounds.isOnePoint) return CameraPosition.fromLatLngZoom(bounds.center, DEFAULT_ZOOM)
        val southWest = bounds.southwest.toMapWorldPoint()
        val northEast = bounds.northeast.toMapWorldPoint()
        // Bounds across the date line end west of their start.
        val width = (northEast.x - southWest.x).let { if (it < 0) it + 1 else it }
        val height = southWest.y - northEast.y
        val padding = 2 * paddingOf(fitPadding)
        val worldSize = minOf((free.width - padding) / width, (free.height - padding) / height)
        val zoom = log2(worldSize / (MAP_WORLD_SIZE_DP * density.density)).coerceIn(SMALLEST_ZOOM, LARGEST_ZOOM)
        val center = MapWorldPoint(southWest.x + width / 2, northEast.y + height / 2)
        return CameraPosition.fromLatLngZoom(center.toLatLng(), zoom.toFloat())
    }

    private fun boundsToFit(activity: ActivityRecord): LatLngBounds? {
        val points = activity.actualPath + activity.plannedRoutePoints
        if (points.isEmpty() || free.isEmpty) return null
        return LatLngBounds.builder()
            .apply { points.forEach { include(LatLng(it.latitude, it.longitude)) } }
            .build()
    }

    /** [wanted], less where the free part is small, so that the padding always leaves room. */
    private fun paddingOf(wanted: Int): Int = minOf(wanted, minOf(free.width, free.height) / SMALLEST_PADDED_PART)
}

private val LatLngBounds.isOnePoint: Boolean get() = southwest == northeast

private const val DEFAULT_ZOOM = 15f

/** The padding takes at most this part of the free width and height at each side, so half of both stays free. */
private const val SMALLEST_PADDED_PART = 4

/** The zooms of the Maps SDK. */
private const val SMALLEST_ZOOM = 2.0
private const val LARGEST_ZOOM = 21.0
