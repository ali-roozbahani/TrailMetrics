package dev.roozbahani.trailmetrics.feature.history

import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId

/** The activities that started in one [month], in the list's order; never empty. */
internal data class MonthSection(val month: YearMonth, val activities: List<ActivitySummary>)

/**
 * [activities] grouped by the month they started in, as a clock in [zone] shows it
 * (`design/history/spec.md#history.list`). The order of the list is kept, inside a section and between sections, and a
 * month has one section only, so it can key a lazy list.
 */
internal fun monthSections(activities: List<ActivitySummary>, zone: ZoneId): List<MonthSection> =
    activities
        .groupBy { YearMonth.from(Instant.ofEpochMilli(it.startedAtEpochMillis).atZone(zone)) }
        .map { (month, inMonth) -> MonthSection(month, inMonth) }
