package dev.roozbahani.trailmetrics

import org.junit.Test
import kotlin.test.assertEquals

/**
 * Predictive back is on from Android 13 (owner decision of 2026-12-07): `android:enableOnBackInvokedCallback="true"`
 * in the merged manifest. At target 37 it is already the default on Android 16 and later; the attribute adds 13 to 15.
 * `BackDuringLiveSessionConfirmsTest` (androidTest) shows that the Tracking screen still asks before a live session is
 * left with it on. Plain JUnit: the merged manifest is a file, no Android framework is needed.
 */
class PredictiveBackManifestTest {

    @Test
    fun `the app opts in to predictive back`() {
        assertEquals("true", MergedManifest.applicationAttribute("enableOnBackInvokedCallback"))
    }
}
