package dev.roozbahani.trailmetrics.domain.util

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin

/** The movement from which on the heading changes, so location noise while standing does not turn the map. */
const val MIN_HEADING_DISTANCE_METERS = 5.0

/**
 * The direction of travel: [degrees] clockwise from north, in [0, 360), or null before the first
 * [MIN_HEADING_DISTANCE_METERS] of movement. [anchor] is the location of the last change, from which the next movement
 * is measured.
 */
data class TravelHeading(val anchor: Coordinates, val degrees: Double?)

/**
 * The heading after a fix at [location]. [previous] is the one after the fix before, null at the first fix; it is
 * returned unchanged until the location is [MIN_HEADING_DISTANCE_METERS] from its anchor.
 */
fun nextHeading(previous: TravelHeading?, location: Coordinates): TravelHeading = when {
    previous == null -> TravelHeading(anchor = location, degrees = null)
    previous.anchor.distanceTo(location) < MIN_HEADING_DISTANCE_METERS -> previous
    else -> TravelHeading(anchor = location, degrees = previous.anchor.initialBearingTo(location))
}

/** Degrees clockwise from north, in [0, 360). */
internal fun Coordinates.initialBearingTo(to: Coordinates): Double {
    val fromLatitude = latitude.toRadians()
    val toLatitude = to.latitude.toRadians()
    val deltaLongitude = (to.longitude - longitude).toRadians()

    val east = sin(deltaLongitude) * cos(toLatitude)
    val north = cos(fromLatitude) * sin(toLatitude) - sin(fromLatitude) * cos(toLatitude) * cos(deltaLongitude)
    // atan2 is in (-180, 180]. The remainder also turns the 360.0 that a tiny negative angle rounds to into 0.
    return (atan2(east, north) * 180.0 / PI + 360.0) % 360.0
}
