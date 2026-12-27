package dev.roozbahani.trailmetrics.feature.tracking

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.CameraPositionState
import dev.roozbahani.trailmetrics.core.map.MAP_WORLD_SIZE_DP
import dev.roozbahani.trailmetrics.core.map.MapWorldPoint
import dev.roozbahani.trailmetrics.core.map.toMapWorldPoint
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlin.math.IEEErem
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.pow

/** Where the map shows the location now, which can be on its way to the last fix. */
internal data class ShownLocation(
    val coordinates: Coordinates,
    /** Degrees clockwise from north. */
    val heading: Double
)

/**
 * Moves the location's marker and, while the map follows, the camera. Both take the same steps in the same frames, so
 * the marker rests in its place on the screen: the SDK's own camera animation has a course of its own, which a marker
 * cannot keep to. A new end during a move is reached from where the map is, at the speed it has.
 *
 * [zoom] is the map's. [moveMap] shows a camera at once, its target in its place under the given padding. [onFrame]
 * runs before each step and can end the move with [hold] or [releaseCamera].
 */
internal class TrackingFollowing(
    private val scope: CoroutineScope,
    private val zoom: () -> Float,
    private val moveMap: (CameraPosition, PaddingValues) -> Unit,
    private val onFrame: () -> Unit
) {
    /** Changes in every frame of a move: read it only in the map's content. Null until the first location. */
    var shownLocation by mutableStateOf<ShownLocation?>(null)
        private set

    private var location: GlidingPlace? = null

    /** What [location] was sent to last; null once it was held on its way. */
    private var sentTo: Pair<LatLng, Double>? = null
    private var camera: GlidingCamera? = null

    /** Whether the map does not show [camera]'s last step yet. */
    private var isCameraDue = false
    private var frames: Job? = null

    /** False when the way to [request]'s location is longer than the map shows: the location is there at once. */
    fun moveLocationTo(request: TrackingCameraRequest, areAnimationsOn: Boolean): Boolean {
        val target = request.location.toLatLng()
        val heading = request.heading ?: 0.0
        val location = location ?: GlidingPlace(target, heading).also { location = it }
        val reach = request.layout.size.run { maxOf(width, height) }
        val isNear = dpBetween(location.latLng, target, zoom()) <= reach.value
        if (sentTo != target to heading) {
            sentTo = target to heading
            location.goTo(target, heading)
            if (!isNear || !areAnimationsOn) location.finish()
            runFrames()
        }
        return isNear
    }

    /** [now] is what the map shows, as a target in its place under [padding]. */
    fun moveCameraTo(end: CameraPosition, padding: PaddingValues, now: CameraPosition, isAnimated: Boolean) {
        val camera = camera?.takeIf { it.padding == padding } ?: GlidingCamera(now, padding).also { camera = it }
        camera.goTo(end)
        if (!isAnimated) camera.finish()
        isCameraDue = true
        runFrames()
    }

    /** The camera is with the location at once, also where that is still on its way to [end]. */
    fun joinCameraToLocation(end: CameraPosition, padding: PaddingValues, isTurned: Boolean) {
        val location = location ?: return
        camera = GlidingCamera(end, padding).also { it.join(location, isTurned) }
        isCameraDue = true
        runFrames()
    }

    /** Leaves the marker and the map where they are, until the next move. */
    fun hold() {
        frames?.cancel()
        location?.stop()
        sentTo = null
        releaseCamera()
    }

    /** Leaves the map where it is, and the marker on its way. */
    fun releaseCamera() {
        camera = null
        isCameraDue = false
    }

    /** The marker is at its end at once, and the map is left where it is. */
    fun finishLocation() {
        releaseCamera()
        frames?.cancel()
        location?.let {
            it.finish()
            shownLocation = it.toShownLocation()
        }
    }

    private fun runFrames() {
        if (frames?.isActive == true) return
        frames = scope.launch {
            var last: Long? = null
            do {
                withFrameNanos { now ->
                    onFrame()
                    show(seconds = (now - (last ?: now)) / NANOS_PER_SECOND)
                    last = now
                }
            } while (location?.isAtRest == false || isCameraDue)
        }
    }

    private fun show(seconds: Double) {
        val tolerance = REST_DP / (MAP_WORLD_SIZE_DP * 2.0.pow(zoom().toDouble()))
        location?.let {
            it.advance(seconds, tolerance)
            shownLocation = it.toShownLocation()
        }
        camera?.takeIf { isCameraDue }?.let {
            it.advance(seconds, tolerance)
            moveMap(it.toPosition(), it.padding)
            isCameraDue = !it.isAtRest
        }
    }
}

/** The SDK's map as it is now, and the app's way to move it. Until [map] exists, [state] stands for it. */
internal class ShownMap(private val state: CameraPositionState) {
    var map: GoogleMap? = null

    /** The one the map has now, which is not yet the one of a move that has just begun. */
    var padding = PaddingValues()

    /** Not [state]'s: that does not hear of a new padding, which gives the map another target. */
    val camera: CameraPosition
        get() = map?.cameraPosition ?: state.position

    /** What the map shows now, as a camera whose target has its place under [other]. */
    fun cameraUnder(other: PaddingValues): CameraPosition = camera.let { positionToAskFor(it, padding, it, other) }

