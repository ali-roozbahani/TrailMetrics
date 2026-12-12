package dev.roozbahani.trailmetrics.core.map

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.luminance
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.CameraPositionState
import com.google.maps.android.compose.ComposeMapColorScheme
import com.google.maps.android.compose.GoogleMap

/**
 * The app's map. Its style follows the theme the app shows, which the user can set apart from the system's, so it is
 * read from the color scheme and never from the system (`FOLLOW_SYSTEM`).
 */
@Composable
fun TrailGoogleMap(
    cameraPositionState: CameraPositionState,
    modifier: Modifier = Modifier,
    onMapLongClicked: ((LatLng) -> Unit)? = null,
    onMapLoaded: () -> Unit = {},
    content: @Composable () -> Unit
) {
    val isDarkTheme = MaterialTheme.colorScheme.background.luminance() < DARK_LUMINANCE
    GoogleMap(
        modifier = modifier.fillMaxSize(),
        cameraPositionState = cameraPositionState,
        onMapLoaded = onMapLoaded,
        onMapLongClick = { latLng -> onMapLongClicked?.invoke(latLng) },
        mapColorScheme = if (isDarkTheme) ComposeMapColorScheme.DARK else ComposeMapColorScheme.LIGHT
    ) {
        content()
    }
}

private const val DARK_LUMINANCE = 0.5f
