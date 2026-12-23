package dev.roozbahani.trailmetrics.core.map

import android.content.Context
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import com.google.android.gms.maps.GoogleMapOptions
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.CameraPositionState
import com.google.maps.android.compose.ComposeMapColorScheme
import com.google.maps.android.compose.GoogleMap
import com.google.maps.android.compose.MapProperties
import com.google.maps.android.compose.MapUiSettings
import dev.roozbahani.trailmetrics.core.ui.permission.hasLocationPermission

/**
 * The app's map. Its style follows the theme the app shows, which the user can set apart from the system's, so it is
 * read from the color scheme and never from the system (`FOLLOW_SYSTEM`).
 *
 * The map is created at [cameraPositionState]'s position: the SDK can draw a new map before it is ready to be moved,
 * and without a position it draws the world.
 *
 * [onMapClick] gets the point of a tap on the map (not on a marker), and [controls] says where the map's own controls
 * go and which of them it shows ([TrailMapControls]).
 */
@Composable
fun TrailGoogleMap(
    cameraPositionState: CameraPositionState,
    modifier: Modifier = Modifier,
    onMapClick: (LatLng) -> Unit = {},
    onMapLoaded: () -> Unit = {},
    controls: TrailMapControls = TrailMapControls(),
    content: @Composable () -> Unit
) {
    val zoomControlsEnabled = controls.zoomControlsEnabled
    val uiSettings = remember(zoomControlsEnabled) {
        MapUiSettings(zoomControlsEnabled = zoomControlsEnabled, myLocationButtonEnabled = false)
    }
    val isLocationDotShown = controls.isLocationDotShown(LocalContext.current)
    val properties = remember(isLocationDotShown) { MapProperties(isMyLocationEnabled = isLocationDotShown) }
    val isDarkTheme = MaterialTheme.colorScheme.background.luminance() < DARK_LUMINANCE
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    val positionWithoutPadding = {
        cameraPositionState.position.withoutPadding(controls.contentPadding, density, direction)
    }
    GoogleMap(
        modifier = modifier.fillMaxSize(),
        cameraPositionState = cameraPositionState,
        googleMapOptionsFactory = { GoogleMapOptions().camera(positionWithoutPadding()) },
        onMapLoaded = onMapLoaded,
        onMapClick = onMapClick,
        properties = properties,
        uiSettings = uiSettings,
        contentPadding = controls.contentPadding,
        mapColorScheme = if (isDarkTheme) ComposeMapColorScheme.DARK else ComposeMapColorScheme.LIGHT
    ) {
        content()
    }
}

/**
 * The position that shows on a map without padding what this one shows on a map with [padding]. A map's target is at
 * the centre of the part its padding leaves free, and it keeps the target when the padding is set: a new map, which has
 * no padding yet, would show the place elsewhere and then jump.
 */
internal fun CameraPosition.withoutPadding(
    padding: PaddingValues,
    density: Density,
    direction: LayoutDirection
): CameraPosition {
    val fromFreeCenter = with(density) {
        Offset(
            x = (padding.calculateRightPadding(direction) - padding.calculateLeftPadding(direction)).toPx() / 2,
            y = (padding.calculateBottomPadding() - padding.calculateTopPadding()).toPx() / 2
        )
    }
    val mapCenter = target.toMapWorldPoint().movedBy(fromFreeCenter, zoom, density)
    return CameraPosition.builder(this).target(mapCenter.toLatLng()).build()
}

/**
 * The map's own controls on a screen: [contentPadding] keeps them (the Google logo, the zoom controls) out of the area
 * the screen covers with its own content; [zoomControlsEnabled] false hides the SDK's zoom controls for a screen that
 * draws its own. [locationDotEnabled] shows the SDK's dot at the current location, without its button, as long as the
 * app has a location permission.
 */
@Immutable
data class TrailMapControls(
    val contentPadding: PaddingValues = PaddingValues(),
    val zoomControlsEnabled: Boolean = true,
    val locationDotEnabled: Boolean = false
)

/** Asked where the map is drawn, not only by the screen: the SDK throws when the permission is gone meanwhile. */
internal fun TrailMapControls.isLocationDotShown(context: Context): Boolean =
    locationDotEnabled && hasLocationPermission(context)

private const val DARK_LUMINANCE = 0.5f
