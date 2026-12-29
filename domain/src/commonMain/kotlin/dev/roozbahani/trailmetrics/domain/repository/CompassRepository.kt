package dev.roozbahani.trailmetrics.domain.repository

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlinx.coroutines.flow.Flow

interface CompassRepository {
    /**
     * The direction the top of the screen points to, in degrees clockwise from true north in [0, 360), however the
     * screen is turned; null while the compass is missing or unreliable, which is also the first value then. Never
     * fails. The sensor runs only while this is collected. [near] is where the phone is, to some kilometers: magnetic
     * north differs from true north by place, and a platform whose compass knows its own location does not need it.
     */
    fun observeHeading(near: Coordinates): Flow<Double?>
}
