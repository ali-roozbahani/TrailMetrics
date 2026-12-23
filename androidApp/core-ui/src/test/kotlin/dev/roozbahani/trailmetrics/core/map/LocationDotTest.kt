package dev.roozbahani.trailmetrics.core.map

import android.Manifest
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * When [TrailGoogleMap] turns the SDK's dot at the current location on. What the map then gets is tested with the
 * screen that uses it (`RouteRepeatMapTest`).
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class LocationDotTest {

    private val application = RuntimeEnvironment.getApplication()

    @Test
    fun `without a location permission there is no dot, although the screen asks for it`() {
        assertFalse(TrailMapControls(locationDotEnabled = true).isLocationDotShown(application))
    }

    @Test
    fun `with the approximate location only the dot is shown`() {
        shadowOf(application).grantPermissions(Manifest.permission.ACCESS_COARSE_LOCATION)

        assertTrue(TrailMapControls(locationDotEnabled = true).isLocationDotShown(application))
    }

    @Test
    fun `a screen that does not ask for the dot gets none, whatever the permission`() {
        shadowOf(application).grantPermissions(Manifest.permission.ACCESS_FINE_LOCATION)

        assertFalse(TrailMapControls().isLocationDotShown(application))
    }

    @Test
    fun `the dot goes when the permission is taken away`() {
        shadowOf(application).grantPermissions(Manifest.permission.ACCESS_FINE_LOCATION)
        shadowOf(application).denyPermissions(Manifest.permission.ACCESS_FINE_LOCATION)

        assertFalse(TrailMapControls(locationDotEnabled = true).isLocationDotShown(application))
    }
}
