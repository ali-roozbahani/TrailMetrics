package dev.roozbahani.trailmetrics.core.map

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.MarkerComposable
import com.google.maps.android.compose.rememberUpdatedMarkerState
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.domain.model.Coordinates

@Composable
fun CurrentLocationMarker(coordinates: Coordinates) {
    val color = MaterialTheme.trailColors.location
    // The color is a key: maps-compose draws the content to a bitmap once and again only when a key changes.
    MarkerComposable(
        color,
        state = rememberUpdatedMarkerState(
            position = LatLng(coordinates.latitude, coordinates.longitude)
        ),
        anchor = Offset(0.5f, 0.5f)
    ) {
        Box(
            modifier = Modifier
                .size(20.dp)
                .background(color, CircleShape)
                .border(3.dp, MapOutlineWhite, CircleShape)
        )
    }
}
