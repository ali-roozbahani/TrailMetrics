package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.util.EARTH_RADIUS_METERS
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import dev.roozbahani.trailmetrics.domain.util.toRadians
import kotlin.math.cos

private const val DEGREES_PER_HALF_TURN = 180.0
private const val DEGREES_PER_TURN = 360.0

/** Two passes over the same street differ by rounding only: the earlier one wins, so an out-and-back starts outward. */
private const val SAME_DISTANCE_METERS = 0.01

/** [point] is on the segment from the line's point [segmentIndex] to the next one, [distanceMeters] away. */
internal data class NearestPoint(val point: Coordinates, val segmentIndex: Int, val distanceMeters: Double)

/** The point of [line], its segments included, that is nearest to [location]; null for fewer than two points. */
internal fun nearestPointOnLine(line: List<Coordinates>, location: Coordinates): NearestPoint? {
    var nearest: NearestPoint? = null
    for (index in 0 until line.lastIndex) {
        val point = nearestPointOnSegment(line[index], line[index + 1], location)
        val distance = point.distanceTo(location)
        if (nearest == null || distance < nearest.distanceMeters - SAME_DISTANCE_METERS) {
            nearest = NearestPoint(point, index, distance)
        }
    }
    return nearest
}

/**
 * [line] without the points that change it by at most [toleranceMeters] (Douglas-Peucker); its ends stay. The tolerance
 * doubles until at most [maxPoints] (two or more) are left.
 */
internal fun simplifyLine(line: List<Coordinates>, toleranceMeters: Double, maxPoints: Int): List<Coordinates> {
    var tolerance = toleranceMeters
    var simplified = simplifyOnce(line, tolerance)
    while (simplified.size > maxPoints) {
        tolerance *= 2
        simplified = simplifyOnce(simplified, tolerance)
    }
    return simplified
}

// A stack of its own, not recursion: a recording of many hours could overflow the call stack.
private fun simplifyOnce(line: List<Coordinates>, toleranceMeters: Double): List<Coordinates> {
    if (line.size <= 2) return line
    val isKept = BooleanArray(line.size)
    isKept[0] = true
    isKept[line.lastIndex] = true
    val ranges = ArrayDeque(listOf(0 to line.lastIndex))
    while (ranges.isNotEmpty()) {
        val (first, last) = ranges.removeLast()
        var farthest = -1
        var farthestMeters = toleranceMeters
        for (index in first + 1 until last) {
            val point = line[index]
            val distance = nearestPointOnSegment(line[first], line[last], point).distanceTo(point)
            if (distance > farthestMeters) {
                farthest = index
                farthestMeters = distance
            }
        }
        if (farthest != -1) {
            isKept[farthest] = true
            ranges.addLast(first to farthest)
            ranges.addLast(farthest to last)
        }
    }
    return line.filterIndexed { index, _ -> isKept[index] }
}

/** On a plane around [location], which is exact enough near it, where the 200 m rule and the simplification look. */
private fun nearestPointOnSegment(from: Coordinates, to: Coordinates, location: Coordinates): Coordinates {
    val eastScale = cos(location.latitude.toRadians())
    val fromX = location.metersEastTo(from, eastScale)
    val fromY = location.metersNorthTo(from)
    val deltaX = location.metersEastTo(to, eastScale) - fromX
    val deltaY = location.metersNorthTo(to) - fromY
    val lengthSquared = deltaX * deltaX + deltaY * deltaY
    if (lengthSquared == 0.0) return from
    return from.towards(to, (-(fromX * deltaX + fromY * deltaY) / lengthSquared).coerceIn(0.0, 1.0))
}

internal fun Coordinates.metersNorthTo(other: Coordinates): Double =
    (other.latitude - latitude).toRadians() * EARTH_RADIUS_METERS

/** [scale] is the cosine of the latitude the plane is laid at. */
internal fun Coordinates.metersEastTo(other: Coordinates, scale: Double): Double =
    shortestLongitudeDelta(longitude, other.longitude).toRadians() * EARTH_RADIUS_METERS * scale

/** The point at [fraction] (0 to 1) of the straight piece from here to [to]; the ends are returned unchanged. */
internal fun Coordinates.towards(to: Coordinates, fraction: Double): Coordinates = when (fraction) {
    0.0 -> this
    1.0 -> to
    else -> Coordinates(
        latitude = latitude + (to.latitude - latitude) * fraction,
        longitude = normalizedLongitude(longitude + shortestLongitudeDelta(longitude, to.longitude) * fraction)
    )
}

// Across the 180th meridian the short way is the other way round.
private fun shortestLongitudeDelta(from: Double, to: Double): Double = normalizedLongitude(to - from)

private fun normalizedLongitude(degrees: Double): Double = when {
    degrees > DEGREES_PER_HALF_TURN -> degrees - DEGREES_PER_TURN
    degrees < -DEGREES_PER_HALF_TURN -> degrees + DEGREES_PER_TURN
    else -> degrees
}
