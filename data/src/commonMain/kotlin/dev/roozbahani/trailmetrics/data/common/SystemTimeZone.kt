package dev.roozbahani.trailmetrics.data.common

import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone

class SystemTimeZone : LocalTimeZone {
    override fun utcOffsetMillisAt(epochMillis: Long): Long = platformUtcOffsetMillisAt(epochMillis)
}

/** The offset from UTC at [epochMillis] of the zone the phone is set to, read again on every call. */
internal expect fun platformUtcOffsetMillisAt(epochMillis: Long): Long
