package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import dev.roozbahani.trailmetrics.domain.util.toRadians
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot

/**
 * A place on a [MeasuredRoute]: [along] meters from its start, on the piece from its point [segmentIndex] to the next
 * one, [distanceMeters] from the location it was looked up for.
 */
internal data class RoutePlace(val along: Double, val segmentIndex: Int, val distanceMeters: Double)

/**
 * A planned route with the length up to each point, on a plane around its first point: exact enough for the meters near
 * the route that are asked for here, and cheap enough to look up a recording of many hours at once.
 */
internal class MeasuredRoute(private val points: List<Coordinates>) {
    private val origin = points.first()
    private val eastScale = cos(origin.latitude.toRadians())
    private val x = DoubleArray(points.size) { points[it].east() }
    private val y = DoubleArray(points.size) { points[it].north() }
    private val along = DoubleArray(points.size)

    /** The box around each run of [RUN] pieces, so that a lookup passes over the runs that are far away. */
    private val boxes: List<Box>

    val length: Double
        get() = along.last()

    init {
        for (index in 1..points.lastIndex) along[index] = along[index - 1] + pieceLength(index - 1)
        boxes = (0 until points.lastIndex step RUN).map { first ->
            val pointIndexes = first..minOf(first + RUN, points.lastIndex)
            Box(
                left = pointIndexes.minOf { x[it] }, right = pointIndexes.maxOf { x[it] },
                bottom = pointIndexes.minOf { y[it] }, top = pointIndexes.maxOf { y[it] }
            )
        }
    }

    /**
     * The place between [from] and [to] meters that is nearest to [location]. A place further from [expectedAlong] than
     * [moved] meters explain counts as less near, so that a crossing or a parallel way back does not take over.
     */
    fun nearestBetween(
        from: Double,
        to: Double,
        location: Coordinates,
        expectedAlong: Double,
        moved: Double
    ): RoutePlace? {
        val east = location.east()
        val north = location.north()
        var best: RoutePlace? = null
        var bestCost = Double.MAX_VALUE
        var index = segmentAt(from)
        while (index < points.lastIndex && along[index] <= to) {
            val place = nearestOnPiece(index, east, north, from, to)
            val cost = place.distanceMeters + SKIP_COST * maxOf(0.0, abs(place.along - expectedAlong) - moved)
            if (cost < bestCost) {
                best = place
                bestCost = cost
            }
            index++
        }
        return best
    }

    /** Each pass of the route within [within] meters of [location], at its nearest place, in the route's order. */
    fun passes(location: Coordinates, within: Double): List<RoutePlace> {
        val east = location.east()
        val north = location.north()
        val passes = mutableListOf<RoutePlace>()
        var current: RoutePlace? = null
        boxes.forEachIndexed { run, box ->
            if (box.isFurtherThan(within, east, north)) {
                current?.let(passes::add)
                current = null
                return@forEachIndexed
            }
            for (index in run * RUN until minOf((run + 1) * RUN, points.lastIndex)) {
                val place = nearestOnPiece(index, east, north, 0.0, length)
                val soFar = current
                if (place.distanceMeters > within) {
                    soFar?.let(passes::add)
                    current = null
                } else if (soFar == null || place.distanceMeters < soFar.distanceMeters) {
                    current = place
                }
            }
        }
        current?.let(passes::add)
        return passes
    }

    /** The point of the route at [meters] from its start. */
    fun pointAt(meters: Double): Coordinates {
        val index = segmentAt(meters)
        val pieceLength = along[index + 1] - along[index]
        if (pieceLength == 0.0) return points[index]
        return points[index].towards(points[index + 1], ((meters - along[index]) / pieceLength).coerceIn(0.0, 1.0))
    }

    /** The route's own points strictly between two places, in the order of the way from [from] to [to]. */
    fun pointsBetween(from: RoutePlace, to: RoutePlace): List<Coordinates> {
        val isForward = from.along <= to.along
        val (low, high) = if (isForward) from to to else to to from
        val between = (low.segmentIndex + 1..high.segmentIndex)
            .filter { along[it] > low.along && along[it] < high.along }
            .map(points::get)
        return if (isForward) between else between.asReversed()
    }

    /** The last piece that begins at or before [meters]. */
    private fun segmentAt(meters: Double): Int {
        var low = 0
        var high = points.lastIndex - 1
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (along[middle] <= meters) low = middle else high = middle - 1
        }
        return low
    }

    private fun nearestOnPiece(index: Int, east: Double, north: Double, from: Double, to: Double): RoutePlace {
        val length = along[index + 1] - along[index]
        val stepX = x[index + 1] - x[index]
        val stepY = y[index + 1] - y[index]
        val fraction = if (length == 0.0) {
            0.0
        } else {
            val nearest = ((east - x[index]) * stepX + (north - y[index]) * stepY) / (length * length)
            nearest.coerceIn(
                ((from - along[index]) / length).coerceIn(0.0, 1.0),
                ((to - along[index]) / length).coerceIn(0.0, 1.0)
            )
        }
        return RoutePlace(
            along = along[index] + length * fraction,
            segmentIndex = index,
            distanceMeters = hypot(x[index] + stepX * fraction - east, y[index] + stepY * fraction - north)
        )
    }

    private fun pieceLength(index: Int) = hypot(x[index + 1] - x[index], y[index + 1] - y[index])

    private fun Coordinates.east() = origin.metersEastTo(this, eastScale)

    private fun Coordinates.north() = origin.metersNorthTo(this)

    private class Box(val left: Double, val right: Double, val bottom: Double, val top: Double) {
        fun isFurtherThan(meters: Double, east: Double, north: Double) =
            east < left - meters || east > right + meters || north < bottom - meters || north > top + meters
    }

    companion object {
        private const val RUN = 32

        /** What each meter too far along the route costs, in meters of distance from it. */
        private const val SKIP_COST = 0.5

        /** Null for a route with fewer than two different points: nothing can be drawn on it. */
        fun of(points: List<Coordinates>): MeasuredRoute? =
            if (points.any { it.distanceTo(points.first()) > 0.0 }) MeasuredRoute(points) else null
    }
}
