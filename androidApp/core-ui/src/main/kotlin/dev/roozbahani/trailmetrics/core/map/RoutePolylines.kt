package dev.roozbahani.trailmetrics.core.map

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.graphics.Color
import dev.roozbahani.trailmetrics.domain.model.PathLine

/**
 * The lines of a recorded path as `domain`'s `DrawnPath` gives them, and nothing between two segments, so a Pause
 * leaves a gap (owner decision of 2026-12-01). Each line is keyed by its index, and one that is the same instance as
 * before is skipped, so a new point redraws only the last line and a new segment adds one.
 */
@Composable
fun RoutePolylines(lines: List<PathLine>, color: Color = MaterialTheme.colorScheme.primary) {
    lines.forEachIndexed { index, line ->
        key(index) {
            RoutePolyline(points = line.points, color = color)
        }
    }
}
