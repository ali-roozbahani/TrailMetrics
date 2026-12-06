package dev.roozbahani.trailmetrics.data.location

import android.location.Location
import android.os.Parcel
import com.google.android.gms.common.internal.safeparcel.SafeParcelWriter
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationAvailability
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.tasks.TaskCompletionSource
import java.lang.reflect.Proxy

/**
 * A [FusedLocationProviderClient] for the host: the client is an interface with dozens of members, so a
 * [Proxy] answers the three the repository calls and fails on any other.
 *
 * - `getCurrentLocation` throws [currentLocationThrows] when set, else returns [currentLocation]'s task, which the
 *   test completes.
 * - `requestLocationUpdates` throws [requestUpdatesThrows] when set, else records the callback in [callbacks].
 * - `removeLocationUpdates` records the callback in [removedCallbacks].
 */
class FakeFusedLocationClient {
    val currentLocation = TaskCompletionSource<Location?>()
    var currentLocationThrows: Exception? = null
    var requestUpdatesThrows: Exception? = null
    val callbacks = mutableListOf<LocationCallback>()
    val removedCallbacks = mutableListOf<LocationCallback>()

    val client: FusedLocationProviderClient = Proxy.newProxyInstance(
        FusedLocationProviderClient::class.java.classLoader,
        arrayOf(FusedLocationProviderClient::class.java)
    ) { _, method, args ->
        when (method.name) {
            "getCurrentLocation" -> {
                currentLocationThrows?.let { throw it }
                currentLocation.task
            }
            "requestLocationUpdates" -> {
                requestUpdatesThrows?.let { throw it }
                callbacks += args.filterIsInstance<LocationCallback>().single()
                completedTask()
            }
            "removeLocationUpdates" -> {
                removedCallbacks += args.filterIsInstance<LocationCallback>().single()
                completedTask()
            }
            else -> error("unexpected call: ${method.name}")
        }
    } as FusedLocationProviderClient

    private fun completedTask(): Task<Any?> = Tasks.forResult(null)
}

/**
 * A [LocationAvailability] as the system delivers it: its constructor is not public, so it is read from a parcel
 * in its own format (field 4, the status: below 1000 is available).
 */
fun locationAvailability(available: Boolean): LocationAvailability {
    val parcel = Parcel.obtain()
    try {
        val header = SafeParcelWriter.beginObjectHeader(parcel)
        SafeParcelWriter.writeInt(parcel, AVAILABILITY_STATUS_FIELD, if (available) 0 else UNAVAILABLE_STATUS)
        SafeParcelWriter.finishObjectHeader(parcel, header)
        parcel.setDataPosition(0)
        return LocationAvailability.CREATOR.createFromParcel(parcel)
    } finally {
        parcel.recycle()
    }
}

private const val AVAILABILITY_STATUS_FIELD = 4
private const val UNAVAILABLE_STATUS = 1000

/** A fix at [latitude], [longitude], with a speed and an accuracy only when given. */
fun location(latitude: Double, longitude: Double, speed: Float? = null, accuracy: Float? = null): Location =
    Location("test").apply {
        this.latitude = latitude
        this.longitude = longitude
        speed?.let { this.speed = it }
        accuracy?.let { this.accuracy = it }
    }
