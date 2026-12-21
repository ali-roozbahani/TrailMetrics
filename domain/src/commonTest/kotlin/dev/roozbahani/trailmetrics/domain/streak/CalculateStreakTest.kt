package dev.roozbahani.trailmetrics.domain.streak

import dev.roozbahani.trailmetrics.domain.fakes.FakeLocalTimeZone
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class CalculateStreakTest {

    private val utc = FakeLocalTimeZone()

    /** The last active day D in the tests that name D. */
    private val lastDay = utcMillis(day = JAN_1_2026 + 100)

    private fun streakOn(daysAfterLast: Int) = calculateStreak(listOf(lastDay), lastDay + daysAfterLast * DAY, utc)

    @Test
    fun `no activity at all has no streak`() {
        assertNull(calculateStreak(emptyList(), lastDay, utc))
    }

    @Test
    fun `an activity today is a streak of one day`() {
        assertEquals(Streak(1, StreakDeadline.NotNear), streakOn(daysAfterLast = 0))
    }

    @Test
    fun `the streak is not near its end up to day 4`() {
        (0..4).forEach { assertEquals(Streak(1, StreakDeadline.NotNear), streakOn(it), "D+$it") }
    }

    @Test
    fun `on day 5 the streak ends tomorrow`() {
        assertEquals(Streak(1, StreakDeadline.EndsTomorrow), streakOn(daysAfterLast = 5))
    }

    @Test
    fun `on day 6 the streak ends today`() {
        assertEquals(Streak(1, StreakDeadline.EndsToday), streakOn(daysAfterLast = 6))
    }

    @Test
    fun `from day 7 on there is no streak`() {
        (7..9).forEach { assertNull(streakOn(it), "D+$it") }
    }

    @Test
    fun `the deadline changes at local midnight and not before`() {
        val started = utcMillis(day = JAN_1_2026, hour = 23, minute = 59)
        val endOfDay6 = utcMillis(day = JAN_1_2026 + 6, hour = 23, minute = 59) + 59_999

        assertEquals(StreakDeadline.EndsTomorrow, calculateStreak(listOf(started), endOfDay6 - DAY, utc)?.deadline)
        assertEquals(StreakDeadline.EndsToday, calculateStreak(listOf(started), endOfDay6 - DAY + 1, utc)?.deadline)
        assertEquals(StreakDeadline.EndsToday, calculateStreak(listOf(started), endOfDay6, utc)?.deadline)
        assertNull(calculateStreak(listOf(started), endOfDay6 + 1, utc))
    }

    @Test
    fun `two activities on both sides of midnight are two days`() {
        val midnight = utcMillis(day = JAN_1_2026 + 1, hour = 0)

        assertEquals(2, calculateStreak(listOf(midnight - 1, midnight), midnight, utc)?.activeDays)
    }

    @Test
    fun `two activities on one day are one day`() {
        val morning = utcMillis(day = JAN_1_2026, hour = 0)
        val evening = utcMillis(day = JAN_1_2026, hour = 23, minute = 59)

        assertEquals(Streak(1, StreakDeadline.NotNear), calculateStreak(listOf(evening, morning), evening, utc))
    }

    @Test
    fun `the day is the local one and not the UTC one`() {
        val beforeUtcMidnight = utcMillis(day = JAN_1_2026, hour = 23)
        val afterUtcMidnight = beforeUtcMidnight + 2 * HOUR
        val starts = listOf(beforeUtcMidnight, afterUtcMidnight)

        assertEquals(2, calculateStreak(starts, afterUtcMidnight, utc)?.activeDays)
        assertEquals(1, calculateStreak(starts, afterUtcMidnight, FakeLocalTimeZone(offsetHours = 2))?.activeDays)
        assertEquals(1, calculateStreak(starts, afterUtcMidnight, FakeLocalTimeZone(offsetHours = -5))?.activeDays)
    }

    @Test
    fun `a gap of 6 days keeps the chain and a gap of 7 days breaks it`() {
        val day = { offset: Int -> lastDay - offset * DAY }

        assertEquals(3, calculateStreak(listOf(day(0), day(6), day(12)), lastDay, utc)?.activeDays)
        assertEquals(2, calculateStreak(listOf(day(0), day(6), day(13), day(14)), lastDay, utc)?.activeDays)
    }

    @Test
    fun `only the active days count and the order of the activities does not matter`() {
        val starts = listOf(3, 0, 14, 8, 2).map { lastDay - it * DAY }

        assertEquals(Streak(5, StreakDeadline.EndsTomorrow), calculateStreak(starts, lastDay + 5 * DAY, utc))
    }

    @Test
    fun `a chain runs over the end of a month and of a year`() {
        val dec30 = utcMillis(day = JAN_1_2026 - 2)
        val jan2 = utcMillis(day = JAN_1_2026 + 1)

        assertEquals(2, calculateStreak(listOf(dec30, jan2), jan2, utc)?.activeDays)
    }

    @Test
    fun `an activity dated after today is ignored until its day comes`() {
        val tomorrow = lastDay + DAY

        assertNull(calculateStreak(listOf(tomorrow), lastDay, utc))
        assertEquals(1, calculateStreak(listOf(lastDay, tomorrow), lastDay, utc)?.activeDays)
        assertEquals(2, calculateStreak(listOf(lastDay, tomorrow), tomorrow, utc)?.activeDays)
    }

    @Test
    fun `an activity later today by a clock that was set back still counts`() {
        assertEquals(1, calculateStreak(listOf(lastDay + HOUR), lastDay, utc)?.activeDays)
    }

    @Test
    fun `a day of 23 or 25 hours is one day`() {
        listOf(1 to 2, 2 to 1).forEach { (before, after) ->
            // The offset changes at 01:00 UTC on the second day, as in central Europe.
            val zone = FakeLocalTimeZone(before, utcMillis(day = JAN_1_2026 + 1, hour = 1), after)
            val firstDayStart = utcMillis(day = JAN_1_2026, hour = 0) - before * HOUR
            val changeDayStart = firstDayStart + DAY
            val thirdDayStart = utcMillis(day = JAN_1_2026 + 2, hour = 0) - after * HOUR
            val starts = listOf(changeDayStart, thirdDayStart - 1)

            assertEquals(1, calculateStreak(starts, thirdDayStart - 1, zone)?.activeDays, "$before to $after")
            assertEquals(2, calculateStreak(starts + thirdDayStart, thirdDayStart, zone)?.activeDays)
            assertEquals(thirdDayStart, zone.nextLocalDayStartAfter(changeDayStart), "$before to $after")
        }
    }

    @Test
    fun `an activity before 1970 falls on its own day`() {
        assertEquals(-1L, utc.localDayAt(-1L))
        assertEquals(0L, utc.localDayAt(0L))
    }

    private fun utcMillis(day: Int, hour: Int = 12, minute: Int = 0): Long = day * DAY + hour * HOUR + minute * 60_000L

    private companion object {
        const val HOUR = 3_600_000L
        const val DAY = 24 * HOUR

        /** 2026-01-01 in days since 1970-01-01. */
        const val JAN_1_2026 = 20_454
    }
}
