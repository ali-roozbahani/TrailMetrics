package dev.roozbahani.trailmetrics.data.common

import platform.Foundation.NSTimeZone
import platform.Foundation.systemTimeZone
import platform.Foundation.timeZoneWithName
import kotlin.test.Test
import kotlin.test.assertEquals

class SystemTimeZoneIosTest {

    @Test
    fun `the offset of a zone has its daylight saving time`() {
        assertOffset("Europe/Berlin", WINTER, hours = 1.0)
        assertOffset("Europe/Berlin", SUMMER, hours = 2.0)
        assertOffset("America/New_York", WINTER, hours = -5.0)
        assertOffset("Asia/Kolkata", SUMMER, hours = 5.5)
        assertOffset("Pacific/Kiritimati", SUMMER, hours = 14.0)
    }

    // A test cannot change the system's zone, and localTimeZone does not follow setDefaultTimeZone.
    @Test
    fun `the zone is the one the system is set to`() {
        listOf(WINTER, SUMMER).forEach { epochMillis ->
            assertEquals(
                NSTimeZone.systemTimeZone.utcOffsetMillisAt(epochMillis),
                SystemTimeZone().utcOffsetMillisAt(epochMillis)
            )
        }
    }

    private fun assertOffset(zoneId: String, epochMillis: Long, hours: Double) {
        val zone = checkNotNull(NSTimeZone.timeZoneWithName(zoneId)) { "no zone $zoneId" }
        assertEquals((hours * MILLIS_PER_HOUR).toLong(), zone.utcOffsetMillisAt(epochMillis), zoneId)
    }

    private companion object {
        const val MILLIS_PER_HOUR = 3_600_000

        /** 2026-01-15 and 2026-07-15, 12:00 UTC. */
        const val WINTER = 1_768_478_400_000L
        const val SUMMER = 1_784_116_800_000L
    }
}
