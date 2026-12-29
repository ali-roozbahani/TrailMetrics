package dev.roozbahani.trailmetrics.domain.model

/**
 * The most points one [PathLine] holds. A longer segment is drawn as several lines, each beginning at the last point of
 * the one before it, so they join without a gap. A map line is replaced as a whole when its points change (Android's
 * `Polyline.points`, iOS's `GMSPolyline.path`), so this bounds what a new point redraws (`tm-robustness` P4).
 */
internal const val MAX_POINTS_PER_LINE = 256

/**
 * One line a map draws of a recorded path: two to [MAX_POINTS_PER_LINE] points of one segment. `DrawnPath`
 * makes them and hands back the same instance as long as its points stay the same, so a map compares two lines by
 * identity (`===`) and redraws only a line that is new.
 */
class PathLine internal constructor(val points: List<Coordinates>)
