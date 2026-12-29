package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MAX_POINTS_PER_LINE
import dev.roozbahani.trailmetrics.domain.model.PathLine
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.usableStarts
import dev.roozbahani.trailmetrics.domain.util.TravelHeading
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import dev.roozbahani.trailmetrics.domain.util.nextHeading

/**
 * How a map shows a recorded path: near the planned route it is drawn on the route, elsewhere where it was recorded
 * (design/tracking/spec.md, "Drawing on the route"). For the drawing only: every number comes from the recorded path.
 *
 * Immutable, and kept from one state of a session to the next: [after] costs one step for each new point, and an
 * unchanged line stays the same instance, so a map redraws only the lines that are new (`tm-robustness` P4). Begin with
 * [of].
 */
class DrawnPath private constructor(
    private val route: MeasuredRoute?,
    private val end: End,
    private val full: List<PathLine>,
    /** The points of the line that still grows; one point is not a line yet. */
    private val growing: List<Coordinates>
) {
    private val growingLine: PathLine? = if (growing.size > 1) PathLine(growing) else null

    /**
     * The lines to draw, in order: each has two points at least, and nothing is drawn between two segments, so a Pause
     * leaves a gap.
     */
    val lines: List<PathLine> = if (growingLine != null) full + growingLine else full

    /**
     * Where the session is drawn: nowhere before its first fix, as the first point of a path is where the session was
     * started.
     */
    val location: Coordinates?
        get() = end.shown.takeIf { end.pointCount > 1 }

    /** Whether [location] is drawn on the planned route. */
    val isOnRoute: Boolean
        get() = end.following.place != null

    /** The direction of travel, in degrees clockwise from north; null before it is known. */
    val travelDirection: Double?
        get() = end.heading?.degrees

    /** The direction of the current path: the route's own while [isOnRoute], else [travelDirection]. */
    val pathDirection: Double? = route?.let(end.following::direction) ?: travelDirection

    /** The drawing of [metrics]: of the same session with its new points, or of another one. */
    fun after(metrics: TrackingMetrics): DrawnPath = after(metrics.path, metrics.pathSegmentStarts)

    internal fun after(path: List<Coordinates>, segmentStarts: List<Int>): DrawnPath {
        val known = end.pointCount
        val isSamePath = path.size >= known && (known == 0 || path[known - 1] == end.recorded)
        if (!isSamePath) return DrawnPath(route, End(), emptyList(), emptyList()).after(path, segmentStarts)
        if (path.size == known) return this

        val starts = usableStarts(path.size, segmentStarts).toSet()
        val drawing = Drawing(end, full, growing, growingLine)
        for (index in known until path.size) drawing.add(path[index], isNewSegment = index in starts, route)
        return DrawnPath(route, drawing.end, drawing.full, drawing.growing)
    }

    /** What the next point goes on from. */
    private data class End(
        val pointCount: Int = 0,
        val recorded: Coordinates? = null,
        val shown: Coordinates? = null,
        val following: RouteFollowing = RouteFollowing(),
        val heading: TravelHeading? = null
    )

    /** Adds points to copies, so that the [DrawnPath] it began with stays as it is. */
    private class Drawing(
        var end: End,
        full: List<PathLine>,
        growing: List<Coordinates>,
        /** The line of [growing] that the map already has; null once a point was added to it. */
        private var growingLine: PathLine?
    ) {
        val full = full.toMutableList()
        var growing = growing.toMutableList()
            private set

        fun add(point: Coordinates, isNewSegment: Boolean, route: MeasuredRoute?) {
            val moved = if (isNewSegment) null else end.recorded?.distanceTo(point)
            val heading = if (isNewSegment) {
                // The way across a Pause has no direction of travel; the one before it stays.
                TravelHeading(anchor = point, degrees = end.heading?.degrees)
            } else {
                nextHeading(end.heading, point)
            }
            val following = route?.let { end.following.after(it, point, moved, heading.degrees) } ?: end.following
            val place = following.place
            val shown = if (route != null && place != null) route.pointAt(place.along) else point

            if (isNewSegment) closeLine()
            val before = end.following.place
            if (before != null && place != null && following.continues(end.following, moved)) {
                route?.pointsBetween(before, place)?.forEach(::draw)
            }
            draw(shown)
            end = End(end.pointCount + 1, point, shown, following, heading)
        }

        private fun draw(point: Coordinates) {
            if (growing.size == MAX_POINTS_PER_LINE) {
                full += growingLine ?: PathLine(growing)
                // The next line begins at this one's last point.
                growing = mutableListOf(growing.last())
            }
            growing += point
            growingLine = null
        }

        private fun closeLine() {
            if (growing.size > 1) full += growingLine ?: PathLine(growing)
            growing = mutableListOf()
            growingLine = null
        }
    }

    companion object {
        /** The empty drawing of a session on [plannedRoute], which is empty for a session without a plan. */
        fun of(plannedRoute: List<Coordinates>): DrawnPath =
            DrawnPath(MeasuredRoute.of(plannedRoute), End(), emptyList(), emptyList())
    }
}

/**
 * The lines a map draws of this activity's recorded path, on its planned route where the path was near it, as the live
 * map drew them. Computed at each call, once through the whole path: keep the result.
 */
fun ActivityRecord.drawnLines(): List<PathLine> =
    DrawnPath.of(plannedRoutePoints).after(actualPath, actualPathSegmentStarts).lines
