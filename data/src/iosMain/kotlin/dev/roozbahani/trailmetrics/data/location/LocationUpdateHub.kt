package dev.roozbahani.trailmetrics.data.location

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import platform.Foundation.NSLock

/** The calls of the one `CLLocationManager` that start and stop its work, so a test can see them. */
internal interface LocationManagerCommands {
    fun startUpdates()
    fun stopUpdates()
    fun requestOneFix()
}

/**
 * Shares one location manager between everybody who needs it: the updates run from the first collector to the last, so
 * the Route screen that stops collecting does not end the updates of a running session.
 *
 * `requestLocation` ends with the updates stopped, and `stopUpdatingLocation` drops a request that waits. So a single
 * fix comes from the running updates when there are any, and each is started again when the other one ended it.
 *
 * Callable from any thread; callbacks run on the caller's.
 */
internal class LocationUpdateHub(private val commands: LocationManagerCommands) {
    private val lock = NSLock()
    private val collectors = mutableListOf<(LocationUpdate) -> Unit>()
    private val waitingForOneFix = mutableListOf<(Result<Coordinates>) -> Unit>()
    private var isOneFixRequested = false

    fun addCollector(collector: (LocationUpdate) -> Unit) = locked {
        collectors += collector
        if (collectors.size == 1) commands.startUpdates()
    }

    /** Does nothing for a collector that was never added. */
    fun removeCollector(collector: (LocationUpdate) -> Unit) = locked {
        if (collectors.remove(collector) && collectors.isEmpty()) {
            commands.stopUpdates()
            if (waitingForOneFix.isNotEmpty()) requestOneFix()
        }
    }

    fun addOneFix(onResult: (Result<Coordinates>) -> Unit) = locked {
        waitingForOneFix += onResult
        if (collectors.isEmpty() && !isOneFixRequested) requestOneFix()
    }

    fun removeOneFix(onResult: (Result<Coordinates>) -> Unit) = locked {
        waitingForOneFix -= onResult
    }

    fun onFix(update: LocationUpdate.Success) = deliver(update, Result.success(update.coordinates))

    fun onError(error: RouteError) = deliver(LocationUpdate.Unavailable(error), Result.failure(error))

    private fun deliver(update: LocationUpdate, oneFix: Result<Coordinates>) {
        val receivers = locked {
            if (isOneFixRequested) {
                isOneFixRequested = false
                if (collectors.isNotEmpty()) commands.startUpdates()
            }
            (collectors.toList() to waitingForOneFix.toList()).also { waitingForOneFix.clear() }
        }
        receivers.first.forEach { it(update) }
        receivers.second.forEach { it(oneFix) }
    }

    private fun requestOneFix() {
        isOneFixRequested = true
        commands.requestOneFix()
    }

    private inline fun <T> locked(block: () -> T): T {
        lock.lock()
        try {
            return block()
        } finally {
            lock.unlock()
        }
    }
}
