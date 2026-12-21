package dev.roozbahani.trailmetrics.data.common

import platform.Foundation.NSDate
import platform.Foundation.NSTimeZone
import platform.Foundation.dateWithTimeIntervalSince1970
import platform.Foundation.localTimeZone

private const val MILLIS_PER_SECOND = 1_000L

// localTimeZone follows a change of the system's zone; systemTimeZone keeps the one it read first.
internal actual fun platformUtcOffsetMillisAt(epochMillis: Long): Long =
    NSTimeZone.localTimeZone.utcOffsetMillisAt(epochMillis)

internal fun NSTimeZone.utcOffsetMillisAt(epochMillis: Long): Long {
    val date = NSDate.dateWithTimeIntervalSince1970(epochMillis.toDouble() / MILLIS_PER_SECOND)
    return secondsFromGMTForDate(date) * MILLIS_PER_SECOND
}
