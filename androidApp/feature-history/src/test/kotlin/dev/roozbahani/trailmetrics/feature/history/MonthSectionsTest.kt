package dev.roozbahani.trailmetrics.feature.history

import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import dev.roozbahani.trailmetrics.domain.model.toSummary
import dev.roozbahani.trailmetrics.feature.history.fakes.activityRecord
import org.junit.Test
import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId
import kotlin.test.assertEquals

/** The month sections of `design/history/spec.md#history.list`; iOS tests the same cases. */
class MonthSectionsTest {

    private fun startedAt(id: Long, instant: String): ActivitySummary =
        activityRecord(id).copy(startedAtEpochMillis = Instant.parse(instant).toEpochMilli()).toSummary()

    @Test
    fun `two activities of one month share a section`() {
        val activities = listOf(startedAt(1, "2026-12-20T09:14:00Z"), startedAt(2, "2026-12-12T14:02:00Z"))

        assertEquals(listOf(MonthSection(YearMonth.of(2026, 12), activities)), monthSections(activities, UTC))
    }

    @Test
    fun `the same month of two years is two sections`() {
        val thisYear = startedAt(1, "2026-12-20T09:14:00Z")
        val lastYear = startedAt(2, "2025-12-20T09:14:00Z")

        assertEquals(
            listOf(
                MonthSection(YearMonth.of(2026, 12), listOf(thisYear)),
                MonthSection(YearMonth.of(2025, 12), listOf(lastYear))
            ),
            monthSections(listOf(thisYear, lastYear), UTC)
        )
    }

    @Test
    fun `late on the last day of a month in UTC is the next month in a zone ahead of it`() {
        val activities = listOf(startedAt(1, "2026-11-30T23:30:00Z"))

        assertEquals(YearMonth.of(2026, 12), monthSections(activities, ZoneId.of("Europe/Berlin")).single().month)
        assertEquals(YearMonth.of(2026, 11), monthSections(activities, UTC).single().month)
    }

    @Test
    fun `an empty list has no section`() {
        assertEquals(emptyList(), monthSections(emptyList(), UTC))
    }

    @Test
    fun `the order of the list is kept`() {
        val activities = listOf(
            startedAt(4, "2026-12-20T09:14:00Z"),
            startedAt(9, "2026-12-12T14:02:00Z"),
            startedAt(2, "2026-11-27T18:40:00Z"),
            startedAt(7, "2026-11-15T08:55:00Z")
        )

        val sections = monthSections(activities, UTC)

        assertEquals(listOf(YearMonth.of(2026, 12), YearMonth.of(2026, 11)), sections.map { it.month })
        assertEquals(activities, sections.flatMap { it.activities })
    }

    private companion object {
        val UTC: ZoneId = ZoneId.of("UTC")
    }
}
