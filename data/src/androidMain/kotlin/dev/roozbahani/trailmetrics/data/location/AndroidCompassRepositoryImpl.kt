package dev.roozbahani.trailmetrics.data.location

import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import android.view.Display
import android.view.Surface
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.util.Clock
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlin.math.IEEErem
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot

class AndroidCompassRepositoryImpl(
    private val sensorManager: SensorManager,
    private val displayManager: DisplayManager,
    private val clock: Clock
) : CompassRepository {

    override fun observeHeading(near: Coordinates): Flow<Double?> = callbackFlow {
        val declination = GeomagneticField(
            near.latitude.toFloat(), near.longitude.toFloat(), 0f, clock.nowMillis()
        ).declination
        val listener = HeadingListener(
            screenRotation = { displayManager.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: Surface.ROTATION_0 },
            declination = declination,
            onHeading = { trySend(it) }
        )
        val sensor = sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        val isListening =
            sensor != null && sensorManager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_UI)
        if (!isListening) trySend(null)
        awaitClose { sensorManager.unregisterListener(listener) }
    }.conflate().distinctUntilChanged(::isSameHeading)
}

private class HeadingListener(
    private val screenRotation: () -> Int,
    private val declination: Float,
    private val onHeading: (Double?) -> Unit
) : SensorEventListener {
    private val rotationMatrix = FloatArray(9)

    override fun onSensorChanged(event: SensorEvent) {
        if (!isReliable(event.accuracy, event.values)) {
            onHeading(null)
            return
        }
        SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
        magneticHeading(rotationMatrix, screenRotation())?.let { onHeading((it + declination).mod(360.0)) }
    }

    // Each event carries its accuracy.
    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) = Unit
}

/** [values] of a rotation vector: the fifth, where there is one, is the heading's accuracy in radians, or -1. */
internal fun isReliable(accuracy: Int, values: FloatArray): Boolean =
    accuracy != SensorManager.SENSOR_STATUS_UNRELIABLE &&
        accuracy != SensorManager.SENSOR_STATUS_NO_CONTACT &&
        (values.getOrNull(4) ?: -1f) <= MAX_HEADING_ERROR_RADIANS

/**
 * The direction from magnetic north the top of the screen points to, from a phone-to-world [matrix] of
 * [SensorManager]; null while the phone is held so that it points nowhere. The top of a phone held upright points at
 * the sky, so the way its back faces is added: lying flat that part points at the ground, and in between both agree.
 */
internal fun magneticHeading(matrix: FloatArray, screenRotation: Int): Double? {
    val (axis, sign) = when (screenRotation) {
        Surface.ROTATION_90 -> 0 to 1f
        Surface.ROTATION_180 -> 1 to -1f
        Surface.ROTATION_270 -> 0 to -1f
        else -> 1 to 1f
    }
    val east = sign * matrix[axis] - matrix[2]
    val north = sign * matrix[3 + axis] - matrix[5]
    if (hypot(east, north) < MIN_HORIZONTAL_PART) return null
    return (atan2(east, north) * 180.0 / PI).mod(360.0)
}

/** Below one degree nobody sees a turn, and the map would never rest. */
internal fun isSameHeading(old: Double?, new: Double?): Boolean =
    if (old == null || new == null) old == new else abs((new - old).IEEErem(360.0)) < 1.0

private const val MAX_HEADING_ERROR_RADIANS = (PI / 4).toFloat()
private const val MIN_HORIZONTAL_PART = 0.2f
