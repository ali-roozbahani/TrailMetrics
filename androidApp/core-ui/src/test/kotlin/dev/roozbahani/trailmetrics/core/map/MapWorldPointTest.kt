package dev.roozbahani.trailmetrics.core.map

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.Density
import com.google.android.gms.maps.model.LatLng
import org.junit.Test
import kotlin.test.assertEquals

class MapWorldPointTest {

    @Test
    fun `the point on the equator at longitude 0 is the centre of the world`() {
        assertPoint(MapWorldPoint(0.5, 0.5), LatLng(0.0, 0.0).toMapWorldPoint())
    }

    @Test
    fun `the north west corner of the world is at 85 degrees north on the date line`() {
        assertPoint(MapWorldPoint(0.0, 0.0), LatLng(MERCATOR_EDGE, -180.0).toMapWorldPoint())
    }

    @Test
    fun `a place comes back from its point`() {
        val place = LatLng(-33.86, 151.21)

        assertPlace(place, place.toMapWorldPoint().toLatLng())
    }

    @Test
    fun `at zoom 0 the world is 256 dp wide, whatever the density`() {
        val quarterOfTheWorld = Offset(x = 64f * 2, y = 0f)

        val moved = MapWorldPoint(0.5, 0.5).movedBy(quarterOfTheWorld, zoom = 0f, density = Density(2f))

        assertPlace(LatLng(0.0, 90.0), moved.toLatLng())
    }

    @Test
    fun `each zoom level halves the distance that the same pixels cover, and down is south`() {
        val moved = MapWorldPoint(0.5, 0.5).movedBy(Offset(x = 0f, y = 128f), zoom = 1f, density = Density(1f))

        assertPoint(MapWorldPoint(0.5, 0.75), moved)
        assertEquals(-66.51326, moved.toLatLng().latitude, TOLERANCE)
    }

    @Test
    fun `a point past the date line is a place on its other side`() {
        assertPlace(LatLng(0.0, -170.0), MapWorldPoint(x = 1 + 10.0 / 360, y = 0.5).toLatLng())
    }

    private fun assertPoint(expected: MapWorldPoint, actual: MapWorldPoint) {
        assertEquals(expected.x, actual.x, TOLERANCE)
        assertEquals(expected.y, actual.y, TOLERANCE)
    }

    private fun assertPlace(expected: LatLng, actual: LatLng) {
        assertEquals(expected.latitude, actual.latitude, TOLERANCE)
        assertEquals(expected.longitude, actual.longitude, TOLERANCE)
    }

    private companion object {
        /** The latitude at which the Mercator world is cut to a square. */
        const val MERCATOR_EDGE = 85.0511287798066
        const val TOLERANCE = 1e-5
    }
}
