package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.Coordinates

/** Where the user is, seen from the repeated route on the Route screen (`design/repeat-route/spec.md`, "States"). */
sealed interface RepeatPosition {
    /** No location yet. */
    data object Locating : RepeatPosition

    /** The app may not read the location. */
    data object PermissionOff : RepeatPosition

    /** At most 200 m from the line: the only position in which Start is enabled. */
    data class Near(val location: Coordinates) : RepeatPosition

    data class TooFar(val location: Coordinates) : RepeatPosition
}
