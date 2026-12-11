package dev.roozbahani.trailmetrics.data.common

import platform.Foundation.NSBundle
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** A Kotlin test executable has no bundle id, so the mapping is tested with given ids. */
class PlatformHttpClientIosTest {

    @Test
    fun `a bundle id is sent in the header Google checks an iOS-apps restriction against`() {
        assertEquals(
            mapOf("X-Ios-Bundle-Identifier" to "dev.roozbahani.TrailMetrics"),
            bundleIdHeaders("dev.roozbahani.TrailMetrics")
        )
    }

    @Test
    fun `no bundle id sends no header`() {
        assertTrue(bundleIdHeaders(null).isEmpty())
    }

    @Test
    fun `the default headers carry the running binary's own bundle id`() {
        assertEquals(bundleIdHeaders(NSBundle.mainBundle.bundleIdentifier), platformDefaultHeaders())
    }
}
