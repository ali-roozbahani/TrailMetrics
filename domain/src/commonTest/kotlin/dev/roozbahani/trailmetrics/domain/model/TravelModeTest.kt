package dev.roozbahani.trailmetrics.domain.model

import kotlin.test.Test
import kotlin.test.assertEquals

class TravelModeTest {

    @Test
    fun `running and walking are routed on foot and cycling by bicycle`() {
        assertEquals(
            mapOf(
                ActivityType.Running to TravelMode.Walking,
                ActivityType.Cycling to TravelMode.Bicycling,
                ActivityType.Walking to TravelMode.Walking
            ),
            ActivityType.entries.associateWith { it.travelMode }
        )
    }
}
