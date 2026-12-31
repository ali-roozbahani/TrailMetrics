package dev.roozbahani.trailmetrics.core.map

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.Polyline
import dev.roozbahani.trailmetrics.domain.model.Coordinates

/**
 * The planned route, its traveled part or a recorded line: 8 dp wide on every map (`design/tracking/spec.md`), times
 * [widthFactor], which is read here so that a new one composes the lines alone.
 */
@Composable
fun RoutePolyline(
    points: List<Coordinates>,
    color: Color = MaterialTheme.colorScheme.primary,
    widthFactor: () -> Float = { 1f }
) {
    Polyline(
        points = remember(points) { points.map { LatLng(it.latitude, it.longitude) } },
        color = color,
        width = with(LocalDensity.current) { LINE_WIDTH.toPx() } * widthFactor()
    )
}

private val LINE_WIDTH = 8.dp
