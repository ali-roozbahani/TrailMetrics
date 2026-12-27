package dev.roozbahani.trailmetrics.core.ui.format

import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.util.Locale
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals

// Every test names its locale (the plan's D9). The en-IE cases are those of domain's former
// MetricsFormatterTest (deleted with MetricsFormatter), worked out by hand from its rules, except what the
// plan changes: calories round a tie to even (D4: 122.5 is "122 kcal"), and an hour and more shows hours
// (the owner's decision 1 of 2026-12-05: "1:40:05", not "100:05").
// Each test runs on API 26 (the oldest ICU the app meets, minSdk) and API 35, unless its own @Config says otherwise.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [26, 35])
class MetricTextsTest {

    private val enIe = Locale.forLanguageTag("en-IE")
    private val enUs = Locale.forLanguageTag("en-US")
    private val enGb = Locale.forLanguageTag("en-GB")
    private val deDe = Locale.forLanguageTag("de-DE")
    private val arEg = Locale.forLanguageTag("ar-EG")
    private val myMm = Locale.forLanguageTag("my-MM")

    private fun texts(locale: Locale) = MetricTexts(locale, RuntimeEnvironment.getApplication().resources)

    @Test
    fun `en-IE keeps today's metric texts`() {
        // en-IE is the metric test locale of the plan (D9).
        assertEquals(UnitSystem.Metric, unitSystemOf(enIe))
        val texts = texts(enIe)

        // Below 1000 m, whole metres, truncated.
        assertEquals("0 m", texts.distance(0.0))
        assertEquals("42 m", texts.distance(42.7))
        assertEquals("850 m", texts.distance(850.0))
        assertEquals("999 m", texts.distance(999.9))
        // From 1000 m, km with two decimals, padded and rounded; the carry reaches the integer part.
        assertEquals("1.00 km", texts.distance(1000.0))
        assertEquals("1.50 km", texts.distance(1500.0))
        assertEquals("10.00 km", texts.distance(10_000.0))
        assertEquals("1.05 km", texts.distance(1050.0))
        assertEquals("1.00 km", texts.distance(1004.0))
        assertEquals("2.00 km", texts.distance(1999.0))
        assertEquals("1.23 km", texts.distance(1234.5))

        // km/h with one decimal ("kph" never: the unit is the resource's); a tie rounds to the even tenth; the sign
        // of a negative value is kept.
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
        assertFalse(texts.speed(10f).contains("kph"))

        // Whole kcal, half to even (D4).
        assertEquals("-- kcal", texts.calories(null))
        assertEquals("0 kcal", texts.calories(0.0))
        assertEquals("0 kcal", texts.calories(0.4))
        assertEquals("123 kcal", texts.calories(123.4))
        assertEquals("124 kcal", texts.calories(123.6))
        assertEquals("122 kcal", texts.calories(122.5))
        assertEquals("124 kcal", texts.calories(123.5))

        // Minutes and seconds, two digits each, below an hour; milliseconds below a second are dropped.
        assertEquals("00:00", texts.elapsedTime(0))
        assertEquals("00:01", texts.elapsedTime(1_000))
        assertEquals("00:59", texts.elapsedTime(59_000))
        assertEquals("01:00", texts.elapsedTime(60_000))
        assertEquals("01:01", texts.elapsedTime(61_000))
        assertEquals("05:00", texts.elapsedTime(300_000))
        assertEquals("59:59", texts.elapsedTime(3_599_000))
        assertEquals("00:00", texts.elapsedTime(999))
        assertEquals("00:59", texts.elapsedTime(59_999))
        assertEquals("59:59", texts.elapsedTime(3_599_999))
    }

    @Test
    fun `an hour and more shows hours`() {
        val texts = texts(enIe)

        assertEquals("1:00:00", texts.elapsedTime(HOUR))
        assertEquals("1:40:05", texts.elapsedTime(HOUR + 40 * MINUTE + 5_000))
        assertEquals("10:00:00", texts.elapsedTime(10 * HOUR))
        // Hours are not wrapped into days and not grouped.
        assertEquals("100:00:05", texts.elapsedTime(100 * HOUR + 5_000))
        assertEquals("1000:00:00", texts.elapsedTime(1000 * HOUR))
    }

    @Test
    fun `an elapsed time is written in the locale's digits`() {
        val texts = texts(arEg)

        assertEquals("٠٠:٠٠", texts.elapsedTime(0))
        assertEquals("٠٥:٠٠", texts.elapsedTime(5 * MINUTE))
        assertEquals("١:٤٠:٠٥", texts.elapsedTime(HOUR + 40 * MINUTE + 5_000))
    }

    @Test
    fun `a negative elapsed time shows as zero`() {
        assertEquals("00:00", texts(enIe).elapsedTime(-1))
        assertEquals("00:00", texts(enIe).elapsedTime(-HOUR))
    }

    @Test
    fun `en-US shows miles and mph`() {
        assertEquals(UnitSystem.UsCustomary, unitSystemOf(enUs))
        assertImperialEnglish(texts(enUs))
    }

