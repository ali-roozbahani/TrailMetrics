package dev.roozbahani.trailmetrics.domain.model

/** A session the manager ended by itself at the end of its planned route, with the finished totals. */
data class SessionEndedByItself(val distanceMeters: Double, val elapsedMillis: Long)
