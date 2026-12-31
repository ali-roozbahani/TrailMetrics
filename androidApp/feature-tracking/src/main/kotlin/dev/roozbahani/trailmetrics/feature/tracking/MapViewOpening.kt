package dev.roozbahani.trailmetrics.feature.tracking

import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import kotlin.math.roundToInt

// How each view of the map opens, and the size that the arrow and the lines have from there on. iOS has the same
// numbers in TrackingMapPlan.swift and MapSizeFactor.swift.

/** The camera of this view on [target]: 2D is north up, 3D is tilted and turned to [direction]. */
internal fun MapViewMode.positionAt(target: LatLng, zoom: Float, direction: Double): CameraPosition {
    val position = CameraPosition.builder().target(target).zoom(zoom)
    return when (this) {
        MapViewMode.TwoD -> position.build()
        MapViewMode.ThreeD -> position.tilt(TILT_3D).bearing(direction.toFloat()).build()
    }
}

/** The zoom that this view opens at. */
internal val MapViewMode.openingZoom: Float
    get() = TrackingZooms()[this]

/** This view as it opens, before anything is known of the session but its [startPoint]. */
internal fun MapViewMode.openingPosition(startPoint: LatLng): CameraPosition =
    positionAt(startPoint, openingZoom, direction = 0.0)

/**
 * The size of the arrow and the width of the lines on a map at [zoom], as a multiple of those at [openingZoom]
 * (`design/tracking/spec.md`, "Behaviour"). In steps, each less than a dp of the widest arrow: nothing is drawn again
 * for another zoom of the same step.
 */
internal fun mapSizeFactor(zoom: Float, openingZoom: Float): Float {
    val factor = (1f + 0.2f * (zoom - openingZoom)).coerceIn(0.6f, 1.4f)
    return (factor * SIZE_STEPS).roundToInt() / SIZE_STEPS
}

private const val TILT_3D = 60f

/** For each whole of the factor. */
private const val SIZE_STEPS = 50f
