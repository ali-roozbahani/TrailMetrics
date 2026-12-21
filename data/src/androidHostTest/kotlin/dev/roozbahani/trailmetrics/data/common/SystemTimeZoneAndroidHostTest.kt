package dev.roozbahani.trailmetrics.data.common

import org.junit.After
import org.junit.Test
import java.util.TimeZone
import kotlin.test.assertEquals

class SystemTimeZoneAndroidHostTest {

    private val original = TimeZone.getDefault()
    private val timeZone = SystemTimeZone()

    @After
    fun tearDown() {
        TimeZone.setDefault(original)
    }

    @Test
    fun `the offset is the one of the zone set now, with daylight saving time`() {
        assertOffset("Europe/Berlin", WINTER, hours = 1.0)
        assertOffset("Europe/Berlin", SUMMER, hours = 2.0)
        assertOffset("America/New_York", WINTER, hours = -5.0)
        assertOffset("Asia/Kolkata", SUMMER, hours = 5.5)
        assertOffset("Pacific/Kiritimati", SUMMER, hours = 14.0)
    }

    private fun assertOffset(zoneId: String, epochMillis: Long, hours: Double) {
        TimeZone.setDefault(TimeZone.getTimeZone(zoneId))
        assertEquals((hours * MILLIS_PER_HOUR).toLong(), timeZone.utcOffsetMillisAt(epochMillis), zoneId)
    }

    private companion object {
        const val MILLIS_PER_HOUR = 3_600_000

        /** 2026-01-15 and 2026-07-15, 12:00 UTC. */
        const val WINTER = 1_768_478_400_000L
        const val SUMMER = 1_784_116_800_000L
    }
}
