package dev.roozbahani.trailmetrics.feature.tracking

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.util.TravelHeading
import dev.roozbahani.trailmetrics.domain.util.nextHeading

/**
 * The heading along a recorded path (`domain`'s [nextHeading]), kept from one state to the next so that a fix costs one
 * step and not the whole path again.
 */
data class PathHeading(
    private val heading: TravelHeading? = null,
    private val lastPoint: Coordinates? = null,
    private val pointCount: Int = 0
) {
    /** Degrees clockwise from north; null before the first 5 m of movement. */
    val degrees: Double?
        get() = heading?.degrees

    /** The heading at the end of [path]: of the same session with its new points, or of another one. */
    fun after(path: List<Coordinates>): PathHeading {
        val isSamePath = path.size >= pointCount && (pointCount == 0 || path[pointCount - 1] == lastPoint)
        if (!isSamePath) return PathHeading().after(path)
        if (path.size == pointCount) return this
        var next = heading
        for (index in pointCount until path.size) next = nextHeading(next, path[index])
        return PathHeading(next, path.last(), path.size)
    }
}
