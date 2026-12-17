package dev.roozbahani.trailmetrics.core.map

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.luminance
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.CameraPositionState
import com.google.maps.android.compose.ComposeMapColorScheme
import com.google.maps.android.compose.GoogleMap
import com.google.maps.android.compose.MapUiSettings

/**
 * The app's map. Its style follows the theme the app shows, which the user can set apart from the system's, so it is
 * read from the color scheme and never from the system (`FOLLOW_SYSTEM`).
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
    val uiSettings = remember(zoomControlsEnabled) { MapUiSettings(zoomControlsEnabled = zoomControlsEnabled) }
    val isDarkTheme = MaterialTheme.colorScheme.background.luminance() < DARK_LUMINANCE
    GoogleMap(
        modifier = modifier.fillMaxSize(),
        cameraPositionState = cameraPositionState,
        onMapLoaded = onMapLoaded,
        onMapClick = onMapClick,
        uiSettings = uiSettings,
        contentPadding = controls.contentPadding,
        mapColorScheme = if (isDarkTheme) ComposeMapColorScheme.DARK else ComposeMapColorScheme.LIGHT
    ) {
        content()
    }
}

/**
 * The map's own controls on a screen: [contentPadding] keeps them (the Google logo, the zoom controls) out of the area
 * the screen covers with its own content; [zoomControlsEnabled] false hides the SDK's zoom controls for a screen that
 * draws its own.
 */
@Immutable
data class TrailMapControls(
    val contentPadding: PaddingValues = PaddingValues(),
    val zoomControlsEnabled: Boolean = true
)

private const val DARK_LUMINANCE = 0.5f