    @Test
    fun `en-GB shows miles and mph`() {
        assertEquals(UnitSystem.UkImperial, unitSystemOf(enGb))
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
        // Calories and durations do not depend on the unit system.
        assertEquals("122 kcal", texts.calories(122.5))
        assertEquals("1:40:05", texts.elapsedTime(HOUR + 40 * MINUTE + 5_000))
    }

    @Test
    fun `a stated minimum is rounded up, so the distance does not read it before it is reached`() {
        val imperial = texts(enUs)
        assertEquals("0.12 mi", imperial.distance(200.0))
        assertEquals("0.13 mi", imperial.distanceRoundedUp(200.0))
        assertEquals("0.13 mi", texts(enGb).distanceRoundedUp(200.0))
        assertEquals("٠٫١٣ mi", texts(Locale.forLanguageTag("en-US-u-nu-arab")).distanceRoundedUp(200.0))

        val metric = texts(enIe)
        assertEquals("200 m", metric.distanceRoundedUp(200.0))
        assertEquals("200 m", metric.distanceRoundedUp(199.2))
        assertEquals("1.00 km", metric.distanceRoundedUp(999.5))
        assertEquals("1.24 km", metric.distanceRoundedUp(1234.5))
        assertEquals("1,24 km", texts(deDe).distanceRoundedUp(1234.5))
        assertEquals("٢٠٠ m", texts(arEg).distanceRoundedUp(200.0))
    }

    @Test
    fun `a distance that is exact at the shown decimals is not raised`() {
        val imperial = texts(enUs)
        (0..300).forEach { hundredths ->
            val meters = hundredths / 100.0 * 1609.344
            assertEquals(imperial.distance(meters), imperial.distanceRoundedUp(meters), "$hundredths hundredths")
        }
        val metric = texts(enIe)
        (0..300).forEach { hundredths ->
            val meters = 1000.0 + hundredths * 10.0
            assertEquals(metric.distance(meters), metric.distanceRoundedUp(meters), "$meters m")
        }
        assertEquals("0.00 mi", imperial.distanceRoundedUp(Double.NaN))
        assertEquals("0 m", metric.distanceRoundedUp(-0.5))
    }

    @Test
    fun `de-DE writes a comma and kilometres`() {
        val texts = texts(deDe)

        assertEquals("999 m", texts.distance(999.9))
        assertEquals("1,00 km", texts.distance(1000.0))
        // The space before the unit is the resource's.
        assertEquals("1,23 km", texts.distance(1234.5))
        assertEquals("1.234,57 km", texts.distance(1_234_567.8))
        assertEquals("3,6 km/h", texts.speed(1f))
        assertEquals("0,4 km/h", texts.speed(0.125f))
        assertEquals("1.234 kcal", texts.calories(1234.4))
        assertEquals("05:00", texts.elapsedTime(5 * MINUTE))
        assertEquals("1:40:05", texts.elapsedTime(HOUR + 40 * MINUTE + 5_000))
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

    // API 26 and 27 answer from the fixed CLDR list (no LocaleData.getMeasurementSystem below API 28).
    @Test
    @Config(sdk = [26, 27])
    fun `the unit system below API 28 comes from the CLDR list`() {
        assertEquals(UnitSystem.UsCustomary, unitSystemOf(myMm))
        assertUnitSystemsOutsideMyanmar()
    }

    // API 28 and above answer from ICU; the answers are the same as the list's, except Myanmar: API 28's ICU puts MM
    // in the US system (as the list does), API 35's in the UK system (a later CLDR moved it). Both show miles and mph.
    @Test
    @Config(sdk = [28, 35])
    fun `the unit system from API 28 comes from ICU`() {
        assertNotEquals(UnitSystem.Metric, unitSystemOf(myMm))
        assertEquals("1.00 mi", texts(Locale.forLanguageTag("en-MM")).distance(1609.344))
        assertUnitSystemsOutsideMyanmar()
    }

    private fun assertUnitSystemsOutsideMyanmar() {
        assertEquals(UnitSystem.UsCustomary, unitSystemOf(enUs))
        assertEquals(UnitSystem.UsCustomary, unitSystemOf(Locale.forLanguageTag("en-LR")))
        assertEquals(UnitSystem.UkImperial, unitSystemOf(enGb))
        assertEquals(UnitSystem.Metric, unitSystemOf(enIe))
        assertEquals(UnitSystem.Metric, unitSystemOf(deDe))
        assertEquals(UnitSystem.Metric, unitSystemOf(Locale.forLanguageTag("en-CA")))
        assertEquals(UnitSystem.Metric, unitSystemOf(Locale.forLanguageTag("en-AU")))
        // No region: the likely region decides, as ICU does ("de" is DE, "en" is US).
        assertEquals(UnitSystem.Metric, unitSystemOf(Locale.forLanguageTag("de")))
        assertEquals(UnitSystem.UsCustomary, unitSystemOf(Locale.forLanguageTag("en")))
    }

    private companion object {
        const val MINUTE = 60_000L
        const val HOUR = 60 * MINUTE
    }
}
