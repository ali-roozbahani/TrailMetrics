package dev.roozbahani.trailmetrics.data.common

import java.util.TimeZone

internal actual fun platformUtcOffsetMillisAt(epochMillis: Long): Long =
    TimeZone.getDefault().getOffset(epochMillis).toLong()
