package dev.roozbahani.trailmetrics.data.location

import android.content.Context
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import android.view.Surface
import dev.roozbahani.trailmetrics.data.fakes.FakeClock
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.SensorEventBuilder
import org.robolectric.shadows.ShadowSensor
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
@RunWith(RobolectricTestRunner::class) // the sensor and display services need the Android framework
@Config(sdk = [35])
class AndroidCompassRepositoryTest {

    private val context: Context = RuntimeEnvironment.getApplication()
    private val sensorManager = context.getSystemService(SensorManager::class.java)
    private val repository = AndroidCompassRepositoryImpl(
        sensorManager, context.getSystemService(DisplayManager::class.java), FakeClock()
    )

    @Test
    fun `without a compass the heading is null`() = runTest {
        val headings = mutableListOf<Double?>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            repository.observeHeading(BERLIN).toList(headings)
        }

        assertEquals(listOf<Double?>(null), headings)
    }

    @Test
    fun `the sensor runs only while the heading is collected`() = runTest {
        shadowOf(sensorManager).addSensor(ShadowSensor.newInstance(Sensor.TYPE_ROTATION_VECTOR))
        assertFalse(shadowOf(sensorManager).listeners.isNotEmpty())

        val job = launch(UnconfinedTestDispatcher(testScheduler)) { repository.observeHeading(BERLIN).collect {} }
        assertTrue(shadowOf(sensorManager).listeners.isNotEmpty())

        job.cancel()
        testScheduler.runCurrent()
        assertFalse(shadowOf(sensorManager).listeners.isNotEmpty())
    }

    @Test
    fun `the heading follows the sensor relative to true north and is null while it is unreliable`() = runTest {
        shadowOf(sensorManager).addSensor(ShadowSensor.newInstance(Sensor.TYPE_ROTATION_VECTOR))
        val headings = mutableListOf<Double?>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) {
            repository.observeHeading(BERLIN).toList(headings)
        }

        turnFlatPhoneTo(90.0)
        turnFlatPhoneTo(90.4)
        turnFlatPhoneTo(180.0)
        turnFlatPhoneTo(180.0, accuracy = SensorManager.SENSOR_STATUS_UNRELIABLE)

        val declination = GeomagneticField(BERLIN.latitude.toFloat(), BERLIN.longitude.toFloat(), 0f, 0L).declination
        assertNotEquals(0f, declination)
        assertEquals(3, headings.size, "$headings")
        assertHeading(90.0 + declination, headings[0])
        assertHeading(180.0 + declination, headings[1])
        assertNull(headings[2])
    }

    @Test
    fun `a phone lying flat points where its top points`() {
        assertHeading(0.0, magneticHeading(phone(heading = 0.0, pitch = 0.0), Surface.ROTATION_0))
        assertHeading(90.0, magneticHeading(phone(heading = 90.0, pitch = 0.0), Surface.ROTATION_0))
        assertHeading(200.0, magneticHeading(phone(heading = 200.0, pitch = 0.0), Surface.ROTATION_0))
    }

    @Test
    fun `raising the phone does not turn the heading`() {
        listOf(0.0, 30.0, 60.0, 89.0, 91.0, 110.0).forEach { pitch ->
            assertHeading(130.0, magneticHeading(phone(heading = 130.0, pitch = pitch), Surface.ROTATION_0))
        }
    }

    @Test
    fun `on a turned screen the heading is that of the screen's top`() {
        // Lying flat with its own top to the north, the phone's right edge is east.
        val flat = phone(heading = 0.0, pitch = 0.0)
        assertHeading(90.0, magneticHeading(flat, Surface.ROTATION_90))
        assertHeading(180.0, magneticHeading(flat, Surface.ROTATION_180))
        assertHeading(270.0, magneticHeading(flat, Surface.ROTATION_270))
    }

    @Test
    fun `an unreliable compass is not used`() {
        val vector = floatArrayOf(0f, 0f, 0f, 1f)
        assertTrue(isReliable(SensorManager.SENSOR_STATUS_ACCURACY_LOW, vector))
        assertTrue(isReliable(SensorManager.SENSOR_STATUS_ACCURACY_HIGH, vector + -1f))
        assertFalse(isReliable(SensorManager.SENSOR_STATUS_UNRELIABLE, vector))
        assertFalse(isReliable(SensorManager.SENSOR_STATUS_ACCURACY_HIGH, vector + 1.2f))
    }

    @Test
    fun `less than a degree is the same heading also across north`() {
        assertTrue(isSameHeading(359.7, 0.4))
        assertFalse(isSameHeading(359.0, 0.4))
        assertFalse(isSameHeading(null, 0.0))
        assertTrue(isSameHeading(null, null))
    }

    @Test
    fun `a phone held so that it points nowhere has no heading`() {
        // Its top points up and forward, and its back up and backward: the two ways cancel each other out.
        val matrix = floatArrayOf(1f, 0f, 0f, 0f, 0.7f, 0.7f, 0f, 0.7f, -0.7f)
        assertNull(magneticHeading(matrix, Surface.ROTATION_0))
    }

    /** The rotation vector of a turn to the right around the axis that points up. */
    private fun turnFlatPhoneTo(degrees: Double, accuracy: Int = SensorManager.SENSOR_STATUS_ACCURACY_HIGH) {
        val half = -degrees * PI / 360
        val event = SensorEventBuilder.newBuilder()
            .setSensor(assertNotNull(sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)))
            .setValues(floatArrayOf(0f, 0f, sin(half).toFloat(), cos(half).toFloat()))
            .setAccuracy(accuracy)
            .build()
        shadowOf(sensorManager).sendSensorEventToListeners(event)
    }

    private companion object {
        val BERLIN = Coordinates(52.52, 13.405)
    }
}

/** The matrix of a phone whose top points to [heading], raised by [pitch] degrees; its columns are its axes. */
private fun phone(heading: Double, pitch: Double): FloatArray {
    val (h, p) = heading * PI / 180 to pitch * PI / 180
    val right = listOf(cos(h), -sin(h), 0.0)
    val top = listOf(sin(h) * cos(p), cos(h) * cos(p), sin(p))
    val screen = listOf(-sin(h) * sin(p), -cos(h) * sin(p), cos(p))
    return FloatArray(9) { listOf(right, top, screen)[it % 3][it / 3].toFloat() }
}

private fun assertHeading(expected: Double, actual: Double?) =
    assertEquals(expected, assertNotNull(actual), absoluteTolerance = 0.01)
