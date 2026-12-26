package dev.roozbahani.trailmetrics.feature.tracking

import android.animation.ValueAnimator
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.mapSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.unit.LayoutDirection
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.CameraMoveStartedReason
import com.google.maps.android.compose.CameraPositionState
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * The camera of the tracking map: carries out what `TrackingCameraPlan.kt` decides and listens for moves by hand. A
 * recreated screen (a turn of the phone) gets it back as it was, a stopped following included.
 *
 * [zoom] is the zoom to follow at: only the user changes it, no camera of a whole path or of a picture does.
 * [isWholePathShown] and [isPathSeen] belong to the session on the screen ([onNoPath]).
 */
internal class TrackingCamera(
    private val scope: CoroutineScope,
    position: CameraPosition,
    isFollowing: Boolean = true,
    private var zoom: Float = position.zoom,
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

    /** The map and the padding it has now, which is not yet the one of a move that has just begun. */
    var map: GoogleMap? = null
    var mapPadding = PaddingValues()

    /** Where the app's last move ends, also while it still runs; null from a move by hand on. */
    private var shown: CameraPosition? = null
    private var beforePicture: CameraPosition? = null
    private var request: TrackingCameraRequest? = null
    private val gesture = TrackingGestureWatch()
    private var animation: Job? = null

    fun recenter() {
        isFollowing = true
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
        animation?.cancel()
        // A second tap during a slow save takes another picture, over the camera of the first.
        if (beforePicture == null) beforePicture = positionState.position
        if (picturePadding == null) picturePadding = padding
    }

    /** Moves the map as [asked], whose session recorded [path]. Call it only once the map exists. */
    fun update(asked: TrackingCameraRequest, path: List<Coordinates>) {
        val old = request
        // A session that ended has no location: the map stays at its last one while the screen is left.
        val hasEnded = path.isEmpty() && old != null
        val new = if (hasEnded) asked.copy(location = old.location, heading = old.heading) else asked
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
        if (!gesture.isActive || isButton || move == TrackingCameraMove.ShowWholePath) perform(move, path)
        if (old?.isSaving == true) {
            beforePicture = null
            picturePadding = null
        }
    }

    private fun perform(move: TrackingCameraMove, path: List<Coordinates> = emptyList()) {
        val request = request ?: return
        when (move) {
            TrackingCameraMove.ShowWholePath -> isWholePathShown = true
            is TrackingCameraMove.Follow -> isWholePathShown = false
            TrackingCameraMove.None, is TrackingCameraMove.Turn, TrackingCameraMove.Restore -> Unit
        }
        val (position, isAnimated) = when (move) {
            TrackingCameraMove.None -> null to false
            TrackingCameraMove.ShowWholePath -> wholePathPosition(path, request.layout) to false
            is TrackingCameraMove.Follow -> request.positionAt(request.location.toLatLng(), zoom) to move.isAnimated
            is TrackingCameraMove.Turn -> {
                // Not [positionState]: it does not hear of a new padding, which gives the map another target.
                val place = shown ?: map?.cameraPosition ?: positionState.position
                request.positionAt(place.target, place.zoom) to move.isAnimated
            }
            TrackingCameraMove.Restore -> beforePicture to false
        }
        isMoveAnimated = isAnimated
        isTilted = request.mode == MapViewMode.ThreeD && !isWholePathShown
        if (position != null) show(position, request.layout, isAnimated)
    }

    private fun show(position: CameraPosition, layout: TrackingMapLayout, isAnimated: Boolean) {
        gesture.end()
        animation?.cancel()
        shown = position
        val paddingAtEnd = layout.paddingAt(if (isTilted) 1f else 0f, LayoutDirection.Ltr)
        // Built right before the SDK reads it: the padding and the view of the map can still change until then.
        val update = {
            val asked = map?.let { positionToAskFor(position, paddingAtEnd, it.cameraPosition, mapPadding) }
            CameraUpdateFactory.newCameraPosition(asked ?: position)
        }
        if (isAnimated) {
            animation = scope.launch { positionState.animate(update()) }
        } else {
            positionState.move(update())
        }
    }

    /**
     * Called on every change of [positionState]. The SDK says why the camera moves; a move for any reason but the app's
     * own is the user's, as the map has no buttons and its marker takes no tap.
     */
    fun onCameraChanged() {
        val request = request ?: return
        val isByHand = when (positionState.cameraMoveStartedReason) {
            CameraMoveStartedReason.GESTURE, CameraMoveStartedReason.API_ANIMATION -> true
            CameraMoveStartedReason.DEVELOPER_ANIMATION,
            CameraMoveStartedReason.UNKNOWN,
            CameraMoveStartedReason.NO_MOVEMENT_YET -> false
        }
        if (!isByHand || request.isSaving) {
            gesture.end()
            return
        }
        val now = positionState.position
        val isAtRest = !positionState.isMoving
        if (!isAtRest) {
            gesture.onMoveByHand(now)
            shown = null
        }
        if (!gesture.isActive) return

        if (isFollowing && gesture.stopsFollowingAt(now, request.layout.size, isAtRest)) {
            isFollowing = false
            this.request = request.copy(isFollowing = false)
            zoom = now.zoom
        }
        val isZoomed = gesture.isZoomedAt(now)
        if (!isFollowing || isZoomed) zoom = now.zoom
        if (!isAtRest) return
        gesture.end()
        perform(cameraMoveAfterGesture(isFollowing, isZoomed, isWholePathShown, ValueAnimator.areAnimatorsEnabled()))
    }

    companion object {
        private const val POSITION = "position"
        private const val IS_FOLLOWING = "isFollowing"
        private const val ZOOM = "zoom"
        private const val IS_WHOLE_PATH_SHOWN = "isWholePathShown"
        private const val IS_PATH_SEEN = "isPathSeen"

        fun saver(scope: CoroutineScope): Saver<TrackingCamera, Any> = mapSaver(
            save = {
                // Not the picture's camera: after the turn the user is back where he was.
                val position = it.beforePicture ?: it.positionState.position
                mapOf(
                    POSITION to position,
                    IS_FOLLOWING to it.isFollowing,
                    ZOOM to it.zoom,
                    IS_WHOLE_PATH_SHOWN to it.isWholePathShown,
                    IS_PATH_SEEN to it.isPathSeen
                )
            },
            restore = { saved ->
                TrackingCamera(
                    scope = scope,
                    position = saved[POSITION] as CameraPosition,
                    isFollowing = saved[IS_FOLLOWING] as Boolean,
                    zoom = saved[ZOOM] as Float,
                    isWholePathShown = saved[IS_WHOLE_PATH_SHOWN] as Boolean,
                    isPathSeen = saved[IS_PATH_SEEN] as Boolean
                )
            }
        )
    }
}

@Composable
internal fun rememberTrackingCamera(startPoint: Coordinates): TrackingCamera {
    val scope = rememberCoroutineScope()
    return rememberSaveable(saver = TrackingCamera.saver(scope)) {
        TrackingCamera(scope, CameraPosition.fromLatLngZoom(startPoint.toLatLng(), DEFAULT_ZOOM))
    }
}

private fun Coordinates.toLatLng() = LatLng(latitude, longitude)
