package dev.roozbahani.trailmetrics.core.map

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.Marker
import com.google.maps.android.compose.rememberUpdatedMarkerState
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.domain.model.Coordinates

/**
 * The live location: an arrow along [direction], in degrees clockwise from north, above every line of the map. A tap on
 * it does nothing. A new [sizeFactor], which scales the arrow, draws a new image: change it in steps.
 *
 * Without [mapBearing] it is the flat arrow of the 2D view, which lies on the map. With it, it is the solid arrow of
 * the 3D view, drawn as it looks on a map that is tilted and turned to [mapBearing].
 */
@Composable
fun CurrentLocationMarker(
    coordinates: Coordinates,
    direction: Double,
    sizeFactor: Float = 1f,
    mapBearing: Double? = null
) {
    val color = MaterialTheme.trailColors.location
    val isFlat = mapBearing == null
    Marker(
        state = rememberUpdatedMarkerState(
            position = LatLng(coordinates.latitude, coordinates.longitude)
        ),
        anchor = if (isFlat) FlatArrowAnchor else SolidArrowAnchor,
        flat = isFlat,
        icon = if (mapBearing == null) {
            rememberMarkerIcon(FlatArrowSize * sizeFactor, color) { drawFlatArrow(color) }
        } else {
            rememberSolidArrowIcons(color)[SolidArrowLook(solidArrowTurn(direction, mapBearing), sizeFactor)]
        },
        rotation = if (isFlat) direction.toFloat() else 0f,
        // The lines have 0.
        zIndex = 1f,
        // Handled, so the SDK does not move the camera to the marker.
        onClick = { true }
    )
}
