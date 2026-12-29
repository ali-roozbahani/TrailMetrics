package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.util.initialBearingTo
import kotlin.math.IEEErem
import kotlin.math.abs

/**
 * Where a session is on its planned route, from one recorded position to the next. [place] is null while the position
 * is away from the route: it is then drawn where it was recorded.
 */
internal data class RouteFollowing(
    val place: RoutePlace? = null,
    /** The last place on the route; it stays while the session is away from it, to find the way back. */
    private val lastAlong: Double = 0.0,
    /** False while the session goes along the route against its direction. */
    private val isForward: Boolean = true,
    /** The furthest place in the present direction: going back from it by some meters turns the direction. */
    private val furthestAlong: Double = 0.0
) {
    /**
     * After the recorded position [location], [moved] meters from the one before; [moved] is null when there is none
     * that it goes on from (the first position, or the first after a Pause). [heading] is the direction of travel.
     */
    fun after(route: MeasuredRoute, location: Coordinates, moved: Double?, heading: Double?): RouteFollowing {
        val next = if (place != null && moved != null) route.onward(place, location, moved) else null
        if (next != null && next.distanceMeters <= JOIN_METERS) return movedTo(next)
        val joined = route.placeToJoin(location)
        return when {
            joined != null -> joinedAt(joined, route, heading)
            // Further from the route than where it is joined: near the limit the drawing does not go to and fro.
            next != null && next.distanceMeters <= LEAVE_METERS -> movedTo(next)
            else -> copy(place = null)
        }
    }

    /** Whether the way from [previous] to here went along the route, so that it is drawn on it. */
    fun continues(previous: RouteFollowing, moved: Double?): Boolean =
        moved != null && place != null && previous.place != null &&
            abs(place.along - previous.place.along) <= reach(moved)

    /** The direction of the route at [place], the way the session goes; null while it is away from the route. */
    fun direction(route: MeasuredRoute): Double? {
        val here = place?.along ?: return null
        val step = if (isForward) LOOK_AHEAD_METERS else -LOOK_AHEAD_METERS
        // At the end of the route there is nothing ahead: the last piece before it says the direction.
        val from = if (here + step in 0.0..route.length) here else (here - step).coerceIn(0.0, route.length)
        val to = (from + step).coerceIn(0.0, route.length)
        val start = route.pointAt(from)
        val end = route.pointAt(to)
        return if (start == end) null else start.initialBearingTo(end)
    }

    private fun MeasuredRoute.onward(from: RoutePlace, location: Coordinates, moved: Double): RoutePlace? =
        nearestBetween(from.along - reach(moved), from.along + reach(moved), location, from.along, moved)

    /** The next pass ahead of the last place, or the nearest one behind it when none is ahead. */
    private fun MeasuredRoute.placeToJoin(location: Coordinates): RoutePlace? {
        val passes = passes(location, JOIN_METERS)
        return passes.firstOrNull { it.along >= lastAlong - SLACK_METERS } ?: passes.lastOrNull()
    }

    private fun movedTo(next: RoutePlace): RouteFollowing {
        val progress = if (isForward) next.along - furthestAlong else furthestAlong - next.along
        return when {
            progress >= 0 -> copy(place = next, lastAlong = next.along, furthestAlong = next.along)
            progress > -TURN_METERS -> copy(place = next, lastAlong = next.along)
            else -> RouteFollowing(next, next.along, !isForward, next.along)
        }
    }

    private fun joinedAt(joined: RoutePlace, route: MeasuredRoute, heading: Double?): RouteFollowing {
        val forward = RouteFollowing(joined, joined.along, isForward = true, furthestAlong = joined.along)
        val direction = forward.direction(route)
        val isAgainst = heading != null && direction != null && abs((heading - direction).IEEErem(360.0)) > 90.0
        return if (isAgainst) forward.copy(isForward = false) else forward
    }

    private companion object {
        /** About 20 m, with a gap between joining and leaving. */
        const val JOIN_METERS = 17.0
        const val LEAVE_METERS = 24.0

        /** How far along the route a position can be from the one before, beyond the way between the two. */
        const val SLACK_METERS = 25.0

        /** As far as the heading asks for (`TravelHeading`): noise does not turn the arrow round. */
        const val TURN_METERS = 5.0
        const val LOOK_AHEAD_METERS = 6.0

        fun reach(moved: Double) = moved * 1.5 + SLACK_METERS
    }
}
