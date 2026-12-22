package dev.roozbahani.trailmetrics.feature.history

import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.time.Instant
import java.util.Locale
import java.util.TimeZone
import kotlin.test.assertEquals

/** The dates of History and Detail: the locale's own order and time, in the given zone. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class ActivityDateTextsTest {

    private fun texts(locale: String, zone: String = "UTC") = ActivityDateTexts(
        locale = Locale.forLanguageTag(locale),
        timeZone = TimeZone.getTimeZone(zone),
        resources = RuntimeEnvironment.getApplication().resources
    )

    @Test
    fun `en-IE puts the day before the month and has a 24-hour time`() {
        val texts = texts("en-IE")

        assertEquals("Sun, 20 Dec · 09:14", texts.dayAndTime(STARTED_AT))
        assertEquals("Sun 20 Dec 2026 · 09:14", texts.dayWithYearAndTime(STARTED_AT))
        assertEquals("December 2026", texts.month(STARTED_AT))
    }

    @Test
    fun `en-US puts the month before the day`() {
        val texts = texts("en-US")

        // The space before AM is the platform's own, a narrow no-break one in newer locale data.
        assertEquals("Sun, Dec 20 · 9:14 AM", texts.dayAndTime(STARTED_AT).replace('\u202f', ' '))
        assertEquals("Sun, Dec 20, 2026 · 9:14 AM", texts.dayWithYearAndTime(STARTED_AT).replace('\u202f', ' '))
    }

    @Test
    fun `day, time and month are those of the zone`() {
        val texts = texts("en-IE", zone = "Europe/Berlin")
        val lateInNovember = Instant.parse("2026-11-30T23:30:00Z").toEpochMilli()

        assertEquals("Tue, 1 Dec · 00:30", texts.dayAndTime(lateInNovember))
        assertEquals("December 2026", texts.month(lateInNovember))
    }

    private companion object {
        val STARTED_AT = Instant.parse("2026-12-20T09:14:00Z").toEpochMilli()
    }
}
