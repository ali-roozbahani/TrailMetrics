package dev.roozbahani.trailmetrics.domain.fakes

import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone

/** A zone [offsetHours] from UTC until [changesAt], and [offsetHoursAfter] from then on. */
class FakeLocalTimeZone(
    var offsetHours: Int = 0,
    private val changesAt: Long = Long.MAX_VALUE,
    private val offsetHoursAfter: Int = 0
) : LocalTimeZone {
    override fun utcOffsetMillisAt(epochMillis: Long): Long =
        (if (epochMillis < changesAt) offsetHours else offsetHoursAfter) * 3_600_000L
}
