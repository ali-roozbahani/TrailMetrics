package dev.roozbahani.trailmetrics.domain.util

/** The time zone the phone is set to now; a change of it shows in the next call. */
interface LocalTimeZone {
    /** What to add to UTC to get the local time at [epochMillis], daylight saving time included. */
    fun utcOffsetMillisAt(epochMillis: Long): Long
}
