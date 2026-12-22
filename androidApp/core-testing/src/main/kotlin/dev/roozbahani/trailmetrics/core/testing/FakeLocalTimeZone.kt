package dev.roozbahani.trailmetrics.core.testing

import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone

/** A zone [offsetMillis] from UTC, all year. */
class FakeLocalTimeZone(var offsetMillis: Long = 0L) : LocalTimeZone {
    override fun utcOffsetMillisAt(epochMillis: Long): Long = offsetMillis
}
