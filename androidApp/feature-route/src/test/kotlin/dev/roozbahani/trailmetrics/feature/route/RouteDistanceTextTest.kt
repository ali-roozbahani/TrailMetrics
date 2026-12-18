package dev.roozbahani.trailmetrics.feature.route

import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.util.Locale
import kotlin.test.assertEquals

/**
 * The routed panel's distance (D15, `design/route/spec.md#route.routed`): one decimal in the locale's unit, kilometres
 * or miles at every length, in the locale's digits. Each test runs on API 26 (the unit system from the CLDR list) and
 * API 35 (from ICU).
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [26, 35])
class RouteDistanceTextTest {

    private fun text(locale: String, meters: Double): String =
        RouteDistanceText(Locale.forLanguageTag(locale), RuntimeEnvironment.getApplication().resources).text(meters)

    @Test
    fun `a metric locale shows kilometres with one decimal`() {
        assertEquals("4.2 km", text("en-IE", 4200.0))
        assertEquals("4.2 km", text("en-IE", 4249.0))
        assertEquals("1.0 km", text("en-IE", 1000.0))
        assertEquals("12.0 km", text("en-IE", 11_999.0))
    }

    @Test
    fun `a metric route below a kilometre is still in kilometres`() {
        assertEquals("0.8 km", text("en-IE", 800.0))
        assertEquals("0.0 km", text("en-IE", 0.0))
    }

    @Test
    fun `the US and UK systems show miles with one decimal`() {
        assertEquals("0.8 mi", text("en-US", 1234.0))
        assertEquals("2.6 mi", text("en-US", 4200.0))
        assertEquals("1.0 mi", text("en-GB", 1609.344))
        assertEquals("1.0 mi", text("en-LR", 1609.344))
        assertEquals("1.0 mi", text("en-MM", 1609.344))
    }

    @Test
    fun `the digits and the separator are the locale's`() {
        assertEquals("1,2 km", text("de-DE", 1234.0))
        assertEquals("1.2 km", text("en-CA", 1234.0))
    }

    @Test
    fun `a tie rounds to the even tenth`() {
        assertEquals("1.2 km", text("en-IE", 1250.0))
        assertEquals("1.4 km", text("en-IE", 1350.0))
    }

    @Test
    fun `a locale with no region takes its likely region`() {
        assertEquals("1,0 km", text("de", 1000.0))
        assertEquals("1.0 mi", text("en", 1609.344))
    }

    @Test
    fun `a value that is not finite or negative shows as zero`() {
        assertEquals("0.0 km", text("en-IE", Double.NaN))
        assertEquals("0.0 mi", text("en-US", Double.POSITIVE_INFINITY))
        assertEquals("0.0 km", text("en-IE", -0.01))
    }
}
