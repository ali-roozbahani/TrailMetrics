package dev.roozbahani.trailmetrics.domain.route

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.util.EARTH_RADIUS_METERS
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import kotlin.math.PI
import kotlin.math.cos
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** A point some metres away from [origin], for lines whose distances a test can read. */
internal fun metersFrom(origin: Coordinates, northMeters: Double, eastMeters: Double): Coordinates {
    val degreesPerMeter = 180.0 / (PI * EARTH_RADIUS_METERS)
    return Coordinates(
        latitude = origin.latitude + northMeters * degreesPerMeter,
        longitude = origin.longitude + eastMeters * degreesPerMeter / cos(origin.latitude * PI / 180.0)
    )
}

class LineGeometryTest {

    @Test
    fun `the nearest point can lie between two points of the line`() {
        val line = listOf(HOME, metersFrom(HOME, 0.0, 2_000.0))

        val nearest = assertNotNull(nearestPointOnLine(line, metersFrom(HOME, 150.0, 900.0)))

        assertEquals(150.0, nearest.distanceMeters, absoluteTolerance = 0.5)
        assertEquals(0, nearest.segmentIndex)
        assertTrue(nearest.point.distanceTo(metersFrom(HOME, 0.0, 900.0)) < 0.5)
    }

    @Test
    fun `beyond an end the nearest point is that end`() {
        val line = listOf(HOME, metersFrom(HOME, 0.0, 100.0))

        assertEquals(HOME, nearestPointOnLine(line, metersFrom(HOME, 0.0, -80.0))?.point)
        assertEquals(line.last(), nearestPointOnLine(line, metersFrom(HOME, 0.0, 180.0))?.point)
    }

    @Test
    fun `fewer than two points have no nearest point`() {
        assertNull(nearestPointOnLine(emptyList(), HOME))
        assertNull(nearestPointOnLine(listOf(HOME), HOME))
    }

    @Test
    fun `a line across the 180th meridian is not taken around the world`() {
        val line = listOf(Coordinates(0.0, 179.99), Coordinates(0.0, -179.99))

        listOf(179.999, -179.999).forEach { longitude ->
            val nearest = assertNotNull(nearestPointOnLine(line, Coordinates(0.0005, longitude)))

            assertEquals(55.6, nearest.distanceMeters, absoluteTolerance = 0.5)
            assertEquals(longitude, nearest.point.longitude, absoluteTolerance = 0.0001)
        }
    }

    @Test
    fun `simplifying removes a point 4 m off the line and keeps one 6 m off`() {
        val end = metersFrom(HOME, 0.0, 200.0)
        val slightBend = metersFrom(HOME, 4.0, 100.0)
        val bend = metersFrom(HOME, 6.0, 100.0)

        assertEquals(listOf(HOME, end), simplifyLine(listOf(HOME, slightBend, end), 5.0, maxPoints = 100))
        assertEquals(listOf(HOME, bend, end), simplifyLine(listOf(HOME, bend, end), 5.0, maxPoints = 100))
    }

    @Test
    fun `the tolerance grows until the line has few enough points`() {
        val zigzag = (0..50).map { metersFrom(HOME, if (it % 2 == 0) 0.0 else 30.0, it * 20.0) }

        assertEquals(51, simplifyLine(zigzag, 5.0, maxPoints = 51).size)
        assertTrue(simplifyLine(zigzag, 5.0, maxPoints = 10).size <= 10)
    }

    private companion object {
        val HOME = Coordinates(47.0, 8.0)
    }
}
