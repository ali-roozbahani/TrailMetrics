package dev.roozbahani.trailmetrics.domain.model

/**
 * The most points one [PathLine] holds. A longer segment is drawn as several lines, each beginning at the last point of
 * the one before it, so they join without a gap. A map line is replaced as a whole when its points change (Android's
 * `Polyline.points`, iOS's `GMSPolyline.path`), so this bounds what a new point redraws (`tm-robustness` P4).
 */
internal const val MAX_POINTS_PER_LINE = 256

/**
 * One line a map draws of a recorded path: two to [MAX_POINTS_PER_LINE] points of one segment to draw
 * ([TrackingMetrics.pathSegmentsToDraw]). [pathLines] hands back the same instance as long as its points stay the same,
 * so a map compares two lines by identity (`===`) and redraws only a line that is new.
 */
class PathLine internal constructor(val points: List<Coordinates>)

/**
 * The lines a map draws of this path: each segment to draw cut into [PathLine]s, in order. Each line of [previous] (the
 * lines this map got last time) at the same position is reused when it has the same number of points and the same first
 * and last point, which within one session means the same points, as a path only grows at its end; so a new point gives
 * a new last line only, and a new segment adds lines. Per call this checks each line once and builds only the lines
 * that changed; no point is copied.
 */
fun TrackingMetrics.pathLines(previous: List<PathLine>): List<PathLine> {
    val lines = ArrayList<PathLine>()
    pathSegmentsToDraw.forEach { segment ->
        var from = 0
        do {
            val to = minOf(from + MAX_POINTS_PER_LINE, segment.size)
            val kept = previous.getOrNull(lines.size)
            lines += if (kept != null && kept.hasSameEnds(segment, from, to)) {
                kept
            } else {
                PathLine(segment.subList(from, to))
            }
            // The next line begins at this one's last point.
            from = to - 1
        } while (to < segment.size)
    }
    return lines
}

private fun PathLine.hasSameEnds(segment: List<Coordinates>, from: Int, to: Int): Boolean =
    points.size == to - from && points.first() == segment[from] && points.last() == segment[to - 1]
