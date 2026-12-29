package dev.roozbahani.trailmetrics.core.testing

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow

/** A compass that gives no heading until [turnTo]; a new collection gets the last one at once. */
class FakeCompassRepository : CompassRepository {
    private val heading = MutableStateFlow<Double?>(null)

    /** Where the phone was at each [observeHeading], in call order. */
    val observedNear = mutableListOf<Coordinates>()

    /** How many collections run now: the sensor is on while there is one. */
    val activeCollectors: Int
        get() = heading.subscriptionCount.value

    override fun observeHeading(near: Coordinates): Flow<Double?> {
        observedNear += near
        return heading
    }

    /** The phone points to [degrees] clockwise from true north; null is a compass that is not reliable. */
    fun turnTo(degrees: Double?) {
        heading.value = degrees
    }
}
