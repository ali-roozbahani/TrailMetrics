package dev.roozbahani.trailmetrics.core.map

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.ui.unit.dp
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * The defaults of [TrailMapControls] are what a screen that passes none gets (the Tracking map): no padding and the
 * SDK's zoom controls. What a screen that sets them gets on the map is tested with that screen
 * (`RouteBottomStackTest`).
 */
class TrailMapControlsTest {

    @Test
    fun `by default the map has no padding and shows the SDK's zoom controls`() {
        val controls = TrailMapControls()

        assertEquals(PaddingValues(), controls.contentPadding)
        assertTrue(controls.zoomControlsEnabled)
        assertFalse(controls.locationDotEnabled)
    }

    @Test
    fun `a screen that draws its own zoom buttons keeps the padding it gives`() {
        val padding = PaddingValues(bottom = 120.dp)

        val controls = TrailMapControls(contentPadding = padding, zoomControlsEnabled = false)

        assertEquals(padding, controls.contentPadding)
        assertEquals(TrailMapControls(padding, zoomControlsEnabled = false), controls)
    }
}
