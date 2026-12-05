package dev.roozbahani.trailmetrics.core.ui.format

import android.icu.util.LocaleData
import android.icu.util.ULocale
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.util.Locale
import kotlin.test.assertEquals

// Every test names its locale (the plan's D9). The en-IE cases are those of the domain's
// MetricsFormatterTest for distance, speed and calories, worked out by hand from its rules, except the one the
// plan changes: calories round a tie to even (D4: 122.5 is "122 kcal").
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MetricTextsTest {

    private val enIe = Locale.forLanguageTag("en-IE")
    private val enUs = Locale.forLanguageTag("en-US")
    private val enGb = Locale.forLanguageTag("en-GB")
    private val deDe = Locale.forLanguageTag("de-DE")

    private fun texts(locale: Locale) = MetricTexts(locale, RuntimeEnvironment.getApplication().resources)

    @Test
    fun `en-IE keeps today's metric texts`() {
        // en-IE is the metric test locale of the plan (D9): ICU reports it as SI.
        assertEquals(LocaleData.MeasurementSystem.SI, LocaleData.getMeasurementSystem(ULocale.forLocale(enIe)))
        val texts = texts(enIe)

        // Below 1000 m, whole metres, truncated.
        assertEquals("0 m", texts.distance(0.0))
        assertEquals("42 m", texts.distance(42.7))
        assertEquals("999 m", texts.distance(999.9))
        // From 1000 m, km with two decimals, padded and rounded; the carry reaches the integer part.
        assertEquals("1.00 km", texts.distance(1000.0))
        assertEquals("1.50 km", texts.distance(1500.0))
        assertEquals("10.00 km", texts.distance(10_000.0))
        assertEquals("1.05 km", texts.distance(1050.0))
        assertEquals("1.00 km", texts.distance(1004.0))
        assertEquals("2.00 km", texts.distance(1999.0))

        // km/h with one decimal; a tie rounds to the even tenth; the sign of a negative value is kept.
        assertEquals("-- km/h", texts.speed(null))
        assertEquals("0.0 km/h", texts.speed(0f))
        assertEquals("3.6 km/h", texts.speed(1f))
        assertEquals("9.0 km/h", texts.speed(2.5f))
        assertEquals("36.0 km/h", texts.speed(10f))
        // 2.7666667 m/s = 9.96 km/h: the carry reaches the integer part.
        assertEquals("10.0 km/h", texts.speed(2.7666667f))
        // 0.125 m/s = 0.45 km/h and 0.625 m/s = 2.25 km/h: half to even.
        assertEquals("0.4 km/h", texts.speed(0.125f))
        assertEquals("2.2 km/h", texts.speed(0.625f))
        assertEquals("-9.0 km/h", texts.speed(-2.5f))
        assertEquals("-0.4 km/h", texts.speed(-0.125f))
        assertEquals("0.0 km/h", texts.speed(-0.01f))

        // Whole kcal, half to even (D4).
        assertEquals("-- kcal", texts.calories(null))
        assertEquals("0 kcal", texts.calories(0.0))
        assertEquals("0 kcal", texts.calories(0.4))
        assertEquals("123 kcal", texts.calories(123.4))
        assertEquals("124 kcal", texts.calories(123.6))
        assertEquals("122 kcal", texts.calories(122.5))
        assertEquals("124 kcal", texts.calories(123.5))
    }

    @Test
    fun `en-US shows miles and mph`() {
        assertEquals(LocaleData.MeasurementSystem.US, LocaleData.getMeasurementSystem(ULocale.forLocale(enUs)))
        assertImperialEnglish(texts(enUs))
    }

    @Test
    fun `en-GB shows miles and mph`() {
        assertImperialEnglish(texts(enGb))
    }

    private fun assertImperialEnglish(texts: MetricTexts) {
        // Miles with two decimals at every length: no metres, no threshold.
        assertEquals("0.00 mi", texts.distance(0.0))
        assertEquals("0.05 mi", texts.distance(80.4672))
        assertEquals("0.62 mi", texts.distance(999.9))
        assertEquals("1.00 mi", texts.distance(1609.344))
        assertEquals("3.11 mi", texts.distance(5000.0))
        // 1 m/s = 2.237 mph, 10 m/s = 22.369 mph.
        assertEquals("0.0 mph", texts.speed(0f))
        assertEquals("2.2 mph", texts.speed(1f))
        assertEquals("22.4 mph", texts.speed(10f))
        // Calories do not depend on the unit system.
        assertEquals("122 kcal", texts.calories(122.5))
    }

    @Test
    fun `de-DE writes a comma and kilometres`() {
        val texts = texts(deDe)

        assertEquals("999 m", texts.distance(999.9))
        assertEquals("1,00 km", texts.distance(1000.0))
        assertEquals("1,23 km", texts.distance(1234.5))
        assertEquals("1.234,57 km", texts.distance(1_234_567.8))
        assertEquals("3,6 km/h", texts.speed(1f))
        assertEquals("0,4 km/h", texts.speed(0.125f))
        assertEquals("1.234 kcal", texts.calories(1234.4))
    }

    @Test
    fun `the placeholders follow the unit system`() {
        assertEquals("-- km/h", texts(enIe).speed(null))
        assertEquals("-- km/h", texts(deDe).speed(null))
        assertEquals("-- mph", texts(enUs).speed(null))
        assertEquals("-- mph", texts(enGb).speed(null))
        assertEquals("-- kcal", texts(enIe).calories(null))
        assertEquals("-- kcal", texts(enUs).calories(null))
        assertEquals("-- kcal", texts(deDe).calories(null))
    }

    @Test
    fun `no negative zero`() {
        val metric = texts(enIe)
        assertEquals("0.0 km/h", metric.speed(-0.01f))
        assertEquals("0.0 km/h", metric.speed(-0f))
        assertEquals("0 kcal", metric.calories(-0.4))
        assertEquals("0 kcal", metric.calories(-0.0))
        assertEquals("0 m", metric.distance(-0.5))
        assertEquals("0 m", metric.distance(-0.0))

        val imperial = texts(enUs)
        assertEquals("0.00 mi", imperial.distance(-1.0))
        assertEquals("0.0 mph", imperial.speed(-0.01f))

        assertEquals("0,0 km/h", texts(deDe).speed(-0.01f))
    }

    @Test
    fun `a non-finite value`() {
        val metric = texts(enIe)
        assertEquals("0 m", metric.distance(Double.NaN))
        assertEquals("0 m", metric.distance(Double.POSITIVE_INFINITY))
        assertEquals("0 m", metric.distance(Double.NEGATIVE_INFINITY))
        assertEquals("-- km/h", metric.speed(Float.NaN))
        assertEquals("-- km/h", metric.speed(Float.POSITIVE_INFINITY))
        assertEquals("-- kcal", metric.calories(Double.NaN))
        assertEquals("-- kcal", metric.calories(Double.NEGATIVE_INFINITY))

        val imperial = texts(enUs)
        assertEquals("0.00 mi", imperial.distance(Double.NaN))
        assertEquals("-- mph", imperial.speed(Float.NEGATIVE_INFINITY))
    }
}
