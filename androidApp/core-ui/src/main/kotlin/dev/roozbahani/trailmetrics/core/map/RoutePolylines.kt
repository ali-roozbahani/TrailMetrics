package dev.roozbahani.trailmetrics.core.map

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.graphics.Color
import dev.roozbahani.trailmetrics.domain.model.Coordinates

/**
 * One [RoutePolyline] per segment of a recorded path, and nothing between two segments, so a Pause leaves a gap
 * (owner decision of 2026-12-01). Pass `domain`'s segments to draw (`pathSegmentsToDraw`, `actualPathSegmentsToDraw`),
 * which leave out a segment of fewer than two points. Each line is keyed by its index, so a new point rebuilds only the
 * last segment's line and a new segment adds one.
 */
@Composable
fun RoutePolylines(segments: List<List<Coordinates>>, color: Color = MaterialTheme.colorScheme.primary) {
    segments.forEachIndexed { index, segment ->
        key(index) {
            RoutePolyline(points = segment, color = color)
        }
    }
}
