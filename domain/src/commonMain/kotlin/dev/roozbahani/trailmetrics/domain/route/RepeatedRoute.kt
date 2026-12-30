package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import kotlin.math.ceil

private const val SIMPLIFY_TOLERANCE_METERS = 5.0
private const val MAX_POINTS = 1_000

/**
 * The line is split into at least this many pieces. Progress along a planned route looks 10 points ahead
 * (`calculateRouteProgress`), so on a loop of few points it would see the end from the start and complete at once.
 */
private const val MIN_PIECES = 40

/** Pieces of equal length differ by rounding: without this a repeated repeat would be split again. */
private const val ROUNDING = 1e-6
private const val LOOP_CLOSED_WITHIN_METERS = 50.0

/**
 * A finished activity's line and type, as the Route screen shows them for "Repeat route". Equal only to itself:
 * [RepeatRouteRequests] holds it in a `StateFlow`, which does not deliver a value equal to the last one it delivered.
 */
class RepeatedRoute(val route: Route, val activityType: ActivityType)

/** Null when [ActivityRecord.canBeRepeated] is false. The distance is the line's length, gaps of pauses included. */
internal fun ActivityRecord.toRepeatedRoute(): RepeatedRoute? {
    if (!canBeRepeated) return null
    val source = lineToRepeat.withoutRepeatedPoints()
    val line = if (repeatsPlannedRoute) {
        source
    } else {
        simplifyLine(source, SIMPLIFY_TOLERANCE_METERS, maxPoints = MAX_POINTS - MIN_PIECES)
    }
    return RepeatedRoute(
        route = Route(
            points = line.splitIntoPieces().mapIndexed { index, point -> RoutePoint(point, index) },
            distanceMeters = line.lengthMeters()
        ),
        activityType = activityType
    )
}

/**
 * The planned route a session along the repeated [line] is tracked against when it starts at [location]. A closed loop
 * (first and last point within 50 m) begins at its point nearest to [location], keeps its direction and ends at that
 * point again; an open line is returned as it is.
 */
fun repeatedLineToTrack(line: List<Coordinates>, location: Coordinates): List<Coordinates> {
    val nearest = nearestPointOnLine(line, location)
    if (nearest == null || line.first().distanceTo(line.last()) > LOOP_CLOSED_WITHIN_METERS) return line
    val rotated = listOf(nearest.point) +
        line.subList(nearest.segmentIndex + 1, line.size) +
        line.subList(0, nearest.segmentIndex + 1) +
        nearest.point
    return rotated.withoutRepeatedPoints()
}

internal fun List<Coordinates>.withoutRepeatedPoints(): List<Coordinates> =
    filterIndexed { index, point -> index == 0 || point != this[index - 1] }

private fun List<Coordinates>.lengthMeters(): Double = zipWithNext { from, to -> from.distanceTo(to) }.sum()

private fun List<Coordinates>.splitIntoPieces(): List<Coordinates> {
    val maxPieceMeters = lengthMeters() / MIN_PIECES
    return take(1) + zipWithNext().flatMap { (from, to) ->
        val pieces = ceil(from.distanceTo(to) / maxPieceMeters - ROUNDING).toInt().coerceAtLeast(1)
        (1 until pieces).map { from.towards(to, it.toDouble() / pieces) } + to
    }
}
