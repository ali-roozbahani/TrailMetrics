package dev.roozbahani.trailmetrics.domain.streak

import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone

/** A chain of active days that is still alive; no streak is a null [Streak]. */
data class Streak(
    /** The count of the chain's active days, at least 1; the days without an activity between them do not count. */
    val activeDays: Int,
    val deadline: StreakDeadline
)

/** How close the chain is to its end, by the days since the last active day D. */
enum class StreakDeadline {
    /** D to D+4. */
    NotNear,

    /** D+5. */
    EndsTomorrow,

    /** D+6, the last day the chain can be continued. */
    EndsToday
}

/**
 * The streak at [nowMillis] of activities that started at [startedAtEpochMillis] (in any order); null when there is
 * none (`docs/roadmap.md`, P3).
 *
 * An activity counts for the local day on which it started, in the zone the phone is set to now. Each active day of the
 * chain is at most [MAX_DAYS_BETWEEN_ACTIVE_DAYS] after the one before it, and today is at most that many days after
 * the last one. A day after today (the phone's clock was set back) is ignored until it comes.
 */
fun calculateStreak(startedAtEpochMillis: List<Long>, nowMillis: Long, timeZone: LocalTimeZone): Streak? {
    val today = timeZone.localDayAt(nowMillis)
    val activeDays = startedAtEpochMillis
        .map { timeZone.localDayAt(it) }
        .filter { it <= today }
        .distinct()
        .sortedDescending()
    val lastActiveDay = activeDays.firstOrNull() ?: return null
    val deadline = when (today - lastActiveDay) {
        in 0 until MAX_DAYS_BETWEEN_ACTIVE_DAYS - 1 -> StreakDeadline.NotNear
        MAX_DAYS_BETWEEN_ACTIVE_DAYS - 1 -> StreakDeadline.EndsTomorrow
        MAX_DAYS_BETWEEN_ACTIVE_DAYS -> StreakDeadline.EndsToday
        else -> return null
    }
    val chainLinks = activeDays
        .zipWithNext { later, earlier -> later - earlier }
        .takeWhile { it <= MAX_DAYS_BETWEEN_ACTIVE_DAYS }
    return Streak(activeDays = chainLinks.size + 1, deadline = deadline)
}

/** The local calendar day at [epochMillis], as days since 1970-01-01. */
internal fun LocalTimeZone.localDayAt(epochMillis: Long): Long =
    (epochMillis + utcOffsetMillisAt(epochMillis)).floorDiv(MILLIS_PER_DAY)

/** When the local day after the one of [epochMillis] starts. */
internal fun LocalTimeZone.nextLocalDayStartAfter(epochMillis: Long): Long {
    val localMidnight = (localDayAt(epochMillis) + 1) * MILLIS_PER_DAY
    // The offset can change before midnight (daylight saving time), so it is read again near midnight.
    val estimate = localMidnight - utcOffsetMillisAt(epochMillis)
    return localMidnight - utcOffsetMillisAt(estimate)
}

private const val MAX_DAYS_BETWEEN_ACTIVE_DAYS = 6L
private const val MILLIS_PER_DAY = 86_400_000L
