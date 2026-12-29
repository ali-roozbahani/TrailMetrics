package dev.roozbahani.trailmetrics.data.location

import platform.CoreLocation.CLDeviceOrientationLandscapeLeft
import platform.CoreLocation.CLDeviceOrientationLandscapeRight
import platform.CoreLocation.CLDeviceOrientationPortrait
import platform.CoreLocation.CLDeviceOrientationPortraitUpsideDown
import platform.UIKit.UIInterfaceOrientationLandscapeLeft
import platform.UIKit.UIInterfaceOrientationLandscapeRight
import platform.UIKit.UIInterfaceOrientationPortrait
import platform.UIKit.UIInterfaceOrientationPortraitUpsideDown
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class IosCompassRepositoryTest {

    @Test
    fun `a heading that is unknown or far off is not used`() {
        assertEquals(120.0, usableHeading(trueHeading = 120.0, accuracyDegrees = 10.0))
        assertEquals(0.0, usableHeading(trueHeading = 360.0, accuracyDegrees = 45.0))
        assertNull(usableHeading(trueHeading = -1.0, accuracyDegrees = 10.0))
        assertNull(usableHeading(trueHeading = 120.0, accuracyDegrees = -1.0))
        assertNull(usableHeading(trueHeading = 120.0, accuracyDegrees = 60.0))
    }

    @Test
    fun `the heading is asked for the turned screen`() {
        assertEquals(CLDeviceOrientationPortrait, deviceOrientationOf(UIInterfaceOrientationPortrait))
        assertEquals(CLDeviceOrientationPortrait, deviceOrientationOf(null))
        assertEquals(CLDeviceOrientationLandscapeRight, deviceOrientationOf(UIInterfaceOrientationLandscapeLeft))
        assertEquals(CLDeviceOrientationLandscapeLeft, deviceOrientationOf(UIInterfaceOrientationLandscapeRight))
        assertEquals(
            CLDeviceOrientationPortraitUpsideDown, deviceOrientationOf(UIInterfaceOrientationPortraitUpsideDown)
        )
    }
}
