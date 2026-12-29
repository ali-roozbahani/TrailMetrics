package dev.roozbahani.trailmetrics.core.map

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
import com.google.android.gms.maps.MapView
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.CameraPositionState
import com.google.maps.android.compose.ComposeMapColorScheme
import com.google.maps.android.compose.GoogleMap
import com.google.maps.android.compose.MapProperties
import com.google.maps.android.compose.MapUiSettings

/**
 * The app's map. Its style follows the theme the app shows, which the user can set apart from the system's, so it is
 * read from the color scheme and never from the system (`FOLLOW_SYSTEM`).
 *
 * The map is created at [cameraPositionState]'s position: the SDK can draw a new map before it is ready to be moved,
 * and without a position it draws the world.
 *
 * [onMapClick] gets the point of a tap on the map (not on a marker), and [controls] says where the map's own controls
 * go and which of them it shows ([TrailMapControls]).
 *
 * With a [LocalMapKeeper] the map outlives this composition and is shown again by the next one.
 *
 * In a debug build it also ends the reports of slow work on the main thread ([endMainThreadReports]).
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
    val uiSettings = remember(controls) { controls.toUiSettings() }
    val properties = remember(controls.buildingsEnabled) { controls.toProperties() }
    val isDarkTheme = MaterialTheme.colorScheme.background.luminance() < DARK_LUMINANCE
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    val positionWithoutPadding = {
        cameraPositionState.position.withoutPadding(controls.contentPadding, density, direction)
    }
    val keeper = LocalMapKeeper.current
    val applicationInfo = LocalContext.current.applicationInfo
    GoogleMap(
        modifier = modifier.fillMaxSize(),
        cameraPositionState = cameraPositionState,
        googleMapOptionsFactory = {
            // Here, because it runs once per map, right before the map's view is made.
            endMainThreadReports(applicationInfo)
            GoogleMapOptions().camera(positionWithoutPadding())
        },
        onMapLoaded = onMapLoaded,
        onMapClick = onMapClick,
        properties = properties,
        uiSettings = uiSettings,
        contentPadding = controls.contentPadding,
        mapColorScheme = if (isDarkTheme) ComposeMapColorScheme.DARK else ComposeMapColorScheme.LIGHT,
        mapViewFactory = keeper?.let { it::viewFor } ?: ::MapView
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
 * draws its own or has no place for them, and [compassEnabled] false the compass of a turned map. [gesturesEnabled]
 * false keeps the user from moving the map, and [panWhileZoomingEnabled] false keeps the middle of the map in its place
 * while he zooms or turns it. [buildingsEnabled] shows the buildings as solids, which a tilted map needs to look like one.
 */
@Immutable
data class TrailMapControls(
    val contentPadding: PaddingValues = PaddingValues(),
    val zoomControlsEnabled: Boolean = true,
    val compassEnabled: Boolean = true,
    val gesturesEnabled: Boolean = true,
    val panWhileZoomingEnabled: Boolean = true,
    val buildingsEnabled: Boolean = false
)

internal fun TrailMapControls.toProperties() = MapProperties(isBuildingEnabled = buildingsEnabled)

internal fun TrailMapControls.toUiSettings() = MapUiSettings(
    compassEnabled = compassEnabled,
    zoomControlsEnabled = zoomControlsEnabled,
    rotationGesturesEnabled = gesturesEnabled,
    scrollGesturesEnabled = gesturesEnabled,
    tiltGesturesEnabled = gesturesEnabled,
    zoomGesturesEnabled = gesturesEnabled,
    scrollGesturesEnabledDuringRotateOrZoom = panWhileZoomingEnabled
)

private const val DARK_LUMINANCE = 0.5f
