package dev.roozbahani.trailmetrics.core.map

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import org.junit.Test
import kotlin.test.assertEquals

/** At zoom 1 the world is 512 dp wide, so 64 dp are 45 degrees of longitude, at every density. */
class CameraWithoutPaddingTest {

    private val camera = CameraPosition.builder().target(LatLng(0.0, 0.0)).zoom(1f).bearing(30f).tilt(10f).build()

    private fun withoutPadding(padding: PaddingValues, direction: LayoutDirection = LayoutDirection.Ltr) =
        camera.withoutPadding(padding, Density(2.5f), direction)

    @Test
    fun `without padding the camera stays as it is`() {
        assertEquals(camera, withoutPadding(PaddingValues()))
    }

    @Test
    fun `the target moves by half of the padding, towards the padded side`() {
        assertEquals(45.0, withoutPadding(PaddingValues(end = 128.dp)).target.longitude, TOLERANCE)
        assertEquals(-45.0, withoutPadding(PaddingValues(start = 128.dp)).target.longitude, TOLERANCE)
        assertEquals(-66.51326, withoutPadding(PaddingValues(bottom = 256.dp)).target.latitude, TOLERANCE)
        assertEquals(66.51326, withoutPadding(PaddingValues(top = 256.dp)).target.latitude, TOLERANCE)
    }

    @Test
    fun `in a right-to-left layout the start is on the right`() {
        val moved = withoutPadding(PaddingValues(start = 128.dp), LayoutDirection.Rtl)

        assertEquals(45.0, moved.target.longitude, TOLERANCE)
    }

    @Test
    fun `only the target changes`() {
        val moved = withoutPadding(PaddingValues(top = 80.dp, bottom = 300.dp))

        assertEquals(listOf(1f, 30f, 10f), listOf(moved.zoom, moved.bearing, moved.tilt))
    }

    private companion object {
        const val TOLERANCE = 1e-5
    }
}
