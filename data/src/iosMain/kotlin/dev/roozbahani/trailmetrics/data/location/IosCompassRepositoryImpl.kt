package dev.roozbahani.trailmetrics.data.location

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOn
import platform.CoreLocation.CLDeviceOrientation
import platform.CoreLocation.CLDeviceOrientationLandscapeLeft
import platform.CoreLocation.CLDeviceOrientationLandscapeRight
import platform.CoreLocation.CLDeviceOrientationPortrait
import platform.CoreLocation.CLDeviceOrientationPortraitUpsideDown
import platform.CoreLocation.CLHeading
import platform.CoreLocation.CLLocationManager
import platform.CoreLocation.CLLocationManagerDelegateProtocol
import platform.CoreLocation.kCLLocationAccuracyThreeKilometers
import platform.UIKit.UIApplication
import platform.UIKit.UIInterfaceOrientation
import platform.UIKit.UIInterfaceOrientationLandscapeLeft
import platform.UIKit.UIInterfaceOrientationLandscapeRight
import platform.UIKit.UIInterfaceOrientationPortraitUpsideDown
import platform.UIKit.UISceneActivationStateForegroundActive
import platform.UIKit.UIWindowScene
import platform.darwin.NSObject

/** [mainDispatcher] is the main thread's: the location manager reports on the thread it was made on. */
class IosCompassRepositoryImpl(private val mainDispatcher: CoroutineDispatcher) : CompassRepository {

    // The system corrects for the place itself, so [near] is not needed.
    override fun observeHeading(near: Coordinates): Flow<Double?> = callbackFlow {
        if (!CLLocationManager.headingAvailable()) {
            trySend(null)
            awaitClose()
            return@callbackFlow
        }
        val delegate = HeadingDelegate { trySend(it) }
        val manager = CLLocationManager()
        manager.delegate = delegate
        manager.headingFilter = MIN_TURN_DEGREES
        manager.headingOrientation = screenOrientation()
        // The true heading is known only while the same manager also has a location, the coarsest one being enough.
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
        // Holds `delegate` too, which the manager does not.
        awaitClose {
            manager.stopUpdatingHeading()
            manager.stopUpdatingLocation()
            if (manager.delegate === delegate) manager.delegate = null
        }
    }.conflate().distinctUntilChanged().flowOn(mainDispatcher)
}

private class HeadingDelegate(private val onHeading: (Double?) -> Unit) :
    NSObject(), CLLocationManagerDelegateProtocol {

    override fun locationManager(manager: CLLocationManager, didUpdateHeading: CLHeading) {
        val orientation = screenOrientation()
        // The next heading is for the turned screen; this one is still for the old one.
        if (manager.headingOrientation != orientation) {
            manager.headingOrientation = orientation
        } else {
            onHeading(usableHeading(didUpdateHeading.trueHeading, didUpdateHeading.headingAccuracy))
        }
    }
}

/** Null for a heading that is not known (either value is negative then) or may be off by more than an eighth turn. */
internal fun usableHeading(trueHeading: Double, accuracyDegrees: Double): Double? =
    trueHeading.takeIf { it >= 0 && accuracyDegrees in 0.0..MAX_HEADING_ERROR_DEGREES }?.mod(360.0)

private fun screenOrientation(): CLDeviceOrientation {
    val scenes = UIApplication.sharedApplication.connectedScenes.filterIsInstance<UIWindowScene>()
    val scene = scenes.firstOrNull { it.activationState == UISceneActivationStateForegroundActive }
    return deviceOrientationOf(scene?.effectiveGeometry?.interfaceOrientation)
}

/** A screen turned to the left belongs to a phone turned to the right: the two are named from opposite sides. */
internal fun deviceOrientationOf(screen: UIInterfaceOrientation?): CLDeviceOrientation = when (screen) {
    UIInterfaceOrientationLandscapeLeft -> CLDeviceOrientationLandscapeRight
    UIInterfaceOrientationLandscapeRight -> CLDeviceOrientationLandscapeLeft
    UIInterfaceOrientationPortraitUpsideDown -> CLDeviceOrientationPortraitUpsideDown
    else -> CLDeviceOrientationPortrait
}

private const val MIN_TURN_DEGREES = 1.0
private const val MAX_HEADING_ERROR_DEGREES = 45.0