    fun moveTo(position: CameraPosition, paddingAtEnd: PaddingValues) {
        val asked = askedFor(position, paddingAtEnd)
        state.move(CameraUpdateFactory.newCameraPosition(asked))
        // What makes up for a turn or a tilt leaves out the perspective, some dp in a frame of a quick turn. Asked
        // again from the new view, there is nothing left to make up for.
        if (asked != position) {
            state.move(CameraUpdateFactory.newCameraPosition(askedFor(position, paddingAtEnd)))
        }
    }

    /** Read right before the move: the padding and the view of the map can still change until then. */
    private fun askedFor(position: CameraPosition, paddingAtEnd: PaddingValues): CameraPosition =
        map?.let { positionToAskFor(position, paddingAtEnd, it.cameraPosition, padding) } ?: position
}

/** A point of the map with a direction; it takes the short way round the world and the short turn. */
private class GlidingPlace(at: LatLng, degrees: Double) {
    private val x = GlidingValue(at.toMapWorldPoint().x)
    private val y = GlidingValue(at.toMapWorldPoint().y)
    private val turn = GlidingValue(degrees)

    /** Null once it was stopped on the way. */
    private var target: LatLng? = at

    /** At the end the target itself, not one computed back from the map's point. */
    val latLng: LatLng
        get() = target?.takeIf { x.isAtRest && y.isAtRest } ?: MapWorldPoint(x.value, y.value).toLatLng()
    val degrees: Double
        get() = turn.value
    val isAtRest: Boolean
        get() = x.isAtRest && y.isAtRest && turn.isAtRest

    fun goTo(target: LatLng, degrees: Double) {
        this.target = target
        val point = target.toMapWorldPoint()
        x.end = x.value + (point.x - x.value).IEEErem(1.0)
        y.end = point.y
        turn.end = turn.value + (degrees - turn.value).IEEErem(360.0)
    }

    fun advance(seconds: Double, tolerance: Double) {
        x.advance(seconds, tolerance)
        y.advance(seconds, tolerance)
        turn.advance(seconds, REST_DEGREES)
    }

    /** On the same way as [other], at the same point of it; in its direction too when [isTurned]. */
    fun join(other: GlidingPlace, isTurned: Boolean) {
        x.join(other.x)
        y.join(other.y)
        target = other.target
        if (isTurned) turn.join(other.turn)
    }

    fun finish() = listOf(x, y, turn).forEach(GlidingValue::finish)

    fun stop() {
        if (!isAtRest) target = null
        listOf(x, y, turn).forEach(GlidingValue::stop)
    }

    fun toShownLocation() = latLng.let { ShownLocation(Coordinates(it.latitude, it.longitude), degrees) }
}

/** The camera whose target has its place under [padding], the map's at the end of the move. */
private class GlidingCamera(from: CameraPosition, val padding: PaddingValues) {
    private val place = GlidingPlace(from.target, from.bearing.toDouble())
    private val zoom = GlidingValue(from.zoom.toDouble())
    private val tilt = GlidingValue(from.tilt.toDouble())

    val isAtRest: Boolean
        get() = place.isAtRest && zoom.isAtRest && tilt.isAtRest

    fun goTo(end: CameraPosition) {
        place.goTo(end.target, end.bearing.toDouble())
        zoom.end = end.zoom.toDouble()
        tilt.end = end.tilt.toDouble()
    }

    fun join(location: GlidingPlace, isTurned: Boolean) = place.join(location, isTurned)

    fun advance(seconds: Double, tolerance: Double) {
        place.advance(seconds, tolerance)
        zoom.advance(seconds, REST_ZOOM)
        tilt.advance(seconds, REST_DEGREES)
    }

    fun finish() {
        place.finish()
        zoom.finish()
        tilt.finish()
    }

    fun toPosition(): CameraPosition = CameraPosition.builder()
        .target(place.latLng)
        .bearing(place.degrees.toFloat())
        .zoom(zoom.value.toFloat())
        // The SDK takes no other tilt.
        .tilt(tilt.value.toFloat().coerceIn(0f, 90f))
        .build()
}

/**
 * A value on its way to [end] as a critically damped spring: it slows down towards the end without passing it, and
 * keeps its speed when the end changes.
 */
internal class GlidingValue(value: Double) {
    var value = value
        private set
    var end = value
    private var speed = 0.0

    val isAtRest: Boolean
        get() = value == end && speed == 0.0

    /** Within [tolerance] of the end, and as slow, it is there. */
    fun advance(seconds: Double, tolerance: Double) {
        val distance = value - end
        val change = speed + STIFFNESS * distance
        val left = exp(-STIFFNESS * seconds)
        value = end + (distance + change * seconds) * left
        speed = (speed - STIFFNESS * change * seconds) * left
        if (abs(value - end) < tolerance && abs(speed) < tolerance * STIFFNESS) finish()
    }

    fun join(other: GlidingValue) {
        value = other.value
        end = other.end
        speed = other.speed
    }

    fun finish() {
        value = end
        speed = 0.0
    }

    fun stop() {
        end = value
        speed = 0.0
    }
}

private const val NANOS_PER_SECOND = 1e9

/** Per second. 9 tenths of the way take a second, so a fix a second later finds the map still moving. */
private const val STIFFNESS = 4.0

/** Less than anyone sees. */
private const val REST_DP = 0.1
private const val REST_DEGREES = 0.05
private const val REST_ZOOM = 0.001
