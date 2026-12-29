package dev.roozbahani.trailmetrics.core.map

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.ui.unit.dp
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * The defaults of [TrailMapControls] are what a screen that passes none gets: no padding, the SDK's zoom controls and
 * its compass. What a screen that sets them gets on the map is tested with that screen
 * (`RouteBottomStackTest`).
 */
class TrailMapControlsTest {

    @Test
    fun `by default the map has no padding and shows the SDK's zoom controls and compass`() {
        val controls = TrailMapControls()

        assertEquals(PaddingValues(), controls.contentPadding)
        assertTrue(controls.zoomControlsEnabled)
        assertTrue(controls.toUiSettings().zoomControlsEnabled)
        assertTrue(controls.toUiSettings().compassEnabled)
    }

    @Test
    fun `the buildings are shown only for a screen that asks for them`() {
        assertFalse(TrailMapControls().toProperties().isBuildingEnabled)
        assertTrue(TrailMapControls(buildingsEnabled = true).toProperties().isBuildingEnabled)
    }

    @Test
    fun `a screen without a place for them hides the SDK's zoom controls and its compass`() {
        val settings = TrailMapControls(zoomControlsEnabled = false, compassEnabled = false).toUiSettings()

        assertFalse(settings.zoomControlsEnabled)
        assertFalse(settings.compassEnabled)
    }

    @Test
    fun `a screen can keep the user from moving the map, or from panning it while he zooms`() {
        val free = TrailMapControls().toUiSettings()
        assertTrue(free.scrollGesturesEnabled && free.zoomGesturesEnabled)
        assertTrue(free.rotationGesturesEnabled && free.tiltGesturesEnabled)
        assertTrue(free.scrollGesturesEnabledDuringRotateOrZoom)

        val held = TrailMapControls(gesturesEnabled = false).toUiSettings()
        assertFalse(held.scrollGesturesEnabled || held.zoomGesturesEnabled)
        assertFalse(held.rotationGesturesEnabled || held.tiltGesturesEnabled)

        val zoomedInPlace = TrailMapControls(panWhileZoomingEnabled = false).toUiSettings()
        assertFalse(zoomedInPlace.scrollGesturesEnabledDuringRotateOrZoom)
        assertTrue(zoomedInPlace.scrollGesturesEnabled)
    }

    @Test
    fun `a screen that draws its own zoom buttons keeps the padding it gives`() {
        val padding = PaddingValues(bottom = 120.dp)

        val controls = TrailMapControls(contentPadding = padding, zoomControlsEnabled = false)

        assertEquals(padding, controls.contentPadding)
        assertEquals(TrailMapControls(padding, zoomControlsEnabled = false), controls)
    }
}
