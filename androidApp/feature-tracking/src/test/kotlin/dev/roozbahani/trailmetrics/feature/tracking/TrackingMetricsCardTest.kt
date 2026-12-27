package dev.roozbahani.trailmetrics.feature.tracking

import org.junit.Test
import kotlin.test.assertEquals

class TrackingMetricsCardTest {

    @Test
    fun `cells that fit their share get equal columns`() {
        assertEquals(listOf(100, 100, 100, 100), metricColumnWidths(400, listOf(80, 60, 100, 70)))
    }

    @Test
    fun `a cell wider than its share gets what it needs and the others share the rest`() {
        assertEquals(listOf(80, 80, 160, 80), metricColumnWidths(400, listOf(60, 50, 160, 70)))
        assertEquals(listOf(130, 60, 150, 60), metricColumnWidths(400, listOf(130, 60, 150, 50)))
    }

    @Test
    fun `cells that fit exactly stay in one row and one pixel more makes two columns`() {
        assertEquals(listOf(130, 60, 150, 60), metricColumnWidths(400, listOf(130, 60, 150, 60)))
        assertEquals(listOf(200, 200), metricColumnWidths(400, listOf(130, 61, 150, 60)))
    }
}
