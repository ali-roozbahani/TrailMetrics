package dev.roozbahani.trailmetrics.feature.tracking

import androidx.compose.ui.unit.DpSize
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.map.MAP_WORLD_SIZE_DP
import dev.roozbahani.trailmetrics.core.map.toMapWorldPoint
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import kotlin.math.IEEErem
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.pow

// The decisions of the camera, which need no map: `TrackingCamera` carries them out. iOS has the same rules and numbers
// in TrackingMapPlan.swift. Where the map's free part puts them is in `TrackingMapLayout.kt`.

/** What the camera does when the recorded path changes. */
enum class CameraPlan { None, FitPath, FollowLastPoint }

/**
 * Decides the camera for [path]. [pathAlreadySeen] is true once a non-empty path has been handled. Only a session that
 * does not record when its path is first seen (a restored one) is fitted, once. One that records is followed from its
 * first path on, however many points that has: it holds its start point, so the first fix can be the second one.
 */
fun cameraPlanFor(path: List<Coordinates>, pathAlreadySeen: Boolean, isRecording: Boolean): CameraPlan = when {
    path.isEmpty() -> CameraPlan.None
    !pathAlreadySeen && !isRecording && path.size >= MIN_POINTS_FOR_LINE -> CameraPlan.FitPath
    else -> CameraPlan.FollowLastPoint
}

/** What the camera depends on, compared from one state of the screen to the next. */
data class TrackingCameraRequest(
    val mode: MapViewMode,
    /** False while [mode] only stands in for the stored choice. */
    val isModeRead: Boolean,
    /** `DrawnPath`'s directions, in degrees clockwise from north; null before they are known. */
    val pathDirection: Double?,
    val travelDirection: Double?,
    val location: Coordinates,
    val isRecording: Boolean,
    /** False from a move by hand until Re-center. */
    val isFollowing: Boolean,
    /** From the tap on Save or Finish until the save failed: the camera is the picture's. */
    val isSaving: Boolean,
    val layout: TrackingMapLayout
) {
    /**
     * Where the arrow points, and in 3D the map with it. Not a part of the request, as [compassHeading] changes many
     * times a second; 2D has no use for it.
     */
    fun directionFor(compassHeading: Double?): Double = when (mode) {
        MapViewMode.TwoD -> pathDirection
        MapViewMode.ThreeD -> compassHeading ?: travelDirection
    } ?: 0.0

    /** The camera of the chosen view on [target]: 2D is north up, 3D is tilted and turned to [direction]. */
    fun positionAt(target: LatLng, zoom: Float, direction: Double): CameraPosition =
        mode.positionAt(target, zoom, direction)
}

/** The zoom to follow at, of each view on its own. */
data class TrackingZooms(val flat: Float = DEFAULT_ZOOM, val tilted: Float = DEFAULT_ZOOM_3D) {
    operator fun get(mode: MapViewMode): Float = when (mode) {
        MapViewMode.TwoD -> flat
        MapViewMode.ThreeD -> tilted
    }

    fun with(mode: MapViewMode, zoom: Float): TrackingZooms = when (mode) {
        MapViewMode.TwoD -> copy(flat = zoom)
        MapViewMode.ThreeD -> copy(tilted = zoom)
    }
}

sealed interface TrackingCameraMove {
    data object None : TrackingCameraMove
    data object ShowWholePath : TrackingCameraMove
    data class Follow(val isAnimated: Boolean) : TrackingCameraMove

    /** The other view, at its own zoom, of the place the user moved the map to. */
    data class Turn(val isAnimated: Boolean) : TrackingCameraMove

    /** Back to where the user had left the map before the picture was taken. */
    data object Restore : TrackingCameraMove
}

/** Whether a change of the view that comes with this move glides as the camera does; [isNear] is the location's. */
internal fun TrackingCameraMove.isViewAnimated(isNear: Boolean): Boolean = when (this) {
    is TrackingCameraMove.Follow -> isAnimated && isNear
    is TrackingCameraMove.Turn -> isAnimated
    // The map stays, and so does the way to its view.
    TrackingCameraMove.None -> true
    TrackingCameraMove.ShowWholePath, TrackingCameraMove.Restore -> false
}

/**
 * What the camera does from the request [old] (null at the first one) to [new]; [plan] is [cameraPlanFor]'s.
 * [isWholePathShown] is true from a [TrackingCameraMove.ShowWholePath] until the next [TrackingCameraMove.Follow].
 */
fun trackingCameraMove(
    old: TrackingCameraRequest?,
    new: TrackingCameraRequest,
    plan: CameraPlan,
    isWholePathShown: Boolean,
    areAnimationsOn: Boolean
): TrackingCameraMove = when {
    // The picture's camera stays until the save failed.
    new.isSaving -> TrackingCameraMove.None
    !new.isFollowing -> moveOnMapMovedByHand(old, new, areAnimationsOn)
    plan == CameraPlan.FitPath -> TrackingCameraMove.ShowWholePath
    old != null && isWholePathShown && new.isRecording && !old.isRecording ->
        TrackingCameraMove.Follow(isAnimated = areAnimationsOn)
    old == null || old.isSaving || old.isOnlyLaidOutAs(new) ->
        if (isWholePathShown) TrackingCameraMove.ShowWholePath else TrackingCameraMove.Follow(isAnimated = false)
    old.differsFrom(new) -> TrackingCameraMove.Follow(isAnimated = areAnimationsOn)
    else -> TrackingCameraMove.None
}

