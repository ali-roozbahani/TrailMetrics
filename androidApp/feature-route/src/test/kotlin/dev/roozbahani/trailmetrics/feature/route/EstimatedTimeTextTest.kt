package dev.roozbahani.trailmetrics.feature.route

import android.content.res.Resources
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import kotlin.test.assertEquals

/** [estimatedTimeText]: the minutes of D1 as the routed panel shows them (`design/route/spec.md#route.routed`). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class EstimatedTimeTextTest {

    private val resources: Resources = RuntimeEnvironment.getApplication().resources

    @Test
    fun `under an hour shows the minutes`() {
        assertEquals("≈ 1 min", estimatedTimeText(minutes = 1, resources = resources))
        assertEquals("≈ 25 min", estimatedTimeText(minutes = 25, resources = resources))
        assertEquals("≈ 59 min", estimatedTimeText(minutes = 59, resources = resources))
    }

    @Test
    fun `a whole number of hours shows the hours only`() {
        assertEquals("≈ 1 h", estimatedTimeText(minutes = 60, resources = resources))
        assertEquals("≈ 2 h", estimatedTimeText(minutes = 120, resources = resources))
    }

    @Test
    fun `from an hour on shows the hours and the minutes`() {
        assertEquals("≈ 1 h 1 min", estimatedTimeText(minutes = 61, resources = resources))
        assertEquals("≈ 1 h 10 min", estimatedTimeText(minutes = 70, resources = resources))
        assertEquals("≈ 2 h 59 min", estimatedTimeText(minutes = 179, resources = resources))
    }
}
