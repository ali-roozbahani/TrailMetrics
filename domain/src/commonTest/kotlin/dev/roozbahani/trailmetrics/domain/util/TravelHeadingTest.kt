package dev.roozbahani.trailmetrics.domain.util

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

class TravelHeadingTest {

    private val origin = Coordinates(0.0, 0.0)

    /** About 111 m per 0.001 degrees at the equator, on both axes. */
    private fun headingTo(latitude: Double, longitude: Double): Double =
        assertNotNull(nextHeading(nextHeading(null, origin), Coordinates(latitude, longitude)).degrees)

    @Test
    fun `there is no heading at the first location and before 5 m of movement`() {
        val first = nextHeading(null, origin)
        assertEquals(TravelHeading(anchor = origin, degrees = null), first)

        val nearby = Coordinates(0.00004, 0.0)
        assertTrue(origin.distanceTo(nearby) < MIN_HEADING_DISTANCE_METERS)
        assertNull(nextHeading(first, nearby).degrees)
    }

    @Test
    fun `the heading is right for the four directions`() {
        assertEquals(0.0, headingTo(0.001, 0.0), absoluteTolerance = TOLERANCE)
        assertEquals(90.0, headingTo(0.0, 0.001), absoluteTolerance = TOLERANCE)
        assertEquals(180.0, headingTo(-0.001, 0.0), absoluteTolerance = TOLERANCE)
        assertEquals(270.0, headingTo(0.0, -0.001), absoluteTolerance = TOLERANCE)
    }

    @Test
    fun `the heading crosses north without leaving 0 to 360`() {
        assertEquals(5.7106, headingTo(0.001, 0.0001), absoluteTolerance = TOLERANCE)
        assertEquals(354.2894, headingTo(0.001, -0.0001), absoluteTolerance = TOLERANCE)
        // So little west of north that adding 360 rounds to 360.0, which is 0.
        assertEquals(0.0, headingTo(0.001, -1e-20))
    }

    @Test
    fun `east is east at a latitude where a degree of longitude is shorter`() {
        val from = Coordinates(52.0, 13.0)

        val heading = nextHeading(nextHeading(null, from), Coordinates(52.0, 13.001))

        assertEquals(90.0, assertNotNull(heading.degrees), absoluteTolerance = 0.001)
    }

    @Test
    fun `the heading is kept while standing and noise does not add up`() {
        val north = nextHeading(nextHeading(null, origin), Coordinates(0.001, 0.0))
        // About 3.3 m east and west of the anchor: each less than 5 m from it, though 6.7 m from one to the next.
        val noise = listOf(0.00003, -0.00003, 0.00003, -0.00003).map { Coordinates(0.001, it) }

        val standing = noise.fold(north) { heading, location -> nextHeading(heading, location) }

        assertSame(north, standing)
    }

    @Test
    fun `slow movement turns the heading once it adds up to 5 m from the last change`() {
        var heading = nextHeading(nextHeading(null, origin), Coordinates(0.001, 0.0))
        // About 2.2 m a step to the east.
        heading = nextHeading(heading, Coordinates(0.001, 0.00002))
        heading = nextHeading(heading, Coordinates(0.001, 0.00004))
        assertEquals(0.0, assertNotNull(heading.degrees), absoluteTolerance = TOLERANCE)

        heading = nextHeading(heading, Coordinates(0.001, 0.00006))

        assertEquals(90.0, assertNotNull(heading.degrees), absoluteTolerance = TOLERANCE)
        assertEquals(Coordinates(0.001, 0.00006), heading.anchor)
    }

    private companion object {
        const val TOLERANCE = 0.001
    }
}
