package dev.roozbahani.trailmetrics.data.location

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.tracking.BackgroundLocationUpdates
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.useContents
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.getAndUpdate
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.suspendCancellableCoroutine
import platform.CoreLocation.CLActivityType
import platform.CoreLocation.CLActivityTypeFitness
import platform.CoreLocation.CLActivityTypeOther
import platform.CoreLocation.CLAuthorizationStatus
import platform.CoreLocation.CLBackgroundActivitySession
import platform.CoreLocation.CLLocation
import platform.CoreLocation.CLLocationManager
import platform.CoreLocation.CLLocationManagerDelegateProtocol
import platform.CoreLocation.kCLAuthorizationStatusAuthorizedAlways
import platform.CoreLocation.kCLAuthorizationStatusAuthorizedWhenInUse
import platform.CoreLocation.kCLAuthorizationStatusNotDetermined
import platform.CoreLocation.kCLLocationAccuracyBest
import platform.Foundation.NSError
import platform.darwin.NSObject
import kotlin.coroutines.Continuation
import kotlin.coroutines.resume

private class LocationManagerDelegate(
    private val onUpdate: (CLLocation) -> Unit,
    private val onError: (NSError) -> Unit,
    private val onAuthorizationChange: (CLAuthorizationStatus) -> Unit
) : NSObject(), CLLocationManagerDelegateProtocol {

    override fun locationManager(manager: CLLocationManager, didUpdateLocations: List<*>) {
        (didUpdateLocations.lastOrNull() as? CLLocation)?.let(onUpdate)
    }

    override fun locationManager(manager: CLLocationManager, didFailWithError: NSError) {
        onError(didFailWithError)
    }

    override fun locationManagerDidChangeAuthorization(manager: CLLocationManager) {
        onAuthorizationChange(manager.authorizationStatus)
    }
}

/** The settings of the location manager that a tracking session changes, so a test can see them. */
internal interface LocationManagerSettings {
    var allowsBackgroundLocationUpdates: Boolean
    var pausesLocationUpdatesAutomatically: Boolean
    var activityType: CLActivityType
}

private class CLLocationManagerSettings(private val manager: CLLocationManager) : LocationManagerSettings {
    override var allowsBackgroundLocationUpdates: Boolean
        get() = manager.allowsBackgroundLocationUpdates
        set(value) {
            manager.allowsBackgroundLocationUpdates = value
        }
    override var pausesLocationUpdatesAutomatically: Boolean
        get() = manager.pausesLocationUpdatesAutomatically
        set(value) {
            manager.pausesLocationUpdatesAutomatically = value
        }
    override var activityType: CLActivityType
        get() = manager.activityType
        set(value) {
            manager.activityType = value
        }
}

private class CLLocationManagerCommands(private val manager: CLLocationManager) : LocationManagerCommands {
    override fun startUpdates() = manager.startUpdatingLocation()
    override fun stopUpdates() = manager.stopUpdatingLocation()
    override fun requestOneFix() = manager.requestLocation()
}

internal fun applyBackgroundTracking(settings: LocationManagerSettings, enabled: Boolean) {
    settings.allowsBackgroundLocationUpdates = enabled
    settings.pausesLocationUpdatesAutomatically = !enabled
    settings.activityType = if (enabled) CLActivityTypeFitness else CLActivityTypeOther
}

class IosLocationRepositoryImpl : LocationRepository, BackgroundLocationUpdates {

    // Two callers can wait for the user's one answer: the current location and the updates.
    private val pendingAuthorizations = MutableStateFlow<List<Continuation<Boolean>>>(emptyList())

    // The update handler reads CLLocation.coordinate, a C struct, with useContents.
    @OptIn(ExperimentalForeignApi::class)
    private val delegate = LocationManagerDelegate(
        onUpdate = { location ->
            val coordinates = location.coordinate.useContents {
                Coordinates(latitude = latitude, longitude = longitude)
            }

            updateHub.onFix(
                LocationUpdate.Success(
                    coordinates = coordinates,
                    speedMetersPerSecond = location.speed.takeIf { it >= 0 }?.toFloat(),
                    accuracyMeters = location.horizontalAccuracy.takeIf { it >= 0 }?.toFloat()
                )
            )
        },
        onError = { nsError ->
            updateHub.onError(RouteError.LocationUnavailable(Throwable(nsError.localizedDescription)))
        },
        onAuthorizationChange = { status ->
            if (status != kCLAuthorizationStatusNotDetermined) {
                val granted = status == kCLAuthorizationStatusAuthorizedWhenInUse ||
                    status == kCLAuthorizationStatusAuthorizedAlways
                pendingAuthorizations.getAndUpdate { emptyList() }.forEach { it.resume(granted) }
            }
        }
    )

    private val locationManager = CLLocationManager().apply {
        desiredAccuracy = kCLLocationAccuracyBest
        delegate = this@IosLocationRepositoryImpl.delegate
    }

    private val updateHub: LocationUpdateHub by lazy { LocationUpdateHub(CLLocationManagerCommands(locationManager)) }

    override suspend fun getCurrentLocation(): Result<Coordinates> {
        if (!ensureLocationPermission()) {
            return Result.failure(RouteError.MissingLocationPermission())
        }

        return suspendCancellableCoroutine { continuation ->
            val onResult: (Result<Coordinates>) -> Unit = { continuation.resume(it) }
            continuation.invokeOnCancellation { updateHub.removeOneFix(onResult) }
            updateHub.addOneFix(onResult)
        }
    }

    private suspend fun ensureLocationPermission(): Boolean {
        return when (locationManager.authorizationStatus) {
            kCLAuthorizationStatusAuthorizedWhenInUse, kCLAuthorizationStatusAuthorizedAlways -> true
            kCLAuthorizationStatusNotDetermined -> requestAuthorization()
            else -> false
        }
    }

    private suspend fun requestAuthorization(): Boolean = suspendCancellableCoroutine { continuation ->
        pendingAuthorizations.update { it + continuation }
        continuation.invokeOnCancellation { pendingAuthorizations.update { it - continuation } }
        locationManager.requestWhenInUseAuthorization()
    }

    override fun observeLocationUpdates(): Flow<LocationUpdate> = callbackFlow {
        val collector: (LocationUpdate) -> Unit = { trySend(it) }
        if (ensureLocationPermission()) {
            updateHub.addCollector(collector)
        } else {
            trySend(LocationUpdate.Unavailable(RouteError.MissingLocationPermission()))
        }

        awaitClose { updateHub.removeCollector(collector) }
    }

    private val backgroundActivity = BackgroundActivityHolder {
        val session = CLBackgroundActivitySession.backgroundActivitySession()
        BackgroundActivity { session.invalidate() }
    }

    override fun setEnabled(enabled: Boolean) {
        applyBackgroundTracking(CLLocationManagerSettings(locationManager), enabled)
        backgroundActivity.setHeld(enabled)
    }
}
