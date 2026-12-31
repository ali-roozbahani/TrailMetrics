package dev.roozbahani.trailmetrics.feature.tracking

import android.animation.ValueAnimator
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.mapSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.LayoutDirection
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.CameraMoveStartedReason
import com.google.maps.android.compose.CameraPositionState
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import kotlinx.coroutines.CoroutineScope

/**
 * The camera of the tracking map: carries out what `TrackingCameraPlan.kt` decides and listens for moves by hand. A
 * recreated screen (a turn of the phone) gets it back as it was, a stopped following included.
 *
 * [zooms] are the zooms to follow at: only the user's zoom, by hand or with [zoomBy], changes one, the one of the view
 * it happens in; no camera of a whole path or of a picture does.
 * [isWholePathShown] and [isPathSeen] belong to the session on the screen ([onNoPath]).
 */
internal class TrackingCamera(
    scope: CoroutineScope,
    position: CameraPosition,
    isFollowing: Boolean = true,
    private var zooms: TrackingZooms = TrackingZooms(),
    private var isWholePathShown: Boolean = false,
    private var isPathSeen: Boolean = false
) {
    val positionState = CameraPositionState(position)

    /** False from a move by hand until [recenter]. */
    var isFollowing by mutableStateOf(isFollowing)
        private set

    /** Whether the map's padding is the 3D view's ([tiltedTopPadding]); [isMoveAnimated] says how it gets there. */
    var isTilted by mutableStateOf(false)
        private set
    var isMoveAnimated = false
        private set

    /** The map's padding while a picture is taken: it stays as it was at the tap. */
    var picturePadding by mutableStateOf<PaddingValues?>(null)
        private set

    val shownMap = ShownMap(positionState)

    /** Where the app's last move ends, also while it still runs; null from a move by hand on. */
    private var shown: CameraPosition? = null
    private var beforePicture: CameraPosition? = null
    private var request: TrackingCameraRequest? = null
    private val gesture = TrackingGestureWatch()

    /** Where a touch had left the map that [endCutOffGesture] ended: the SDK still calls that one a gesture. */
    private var cutOffAt: CameraPosition? = null
    private val following = TrackingFollowing(
        scope = scope,
        zoom = { positionState.position.zoom },
        moveMap = shownMap::moveTo,
        // The touch of this frame, which the screen's effect hears of only after it.
        onFrame = ::onCameraChanged
    )

    /** Changes in every frame of a move: read it only in the map's content. Null until the first location. */
    val shownLocation: ShownLocation?
        get() = following.shownLocation

    /** The way up the screen, in degrees clockwise from north; as [shownLocation], and of the same frame. */
    val mapBearing: Double
        get() = following.cameraBearing ?: positionState.position.bearing.toDouble()

    /**
     * The size of the arrow and the width of the lines ([mapSizeFactor]) in the frame of [shownLocation]. Whoever reads
     * it is composed again only for another step of it, not for every zoom.
     */
    val sizeFactor: Float by derivedStateOf {
        val zoom = following.cameraZoom ?: positionState.position.zoom
        following.openingZoom?.let { mapSizeFactor(zoom, it) } ?: 1f
    }

    /**
     * Null while there is none. A new one turns the arrow, and the map with it while that follows, at once and without
     * a new location; the way both are on goes on.
     */
    var compassHeading: Double? = null
        set(heading) {
            if (heading == field) return
            field = heading
            val request = request
            if (request == null || request.isSaving) return
            val areAnimationsOn = ValueAnimator.areAnimatorsEnabled()
            val isMapTurned =
                request.mode == MapViewMode.ThreeD && isFollowing && !isWholePathShown && !gesture.isActive
            if (isMapTurned) {
                perform(TrackingCameraMove.Follow(isAnimated = areAnimationsOn))
            } else {
                following.turnLocationTo(request.directionFor(heading), areAnimationsOn)
            }
        }

    fun recenter() {
        isFollowing = true
    }

    /**
     * Zooms by [levels] from the zoom the map has, or is on its way to. As after a pinch, a followed location is
     * followed on, also from a whole path, and a map moved by hand stays where it is.
     */
    fun zoomBy(levels: Float) {
        val request = request ?: return
        if (request.isSaving) return
        val from = shown ?: shownMap.cameraUnder(request.layout.paddingAtEnd(isTilted))
        val zoom = shownMap.possibleZoom(from.zoom + levels)
        zooms = zooms.with(request.mode, zoom)
        val isAnimated = ValueAnimator.areAnimatorsEnabled()
        if (isFollowing) {
            perform(TrackingCameraMove.Follow(isAnimated))
        } else {
            val position = CameraPosition.builder(from).zoom(zoom).build()
            glide(position, request, isAnimated, isWithLocation = false)
        }
    }

    /**
     * No session has a path: the next path is first seen again. A screen rebuilt after process death comes here before
     * its session is restored, so the restored path is shown whole; a recreated one, whose ViewModel lives, does not.
     */
    fun onNoPath() {
        isPathSeen = false
        isWholePathShown = false
    }

    /** Called right before the picture's camera moves; [padding] is the map's own at this moment. */
    fun holdForPicture(padding: PaddingValues) {
        following.finishLocation()
        // A second tap during a slow save takes another picture, over the camera of the first.
        if (beforePicture == null) beforePicture = positionState.position
        if (picturePadding == null) picturePadding = padding
    }

    /** Moves the map as [asked], whose session recorded [path]. Call it only once the map exists. */
    fun update(asked: TrackingCameraRequest, path: List<Coordinates>) {
        val old = request
        // A session that ended has no location: the map stays at its last one while the screen is left.
        val hasEnded = path.isEmpty() && old != null
        val new = if (hasEnded) {
            asked.copy(
                location = old.location,
                pathDirection = old.pathDirection,
                travelDirection = old.travelDirection
            )
        } else {
            asked
        }
        val plan = cameraPlanFor(path, isPathSeen, new.isRecording)
        val move = trackingCameraMove(old, new, plan, isWholePathShown, ValueAnimator.areAnimatorsEnabled())
        if (path.isNotEmpty()) isPathSeen = true
        request = new
        if (new.isSaving) {
            gesture.end()
            return
        }
        // A location that comes during a gesture waits for its end; a button of the screen does not.
        val isButton = old != null &&
            (old.isFollowing != new.isFollowing || old.mode != new.mode || old.isRecording != new.isRecording)
        if (!gesture.isActive || isButton || move == TrackingCameraMove.ShowWholePath) {
            perform(move, path)
        } else if (!isFollowing) {
            following.moveLocationTo(new, new.directionFor(compassHeading), ValueAnimator.areAnimatorsEnabled())
        }
        if (old?.isSaving == true) {
            beforePicture = null
            picturePadding = null
        }
    }

    private fun perform(move: TrackingCameraMove, path: List<Coordinates> = emptyList()) {
        val request = request ?: return
        val direction = request.directionFor(compassHeading)
        val isNear = following.moveLocationTo(request, direction, ValueAnimator.areAnimatorsEnabled())
        val isWholePath = move == TrackingCameraMove.ShowWholePath
        if (isWholePath || move is TrackingCameraMove.Follow) isWholePathShown = isWholePath
        isTilted = request.mode == MapViewMode.ThreeD && !isWholePathShown
        isMoveAnimated = false
        following.goToView(request.mode.openingZoom, move.isViewAnimated(isNear))
        when (move) {
            TrackingCameraMove.None -> Unit
            TrackingCameraMove.ShowWholePath, TrackingCameraMove.Restore -> {
                val position = if (isWholePath) wholePathPosition(path, request.layout) else beforePicture
                position?.let {
                    gesture.end()
                    following.releaseCamera()
                    shown = it
                    shownMap.moveTo(it, request.layout.paddingAtEnd(isTilted))
                }
            }
            is TrackingCameraMove.Follow -> {
                val position = request.positionAt(request.location.toLatLng(), zooms[request.mode], direction)
                glide(position, request, isAnimated = move.isAnimated && isNear, isWithLocation = true)
            }
            is TrackingCameraMove.Turn -> {
                val place = shown ?: shownMap.camera
                val position = request.positionAt(place.target, zooms[request.mode], direction)
                glide(position, request, move.isAnimated, isWithLocation = false)
            }
        }
    }

    private fun glide(
        position: CameraPosition,
        request: TrackingCameraRequest,
        isAnimated: Boolean,
        isWithLocation: Boolean
    ) {
        gesture.end()
        shown = position
        isMoveAnimated = isAnimated
        val padding = request.layout.paddingAtEnd(isTilted)
        if (isWithLocation && !isAnimated) {
            following.joinCameraToLocation(position, padding, isTurned = request.mode == MapViewMode.ThreeD)
        } else {
            following.moveCameraTo(position, padding, now = shownMap.cameraUnder(padding), isAnimated)
        }
    }

    /**
     * Called on every change of [positionState]. The SDK says why the camera moves; a move for any reason but the app's
     * own is the user's, as the SDK's own buttons are off and its marker takes no tap.
     */
    fun onCameraChanged() {
        val request = request ?: return
        val told = positionState.position
        val isAtRest = !positionState.isMoving
        if (!isLastMoveByHand || request.isSaving) {
            cutOffAt = null
            gesture.end()
            return
        }
        if (isAtRest || told != cutOffAt) cutOffAt = null
        if (cutOffAt != null) return
        // Not [told]: a gesture can be told before the app's last step, which would then pass for a part of it.
        val now = shownMap.camera
        if (!isAtRest) onMovedByHand(now)
        if (!gesture.isActive) return

        val isZoomed = gesture.isZoomedAt(now)
        if (isFollowing && gesture.stopsFollowingAt(now, request.layout.size, isAtRest)) {
            isFollowing = false
            val moved = request.copy(isFollowing = false)
            this.request = moved
            following.moveLocationTo(moved, moved.directionFor(compassHeading), ValueAnimator.areAnimatorsEnabled())
        }
        if (isZoomed) zooms = zooms.with(request.mode, now.zoom)
        if (isAtRest) onGestureEnded(isZoomed)
    }

    private val isLastMoveByHand: Boolean
        get() = when (positionState.cameraMoveStartedReason) {
            CameraMoveStartedReason.GESTURE, CameraMoveStartedReason.API_ANIMATION -> true
            CameraMoveStartedReason.DEVELOPER_ANIMATION,
            CameraMoveStartedReason.UNKNOWN,
            CameraMoveStartedReason.NO_MOVEMENT_YET -> false
        }

    private fun onMovedByHand(now: CameraPosition) {
        // A location that comes during a pinch waits for its end, and so does the one on its way.
        if (!gesture.isActive && isFollowing) following.hold() else following.releaseCamera()
        gesture.onMoveByHand(now)
        shown = null
    }

    private fun onGestureEnded(isZoomed: Boolean) {
        gesture.end()
        perform(cameraMoveAfterGesture(isFollowing, isZoomed, isWholePathShown, ValueAnimator.areAnimatorsEnabled()))
    }

    /**
     * The app leaves the foreground or comes back to it: the map of a stopped screen may never say that a touch ended,
     * which would hold back every location.
     */
    fun endCutOffGesture() {
        if (!gesture.isActive && !(isLastMoveByHand && positionState.isMoving)) return
        cutOffAt = positionState.position
        onGestureEnded(gesture.isZoomedAt(shownMap.camera))
    }

    companion object {
        private const val POSITION = "position"
        private const val IS_FOLLOWING = "isFollowing"
        private const val ZOOM_2D = "zoom2D"
        private const val ZOOM_3D = "zoom3D"
        private const val IS_WHOLE_PATH_SHOWN = "isWholePathShown"
        private const val IS_PATH_SEEN = "isPathSeen"

        fun saver(scope: CoroutineScope): Saver<TrackingCamera, Any> = mapSaver(
            save = {
                // Not the picture's camera: after the turn the user is back where he was.
                val position = it.beforePicture ?: it.positionState.position
                mapOf(
                    POSITION to position,
                    IS_FOLLOWING to it.isFollowing,
                    ZOOM_2D to it.zooms.flat,
                    ZOOM_3D to it.zooms.tilted,
                    IS_WHOLE_PATH_SHOWN to it.isWholePathShown,
                    IS_PATH_SEEN to it.isPathSeen
                )
            },
            restore = { saved ->
                TrackingCamera(
                    scope = scope,
                    position = saved[POSITION] as CameraPosition,
                    isFollowing = saved[IS_FOLLOWING] as Boolean,
                    zooms = TrackingZooms(flat = saved[ZOOM_2D] as Float, tilted = saved[ZOOM_3D] as Float),
                    isWholePathShown = saved[IS_WHOLE_PATH_SHOWN] as Boolean,
                    isPathSeen = saved[IS_PATH_SEEN] as Boolean
                )
            }
        )
    }
}

@Composable
internal fun rememberTrackingCamera(startPoint: Coordinates, mode: MapViewMode): TrackingCamera {
    val scope = rememberCoroutineScope()
    return rememberSaveable(saver = TrackingCamera.saver(scope)) {
        TrackingCamera(scope, mode.openingPosition(startPoint.toLatLng()))
    }
}

private fun TrackingMapLayout.paddingAtEnd(isTilted: Boolean) =
    paddingAt(if (isTilted) 1f else 0f, LayoutDirection.Ltr)

internal fun Coordinates.toLatLng() = LatLng(latitude, longitude)
