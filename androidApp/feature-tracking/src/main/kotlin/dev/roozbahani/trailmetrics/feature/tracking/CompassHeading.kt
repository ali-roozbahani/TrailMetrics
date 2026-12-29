package dev.roozbahani.trailmetrics.feature.tracking

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged

/**
 * The compass's heading while it [isNeeded], and null with the sensor off while it is not. [near] is asked once each
 * time the sensor starts: true north does not change over the way of a session, so a new location does not restart it.
 * Conflated: a slow collector gets the latest heading.
 */
internal fun CompassRepository.headingWhile(isNeeded: Flow<Boolean>, near: () -> Coordinates): Flow<Double?> =
    channelFlow {
        isNeeded.distinctUntilChanged().collectLatest { needed ->
            if (needed) observeHeading(near()).collect(::send) else send(null)
        }
    }.conflate()
