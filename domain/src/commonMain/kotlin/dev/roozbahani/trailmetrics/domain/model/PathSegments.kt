package dev.roozbahani.trailmetrics.domain.model

/**
 * [points] cut into the segments of a recorded path: the first begins at index 0, and each value of [starts] is the
 * index where the next one begins. A start that is not greater than the one before it, or not inside
 * `1..points.lastIndex`, is ignored rather than thrown on, because the starts can come from storage. No segment is
 * empty; no points give no segment.
 */
internal fun pathSegmentsOf(points: List<Coordinates>, starts: List<Int>): List<List<Coordinates>> {
    if (points.isEmpty()) return emptyList()
    val cuts = listOf(0) + usableStarts(points.size, starts)
    return cuts.mapIndexed { index, from ->
        points.subList(from, cuts.getOrElse(index + 1) { points.size })
    }
}

/** The values of [starts] at which a path of [size] points is cut, as [pathSegmentsOf] says. */
internal fun usableStarts(size: Int, starts: List<Int>): List<Int> {
    var last = 0
    return starts.filter { start -> (start > last && start < size).also { isUsed -> if (isUsed) last = start } }
}