private fun moveOnMapMovedByHand(
    old: TrackingCameraRequest?,
    new: TrackingCameraRequest,
    areAnimationsOn: Boolean
): TrackingCameraMove = when {
    old == null -> TrackingCameraMove.None
    old.isSaving -> TrackingCameraMove.Restore
    old.mode != new.mode -> TrackingCameraMove.Turn(isAnimated = areAnimationsOn)
    else -> TrackingCameraMove.None
}

/** Pause and Resume alone move nothing. */
private fun TrackingCameraRequest.differsFrom(new: TrackingCameraRequest) = copy(isRecording = new.isRecording) != new

/** Whether nothing but the layout differs, or the stored view that was read only now. */
private fun TrackingCameraRequest.isOnlyLaidOutAs(new: TrackingCameraRequest) =
    differsFrom(new) && asLaidOutFor(new) == new

/** This request with what is not the user's doing taken from [new]: the layout, and the stored view read only now. */
private fun TrackingCameraRequest.asLaidOutFor(new: TrackingCameraRequest): TrackingCameraRequest {
    val laidOut = copy(layout = new.layout, isRecording = new.isRecording)
    return if (isModeRead) laidOut else laidOut.copy(mode = new.mode, isModeRead = new.isModeRead)
}

/**
 * Tells a move of the map by hand from the app's own moves, and a pinch zoom alone from a pan, a rotation or a tilt.
 */
class TrackingGestureWatch {
    /** The camera when the gesture began; null while no gesture (or its fling) moves the map. */
    private var start: CameraPosition? = null

    val isActive: Boolean
        get() = start != null

    /** A gesture moves the map, now at [position]; it began at the first call since [end]. */
    fun onMoveByHand(position: CameraPosition) {
        if (start == null) start = position
    }

    /** The camera came to rest, or the app moves it itself from here on. */
    fun end() {
        start = null
    }

    fun isZoomedAt(now: CameraPosition): Boolean = start?.let { abs(now.zoom - it.zoom) > 0.01f } ?: false

    /**
     * A pan stops the following at once. A gesture that zooms or turns the map is judged when it is at rest: a pinch
     * can begin with a twist.
     */
    fun stopsFollowingAt(now: CameraPosition, mapSize: DpSize, isAtRest: Boolean): Boolean {
        val start = start ?: return false
        val isPanSoFar = !isZoomedAt(now) && now.bearing == start.bearing
        return (isAtRest || isPanSoFar) && isMoreThanZoom(start, now, mapSize)
    }
}

/**
 * Whether the camera did more than zoom. A zoom by the factor f around a point d from the middle moves the target by
 * d * (1 - 1/f), and d is at most half the map's diagonal: a target that moved further was panned. A little of each is
 * allowed for fingers that are not exact, and more of a turn the more they zoom: a wide pinch twists.
 */
fun isMoreThanZoom(start: CameraPosition, now: CameraPosition, mapSize: DpSize): Boolean {
    val zoomedBy = now.zoom - start.zoom
    val allowedTurn = minOf(30f, ALLOWED_DEGREES + 20f * abs(zoomedBy))
    val turnedBy = (now.bearing - start.bearing).IEEErem(360f)
    val tiltedBy = now.tilt - start.tilt
    // The SDK lowers the tilt itself as the map zooms out.
    val isTiltLoweredByZoom = tiltedBy < 0 && zoomedBy < -0.1f
    val isTilted = abs(tiltedBy) > ALLOWED_DEGREES && !isTiltLoweredByZoom

    // On a tilted map a point of the screen is further away on the ground.
    val reach = hypot(mapSize.width.value, mapSize.height.value) / 2 / cos(Math.toRadians(start.tilt.toDouble()))
    val allowedDistance = reach * abs(1 - 2.0.pow(-zoomedBy.toDouble())) + ALLOWED_DP
    return abs(turnedBy) > allowedTurn || isTilted || dpBetween(start.target, now.target, start.zoom) > allowedDistance
}

internal fun dpBetween(start: LatLng, end: LatLng, zoom: Float): Double {
    val (from, to) = start.toMapWorldPoint() to end.toMapWorldPoint()
    return hypot((to.x - from.x).IEEErem(1.0), to.y - from.y) * MAP_WORLD_SIZE_DP * 2.0.pow(zoom.toDouble())
}

/**
 * The move once a gesture came to rest. After a zoom alone the location goes back to its place, at the new zoom; a
 * touch that changed nothing leaves a whole path in view.
 */
fun cameraMoveAfterGesture(
    isFollowing: Boolean,
    isZoomed: Boolean,
    isWholePathShown: Boolean,
    areAnimationsOn: Boolean
): TrackingCameraMove =
    if (isFollowing && (isZoomed || !isWholePathShown)) {
        TrackingCameraMove.Follow(isAnimated = areAnimationsOn)
    } else {
        TrackingCameraMove.None
    }

internal const val DEFAULT_ZOOM = 15f

/** Close enough to see the streets and buildings around the location. */
internal const val DEFAULT_ZOOM_3D = 17.5f

private const val MIN_POINTS_FOR_LINE = 2

private const val ALLOWED_DEGREES = 5f

/** How far a finger may move the map by accident. */
private const val ALLOWED_DP = 16.0
